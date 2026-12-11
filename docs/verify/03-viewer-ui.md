# 03 ビューアの画面（構成図・部品の詳細・凡例）

この章は、作業単位 **V2** の実装に必要なことをすべて書く。対象は、構成図・部品の詳細・凡例の 3 つの画面と、それらを今のページの仕組み（`CodeDoc` → `CodePane` → `SpecHost` → `SpecCanvas`、中身は `SpecVisual`）に載せるための変更である。新しいビュー階層は作らない。新しい first responder も作らない。変更のレビュー（V3）の画面の中身は章 04 が書くが、ページの種類 `DocView.review` をタブ・履歴・ステータスバーに載せる所と、V3 が中身を入れるフック（2.10）の名前と形まではこの章が決める。行番号はビューアの今の `main` のもの。例はモックの会員登録の画面（`register`、`onSubmit`、`POST /members`）を使う。試験は章 09 の共有アプリ `verify-app` を `tools/verify-fixture.py` で使い捨てのリポジトリにしたもので行う（11 節）。

章の番号は 00 概要 / 01 記録の形式 / 02 ビューアのモデル / 03 この章 / 04 変更のレビュー / 05 送信とマージ / 06 verify run / 07 verify mutate / 08 viz とエージェントの手順書 / 09 試験計画 / 10 作業単位。この章の中の節は「5.4」「7 節」のように書く。

## 1. 範囲と前提

### 1.1 この章で作るファイル

| ファイル | 中身 |
|---|---|
| `Sources/VerifyBoard.swift` | 文言 `VText`、描画の語彙（マーク・2 段の箱の描き方）、`VerifyPage`、構成図の組み立てと配置、右の欄 `VerifyPanel`、`MainController` の拡張（開く・閉じる・キー）、`extension VRow`（`isOffPlatform`。1.2 の計算プロパティ）、シナリオ `VBOARD`・`VKEYS`・`VSTALE`・`VRACE`・`V1` と、シナリオだけが使う `VScenarioChange`（10.1） |
| `Sources/VerifyPart.swift` | 部品の詳細の組み立て、右の欄の中身（テスト範囲・選択中の行の検証結果）、一覧の選んだ行の下の検証結果（6.8）、飛び先、シナリオ `VPART` |
| `Sources/VerifyLegend.swift` | 凡例のオーバーレイ `LegendView`、シナリオ `VLEGEND` |
| `Sources/VerifyHooks.swift` | V3 が中身を入れるフック（2.10）。V2 は何もしない形で置き、V3 がこのファイルの中身を差し替える |

既存のファイルで変える所は 2.3 の表にすべて挙げる。

### 1.2 章 02 のモデルから読む項目

この章はモデルを作らない。`VStore` が作った `VScreen` を読むだけである。下は章 02 の 3 節の定義のうち、この章が読む項目の写しで、名前と形は章 02 と同じ（章 02 にあってここに無い項目をこの章は読まない）。`VRecState` は章 02 の 3 節を 1 文字も変えずに写したもので、その中の `// +` と節の番号（6.1 など）は章 02 のものである。`// 03` の付いた計算プロパティはこの章が `Sources/VerifyBoard.swift` の `extension` で作る。

```swift
extension VStore {
    // この章が呼ぶのは 2 つだけ。どちらもメインスレッドから呼び、done はメインスレッドで呼ばれる
    static func load(_ p: Project, app: JApp, screen: String, change: VChangeRef?, done: @escaping (VScreen?) -> Void)
        // 作るのはメインスレッドの外。キャッシュに有効なモデルがあれば、呼び出しの中で done を呼ぶ（章 02 の 8.2）。
        // screen は JApp.specs の値（sub spec の値でもよい。モデルは親の画面に直して作り、VScreen.screen は親の id）。
        // nil = 画面として読めない（spec が無い・JSON が壊れている・8 MB を超える・画面の spec でない。章 02 の 9 節）
    static func isStale(_ s: VScreen, done: @escaping (Bool) -> Void)
}

protocol VChangeRef {                     // 章 02 の 7 節。タグの元にする変更
    var id: String { get }
    var label: String { get }
    func files(_ p: Project) -> VFiles
    func tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?)   // failure は章 02 の 8.4.1
}

final class VScreen {
    let app: JApp, screen: String         // screen は直した後の画面の id（分割された画面は親）
    let specRel: String                   // 画面の spec（分割された画面は親の spec）
    let title: String                     // metadata.displayName → metadata.name → screen の順で最初にあるもの
    let platforms: [String]               // 有効なプラットフォーム。"ios" "android" "web" の順
    let parts: [VPart]                    // 列ごと、spec に書かれた順
    let edges: [VEdge]
    let hasDataFlow: Bool, hasBranchContracts: Bool
    let storeFound: Bool                  // 記録の置き場所（<state>/verify/<store key>/）がある
    let records: [String: VRecState]      // platform → 画面の記録
    let appRecords: [String: VRecState]   // platform → アプリ全体（_app）の記録。アプリ全体の部品の記録の行とお知らせに使う
    let problems: [String]                // 読めなかった記録。1 件 1 行の表示用の文（章 02 の 6.1）
    let changeLabel: String?              // タグ（変更・新規）が指す変更の名前。nil = タグを持たない
    func counts() -> VCounts              // 章 02 の 6.11（下）
    var noneCount: Int                    // 章 02 の 6.11
}
struct VCounts { var byState = [Int](repeating: 0, count: 6); var total: Int { byState.reduce(0, +) } }   // byState は VState.rawValue で引く。total は計算プロパティ（章 02 の 6.11）
struct VEdge { let from, to: String; let inferred: Bool; let label: String? }   // 部品の id。label は線の横の短い文字（"401・426"）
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

final class VPart {
    enum Kind { case screen, method, useCase, helper, repository, api, appWide }
    enum TestKind { case branch, unit, screen, response, appUnit }
    enum Verify { case tests(TestKind), byCallers([String]), none, noBranch, unmeasured }
        // tests: 行（rows）を持つ ／ byCallers: 呼び出し元（契約のあるメソッドの部品の id。空の配列もある）のテスト範囲（記録の scope.real）に
        //   実装ファイルがある ／ none: 検証なし（専用のテストがなく、記録の extents で分岐が 1 つ以上）／ noBranch: 専用のテストがなく、分岐が 0
        //   （画面テストのケースが無い画面もこれ）／ unmeasured: 専用のテストがなく、記録がないので分からない
    let id: String                        // 画面の中で一意。作り直しても同じ。この章は中身を解釈しない
    let kind: Kind
    let column: Int                       // 0 画面 / 1 ViewModel / 2 UseCase・ヘルパークラス / 3 Repository / 4 API / 5 アプリ全体（帯）
    let name: String                      // 識別子: "onSubmit" "RegisterUseCase" "POST /members"、画面はレイアウトのファイル名 "register.json"
    let owner: String?                    // method のクラス名 "RegisterViewModel"
    let label: String?                    // 人が書いた文: 画面は metadata.displayName、ほかは description（API は notes）。無ければ nil
    let specRel: String, specLine: Int    // 宣言のある spec と行。契約があり宣言が別の spec にあれば specRel は契約の spec で specLine = 0。
                                          //   記録だけが知っている部品も specLine = 0
    let contractLine: Int?                // 契約（branchContracts.methods.<名前>、unitContracts のその target）の行。specRel の中。無ければ nil
    var places: [VLoc] {                  // spec の中の場所。先頭が主な場所（章 02 の 3 節）
        guard declared else { return [] }
        var out: [VLoc] = []
        if let c = contractLine { out.append(VLoc(rel: specRel, line: c)) }
        if specLine > 0, specLine != contractLine { out.append(VLoc(rel: specRel, line: specLine)) }
        return out
    }
    let verify: Verify
    let rows: [VRow]                      // 四角と数はすべてここから作る
    let elsewhere: [VRow]                 // excludedOutcomes のうち by: "unit" のもの（章 02 の 4.7 の 2）。rows に入らない。
                                          //   四角にせず、数にも入れない。部品の詳細の「別のテストで検証（by: unit）」の畳んだ節に出す
    let unspecified: [VUnspec]            // 仕様にない分岐（suppressed でないもの）。プラットフォームごとの記録の 1 件が 1 つ
    let suppressed: [VUnspec]             // 雑音として数えない分岐
    let mutants: [VMutantInfo]            // この部品の範囲のミュータントのうち status が survived・no_coverage のもの
    let impl: [String: VImpl]             // platform → 実装の範囲（記録の extents）。無ければ空
    let scope: VScope
    let tests: [String: VLoc]             // platform → テストのファイルと、この部品のテストが始まる行
    var tag: VTag?
    let fallback: SpecTarget?             // 記録がないときの b の行き先（今の spec 表示と同じ探し方）
    let missing: Bool                     // 宣言はあるがファイルが無い（画面のレイアウトだけが使う）
    let declared: Bool                    // spec に宣言がある（false = 記録だけが知っている部品）
    let calls: [String]                   // この部品の行が名前を挙げた操作（正規の名前。出た順、同じ名前は 1 度）。method だけ
    var unspecifiedCounts: [(platform: String, count: Int)] {   // 仕様にない分岐のプラットフォームごとの数（vPlatforms の順、0 は入れない）
        vPlatforms.compactMap { p in
            let n = unspecified.filter { $0.platform == p }.count
            return n > 0 ? (p, n) : nil
        }
    }
    func counts() -> VCounts              // 章 02 の 6.11。elsewhere は rows に無いので数に入らない
}
struct VImpl { let rel: String; let startLine, endLine: Int; let armsTotal, armsUnexecuted: Int? }
struct VLoc { let rel: String; let line: Int; var platform: String? = nil; var text = "" }   // この章は rel と line だけを使う
enum VTag { case changed, new }
struct VScope {
    let measured: Bool                    // 記録の scope.measured
    let real: [String]                    // 範囲内の部品の id（自分を含む）
    let mocked: [VMock]
    let appStatuses: [String]             // この部品が呼ぶ操作のステータスのうち、app contracts spec の apiOutcomeRules が扱うもの
}
struct VMock { let op, method, path: String; let apiPart: String?; let scenarios: [String] }

final class VRow {
    enum Kind { case branch, note, excluded, unitCase, uiCase, response }
    let key: String                       // 部品の中で一意。作り直しても同じ
    let kind: Kind
    let title: String                     // branch・note = 番号 "3" ／ excluded = ステータス "500"（unreachedOps の行は "api.<op>"）
                                          //   ／ unitCase・uiCase = ケース名 ／ response = ステータス "201"
    let method: String                    // branch・note・excluded = メソッド名 ／ unitCase = target ／ uiCase = テストの metadata.name ／ response = ""
    let branch: Int                       // branch・note = n。ほかは 0
    let when: [(String, JNode)], then: [(String, JNode)]   // spec のキーの順。branch 以外は空
    let notes: String?                    // branch = notes ／ note = note ／ unitCase = intent ／ uiCase = description。人が書いた文。無ければ nil
    let condMeaning: [String: String]     // when の cond が指す名前 → conditions.<名前>.meaning
    let specRel: String, specLine: Int
    let specText: String                  // その行の JSON（整形済み。40 行を超える分は切ってある）
    let platforms: [String]               // この行が対象にするプラットフォーム（空 = 検証対象外のプラットフォームだけを指す行。理由は `why`: (a) か (b)）
    let state: VState                     // プラットフォームと alsos をまとめた状態
    let checks: [String: VChecks]         // platform →
    let results: [String: VRowResult]     // platform →
    let alsos: [VRow]                     // alsoStatuses の写し（title = ステータス）。四角は親の行に含める
    let excluded: (by: String, reason: String)?   // excluded の行と、検証対象外になったレスポンスの行
    let ops: [(op: String, called: Bool)] // この行が「呼ぶ」「呼ばない」と宣言した操作
    let responseOf: (method: String, branch: Int?)?   // response: 対応する分岐
    var tag: VTag?
    let items: VChecks                    // プラットフォームと alsos をまとめた 4 項目（章 02 の 6.4。6.3 の帯に使う）
    let why: String                       // state の理由の文（章 02 の 6.12）
    let at: Date?                         // uiCase: 最も新しい結果の時刻
}
enum VState: UInt8 { case verified, ineffective, excluded, unspecified, unmeasured, broken }
struct VChecks { var spec = VCheck.ok, test = VCheck.unknown, detect = VCheck.unknown, fresh = VCheck.unknown }
enum VCheck: UInt8 { case ok, ng, na, unknown }   // OK ／ 欠けている ／ 対象外 ／ 未計測
struct VRowResult {
    let test: String?                     // "passed" "failed" "skipped" "missing"。記録が無い・読めない・その行が無ければ nil（古い記録の値は入る）
    let failure: String?, runAt: Date?, hash7: String?   // failure は記録の tests[].failure.message を文字列にしたもの
    let fresh: Bool                       // その platform の run が fresh
    let detected: String?                 // "yes" "no" "unknown" "not_applicable"。mutation が fresh でなければ nil
    let killer: VMutantInfo?, mutantsTried: Int, mutationAt: Date?
    let testLoc: VLoc?                    // 生成テストの中の、この行のテストの行
    let state: VState                     // この platform だけで見た状態（章 02 の 6.3。レスポンスの行は章 02 の 6.7 の 4 の値）
    let why: String                       // その状態の理由の文（章 02 の 6.12）
}
struct VMutantInfo { let id, rel: String; let line: Int; let op, before, after, status, platform: String }
struct VUnspec { let id, rel: String; let line, column: Int; let kind, excerpt, platform, precision: String; let suppressed: String?; let tags: [String] }
```

この章が `extension` で足す計算プロパティ（`Sources/VerifyBoard.swift`）:

```swift
extension VRow {
    // 03: 検証対象外のプラットフォームだけを指す行（Q18。章 02 の 6.4 の 3 の (a)・(b) の行。理由は why）
    var isOffPlatform: Bool { kind == .branch && platforms.isEmpty }
}
```

- **`counts()` と `elsewhere`**: 構成図の合計（5.2）・部品の検証結果の文（5.9）・内訳（6.2）の数は、章 02 の `counts()` が返す数である。`counts()` は `rows` の行だけを数え、`elsewhere`（`excludedOutcomes` のうち `by: "unit"`）は `rows` に無いので数に入らない（設計の決定 Q17。章 02 の 6.11）。
- **API のレスポンスの鮮度**（設計の決定 C）: レスポンスの行の状態と `why` は章 02 の 6.7 が決める。`records[p].api == .stale` のプラットフォームでは、記録の値によらず未計測で、`why` は `OpenAPI の文書が記録と違う`。run が stale でも `api` が fresh なら記録のレスポンスの値を使う。OpenAPI の文書だけが変わったときは API の部品の四角だけが未計測になる。

状態の名前は `VState` の順に、検証済み（`verified`）／テストが効いていない（`ineffective`）／検証対象外（`excluded`）／仕様にない分岐（`unspecified`）／未計測（`unmeasured`）／テストなし・失敗（`broken`）。

検出（ミューテーション）が `not_applicable`（この行に適用できるミューテーションがない）の行は、章 02 の 6.3 のとおり状態は未計測で、検証済みにも検証対象外にもならない（設計の決定 I5）。この章は、その行の 4 項目の「検出」を未計測（枠だけ）で描き、理由を `適用できるミューテーションがない` と出す（6.3・6.6）。`detected` が `unknown` の理由は `未実行`。

## 2. ページの仕組みへの載せ方

### 2.1 ページの種類とキー

`Sources/Code.swift` の `CodeDoc`（`:27`）に足す。

```swift
enum DocView: Equatable { case file, diff, board, part(String), review(String) }
// part の値は VPart.id、review の値は変更の id（章 04）

// CodeDoc に足すもの
var view = DocView.file
var vApp: JApp?, vScreen: String?      // board・part: どの画面か（読み込み後は VScreen.screen = 親の画面の id に直す）
var vAliases: Set<String> = []         // board・part: このタブを開くのに使われた画面の id（sub spec の id を含む。2.4）
var vName: String?                     // part: 部品の name（タブの題と読み込み前のページに出す。2.4）
var vChange: VChangeRef?               // board・part: タグの元にする変更（作り直しのときも同じものを渡す）
var loadGen = 0                        // 読み込みの世代（2.6）
var isVerify: Bool { switch view { case .board, .part, .review: return true; default: return false } }
var pageKey: String {
    switch view {
    case .file: return "file|" + rel
    case .diff: return "diff|" + rel
    case .board: return "board|" + rel
    case .part(let id): return "part|" + rel + "|" + id
    case .review(let id): return "review|" + id
    }
}
```

- `diffKind`（`Code.swift:31`）に `didSet { if diffKind != .none { view = .diff } }` を足す。差分を作る 3 つの関数は変えない。
- `rel` の値: `board`・`part` は `VScreen.specRel`（読み込みの前は `app.specPath(screen)`。sub spec から開いて食い違ったときは 2.6 の 6 で直す）。`review` は空文字。
- 1 つの spec に対してタブは「文書か生の JSON（`file|rel`、今と同じく 1 つを共有）」「構成図（`board|rel`）」「部品ごとの詳細（`part|rel|id`）」が並ぶ。タブは今と同じ最大 8 で、古いものから閉じる。手で閉じる形（タブの ×・ホイールボタンのクリック・`x`・⌘W）と、閉じた後に出すタブは、章 11 の 5j。列に入らない時は、タブの列を横に送れる（章 11 の 5j.10〜5j.16）。
- **画面 1 つに構成図のタブは 1 つ**（部品の詳細は部品 1 つに 1 つ）。`pageKey` に変更は入れない。別の変更（`change?.id` が `doc.vChange?.id` と違う）で同じ画面を開くと、そのタブの `vChange` を入れ替えて読み込み直す（2.4 の `openBoard` の 2）。前の変更のタグは残らない。
- `board`・`part` の `CodeDoc` は `visual` を必ず持つ（読み込み中も、読み込み中の `SpecVisual` を持つ）。本文は `openSpecVisual`（`SpecApp.swift:22-23`）と同じく空の 1 行。`tag` は空文字、`decls` は空。

### 2.2 `SpecVisual` に足すもの

`Sources/SpecModel.swift` の `SpecVisual`（`:533`）に 4 つ足す。

```swift
var verify: VerifyPage?        // 検証ページのときだけ。nil = 今までの spec・OpenAPI のページ
var offsetX: CGFloat = 0       // 横の送り（構成図だけが使う）
var width: CGFloat = 0         // 中身の幅。layout(width:) が入れる（構成図は盤の幅、ほかは渡された幅）
var crumbLead: [String] = []   // パンくずの先頭に淡く出す部分
```

`VerifyPage`（`Sources/VerifyBoard.swift`）は、ページの種類・モデル・配置の結果・選択から決まる表示をまとめて持つ。

```swift
final class VerifyPage {
    enum Kind { case loading, failed(String), board, part(String) }
    var kind: Kind
    var screen: VScreen?
    var retryKey: String?                   // git の失敗で作れなかったページ: そのキーの待ち（章 02 の 8.4.1）が終わるまで読み直さない。値は cacheKey
    var goneFrom: VScreen?                  // 「部品が無い」ページのうち、git の失敗なしで作ったモデルから作ったもの: そのモデル。強参照（2.6）
    var changedOnly = false                 // 「変更箇所のみ表示」
    var restGroup = -1                      // 「契約のないメソッド」の折りたたみ（SpecVisual.folded の番号）
    var partItem: [String: Int] = [:], itemPart: [Int: String] = [:]   // 部品の id ⇄ items の添字
    var rowItem: [String: Int] = [:], itemRow: [Int: String] = [:]     // 行のキー ⇄ items の添字（部品の詳細）
    var markRows: [(part: String, row: String)] = []                    // SPrim.tag が指す行
    var pickRow: [String: String] = [:]     // 構成図で四角を押した行（部品の id → 行のキー）
    // 配置の結果（layoutBoard が入れる）
    var top: CGFloat = 0, laidEdges: [[CGPoint]?] = [], bandRect = NSRect.zero, bandParts = 0   // laidEdges は vs.edges と同じ添字（5.5 の 5）
    var dense = false, colX: [CGFloat] = [], colW: CGFloat = 0, gap: CGFloat = 0, boardW: CGFloat = 0
    var colHeadY: CGFloat = 0, colHeadH: CGFloat = 0, colHead: [NSAttributedString] = []
    var toggleRect = NSRect.zero, truncated = 0
    var moreRect = NSRect.zero, headDump: VHeadDump?   // 部品の詳細の見出しの「… 続きを表示」の矩形（描いた文字の矩形と同じ。ページの座標）とダンプの値（layoutPartHead が入れる。6.2、10.3）
    // 選択から決まるもの（computeScope が入れる）
    var mocked: Set<Int> = [], tagged: Set<Int> = []
    var scopeOn = false, scopeOrange = false, caption: NSAttributedString?
    var near: Set<Int> = []                 // 選択に関係のある部品の項目（relatedIds。章 11 の 5h.1）
    var restItem = -1                       // 「契約のないメソッド」の行の項目（restGroup は畳みの番号で別物）
    // 選択を外すこと（章 11 の 5h.4・5h.6）
    var cleared = false, lastPick: String?, firstPick: String?
    static let opensSelected = true         // 新しく開いた構成図は最初の部品を選んで始める
    static let headingPick = "c1_rest"      // 見出しの行を lastPick に覚えるときの印（置き方が予約している id）
    var drawn: VDrawn?                      // 描いた結果の記録（試験のときだけ。章 11 の 5h.3）
    // 部品の詳細の畳み（作り直しで節の題で持ち越す。2.6 の 4）
    var foldedTitles: Set<String> = [], openMore: Set<String> = []
    var selectMaxMs = 0.0                   // SpecHost.select の最も長かった時間（vTrace のときだけ入れる。10.3）
    var laidSel: Int?                       // 部品の詳細: 最後に配置したときの選択（6.8）
    var under: (item: Int, rowH: CGFloat, blockH: CGFloat, x: CGFloat, w: CGFloat, ops: [VOp])?   // 部品の詳細: 選んだ行の下の検証結果（layoutTable が入れ、layout(width:) の初めに nil。x・w は置いた左端と幅。6.8）
    var selectMs: [Double] = []             // 部品の詳細: 選択が変わった select の時間（10.2 の VKEYS の 4）
    // 右クリックで右の欄に出した部品（章 11 の 5k）
    var panelPart: String?                  // 右の欄が選択の代わりに出す部品の id（nil: 選択の部品）。部品に向く操作は全部これに向く
    func panelShown() -> Int?               // panelPart の項目（モデルにあるときだけ。無ければ右の欄は選択の部品）
    func panelItem(_ v: SpecVisual) -> Int? // panelShown() ?? v.sel（右の欄と、部品に向く操作が見る項目）
    var panelNote: VPanelNote?              // 右の欄が最後に書いた 1・2 行目とボタン（シナリオだけ。10.3 の VERIFY panel）
    init(_ k: Kind) { kind = k }
}
```

`VDrawn`（描いた結果の記録）に `var panelRing: Int?`（右の欄の部品の枠を描いた項目。試験のためだけ）。`VPanelNote`（`part`・`head`・`sub`・`footer`。どれも既定は `-`）と `VPanelRing`（右の欄の部品の枠の形: `outset` 4・`width` 2.5・`colour(_ p: VPart?)` は `Pal.mMod`）は章 11 の 5k.4。

### 2.3 既存の関数の変更（すべて）

「1 ページ = 1 つのファイル `rel`」を前提にしている所と、新しい描画・右の欄のために変える所。ここに無い既存の関数は変えない。

**`Sources/Code.swift`**

| 場所 | 変更 |
|---|---|
| `TabInfo`（`:1264`） | `let view: DocView` を足す |
| `TabStrip.draw`（`:1323-1324`） | 「縮めるときは拡張子を落とし、プラットフォームのマークを付ける」は `view` が `.file`・`.diff` のときだけ。それ以外は題をそのまま `fitMiddle` に渡す |
| `refreshTabs`（`:1443`） | `TabInfo(…, view: $0.view)` |
| `show`（`:1451`） | タブを探す条件を `$0.pageKey == doc.pageKey` にする |
| `load`（`:1498-1544`） | 変えない。`doc.visual` の有無で切り替わる今の形のまま動く。`hadFocus`（`:1537`）も変えない（検証ページの first responder は `spec.canvas`） |
| `updateCrumb`（`:1668`） | 最初の `guard`（`:1669`。`review` の `rel` は空なので、そのままでは「—」になる）の前に `if let d = current, d.isVerify, let s = specOn { crumb.set(lead: d.visual?.crumbLead ?? [], segs: s.crumb); return }` を置く。`segs` が空なら `lead` の最後の語を濃い部分にする（構成図で選択なし。章 11 の 5h.5） |
| 追加 `drop(_ doc: CodeDoc)` | `docs.removeAll { $0 === doc }; refreshTabs()`。表示中でないタブを消す（構成図を閉じるときに使う） |
| 追加 `replace(_ old: CodeDoc, with new: CodeDoc)` | `docs` の中の `old` の位置に `new` を入れ、`current === old` なら `show(new)`、そうでなければ `refreshTabs()`。sub spec から開いた構成図の `rel` を直すときに使う（2.6 の 6） |

**`Sources/App.swift`**

| 場所 | 変更 |
|---|---|
| `back`・`fwd`（`:250-251`） | 型を `[PagePos]` にする（2.5）。プロジェクトごとの `backBy`・`fwdBy`（`[String: [PagePos]]`）にする（12 の 2.1。コミット 6d のレビューの決め） |
| `updateStatus`（`:442`） | `d.isVerify` のときは 2.7 の形だけを出し、ファイル用の部分（タグ、git、AI、差分、`y で JSON ポインタ`、`表示（m で JSON）`）は出さない。`review` は `reviewStatus(d)`（2.10）が返す文字をそのまま左に出す（nil なら空）。`hoverHint`（5.7）があれば `bindingHint` の代わりに出す |
| `caretChanged`（`:494`） | `hoverHint = nil` も行う（`MainController` に `var hoverHint: String?` を足す。5.7） |
| `resolveHint`（`:512`） | 先頭に `if let h = verifyHint() { hintGen += 1; bindingHint = h.isEmpty ? nil : h; updateStatus(); return }`。その前に、別のプロジェクトのタブ（`otherProjectTab`）なら手がかりを出さずに終わる（`hintGen += 1; bindingHint = nil`。2.6、12 の 2.1、6i） |
| `revealInNav`（`:608`） | 関数の最初の文として、先頭の `guard`（`:609`。`!d.rel.isEmpty` を見るので `review` はそこで返ってしまう）より前に `if case .review = d.view { revealReviewInNav(d); return }`（2.10）。`board`・`part` は今のコードのまま動く（ツリーは spec のファイル、画面はその画面の行を選ぶ。変更では何も選ばない）。レビューの枝の後で、別のプロジェクトのタブ（`otherProjectTab`）は左の一覧の行を選ばない（`updateCrumb()` だけ。2.6、12 の 2.1、6i） |
| `updateRail`（`:723`） | 最初の `guard` の前に `if let d = code.current, d.isVerify { verifyRail(d); return }`（2.8） |
| `openFile`（`:767`） | 履歴の記録を `if record { recordPage() }` にする（2.5）。既存のタブを探す条件に `&& $0.projectId == p.id` を足す（12 の 2.1） |
| `docChanged`（`:831`） | 末尾に `verifyTick()`（2.6）。`board`・`part` の `chain` は今の行（`p.screen(for: d.rel)`）で決まる。別のプロジェクトのタブ（`otherProjectTab`）では `chain = nil`（今のプロジェクトのチェーンの行を出さない。12 の 2.1、6h） |
| `Overlay`（`:123`）、その `layout`（`:187`）と `move`（`:213`） | 7 節のとおり、中身のビューを 1 つ持てるようにする |
| `overlayFrame`（`:873`） | `o.kind == "legend"` の高さ = `min(b.height - 80, o.contentHeight + 84)` |
| `openHelp`（`:1037-1047`） | 一覧の行を 3.3 のとおり足す・変える |
| `bindingJump`（`:1084`） | 先頭に `if verifyJump() { return }`（6.7）。その前に、文書が `otherProjectTab` なら `refuseForeign()` で終わる（12 の 2.1。6g。`verifyJump` より先に見る） |
| `goBack`・`goFwd`（`:1112-1121`） | 2.5 の形にする |
| `nextChange`（`:1123`）・`toggleDiffView`（`:1157`） | 変えない（`.`・`,`・`v` は検証ページでも今のまま。検証ページの「次・前のタグ」は `>`・`<`、「変更箇所のみ表示」は `f`。3.2） |
| `openInEditor`（`:1136`） | 先頭に `if let (rel, line) = verifyLocation() ?? reviewLocation() { … }`: `rel`・`line` を今の `d.rel`・`fl` の代わりに使う（2.9、2.10）。`code.current?.isVerify == true` で、どちらのフックも nil なら警告音を鳴らして終わる（今のファイル用の処理へ進まない。レビューのページで選んだ項目に spec の場所が無いときなど）。決め所は副作用の無い `editorPlan()`（`refused`・`beep`・`none`・`run(exe, args)`）に分け、`openInEditor` はその結果で分けて起動するだけ。別のプロジェクトのタブは `refused`、`noPath` の文書のタブ（はじめに・レビューの知らせ・未追跡のフォルダ）は `beep`（12 の 2.1。6f のレビュー）。シナリオの中では何も起こさず、`EDITOR plan …` と言うだけ（警告音も鳴らさない。REC が場面の名前のどのキーを押してもエディタは起きない。T-RC a の ⌥E） |
| `copyLocation`（`:1147`） | 先頭に `if let (rel, line) = verifyLocation() ?? reviewLocation() { "\(rel):\(line)" をコピー; return }`。`code.current?.isVerify == true` で、どちらのフックも nil なら警告音を鳴らして終わる（今のファイル用の処理へ進まない。レビューのページで選んだ項目に spec の場所が無いときなど） |
| `handleInput`（I2b から。もとは `handleKey`） | 3.2 のとおり。構成図の Esc は、キーの表の `board.deselect`（board scope、既定 `escape`）で、`perform` の `case .boardDeselect` が `verifyEndPanel()`、`verifyDeselect()`、`verifyRelatedOff()` の順に呼ぶ（`if !verifyEndPanel() && !verifyDeselect() && !verifyRelatedOff() { NSSound.beep() }`。どれにも当たらなければ警告音。章 11 の 5k.2、5h.7・5i の E18）。`perform` の前で、別のプロジェクトのタブなら許す操作の一覧（`KeyMap.onOtherProjectTab`）に無い操作を `refuseForeign()` で断る（2.6 の「別のプロジェクトのタブでできること」。12 の 2.1、6h） |
| `startTimers`（`:1309`） | `else if Int(Date().timeIntervalSince1970) % 10 < 5 { self.refreshStatusAsync(p) }` の中に `self.verifyTick()` を足す（5 秒ごとのタイマーのうち、時刻の 10 秒の前半に当たり、`.git/index` が変わっていない回。おおよそ 10 秒ごとで、間隔は保証しない） |
| `windowDidBecomeKey`（`:1329`） | `verifyTick()` を足す |

**`Sources/SpecApp.swift`**

| 場所 | 変更 |
|---|---|
| `openSpecVisual`（`:16`） | 既存のタブを探す条件に `&& $0.view == .file` を足す（足さないと、同じ `rel` の構成図のタブを spec の文書と取り違える）。`&& $0.projectId == p.id` も足す（12 の 2.1） |
| `toggleSpecView`（`:47`） | `guard` に `d.view == .file` を足す。構成図・部品の詳細で `m` を押すと今の「対象外」と同じく警告音だけ |
| `specEnter`（`:71`）・`specGoLocal`（`:86`） | 履歴の記録を `PagePos` にする（2.5） |
| `peekSpecItem`（`:163`） | `v.verify != nil` のときは、題を `"\(VText.peekKind(it.kind)) · \(oneLine(it.title, max: 60))"` にし、`（JSON 行 n）` は `it.kind` が `vunspec`・`vmutant`・`vnoise` でないときだけ付ける（それらの行の `line` はコードの行なので `（<ファイル名>:<line>）` を付ける）。`peekKind` は 5.1・6.1 の表の「`w` の題」の列。引数 `_ i: Int? = nil` を足す。nil なら今どおり `v.sel` の項目、数ならその添字の項目の全文を出す（6.2 の `… 続きを表示` が、見出しの部分の添字を渡す。選択は変えない）。 |

**`Sources/SpecModel.swift`**

| 場所 | 変更 |
|---|---|
| `SPrim`（`:345`） | 4.3 のとおり、種類 2 つと項目 3 つを足す |
| `SpecVisual`（`:533`） | 2.2 の 4 つ |
| `computeLit`（`:605`） | 先頭に `if let vp = verify { vp.computeScope(self); return }` |
| `DCell`（`:661`） | `case marks(DMarks)` を足す（6.3） |
| `DTable`（`:666`） | `var fixed: [CGFloat?] = []`、`var weights: [CGFloat] = []` を足す（6.3） |
| `DB`（`:674`） | `case board`、`case partHead` を足す |

**`Sources/SpecCanvas.swift`**

| 場所 | 変更 |
|---|---|
| `layout(width:)`（`:61`） | `layoutDoc` の後に 2 行足す: `self.width = (構成図なら verify.boardW、ほかは width)`、`offsetX = min(offsetX, max(0, self.width - width))`。`verify != nil && vTrace` のときは、入口から出口までの時間で 10.3 の「配置した」の行を出す。部品の詳細では、初めに `verify.laidSel = sel`・`verify.under = nil`。畳みで選択が近くの項目へ移ったとき（`layout(width:)` の終わりの、畳みで隠れた選択を近くの項目へ移す所）は、もう 1 回配置する（6.8） |
| `layoutDoc`（`:77`） | `case .board: y = layoutBoard(width: width, y: y)`、`case .partHead: y = layoutPartHead(x0: x0, W: W, y: y)`。節の見出しの右の `キー · 行 n`（`:102-104`）はキーが空のとき描かない |
| `cellNaturalW`（`:149`）・`layoutTable`（`:156`） | 6.3 のとおり（5 は 6.8） |
| `SpecCanvas.setOffset`（`:436`） | 変えない。`setOffsetX(_:)` と `maxOffsetX` を足す（5.3） |
| `scrollWheel`（`:444`） | 5.3 のとおり横も送る |
| `relayoutIfNeeded`（`:450`） | 配置し直す条件に、部品の詳細で `verify.laidSel != sel` を足す。ただし、選んだ項目の矩形が `.zero` のときは除く（6.8） |
| `draw(_ dirty:)`（`:461`） | 4.7 の順にする。部品の詳細では、prims の後に `verify.under` の op を `vDraw` で描く（6.8） |
| `draw(_ p:_ v:)`（`:501`） | `.mark`・`.pbox` を足し、`.chip`・`.edge` に `sub` の分岐を足す（4.3〜4.6）。`.edge`（`:520-526`）の強さは、`v.verify != nil` のときだけ 4.6 の式に替える（今の `lit`・`selEdge` の式は使わない）。構成図の折れ線（`.edge` の `sub == 2`）は、1 本ずつではなく、まとめて 3 回（薄い・弱い・強い）に分けて描く。薄い部品は回の最後に、下地を塗ってから層 1 つで描く（4.7 の 5、章 11 の 5g.8・5h.3） |
| `hit`（`:544`） | `q` の x に `v.offsetX` を足す |
| `mouseDown`（`:554`） | `v.verify != nil` のときは 5.7・6.7・6.8 の動き |
| `mouseMoved`（`:592`）・`mouseExited`（`:593`） | 5.7 のホバー。`v.verify != nil` のときは `linkCursor` の代わりに 5.7 の動き（指の形のカーソルは今の `handShown` で出し入れする） |
| `SpecHost.order`（`:825`） | 列のある項目どうし（`ca >= 0 && cb >= 0`）で列が同じとき、`abs(ra.minY - rb.minY) > 2 ? ra.minY < rb.minY : ra.minX < rb.minX` で比べる（今は `minY` だけで、アプリ全体の帯の同じ段の箱の順が決まらない）。今の図の動きは変わらない（同じ列で上端が同じ箱は今の図に無い） |
| `SpecHost`（`:706`） | 5.9 のとおり、右の欄をもう 1 つ持つ |
| `SpecHost.inspectorH`（`:750`） | 先頭に `if v?.verify != nil { return 0 }`（検証ページは下の欄を使わない） |
| `SpecHost.select`（`:799`） | 5.9 のとおり（欄の出し入れの判定、横の送り、`partSide` の描き直し）。`v?.verify != nil && vTrace` のときは、入口から出口までの時間を `VerifyPage.selectMaxMs` の最大に入れる（10.3）。部品の詳細で選択が変わったときは、配置し直してから 6.8 の 4 のとおり送る。その時間を `verify.selectMs` に足す（10.2）。選択が変わらないとき（部品の詳細で、選んだ行の下に検証結果があるとき。`frac` が無い `reveal`）は、行と検証結果を合わせた矩形が少しでも画面に見えていれば送らない。何も見えていなければ、行だけの矩形で、上の送りの規則のとおり送る（6.8 の 4） |
| `SpecHost.show` | `canvas.clickItem = nil`（前のページの 1 回目を、このページの 1 回目にしない。6.8 の 5） |
| `SpecCanvas`（クラスの宣言） | `var clickItem: (item: Int?, at: TimeInterval, page: ObjectIdentifier)?`（1 回目のクリックの項目（何も無い所なら nil）・時刻・ページ）と `var clickPress = false`（今押している押しが `clickItem` を作った）を足す（6.8 の 5） |
| `SpecCanvas.mouseDown`・`mouseUp` | `mouseDown` の初めに `clickPress = false`。`mouseUp` を足す: `clickPress` で `clickItem` があれば、`clickItem.at` を離した時刻にする。`clickPress = false` にして `super.mouseUp` を呼ぶ（6.8 の 5） |
| `SpecCanvas.verifyMouseDown`・`opensOnClick` | 部品の詳細のダブルクリックは 6.8 の 5 のとおり（`clickItem` を作ったら `clickPress = true`）。`opensOnClick(i, vp)`（1 回のクリックで開閉する項目: `toggles` を持つ項目のうち、構成図の見出し（`kind` が `section`）を除いたもの。部品の詳細では畳みの行と畳みのある見出し、構成図では「契約のないメソッド」の行（`kind` が `vgroup`）が当たる）を足し、1 回目の開閉と、2 回目で開かないことの両方に使う |
| `SpecHost.activate`（`:880`） | `if it.kind == "fold" { toggleFold(); return }`（`:883`）の**後ろ**に `if v.verify != nil { pane?.controller?.verifyActivate(); return }`（「ほか N 件」の行の Enter は今のまま開閉） |
| `SpecHost.show`・`select`・`move`・`horizontal`・`find`・`crumb`（章 11 の 5h） | `show`: `cleared` なら選ばない。`select`: `cleared = false`。`move`・`horizontal`: 構成図で選択なしなら `verifyReselect()` だけ。`activate`: 選択なしの検証ページは警告音。`find`: 選択なしで前へ探すときは末尾から。`crumb`: 構成図で選択なしは `[]` |
| `SpecCanvas.captionPlate` | 足す: 注記の地の板の矩形（`drawScopeCaption` が入れる。描かないときは `.zero`。選択を外すかの判定に使う。章 11 の 5h.4） |

**`Sources/Base.swift`**: `Pal` に 4.1 の色を足す。**`Sources/Scenario.swift`**: `steps()`（`:86`）に 10.1 の `case` を足す。最上位に `var vTrace = false`（検証ページの計測の行を出すか。`Scenario` が検証のシナリオを始めるときに立てる。`Sources/VerifyBoard.swift`）。**`README.md`**・**`scenarios.example.json`**・**`tools/run-verify.sh`**（V1 が置いたもの。V2 は `ui` の受け渡しと、合否を判定しない `perf` を足す。`ui` は引数を `python3 tools/run-verify.py`（章 09 の 5.2）にそのまま渡す）: 10 節。

**右クリックで右の欄だけを替える（章 11 の 5k）**: 次を変える・足す。

| 場所 | 変更 |
|---|---|
| `SpecVisual.layout(width:)`（`SpecCanvas.swift`） | 畳みの選択を近くへ移す行の次に、`panelPart` の部品があって `rect == .zero`（畳み・依頼 E の絞り込みで隠れた）なら `panelPart = nil`。モデルに無い id は消さない（`panelShown()` が nil になる。消すのは `loadVerify` の持ち越し） |
| 追加 `SpecCanvas.rightMouseDown` | 構成図で `keymap.pointer(.pointerPanel, e)` なら、`clickItem = nil`・`relatedPress = nil`、`makeFirstResponder(self)`、`focus = .code`、`verifyPanelClick(e)`。ほかは `super.rightMouseDown`（3.5.7） |
| `SpecCanvas.mouseDown` | `focus = .code` の次、`zoomClick` の前に、構成図の ⌃クリック（`keymap.pointer(.pointerPanel, e)`）を `verifyPanelClick(e)` に渡す（3.5.7） |
| `SpecCanvas.draw(_ dirty:)` | 選択の枠の次に、右の欄の部品の枠（`VPanelRing`。薄い層の外に描き、タグを描き直す。章 11 の 5k.4） |
| `SpecHost.show` | 最初に `if v !== nv { nv.verify?.panelPart = nil }`（別のページ・タブで終わる。同じページを出し直すだけなら残る） |
| `SpecHost.select` | 引数 `keepPanel: Bool = false`。`cleared = false` の次に `if !keepPanel { panelPart = nil }`（同じ部品を選び直しても終わる） |
| `SpecHost.toggleFold` | 畳む前の `panelPart` を覚え、`layout` の後で変わっていれば `partSide.invalidate()` |
| `SpecHost.activate` | 最初に、構成図で `panelShown()` があれば `verifyActivate()`（選択が無くても、「契約のないメソッド」の行でも、右の欄の部品を開く） |
| `verifyMouseDown` | 何もない所のクリックで `verifyDeselect()` が false（選択なし）なら `verifyEndPanel()` |
| `verifyDeselect` | `cleared = true` の次に `panelPart = nil` |
| `verifySelection` | 最初の `guard` を `let s = vp.panelItem(v)` にする（Enter・`b`・`T`・ヒント・依頼 G のチャットが右の欄の部品に向く） |
| `verifyJump` | `guard` を `vp.panelItem(v)` にする。実装が無く `target` があるときは `specJump(s)` を呼んで true |
| `verifyTestJump` | 構成図の警告音を `vp.panelItem(v) == nil` のときにする |
| `verifyLocation` | `guard let s = vp.panelItem(v)`（`e`・`y`・`g`） |
| `verifyHint` | `bPart` の `target` を `panelItem(v)` で見る。`switch` の前に、構成図で右の欄に部品があれば、その部品のヒント（6.7） |
| `peekSpecItem`（`SpecApp.swift`） | `let s = i ?? v.verify?.panelShown() ?? v.sel` |
| `specJump`（`SpecApp.swift`） | `specJump(_ i: Int? = nil)`。`i ?? v.sel` の項目の行き先 |
| `loadVerify` | 前のページが構成図なら `panelPart` を覚え、作り直した後で、今のタブで、部品があって見えていて選択でなければ戻す。見えているかは `rect != .zero` で決め、「契約のないメソッド」の塊の部品は、まだ並べ直していない時（`v.layoutStale`）だけ塊の開閉（`!v.folded.contains(vp.restGroup)`）で決める（仕切りを動かしている間は並べ直しが後回しで、塊の部品の rect が `.zero` のまま残るため）。置き方が外した部品と、E の絞り込みで隠れた部品（`vp.hides(i)`）は戻さない |
| `VerifyPanel.rebuildIfNeeded` | 鍵を `(panelItem(v), sel, 幅, ページ)` にする。送りを 0 にするのは出す部品かページが替わったときだけ。出した物（部品の id（`itemPart`）、無ければ行の鍵（`itemRow`）、どちらも無ければ項目の番号）とページ（タブ（`CodeDoc`）の identity と `pageKey` の組）は `invalidate()` で消さない別の覚え（`shownFor`）で比べる。タブは弱い参照（`shownDoc`）で持ち `===` で比べる（5.9） |
| `VerifyPanel.mouseDown` | 最初に `rebuildIfNeeded()` を呼ぶ（3.4） |
| `buildBoardPanel` | `panelItem(v)` の部品を出す。右の欄に部品が出ていれば 1 行目と 2 行目（5.9）。`vTrace` のときは `panelNote` を書く |
| `VOpWriter.head` | 引数 `color: NSColor = Pal.vInk3` |
| `perform` の `case .boardDeselect`（`App.swift`） | `if !verifyEndPanel() && !verifyDeselect() { NSSound.beep() }`（1 回に 1 段。3.2） |
| 追加 `verifyPanelClick(_:)`（`extension SpecCanvas`） | 右クリックの当たる所（5.7） |
| 追加 `verifyShowInPanel(_:)`・`verifyEndPanel()`（`extension MainController`） | 右の欄にその部品を出す（選択の部品なら終える）・選択の部品に戻す。どちらも描き直し、`partSide.invalidate()`、`caretChanged()` |

### 2.4 開く・閉じる

`extension MainController`（`Sources/VerifyBoard.swift`）。

```swift
func openBoard(app: JApp, screen: String, selectPart: String? = nil, row: String? = nil,
               change: VChangeRef? = nil, changedOnly: Bool? = nil, record: Bool = true)
func openPart(app: JApp, screen: String, part: String, name: String? = nil, row: String? = nil,
              change: VChangeRef? = nil, record: Bool = true)
func toggleBoard()            // g
func closeBoard(_ d: CodeDoc)
func boardDoc(_ app: JApp, _ screen: String) -> CodeDoc?            // view == .board、vApp === app、vScreen == screen か vAliases に screen
func partDoc(_ app: JApp, _ screen: String, _ part: String) -> CodeDoc?   // 同じで view == .part(part)
```

`selectPart`・`row` は部品の id（`VPart.id`）と行のキー（`VRow.key`）。

**`openBoard`**

1. `guard current != nil`（無ければ警告音）。`record` なら `recordPage()`（2.5。そのページのプロジェクトの戻るに積み、今のプロジェクトの進むを空にする）。
2. `d = boardDoc(app, screen)` があれば:
   - `change?.id != d.vChange?.id` なら `d.vChange = change`。
   - `code.show(d)`。
   - 変更を入れ替えたなら `loadVerify(d) { 当てる }`。そうでなく、今の `visual` にモデルがある（`visual.verify?.screen != nil`）なら、今の `visual` にすぐ当てる。モデルが無い（読み込み中のページ、失敗のページ。8.1）なら、「当てる」を `d.vThen` に足して、次に読み込みが終わったときに 1 度だけ当てる（すぐ当てると、部品が 1 つも無いので頼みが消える。壊れた spec を直してから `g` を押す、最初の読み込みが終わる前に戻る・進むで来る、などで起きる）。失敗のページのうち `retryKey` か `goneFrom` を持つものは、`verifyTick` のたびには読み直さない（2.6）。その間に頼まれた「当てる」は `d.vThen` に順にたまり、そのタブで次に読み込みが終わったときに、どのページができても、順に全部呼んで空にする。その読み込みで構成図・部品の詳細ができていれば選択が当たり（後から頼まれたものが残る）、まだ失敗のページなら当てる先が無いので、頼みはそこで消える。たまる数に上限は無い（そのタブへの `openBoard`・`openPart` 1 回につき 1 つ）。「当てる」= `selectPart` があればその部品を選ぶ（`selectPart(_:in:)`、下）、`row` があれば `pickRow[selectPart] = row`、`changedOnly` があれば入れて配置し直す。終わり。
3. 無ければ `CodeDoc(rel: app.specPath(screen))` を作る。`view = .board`、`vApp = app`、`vScreen = screen`、`vAliases = [screen]`、`vChange = change`、`title = VText.tabBoard(<screen の最後の / より後ろ>)`（例 `register 構成図`）、`tag = ""`、本文は空の 1 行、`visual = loadingVisual(title: app.displayNames[screen] ?? screen)`（8.1）。
4. `chain = chainFor(app, screen)`、`code.show(doc)`。シナリオのときは `VERIFY open <pageKey> shown in N ms`（10.3）。
5. `loadVerify(doc) { 当てる }`（2.6）。`selectPart` が無ければ最初の選択（5.7）。

**`openPart`** は同じ手順で、2 の探し方は `partDoc(app, screen, part)`、3 は `view = .part(part)`、`vName = name`、`title = VText.tabPart(<screen の最後の部分>, name ?? vNameFromBoard ?? "…")`（例 `register › onSubmit`）。`vNameFromBoard` は、同じ画面の構成図のタブ（`boardDoc`）の `visual.verify.screen` にその id の部品があればその `name`。どれも無ければ題は `register › …` で、読み込み後に `vName` と題を直して `refreshTabs()`。部品の id はタブの題・パンくず・ページのどこにも出さない。読み込み後に `row` の行を選ぶ。`row` が nil のときの最初の選択は 6.1。`change` は構成図と同じく、違えば入れ替えて読み込み直す。

**`selectPart(_ id: String, in doc: CodeDoc)`**: `guard let v = doc.visual, let vp = v.verify, let i = vp.partItem[id] else { return }`（id が無ければ何もしない）。
- 項目が畳まれていれば（`v.items[i].rect == .zero`）`v.folded.remove(vp.restGroup)` と `v.layout(width: v.laidWidth)`（`laidWidth` は最後に配置した幅。`SpecCanvas.swift:64`）。
- `doc === code.current` なら `code.spec.select(i)`（畳みを外したときは、その前に `code.spec.canvas.needsDisplay = true`）。
- `doc !== code.current` なら `SpecHost` には触らず、`v.sel = i` と `verify.cleared = false` だけを入れる。そのタブを表示したときに `SpecHost.show` がこの `sel` を使う（読み込みが戻る前に別のタブへ移っても、表示中のページの項目を選ばない）。

部品の詳細の行を選ぶ `selectRow(_ key: String, in doc: CodeDoc)` も同じ形（`vp.rowItem[key]`。畳まれた節の中なら、その節の畳みを外す）。

**`toggleBoard`（`g`）**

1. `inCode`（`pageContext()` と同じ判定: first responder が `code.text` でも `code.spec.canvas` でもない）が偽で、`mode == .screens` で、ナビで選んでいる行が `.screen` なら: `openBoard(app:screen:change: changeForSpec(app.specPath(screen)))`、`setFocus(.code)`。終わり。
2. `guard let d = code.current, let p = current else { 警告音 }`。`d.vApp` があり `!p.apps.contains { $0 === d.vApp! }`（別のプロジェクトで開いたタブ）なら警告音で終わり。`d.view` で分ける。
   - `.board`: `closeBoard(d)`。
   - `.part`: `openBoard(app: d.vApp!, screen: d.vScreen!, selectPart: 選んでいる部品の id（d.view の値）, change: d.vChange)`。
   - `.file` で、`d.rel` が `.spec.json` で終わり、`p.screen(for: d.rel)` が `(app, s)` を返す: `openBoard(app: app, screen: s, change: changeForSpec(d.rel))`。開いた後（タブが既にあったときも）、`places` のうち `rel == d.rel` で `line <= caretFileLine()` のものの中で `line` が最も大きい部品を選ぶ。無ければ選択は変えない（新しいタブなら 5.7 の最初の選択）。spec が画面の spec でない（app contracts spec など）ときは、読み込みが nil を返して 8.1 の「作れない」ページになる。
   - `.review`: `reviewToggleBoard(d)`（2.10。章 04 が中身を書く）。
   - それ以外（`.diff`、spec でないファイル、`.component.json`、OpenAPI のページ）: 警告音。

**`changeForSpec(_ rel: String) -> VChangeRef?`**: spec・画面の一覧から開いた構成図のタグの元（設計の決定 Q6）。`vScenarioChange`（10.1。シナリオで設定に `VERIFY.tags` があるときだけ入る）があればそれ。無ければ `uncommittedChange(p, rel: rel)`（2.10）。V2 だけのときは nil で、タグは出ない。V3 が入ると、その spec を含むチェックアウトの「未コミットの変更」（章 04 の `VChange` の `uncommitted`）が返り、未コミットの変更が無ければ nil（タグなし）。

**`closeBoard`**

1. 選んでいる部品の spec の場所 `(rel, line)` を決める（`verifyLocation()`、2.9。無ければ `(d.rel, 1)`）。
2. `recordPage()`（2.5。そのページのプロジェクトの戻るに積み、今のプロジェクトの進むを空にする）。
3. `openFile(rel, fileLine: line, record: false)`。spec は最後に読んだ形（文書か生の JSON）で開く。
4. `code.drop(d)`。

### 2.5 戻る・進む

```swift
struct PagePos {
    let rel: String; let view: DocView; let line: Int; let anchor: String?; var change: VChangeRef? = nil
    var projectId: String? = nil       // the project the page was in (12 2.1)
}
```

- `currentPos() -> PagePos?`（`noPath` の文書（見出し・フォルダのタブ）では nil）:
  - `.file`・`.diff`: 今と同じ条件（`!d.rel.isEmpty`）で `PagePos(rel: d.rel, view: .file, line: caretFileLine(), anchor: nil)`。差分のページから戻ると、今と同じくそのファイルが開く。
  - `.board`: `PagePos(rel, .board, 0, 選んでいる部品の id, change: d.vChange)`。
  - `.part(id)`: `PagePos(rel, .part(id), 0, 選んでいる行のキー, change: d.vChange)`。
  - `.review(id)`: `PagePos("", .review(id), 0, reviewAnchor(d))`（2.10。V2 では nil）。
  - 読み込み中・失敗のページ（`verify.kind` が `.loading`・`.failed`）も同じ形で、`anchor` は nil。
- `currentPos` と `specEnter`・`specGoLocal` の記録は、ページのプロジェクトの id（文書の `projectId`、無ければ今のプロジェクトの id）を `projectId` に入れる（12 の 2.1）。
- 履歴はプロジェクトごと（`backBy`・`fwdBy`: プロジェクトの id → `[PagePos]`。12 の 2.1）。戻るはプロジェクトごとに 200 件まで（`MainController.backLimit`。積むのは `pushBack` で、超えたら古いものから捨てる。6f のレビュー）。`recordPage(_ pos: PagePos? = nil)`: `pos`（無ければ `currentPos()`）を `backBy[pos.projectId ?? 今のプロジェクトの id]` に積み、今のプロジェクトの `fwdBy` を空にする。ページを開く所（`openFile`・`openBoard`・`openPart`・`closeBoard`・`verifySpecLine`・レビューの行・レビューのページ・`specEnter`・`specGoLocal`）は、どれもこれで記録する。別のプロジェクトのタブが出ている時に開けば、そのページはそのプロジェクトの戻るに入る。
- `openPage(_ pos: PagePos) -> PageOpen`（`opened`・`gone`・`refused`）:
  - 始めに `pos.projectId` を `current?.id` と比べ、違えば警告音で `refused` を返す（前のプロジェクトのページ・変更を、今のプロジェクトの構成図・部品に持ち込まない。12 の 2.1）。履歴がプロジェクトごとなので、ここへは届かない。守りとして置く。
  - `.file`: `openFile(pos.rel, fileLine: pos.line, record: false)`（spec のファイルも、積んだ時のファイルのページ。`openFile` の決まりで spec の見た目のページか生のページ。I4h: 前は `openMaybeScreen` で、構成図を画面の見方に覚えている時は構成図が出ていた）。`.diff`: 同じ。
  - `.board`: `p.screen(for: pos.rel)` で `(app, s)` を得て `openBoard(app: app, screen: s, selectPart: pos.anchor, change: pos.change, record: false)`。得られなければ警告音で `gone`（呼ぶ側がその項目を外す。残すと、その奥の古い項目へ戻れなくなるため。6f のレビュー）。画面の一覧はプロジェクトの読み込みの時に決まるので、ここへは届かない。守りの枝として置く（12 の 8.6）。
  - `.part(id)`: 同じく `openPart(app: app, screen: s, part: id, row: pos.anchor, change: pos.change, record: false)`。
  - `.review(id)`: `openReview(id, item: pos.anchor, record: false)`（2.10）。
  - 戻ったときに変更が持ち越されるので、タグは消えない。
- `goBack`: 今のプロジェクトの `backBy` の最後を `openPage` に渡す。`opened` なら、そこから外して、その前の `currentPos()` を、そのページのプロジェクトの `fwdBy` に積む。`gone`（画面が今のプロジェクトに無い）なら、そこから外すだけで、今のページは積まない（警告音は `openPage`）。`refused` なら残す。`goFwd` は逆（今のページは `pushBack` で戻るに積む）。
- I4c: `goBack`・`goFwd` は、始めに、戻る（進む）の最後が今出ているページそのもの（`shownAlready`: プロジェクト・ページ・場所（行、選んでいる部品・行、変更）が `currentPos()` と同じ）の間、それを外す。開いても何も変わらないので、`[`（`]`）はその前のページを開く。外した物は反対の側にも積まない（今のページは、前のページを開いた時に反対の側へ積まれる）。外して何も残らなければ、何もしない。差分のページが出ている時は、同じパスのファイルの項目でも同じとしない（開くとファイルのページに替わる）。別のプロジェクトのタブが前にある時は、その場所のプロジェクトが今のプロジェクトと違うので、同じにならない。
- I4（15.4）のプロジェクトとアプリの切り替えも、この形（プロジェクトごとの `backBy`・`fwdBy` と、ページのプロジェクトの `projectId`）をそのまま使う。別のプロジェクトに入ると `[` `]` はそのプロジェクトの組になり、戻ってきた時は離れた時の組のまま。入る時に開く最後のページ（`placesEnter`）は戻るに積まない。アプリを替えた時（`enterApp`）は、ふつうにページを開く時と同じく `recordPage` で、出ていたページを、そのページのプロジェクトの戻るに積む。
- `specEnter`・`specGoLocal` の `back.append((d.rel, 行))` は `recordPage(PagePos(rel: d.rel, view: .file, line: 行, anchor: nil, projectId: d.projectId ?? current?.id))` にする（`specGoLocal` は今の文書の `projectId`）。
- 構成図から部品の詳細（Enter）、部品の詳細から spec の行（Enter）・コード（`b`）・テスト（`T`）へ移るたびに、移る前のページを積む。`[` で 1 つずつ戻れる。

### 2.6 読み込みと作り直し

重い仕事（spec・生成テスト・記録の読み込み、sha256）は `VStore.load` がメインスレッドの外で行う。この章の側は世代番号で古い結果を捨てる（今の `hintGen` と同じ形）。

**`loadVerify(_ doc: CodeDoc, then: (() -> Void)? = nil)`**

1. `doc.loadGen += 1`、`let gen = doc.loadGen`、`let t0 = Date()`。
2. `VStore.load(p, app: doc.vApp!, screen: doc.vScreen!, change: doc.vChange) { vs in … }`。
3. 戻ってきたら、`code.docs.contains { $0 === doc }` と `doc.loadGen == gen` を確かめる。どちらかが偽なら捨てる。
4. 前の `visual` から持ち越すもの: 選んでいる部品の id または行のキー、`offsetY`・`offsetX`、`verify.changedOnly`、`folded` に `restGroup` が入っているか、`pickRow`、`verify.cleared`（前のページが構成図で選択なしのとき）、`verify.lastPick`、`verify.relatedOf`（前のページも新しいページも構成図で、起点の部品が新しいモデルにある時だけ。出す部品 `shownIds` は新しいモデルで求め直す。章 11 の 5i.2）。部品の詳細では、畳んである節の題の集まり（`foldedTitles: Set<String>`）と、開いてある「ほか N 件」の節の題の集まり（`openMore: Set<String>`）。畳みの番号は作る順に振られるので、番号ではなく節の題で持ち越す。
5. `vs == nil` なら `failedVisual`（8.1）。そうでなければ、`doc.view` が `.board` なら `buildBoardVisual(vs)`、`.part(id)` なら `buildPartVisual(vs, id)`（その id の部品が無ければ 8.1 の「部品が無い」ページ。この時、ページの `VerifyPage` に、`vs.gitFailure` があれば `retryKey` にキーを、無ければ `goneFrom` に `vs` を入れる。両方が入ることはない。`screen` は、どの `.failed` のページでも nil のまま）。
6. **sub spec から開いたときの直し**: `vs.specRel != doc.rel` なら（sub spec の画面の id で開き、モデルが親の画面に直した）、`boardDoc(app, vs.screen)`（部品の詳細は `partDoc`）で別のタブを探す。あればそのタブを（`code.current === doc` のときだけ）`code.show` して、渡された選択をそちらに当て、このタブは `code.drop`（利用者がもう別のタブへ移っていたら、表示は切り替えない。選択だけ当てておく）。「渡された選択を当てる」先は、どちらの場合も最後に残るタブ（見つかった別のタブ、または作り替えた新しいタブ）で、消える方のタブではない（`loadVerify` の後処理には、残るタブを渡す）。無ければ `rel = vs.specRel` の `CodeDoc` を作り、このタブの項目（`view`・`vApp`・`vChange`・`vName`・`loadGen`・`chain`・`title`・`tag`・本文）を写し、`vScreen = vs.screen`、`vAliases` にこのタブの `vAliases` と `vs.screen` を入れて、`code.replace(doc, with: 新しいタブ)`。以降の手順は新しいタブについて行う。直さないとき（`vs.specRel == doc.rel`）も `doc.vScreen = vs.screen` と `doc.vAliases.insert(vs.screen)` を行う。
7. 持ち越したものを新しい `visual` に入れ、`doc.visual` を差し替える。`code.current === doc` なら `code.spec.show(v)` の後で、持ち越した選択を当てる（id・キーが無くなっていれば最初の選択。`cleared` なら選択なしのまま）。`doc !== code.current` なら、選択は `v.sel` に直接入れる（2.4 の `selectPart`）。`offsetY` は `min(maxOffset, 前の値)`。
8. `updateStatus()`、`code.updateCrumb()`、`then?()`。シナリオのときは `say("VERIFY built …")`（10.3）。

**`verifyTick()`**: 次をすべて満たすときだけ `VStore.isStale(vs) { stale in if stale, doc.visual?.verify?.screen === vs { self.loadVerify(doc) } }`（答えが届いた時、そのタブがまだ同じモデルを出している時だけ読み直す。作り直しの途中に届いた古いモデルの答えで、もう一度作り直さない）: `frontmost`（`App.swift:1284`。シナリオは `--assume-frontmost` で真にする）、`code.current` が `.board`・`.part`、その `visual.verify.screen` がある（下の「作れなかったページ」を除く）、`current?.apps.contains { $0 === doc.vApp }`（別のプロジェクトで開いたタブではない）。作り直しの間、前の表示はそのまま（読み込み中の表示に戻さない）。呼ばれるのは 3 か所: おおよそ 10 秒ごと（最前面のときだけ、`startTimers` の git の確認と同じ拍。2.3）、ウィンドウがキーになったとき、タブを切り替えたとき（`docChanged`）。表示していないタブは見直さない。

**作れなかったページ・部品がなくなったページ**（8.1 の `.failed` のページ。`verify.screen` が無い）: `verifyTick` は、`frontmost` で、そのタブが今のプロジェクトのものなら、次の 3 つのうち当てはまる最初の 1 つだけを行う。

1. `retryKey` がある（git の失敗で作れなかった、または git が失敗したときに作ったモデルに、その部品が無い。章 02 の 8.4.1 の 5）: `VStore.retryDue(retryKey)` が真のときだけ `loadVerify(doc)`。偽なら何もしない。入力が変わっても、待ちが終わる前には読み直さない（待ちが終わった後の最初の `verifyTick` で 1 度読み直す）。
2. `goneFrom` がある（git の失敗なしで作ったモデルに、その部品が無い）: `m = goneFrom`、`ask = VStore.models[m.cacheKey] ?? m` として、`VStore.isStale(ask) { stale in if (stale || ask !== m), doc.visual?.verify?.goneFrom === m { self.loadVerify(doc) } }`。聞く相手は、そのキーで `VStore.models` にあるモデルがあればそれ、無ければページを作ったモデル。読み直すのは、聞いたモデルが古い時（モデルを作り直す）か、聞いたモデルがページを作ったモデルと別のインスタンスの時（`VStore.models` にあるものをそのまま受け取る。モデルは作り直さない）で、どちらも、答えが届いた時にそのタブがまだ同じモデルから作ったページを出している時だけ。どちらでもなければ何もしない（ページを作り直さず、描き直さない）。`VStore.load` は持っているモデルを確かめずに返す（章 02 の 8.2 の 3）ので、聞かずに `loadVerify` を呼ぶと同じモデルが返り、部品が戻ったことを拾えない。`isStale` は git を起こさない（章 02 の 8.4）。待ちは持たない。
3. どちらも無い（モデルを作れなかった。spec が読めない、画面の spec でない、プロジェクトの読み込み前、変更のチェックアウトのフォルダに `.git` が無い（章 02 の 9 節。git は起こさない））: `verifyTick` のたびに `loadVerify(doc)`（持っているモデルが無いので、毎回作ることを試す。読めない spec の読み直しは軽い）。

`retryKey` と `goneFrom` が両方入ることはない（`loadVerify` は、部品の無いモデルに `gitFailure` があれば `retryKey` を、無ければ `goneFrom` を入れる）。見る順は `retryKey` が先である。`goneFrom` のモデルは、そのタブを読み直して新しい `VerifyPage` に替わった時か、タブを閉じた時に手放す。ほかに持つ所は無い。読み直しても同じ結果なら、表示は変わらない。3 が無いと、spec を直しても、タブを閉じて開き直すまで「作れません」のままになる（9 節の「次の見直しで作り直す」）。

**別のプロジェクトで開いたタブ**（プロジェクトを切り替えた後も残っているタブ）: `verifyTick`・`loadVerify` は何もしない、`toggleBoard` は警告音、そこからは部品・構成図・ファイル・テストのどれも開かない（`openPart`・`openBoard`・`verifyActivate`・`verifyJump`・`verifyTestJump`・`openInEditor` の始めで警告音。ふつうのタブ（文書の `projectId` が今のプロジェクトのものでない）からも、`specEnter`・`toggleSpecView`・`toggleBoard` の `.file`・`bindingJump`・`openInEditor` の始めで同じく断る（`otherProjectTab`。6f のレビュー）。`verifyActivate` の畳む・開くは門の前に行う。12 の 2.1）、`verifyRail` はチェーンを出さず `rail.show(title: "—", items: [])`。表示は最後に作ったまま。

**別のプロジェクトのタブでできること**（6h。6g のレビューの決め）: 別のプロジェクトのタブ（`otherProjectTab(d)`）が前にある間は、許す操作の一覧（`KeyMap.onOtherProjectTab`。`Sources/Keys.swift` のキーの表の隣）にある操作だけを行う。ほかの操作は `refuseForeign()`（警告音と、状態の帯の知らせ「別のプロジェクトのタブでは使えません」（`VText.foreignRefused`、警告の色。6i）。知らせは、文書の切り替え・カーソルの移動・プロジェクトの切り替えで消える。数はシナリオの `CHAT foreign refused=`）で断る。一覧に無い操作は、表に足した時から断る側になる。セッションを追う間の知らせ（15.7）は、この知らせと違って、文書の切り替え・カーソルの移動では消えない（追うこと自体がページを替えるため）。
- 判定はキーの 1 か所: `handleKey`（I2b から `handleInput` の `act`）の `perform(a)` の前（オーバーレイ・チャットの欄の後）。押している間の操作は、その始まり（`HOLD down`・`LONG`）で同じ判定を通し、断った押しの終わりは何もしない（I2f。15.5 の「つなぐ部分」）。判定の関数は `KeyMap.allowedOnOtherProjectTab(a, ctx)`: 一覧のほかに、Enter（`item.open`）だけはフォーカスで決める。コードの列のページでは断り、左の一覧の行は今のプロジェクトの物なので開き、右の列の行は `railActivated` の判定に任せる（6i）。
- 許すのは、タブの中だけで済む操作（カーソル・行・ページの移動、`.`・`,`、`:`、ページ内の検索、開閉、`y`、`w`、構成図の拡大・縮小と横の端、全体図（`board.map`。6k）、構成図の `Esc`（右の欄を戻す → 選択を外す → 関連する部品のみ表示を切る。6k）、右クリックで部品を右の欄に出す（`pointer.panel`。6k。右の欄はタブの visual から作り、そこから開く道は断る側）、「変更箇所のみ表示」「関連する部品のみ表示」のキー（`board.changedOnly`・`board.relatedOnly`。6l。どちらもタブの `VerifyPage` だけで済む）、押している間ポインタの下の部品を右の欄に出す（`board.freeLook`。I11。右の欄は `pointer.panel` と同じくタブの visual から作る）、タブを閉じる）と、タブに関係なく今のプロジェクトを相手にする操作（プロジェクトの切り替え、アプリの切り替え（I4 の `app.next`・`app.prev`。今のプロジェクトの覚えたページを開く）、`t` `s` `c`・ノイズ・列の出し入れ、`o`・⌘P、プロジェクトの検索、戻る・進む、フォーカスの移動、`?`、チャットの欄（画像を添える `chat.attachImage` も。画像はタブの中身を読まない。J2）、I5 のセッションの番号・`q`・`⇧Q`・ページから送る・送ってページへ（15.6）、終了）と、タブの列を動かす操作（I3 の左・右のタブ `⇧A` `⇧D`（別のプロジェクトのタブへも移る）と、閉じたタブを開き直す `⇧⌘T`（開くのはそのタブのプロジェクトのページで、離れるページはそのページのプロジェクトの戻るに積む。15.3））。ダイアログ・オーバーレイ・spec の図・チャットの欄の操作も一覧に入れる（`perform` へは来ない）。迷う操作は断る側に置く（ページの `Enter`、`1`〜`9`、`b` `T`、`e`、`m` `v`、`J` `K`、`g`、凡例、`>` `<`、レビューの `a` `d` `u`、次に見る所へ（I8 の `attention.next`）、選んでいる場所をチャットの入力欄に足す（I9 の `chat.addPlace`）、セッションを追う（I13 の `session.follow`。追うのは今のプロジェクトのセッションだけなので、別のプロジェクトのタブの前では始めない。15.7）、I3 の前・次のファイル（`⇧W` `⇧S`。送りは今のプロジェクトのファイルを 1 つのタブで次々に開く。`J` `K` と同じ側）、予約、⌘クリック）。一覧は 12 の 8 の C25 の期待のファイル（`tools/fixtures/chat/foreign-actions.txt`）と同じ。構成図でないタブでは、`board.changedOnly`・`board.relatedOnly` のキーは、今のプロジェクトのタブと同じく警告音だけ（知らせは出ない。`board.map` と同じ）。
- キーの表の外から来る道も同じ判定を呼ぶ: `railActivated` の開く行（チェーンのファイル・枠・git の塊（`toggleHunk` は今のプロジェクトから文書を作り直す）・AI の変更の差分の行・差分のタブの見せ方と時系列の 1 回の行）、レビューのページの操作のボタン（`reviewAction`）。差分の塊の行・宣言の行はタブの中の移動なので行う。`railActivated` の行の種類の `switch` には `default` を置かず、全部の種類を書く（種類を足すと、開くかどうかをコンパイルで決めることになる。6i）。構成図・spec のページのクリックで開く所は、6g までの個々の門（`specEnter`・`toggleSpecView`・`toggleBoard` の `.file`・`bindingJump`・`editorPlan`）で断る。
- `peekLine`（`w`）は文書のプロジェクトの top から読む（`d.projectId` のプロジェクト、無ければ今の top）。spec のページの選んだ場所（`specLastSel`）の鍵は `specPreferRaw` と同じくプロジェクト＋パス（`specRawKey`）。
- 今のプロジェクトから読んだ物は出さない（6i。6h のレビューの決め）。出すのは、タブの文書そのものと、文書のプロジェクトから読める物だけ:
  - 状態の帯: 文書の名前と行・列、差分の種類、表示の印だけ。追跡の印（手書き・生成など）・git の状態・AI の印は出さない（文書のプロジェクトの状態は、今のプロジェクトでない間は新しくならない）。binding の手がかり（`resolveHint`）も出さず、前のタブで始まった探しの結果は捨てる。次に見る所への帯の文（`attnText`。I8）も出さない。
  - 右の列: 文書の git の塊と見出しの一覧だけ。AI の変更・コミット・前回見た所の日付・チェーンは出さない。文書の無いタブ（追跡していないファイルのタブ）でも、今のプロジェクトのチェーンを出さない（6j）。差分のタブは自分の行（見せ方・時系列）を、前回見た所の日付なしで出す。
  - プロジェクトを切り替えた時（`selectProject`）は、前にあるタブのチェーンを `docChanged` と同じ決まりで作り直し（`frontChain`。読み込みがまだのプロジェクトは `afterProjectLoad` で。6k）、レビューのタブを全部組み直し（出ている物だけ出し直す）、前にあるタブの右の列と状態の帯を `selectProject` の本体で 1 回ずつ作り直す（状態の帯は、読み込み済みなら `afterProjectLoad` で、前にあるのがレビューのタブなら選択（`code.spec.select` → `caretChanged`）でも、もう 1 回）（6j・6k。裏にあったレビューのタブのボタンの色や、前のプロジェクトの情報で作った右の列が残らない）。
  - 左の一覧: ほかのプロジェクトのタブは、左の一覧の位置を出さない（`revealInNav` は、今のプロジェクトの同じパスの行を選ばない）。
  - spec のページの属性の欄: 文字列・色・スタイル・画像・include を、文書のプロジェクトの top から読む（`layoutResCache` の鍵は top と app の dir）。
  - 変更のファイルのタブ（`d.diffKind == .change`）の `w` は、変更のツリー（`d.changeDir`。サブモジュールのファイルは、`editorPlan` と同じくサブモジュールの頭を除いた道）から読む。読めなければ警告音。
- マウスで許す物（6i）: 構成図の「変更箇所のみ表示」のボタン（`verifyToggleChangedOnly`）、「関連する部品のみ表示」のボタン（`verifyToggleRelatedOnly`）と、何もない所のクリック（`verifyDeselect`。選択を外す）。どれもタブの中だけで済む。右クリック（⌃クリック。`pointer.panel`）も行う。マウスの道は門を通らないので、一覧でも許す側に置き、表と動きをそろえた（6k）。

### 2.7 タブの題・パンくず・ステータスバー

| ページ | タブの題 | パンくず（淡い部分 › 濃い部分） | ステータスバーの左 |
|---|---|---|---|
| 構成図 | `register 構成図` | `会員登録 › 構成図` › `ViewModel › onSubmit` | `<rel>` `  ·  ` **構成図**`（g で閉じる · l で凡例）` |
| 構成図（選択なし。章 11 の 5h.5） | `register 構成図` | `会員登録` › `構成図` | 同じ。ヒントは `↑↓ j k → 部品を選ぶ` |
| 部品の詳細 | `register › onSubmit` | `会員登録 › ViewModel` › `onSubmit › 分岐 3` | `<rel>` `  ·  ` **部品の詳細**`（g で構成図 · l で凡例）` |
| 読み込み中 | 同じ | `会員登録` › `読み込み中…` | 上の形の後ろに `  ·  読み込み中…` |
| 作れない・部品がない（8.1） | 同じ | `会員登録` › `構成図`（部品の詳細は `会員登録` › `onSubmit`） | 上の形（後ろに何も足さない） |
| 変更のレビュー（`review`） | 章 04 が決める（`title` は章 04 の `openReview` が入れる） | `reviewStatus` と同じく章 04 が `visual.crumbLead` と項目で決める | `reviewStatus(d)`（2.10）の文字。V2 では `review` のページは作られない（`openReview` が警告音） |

- パンくずは `SpecVisual.crumbLead`（淡い部分）と、今の `SpecHost.crumb`（`SpecCanvas.swift:905`。選んでいる項目の `section`、`title` が `section` と違えば続けて `title`）で出す。項目ごとの `section`・`title` は 5.1 と 6.1 の表のとおり。読み込み中・失敗のページは、`crumbLead` を空にし、文の項目（`section` = **画面の名前**（`app.displayNames[screen] ?? screen`。部品の詳細のページでも画面の名前で、8.1 の題（部品の `name`）ではない）、`title = "読み込み中…"`。失敗のページは `構成図`、部品の詳細は部品の `name`（`doc.vName`。無ければ `…`））を選んだ状態で出す（題の項目を選んだままにすると、パンくずが `会員登録 › 会員登録` になる。部品の詳細で `section` を題の文字にすると、読み込み中が `onSubmit › 読み込み中…`、失敗が `onSubmit` だけになり、どの画面のページか分からなくなる）。
- ステータスバーの `<rel>` はタブの `rel`（spec のパス。行は付けない）で `Fonts.uiMono`・`Pal.fg`、ページの名前は `Fonts.uiBold`・`Pal.mMod`、かっこの中は `Fonts.ui`・`Pal.comment`。構成図で「変更箇所のみ表示」が入のときは `  ·  変更箇所のみ` を足す。「関連する部品のみ表示」が入のときは `  ·  関連する部品のみ（N 件中 M 件）` を足す（N は画面の部品の数、M は出している部品の数。章 11 の 5i.4）。構成図で全体図（`board.map`、章 11 の 5l）の間は、その後ろに `  ·  全体図 · <board.map のキー> で戻る` を足す（`VText.boardMapOn`。`board.map` にキーが無ければ `  ·  全体図` だけ）。構成図で `board.freeLook` のキーを押している間（章 11 の 5n）は、その後ろに `  ·  <キー> を離すと戻る` を足す（`VText.freeLookOn`。キーが無ければ足さない）。最後に、ヒント（`hoverHint`、無ければ `bindingHint`）を今と同じ形（`  ·  ` + `Fonts.uiMono`・`Pal.binding`）で足す。
- クラムの右の帯（`bannerText`）は使わない（nil）。

### 2.8 右の列（`verifyRail`）

- `.board`・`.part`: その画面のチェーンだけを出す。`rail.show(title: chainTitle(c), items: [chainHead(c)] + chainItems(c, current: d.rel, rows: rail.fileRows(reserved: 9 * 20 + 74)), select: d.rel)`。`c = chainFor(d.vApp!, d.vScreen!)`。ファイルの変更の一覧とアウトラインは出さない。`1`–`9` は今のまま動く（`1` は spec を開く）。
- `.review`: `reviewRail(d)`（2.10）を呼ぶ。V2 では `rail.show(title: "—", items: [])`。
- チェーンの覚え（`chainCache`。6 件まで）: 鍵は `プロジェクトの id|app.dir|画面` で、同じリポジトリの 2 つの作業木をプロジェクトとして並べても、チェーンは混ざらない。状態の帯の binding の手がかりの覚え（`hintCache`）も、鍵の頭にプロジェクトの id を付ける。プロジェクトの追跡しているファイルの一覧を読み直して中身が変わった時（`applyTable`。5 秒のタイマーが `.git/index` の時刻の変化で読み直す）、そのプロジェクトの 2 つの覚えだけを消し、表の世代（`tableGen`）を 1 つ進める。手がかりは、読み始めた時と世代が同じ時だけ覚える（読んでいる間に一覧が変わった手がかりは覚えない）。そのプロジェクトを見ていて、開いているタブが差分でもレビューでもない時は、今出ているチェーンを作り直す（`chain` がそのプロジェクトのアプリの物なら、その画面で作り直す。一覧で別の画面を見ている時のチェーンも、そのまま印だけが新しくなる。`chain` が無いか別のプロジェクトの物なら、開いているファイルの画面で作る）。作り直した後にチェーンがあれば、右の列を描き直し、右の列で選んでいたチェーンのファイルの行が新しい行にもあれば、開かずに選び直して、送り位置も描き直す前に戻す。差分・レビューのタブの右の列は描き直さない（選んでいた塊の行と送り位置は動かない）。一覧が同じなら、どちらも消さない。プロジェクトを切り替えた時は、状態の帯の手がかりを消す（前のプロジェクトの手がかりを出さない）。チェーンの印（ある・ない）は「git が追跡しているか」で、ディスクは見ない（git add の前の新しいファイルはまだ無い、git rm をせずに消したファイルはまだある）。リンクされた worktree・サブモジュールを開いている時（`.git` がファイル）は、タイマーが `.git/index` の時刻を読めず、表を読み直さないので、覚えと印は読み込んだ時のまま（02 の 1141 行の段落）。spec が一覧に増えた・一覧から消えた時も、画面の一覧と `screen(for:)` は読み込んだ時のまま（読み直すのは load の時だけ）。
- 別のプロジェクトで開いたタブ（2.6）: `rail.show(title: "—", items: [])`。

### 2.9 場所（`e`・`y`・`g` で閉じたときの行）

`verifyLocation() -> (rel: String, line: Int)?`

1. `code.current` が `.board`・`.part` でなければ nil（`review` は `reviewLocation()`、2.10）。
2. 選んでいる項目が「仕様にない分岐」「ミュータント」「雑音」の行なら、そのコードの場所（`VUnspec.rel`・`line`、`VMutantInfo.rel`・`line`）。
3. 部品の詳細の行（`vrow`）なら `(VRow.specRel, VRow.specLine)`。画面テストのケースはテストのファイルの 1 行目（`specRel`・`specLine` がそれ）。
4. 構成図の部品なら `VPart.places` の先頭。空なら `(d.rel, 1)`。
5. それ以外（「契約のないメソッド」の行、見出し・節・文、呼び出し元の行、読み込み中・失敗のページ）は `(d.rel, items[sel].line)`。構成図で選択なしは `(d.rel, 1)`（今のコードのとおり）。`line` の値は 5.1・6.1 の表（どれも 1 以上）。

`y` は `rel:line` をコピーする。`e` はその場所をエディタで開く（今の `openInEditor` の拡張子ごとの分け方をそのまま使う）。

### 2.10 V3 のフック（`Sources/VerifyHooks.swift`）

変更のレビュー（V3）の中身を、この章のコードを書き換えずに入れるための関数。V2 は下の「V2 の中身」で置き、V3 は同じ名前と形のまま中身を差し替える（中身は章 04 が書く。名前と形は設計の決定 I16 のとおりこの章のもの）。どれも `extension MainController` で、メインスレッドから呼ぶ。

| 関数 | 呼ぶ所 | V2 の中身 |
|---|---|---|
| `reviewKey(_ d: VDecision)` | `perform` の review.approve・review.sendBack・review.hold（既定は `a`・`d`・`u`。3.2） | 何もしない |
| `reviewRail(_ d: CodeDoc)` | `verifyRail`（2.8） | `rail.show(title: "—", items: [])` |
| `revealReviewInNav(_ d: CodeDoc)` | `revealInNav`（2.3） | 何もしない |
| `openReview(_ id: String, item: String? = nil, record: Bool = true)` | `openPage`（2.5） | 警告音 |
| `reviewAnchor(_ d: CodeDoc) -> String?` | `currentPos`（2.5）。レビューのページで選んでいる項目のキー | nil |
| `reviewToggleBoard(_ d: CodeDoc)` | `toggleBoard` の `.review`（2.4）。選んでいる項目の画面の構成図を、その変更のタグ付きで開く（`openBoard(app:screen:selectPart:change:changedOnly: true)`） | 警告音 |
| `reviewStatus(_ d: CodeDoc) -> NSAttributedString?` | `updateStatus`（2.3） | nil |
| `reviewLocation() -> (rel: String, line: Int)?` | `openInEditor`・`copyLocation`（2.3）。検証ページで `verifyLocation()` とこれがどちらも nil なら、呼ぶ側は警告音を鳴らして終わる | nil |
| `uncommittedChange(_ p: Project, rel: String) -> VChangeRef?` | `changeForSpec`（2.4）。`rel` を含むチェックアウトの「未コミットの変更」。無ければ nil | nil |

## 3. 入口とキー

### 3.1 入口

| 入口 | 動き |
|---|---|
| spec（文書か生の JSON）を開いて `g` | その画面の構成図を開く（タグは `changeForSpec`。2.4） |
| 左の一覧「画面」で画面の行を選んで `g` | その画面の構成図を開き、フォーカスをページへ移す |
| 構成図で部品を選んで `Enter`（ダブルクリック、右の欄のボタン） | 部品の詳細を開く |
| 構成図で四角をダブルクリック、右の欄の行をクリック | 部品の詳細を、その行を選んだ形で開く |
| 部品の詳細で `g` | 構成図へ（その部品を選ぶ） |
| どこでも `l` | 凡例のオーバーレイ（もう一度 `l` か `Esc` で閉じる） |
| 変更のレビューの「構成図での位置を表示」（章 04） | `openBoard(app:screen:selectPart:change:changedOnly: true)` を呼ぶ |

表のキーは既定のもの。3.5 の操作の表の id で `keys.json` から変えられる。

ヘッダーのモードのタブ（ツリー・画面・変更）は増やさない。

### 3.2 `handleKey` の形（I2b から `handleInput`）

- I2a までの `handleKey` は、確認ダイアログ（`confirm`）→ 送信・マージの準備中（`actions.busy`）→ `keyContext()` → `KeyResolve.resolve` → `perform`（オーバーレイがあれば `performOverlay`）の順に進むだけだった。
- I2b から、窓の受け口は `handleInput`（15.5）。文脈（確認ダイアログが出ていれば `dialog`、無ければ `keyContext()`）と準備中かどうかを、受け口の純粋な部分（`KeyInput`）に渡し、決まった操作を同じ順（確認ダイアログ → オーバーレイ → チャットの欄（`performChat`）→ 別のプロジェクトのタブの判定（一覧に無い操作は `refuseForeign()`）→ `perform`。`act`。15.5 の「つなぐ部分」）でする。キーを id にするのは同じ表（`KeyMap.press`。`KeyResolve.resolve` と同じ探し方）。
- 操作の id・scope・既定のキーは 3.5.2 の表（`Sources/Keys.swift` の `KeyMap.table`）。id ごとの中身は `App.swift` の `perform`（オーバーレイは `performOverlay`）にある。e36b0bf でどこにあったかは、3.5.2 の「今の所」の列。
- 使えるかどうかの判断（検証ページの警告音、凡例かどうか、送信先の一覧で `}`・`{` を受けないことなど）は `perform` にある。`resolve` はキーを id にするだけ。
- V2 で足したキー（`g`・`l`・`T`・`f`・`>`・`<`・`H`・`L`・`a`・`d`・`u`）は、3.5.2 の board.toggle・legend.open・jump.test・board.changedOnly・tag.next・tag.prev・board.scrollStart・board.scrollEnd・review.approve・review.sendBack・review.hold の行になった。`a`・`d`・`u` は review scope で、フォーカスがページにあって、表示中が変更のレビューのときだけ探す（3.5.4。章 04 の 8.7）。`i` は board.relatedOnly（章 11 の 5i）。
- Esc（53）: 構成図で、フォーカスがページにあるときは、キーの表の `board.deselect`（board scope）になり、`perform` が選択を外す（章 11 の 5h.4）。何も選んでいなければ、関連する部品のみ表示を切る（章 11 の 5i の E18）。それも無ければ警告音。確かめの窓・処理中・オーバーレイ（入力欄を含む）の Esc は、今のとおり先に取られる（`confirm` → `actions.busy` → overlay の文脈）。左の一覧と右の列にフォーカスがあるときは board scope を探さないので、今のまま。
- Esc の段: 1 回押すと 1 段だけ戻す。順は、話すのを取り消す（依頼 I）→ 重なった窓を閉じる・入力欄から出る → 右の欄の部品を終える（依頼 H）→ 選択を外す（依頼 D）→「関連する部品のみ表示」を切る（依頼 E）。依頼 D で「選択を外す」の段を、依頼 H で「右の欄の部品を終える」の段を、依頼 E で「関連する部品のみ表示」を切る段を入れた（`perform` の `case .boardDeselect` が `verifyEndPanel()`、`verifyDeselect()`、`verifyRelatedOff()` の順に呼ぶ: `if !verifyEndPanel() && !verifyDeselect() && !verifyRelatedOff() { NSSound.beep() }`。切るのは、何も選んでいなくて絞り込みが入の時だけ。章 11 の 5k.2、5i の E18）。どれにも当たらなければ警告音。I の段は、その依頼で足す。
- チャットの欄（12 の 5.2 の 4。依頼 G）: オーバーレイの後、ページの前に、first responder がチャットの欄の中（入力欄か、欄の中の読むだけの箱）かを見る（文脈 `page.chat.input`・`page.chat.box`。3.5.4）。入力欄で変換中（`hasMarkedText()`。見るのは `composing(_:)` の 1 か所。I2e）なら、何も見ずに入力欄へ渡す。入力欄は chat の操作と ⌘Q（メニューへ渡す）のほかを全部入力欄へ渡し、箱は `chat.toggle`・`chat.leave`・`chat.edit.copy` と ⌘Q のほかを食べる。Esc（`chat.leave`）は、上の「入力欄から出る」段で、ページの Esc（board.deselect）より先に取る。押し続けた chat の操作の OS の繰り返しは、ほかの操作と同じく、受け口の純粋な部分（`KeyInput`）の決まりで見る（繰り返す印の無い操作は受け取って何もしない。チャットの文脈では fps でも自分で刻まず OS の繰り返しに任せる: `KeyInput.osRepeats`。15.5。chat の操作で繰り返す印を持つのは、改行（⇧Return）・取り消し（⌘Z）・やり直し（⇧⌘Z）だけ。押し続けた Enter は 1 回だけ送る。15.1）。マウスのボタンの押し（I9b）は、入力欄でも箱でも、`chat.addPlace` のボタン（fps の既定は `mouse3`）だけを引く（`KeyMap.hit` の `.chat` の枝。キーの道より先。ほかのボタンの操作はチャットの文脈では効かない）。変換中は、窓の受け口がボタンの押しも `handleInput` に渡さずにそのまま通す（何もしない、警告音も無い。I9c）。12 の 12.7。

### 3.3 キーの一覧（更新後の全部）

「—」は今と同じで、検証ページでも変わらない。キーの列は既定。id は 3.5.2。

| キー | ファイル・差分 | spec の文書・OpenAPI | 構成図 | 部品の詳細 |
|---|---|---|---|---|
| `p` `}` `{` | プロジェクト一覧 / 次 / 前 | — | — | — |
| `t` `s` `c` | ツリー / 画面 / 変更 | — | — | — |
| `Tab` `⇧Tab` | ナビ → ページ → 右の列 | — | — | — |
| `↑↓` `j` `k` | 行を移る | 項目を移る | 部品を移る（列ごとに上から） | 項目を移る |
| `←` `→` | 横に 8 桁 | 図: 線をたどる / 文書: 畳む・開く | 線をたどる（上流・下流） | 畳む・開く |
| `Enter` | （ナビ・右の列の行を開く） | その項目の生の JSON の行 | 部品の詳細を開く。「契約のないメソッド」の行は開閉。右の欄に部品が出ていればその部品（章 11 の 5k） | 6.7 の表 |
| `Space` | （ナビの行を開閉） | 畳む・開く | 「契約のないメソッド」の行を選んでいれば開閉、ほかは警告音 | 畳む・開く |
| `PageUp` `PageDown` | 1 ページ送る | — | — | — |
| `Home` `End` | 先頭 / 末尾 | 最初 / 最後の項目 | 最初 / 最後の部品 | 最初 / 最後の項目 |
| `z` | 折りたたんだ雑音を見せる | — | — | — |
| `o` `Ctrl-P` | ファイルを開く | — | — | — |
| `1`–`9` | チェーンの枠 | — | —（`1` は spec） | — |
| `b`（⌘クリック） | バインディングへ | 名前の先へ | 部品の実装コードへ（右の欄に部品が出ていればその部品） | 行の実装コードへ |
| `T` | 警告音 | 警告音 | 部品のテストへ（右の欄に部品が出ていればその部品） | 行のテストへ |
| `[` `]` | 戻る / 進む | — | — | — |
| `/` `n` `N` | ファイル内検索 | 項目を探す | 部品を探す | 項目を探す |
| `F` | プロジェクト内検索 | — | — | — |
| `:` | 行へ | 行へ | 警告音 | 警告音 |
| `.` `,` | 次・前の変更 | 警告音 | 警告音 | 警告音 |
| `>` `<` | 警告音 | 警告音 | 次・前のタグのある部品 | 次・前のタグのある行 |
| `e` | エディタで開く | — | spec の、選んだ部品の行（右の欄に部品が出ていればその部品） | spec の、選んだ行（2.9） |
| `y` | path:line をコピー | — | 同じ場所（右の欄に部品が出ていればその部品） | 同じ場所 |
| `m` | spec なら表示 ↔ 生の JSON | 表示 ↔ 生の JSON | 警告音 | 警告音 |
| `w` | 長い行の全体 | 項目の全文 | 部品の説明の全文（右の欄に部品が出ていればその部品） | 行の全文 |
| `v` | AI の差分: まとめ ↔ 時系列 | 警告音 | 警告音 | 警告音 |
| `f` | 警告音 | 警告音 | 変更箇所のみ表示の入・切 | 警告音 |
| `i` | 警告音 | 警告音 | 関連する部品のみ表示の入・切 | 警告音 |
| `g` | spec なら構成図を開く | 構成図を開く（OpenAPI・コンポーネントは警告音） | 構成図を閉じて spec へ（右の欄に部品が出ていればその部品の行） | 構成図へ |
| `l` | 凡例 | 凡例 | 凡例 | 凡例 |
| `0` `$` | 行頭 / いまの行だけ行末まで | — | — | — |
| `H` `L` | 警告音 | 警告音 | 横の送りの左端 / 右端 | 警告音 |
| `r` | 右の列を出す・隠す | — | — | — |
| `?` `x` `q` | キー一覧 / タブを閉じる / 終了 | — | — | — |
| `a` `d` `u` | 何もしない | 何もしない | 何もしない | 何もしない（変更のレビューだけ。章 04） |
| `Esc` | — | — | 右の欄の部品を戻す → 選択を外す → 関連する部品のみ表示を切る（1 回に 1 段。どれも無ければ警告音） | — |
| 右クリック（構成図では ⌃クリックも） | — | — | 選択はそのままで、その部品を右の欄に出す。部品に向く操作もその部品に向く | — |
| `C`（⇧C） | チャットの欄を開く・閉じる（12 章。欄の入力欄の中では「C」の文字） | 同じ | 同じ | 同じ |

チャットの欄の入力欄の中のキー（12 の 5.1。ページのキーは効かず、入力欄に渡る）: `Enter`（テンキーの Enter も）で送る、`⇧Enter` で改行、`Esc` でページへ戻る（欄は開いたまま）、`⌘X` `⌘C` `⌘V` `⌘A` `⌘Z` `⇧⌘Z` で編集（⌘V は、画像のファイルや画像のデータなら画像を足す。12 の 13.1。J2）。画像を添える `chat.attachImage` は既定のキーが無い。欄の中の読むだけの箱（「送る内容」の箱、コマンドの箱）では、`⌘C`・`C`・`Esc` だけが効き、ほかのキーは何もしない。

`openHelp` の一覧は `KeyHints.helpRows()`（3.5.5）。V2 では、`("m  w", …)` の次に 3 行足した（`("v", …)` は変えない）。

```swift
("g  l", "構成図を開く・閉じる / 凡例"),
("Enter  T", "構成図: 部品の詳細 / 部品の詳細: spec の行・テストへ"),
("f  i  >  <  H  L", "構成図: 変更箇所のみ表示 / 関連する部品のみ表示 / 次・前のタグ / 横の左端・右端"),
```

`README.md` の「既定のキー」の表にも同じ 3 行を入れる。依頼 D の Esc で、`("f  >  <  H  L", …)` の次に Esc の行（キーは `board.deselect` の最初のキー、文は `構成図: 選択を外す（図の何もない所のクリックでも）`。3.5.5 の 20 行目）を足した。README の表にも、`f` `>` `<` `H` `L` の行の次に `| \`Esc\` | 構成図: 選択を外す（図の何もない所のクリックでも） |` を足した。依頼 H で、Esc の行の次に右クリックの行（キーは `pointer.panel` の最初のキー、文は `構成図: 選択はそのままで、その部品の実装と検証を出す`、括弧は `board.deselect` の最初のキーに ` で戻る`。3.5.5 の 21 行目）を足した。README の表にも、Esc の行の次に右クリックの行を足した（章 11 の 5k.5）。I の README の 2 つの表（15.1）では、その行は一覧の行と同じ文にし（fps の表も Esc の行の次）、部品に向く操作と keys.json の pointer.panel のことは表の下の 1 行に書いた。

依頼 I の I8 で、次に見る所へ跳ぶ操作 `attention.next`（章 11 の 5m）を足した。classic には既定のキーが無い（上の表に行が無く、`?` の一覧にも出ない）。fps の既定は `Space`（15.1）。構成図では赤の部品へ、左の一覧が「変更」でフォーカスがそこにある時は新しい変更へ跳び、ほかは警告音。跳んだ時は、下の帯（ファイル・差分・構成図・レビューのページの帯）の右に、`赤の部品 n / m` か `新しい変更 n / m` を `  ·  ` でつないで出す（n は跳んだ先が何番目か、m は全部の数。どちらも `VText`）。最後の次で最初に戻った時は、その後に ` · 最初に戻りました`。帯の文（`attnLine`。跳んだ先のページの `pageKey` と一緒に持つ）は、利用者が動かすと消える: カーソル・選択の移動、タブの切り替え、構成図（検証のページ）の上のマウス、次の帯の知らせ（`hoverHint`。部品の上のマウスの文、「変更箇所のみ表示」の知らせ）。跳んだ先のページの組み立てと選び直し（レビューのページの `vOpenReviewPage`・`reviewReady`・`reviewRelayout` の中の select と show。`attnHold`）では消えない。`?` の一覧の行は、キーがある時だけ、移動の行（fps の 01）の次に `次に見る所へ（構成図は赤の部品、変更の一覧は新しい変更）`（`KeyHints.helpRows()`。classic でキーを付けた時は、移動の行（classic の 04）の次）。

### 3.4 フォーカス

- 検証ページを描くのは `SpecCanvas` で、first responder は今と同じ `code.spec.canvas`。`inCode`（`App.swift:1224`）、`focusView`（`Code.swift:1354`）、`hadFocus`（`Code.swift:1537`）は変えない。
- 右の欄 `VerifyPanel` と凡例の `LegendView` は first responder にならない（`acceptsFirstResponder` は既定の false）。`VerifyPanel.mouseDown` は最初に `rebuildIfNeeded()` を呼び（右クリックや Esc で出す部品が替わった直後、まだ描く前のクリックが、前の部品の押せる所に当たらないため。章 11 の 5k）、次に `window?.makeFirstResponder(host?.canvas)`（`SpecAttrPanel.mouseDown`、`SpecAttrs.swift:931` と同じ）と `host?.pane?.controller?.focus = .code`（`SpecCanvas.mouseDown`、`SpecCanvas.swift:556` と同じ。`SpecAttrPanel` はこれを行わない）を行う。
- 凡例は入力欄のないオーバーレイなので、開いている間のキーは `handleInput` のオーバーレイの枝（`act` が `performOverlay` を呼ぶ）に行く。閉じると `closeOverlay` が今のまま元の所（ページかナビ）へ返す。
- 読み込みが終わって `visual` を差し替えるときは `code.spec.show(v)` だけを呼ぶ。first responder は動かさない。
- `Focus` に `.chat`（チャットの欄の入力欄。12 の 5.1）がある。`setFocus(.chat)` は、欄が開いていれば入力欄を first responder にし（その前のフォーカスを `chatBefore` に控える）、閉じていれば `setFocus(.code)`。マウスで欄の中を押した時と、欄の外のページの view を押した時は、`window.firstResponder` の KVO（`chatWatchFocus`）で、控えと戻しをする（オーバーレイ・確認の窓が出ている間は動かさない）。`closeOverlay`・`closeConfirm` は、`focus == .chat` の時だけ `setFocus(.chat)` で入力欄へ戻し、ほかの時は今の式のまま。入力欄と欄の中の箱では、ページのキーは効かない（3.2）。

### 3.5 キーの割り当て（操作の表と keys.json）

#### 3.5.1 決め

依頼者の言葉（2026-12-04）:

> ショートカットやキーバインディングは自由にコンフィグできるようにしたいので、その前提でコード組んで

| # | 決め |
|---|---|
| D1 | 表は 1 つ。`Sources/Keys.swift` の `KeyDef` の配列で、列は id・scope・既定・固定・予定（予定は予約の id だけ）。依頼 I の I1 から、fps の既定（classic と違う時だけ）・fps の予定・繰り返す印の列もある（15.1）。I2 から、押している間の印の列もあり、予定は一覧（classic の予定は空でもよい）になった（15.5）。並びは `KeyAction.allCases` と同じ（同点のときと、ファイル同士が重なったときの順に使う）。 |
| D2 | キーを読むのは `Keys.swift` だけ。ほかのファイルでは次を使わない: `.keyCode`・`.characters`・`.charactersIgnoringModifiers`・`.modifierFlags`・`.specialKey`・`.contains(.command/.option/.control/.shift)`・`performKeyEquivalent`・`addLocalMonitorForEvents`・`addGlobalMonitorForEvents`・`interpretKeyEvents`・`override func keyUp`・`.cgEvent`・`CGEventSource`・`charactersByApplyingModifiers`・`.flags`・`CGEventFlags`・`tapCreate`・`keyboardEventKeycode`・`GetCurrent(Event)?KeyModifiers`・`forKey(Path)?: "modifierFlags\|keyCode\|characters(IgnoringModifiers)?\|specialKey"`・`.buttonNumber`・`pressedMouseButtons`・`.isARepeat`（I1c から。押し続けは受け口が見る）・`.keyState`（I2e から）（`charactersByApplyingModifiers` は、Swift では `characters(byApplyingModifiers:)` と書くので `.characters` で捕まる（この形はセレクタの文字列などで名前を書いた時に捕まる））。空でない `keyEquivalent:` はメニューの「コード閲覧を終了」の行だけ。`override func keyDown` は `SpecCanvas` だけ。T18 がソースを読んで確かめる（一覧の正は 3.5.8）。数えるのは行（1 行に 2 つ当たっても 1 件）。マウスの ⌘ は K4 で表の項目（pointer.jump・pointer.zoom。3.5.7）にしたので、許す行は、試験のシナリオがホイールのイベントに修飾を付ける `KeysScenario.swift` の 2 行だけ（K4c）。 |
| D3 | キー入力の流れ: 文脈を作る → `KeyResolve.resolve(e, ctx)` → 操作の id → `perform`（I2b から、窓の受け口 `handleInput` → 受け口の純粋な部分 `KeyInput`（同じ表で決める）→ `perform`。15.5）。使えるかどうかの判断は全部 `perform` に置く。検証ページの警告音、vsession、凡例の種類、0.35 秒の守り（`VAct.enterGuardSec`）がそれにあたる。押し続け（`isARepeat`）は `perform` の前に、受け口が見る（3.5.4。Enter の押し続けもここで落ちる。I1c で `perform` の中の確かめを消した。I2a までは `KeyResolve.dropped` で見た。I2b からは `KeyInput` の決まりで見る: OS の繰り返しに任せるかは `KeyInput.osRepeats` の 1 か所で、チャットの文脈・classic・⌘ を含むキーでは、繰り返す印のある操作が OS の繰り返しで 1 回ずつ動き、ほかは受け取って何もしない。fps のほかの所の動く操作は、OS の繰り返しを受け取って自分で刻む。15.5）。 |
| D4 | 文脈は `dialog`・`dialog.executing`・`overlay`・`overlay.typing`・`page.<nav\|code\|rail>.<none\|file\|diff\|board\|part\|review>`・`page.chat.input`・`page.chat.box`・`canvas` の 25 種（`page.chat.*` は依頼 G で足した）。 |
| D5 | scope は dialog・overlay・review・board・global・canvas・chat・pointer。探す順は次のとおり。<br>・dialog と dialog.executing: app.quit の固定のキー → dialog（executing のときは app.quit だけ）<br>・overlay: overlay だけ<br>・page: review（code にフォーカスがあり、レビューのページのときだけ）→ board（code にフォーカスがあり、構成図のときだけ）→ global<br>・canvas: canvas だけ<br>・chat: マウスのボタンの押しは chat.addPlace のボタンだけを探す（入力欄でも箱でも。I9b、12 の 12.7）。キーは、チャットの欄の入力欄（page.chat.input）は chat を、読むだけの箱（page.chat.box）は chat.toggle・chat.leave・chat.edit.copy だけを、lead だけで探し、無ければ app.quit の固定のキー（12 の 5.2 の 4。依頼 G）<br>・pointer: マウスの所だけが見る |
| D6 | 合わせ方（3.5.4）:<br>・lead は ⌘、無ければ ⌃、無ければ ⌥、どれも無ければ「なし」。<br>・キーが同じで、lead が同じで、キーの修飾が押した修飾に含まれれば合う。lead が ⌘ のときは、押した文字を小文字にしてから比べる。<br>・合うものが 2 つ以上あれば、修飾の多い方。同じ数なら表の順。<br>・bare の戻り（dialog・overlay・canvas だけ）: lead で合わなければ ⌘⌃⌥ を外し、⇧ は残して、文字は打ったままでもう一度探す。<br>・fps での例: 確認の窓で ⌘P を押すと、dialog の ⌘P には何も無いので、bare の `p`（dialog.pickTarget）に戻り、送り先の選び直しになる（classic では `s` が dialog.pickTarget なので、⌘P は何もしない）。<br>・入力欄で打っている間（overlay.typing）: escape・return・up・down だけを lead → bare で探す。それ以外は、⌘ か ⌃ の lead のキーだけを lead で探す。ほかは入力欄へ渡す。<br>・そのため、overlay の操作に space・tab・delete・←→・Home・End・PageUp・PageDown や、⌘・⌃ の無い文字を書くと、入力欄のある一覧（quick・find・pfind・goto）では効かない（入力欄に入る）。ほかの一覧では効く。これは問題として知らせず、03 の 3.5.6 と README に書く。 |
| D7 | キーの書き方（3.5.3）:<br>・`cmd+shift+p`・`J`・`shift+tab`・`escape` の形。`+` のキーは `plus`。<br>・⌘ が無いとき、`shift+英字` は大文字 1 字になる。⌘ があるときは英字を小文字にし、`shift` は修飾として残す。<br>・`shift+` を英字でない文字に付けたら読めないキー。<br>・ラベル: ⌃⌥⇧⌘ の順。⌃ は `Ctrl-` と書く。lead の後の英字は大文字。⌃・⌥ と大文字の英字なら ⇧ を付ける。 |
| D8 | 固定のキーは ⌘Q（app.quit）、Esc（overlay.close・dialog.cancel）、?（app.help）、それにオーバーレイの入力欄に打つ文字。keys.json から外せず、ほかの操作にも付けられない。<br>・通常の起動では、⌘Q はメニューが先に受ける（今と同じ）。<br>・メニューの無いシナリオでオーバーレイが出ているときは、⌘Q は bare の戻りで `q`、つまり overlay.close になる（今と同じ。直さない）。 |
| D9 | 予約の id は、表には載せるが動きは付けない。今の表に予約の id は無い（I7 で無くなった。予約の道（`KeyMap.apply` の reserved の問題、`KEYTABLE` の reserved の行）は試験の空き。15.5）。押している間の操作の session.board は I6 で予約から外れ、fps の既定 `tab`（focus.next と組）の操作になり（15.8）、chat.talk は I7 で予約から外れた（fps の既定 `t`・`T`・`mouse4`、classic は無し。15.10）。I2 の予約の 4 つのうち board.freeLook は I11 で予約から外れ、fps の既定 `opt` の操作になった（scope board。章 11 の 5n）。chat.wheel は I12 で予約から外れた（fps の既定 `V`＝⇧V、classic は無し。章 12 の 14）。<br>（board.deselect（board、予定 `escape`）は依頼 D の Esc で既定 `escape` の操作に、board.relatedOnly（global、予定 `i`）は依頼 E で既定 `i` の操作に、chat.toggle（global、予定 `C`）・chat.send（chat、予定 `return`）・chat.newline（chat、予定 `shift+return`）は依頼 G のキーのコミットで既定のキーを持つ操作になり、どれも予約から外れた。）<br>board.relatedOnly の fps の既定は `f`（15.1）。chat.send の fps の既定は `cmd+return`（依頼 I の I5 で chat.sendLeave の `return` と一緒に移した。15.6）。<br>合わせの対象にしない。keys.json に書いた分は「予約」として使わない。既定の表は、予定のキーをその探す道で使わない（表の自己確認）。 |
| D10 | 文言は型で書く。`«id»` と `«id:kind»` を使い、kind は first（既定）・char・named・cmd・ctrl・opt。キーの無い部分は落とす。プローブのときは、ラベルの代わりに型の印のまま返す。 |
| D11 | keys.json の置き場所は `--keys FILE`、無ければ `<state-dir>/keys.json`。シナリオでは `--keys` があるときだけ読む。<br>・形: `{"format":"jui-codeview-keys","version":1,"preset":"fps","bindings":{"<id>":["<キー>",…]}}`（preset は 15.1）<br>・書いた id は既定を全部置き換える。`[]` は固定のキー以外を外す。 |
| D12 | 重なりは同じ scope の中だけで調べる。scope をまたぐ重なりは探す順で前が効き、知らせない。<br>・ファイルのキーは既定のキーに勝つ。<br>・ファイル同士なら、表の順で前の id が勝つ。<br>・固定のキーは最後に足す。 |
| D13 | 知らせる所は 2 つ。<br>・標準エラーの `KEYMAP` の行。起動のたびに出す（読みの行と配置の行。15.1）。<br>・`?` の一覧のいちばん上。5 件まで出し、残りは「ほか n 件」。<br>読めて問題が無ければ何も出さない。 |
| D14 | マウスは pointer.jump（`cmd+click`）、pointer.zoom（`cmd+wheel`）、pointer.panel（`rightclick`。章 11 の 5k）。クリックとホイールは ⌘ を含む形だけ書ける（K4）。右クリックは ⌘ が要らない。pointer.jump はクリック、pointer.zoom はホイール、pointer.panel は右クリックの形だけで、⌃ とホイールの ⇧ は書けない（K4b）。合うのは、その操作のキーのどれか 1 つについて、その修飾が全部押されているとき（押した修飾が多くても合う）。右クリックのキーは、右ボタンか ⌃ 付きの左ボタンのときだけ合う。 |
| D15 | 設定の画面は作らない。⌘, も予約しない。 |
| D16 | コミットの順は K0 → K1 → K2a → K2b → K3 → K4。どのコミットでも、既定の動きと文言は変わらない。例外は、K4c・K6・K7 で変えた ⌘ のホイールとトラックパッドの行き先（3.5.7・5.3）。 |
| D17 | 試験は 03 の 11.2 の T18（`run-verify.py ui T18`）1 つ。期待のファイルは新しい `K-*.txt` だけを足し、今ある期待のファイルは変えない。例外は I1 の `K-errors-stderr.txt`（どの起動でも出る配置の行を 1 行足した。15.1）。 |
| D18 | ドキュメントの節: 03 に 3.5 を足す。09 に 5.10、10 に 2.10 と Q37。11 は 5h・5i を使わず、関係する節に 1 行の注を足すだけ。 |

#### 3.5.2 操作の表

表は `Sources/Keys.swift` の `KeyMap.table`（`KeyDef` の配列）。並びは `KeyAction.allCases` と同じ。既定のキーは文字で書き、起動時に `Chord.parse`（3.5.3）で読む。読めない既定のキーは捨て、標準エラーに `KEYMAP bad-default <配置> <id> <chord>` を出す（T18 の K-table・K-fps-table で落ちる。配置は classic か fps。15.1）。表は起動のとき（`applicationDidFinishLaunching` の最初）に 1 回読むので、この行はどの起動でも出る。既定は今のキーと同じ。「今の所」の列は、e36b0bf でそのキーを判定していた行。

| id | scope | 既定 | 固定 | 今の所（e36b0bf） |
|---|---|---|---|---|
| dialog.cancel | dialog | escape | escape | VerifyActions.swift:1087 |
| dialog.press | dialog | return | | :1093 |
| dialog.primary | dialog | cmd+return | | :1091-1092 |
| dialog.next | dialog | right, tab | | :1095-1096 |
| dialog.prev | dialog | left, shift+tab | | :1096-1097 |
| dialog.down | dialog | down, j | | :1098・1108 |
| dialog.up | dialog | up, k | | :1099・1109 |
| dialog.pageDown | dialog | space, pagedown | | :1100 |
| dialog.pageUp | dialog | pageup | | :1101 |
| dialog.top | dialog | home | | :1102 |
| dialog.bottom | dialog | end | | :1103 |
| dialog.copy | dialog | y, cmd+c | | :1106・1110 |
| dialog.pickTarget | dialog | s | | :1111 |
| dialog.toggleCheck | dialog | c | | VerifyActions.swift の `perform`（12 4.9: リンクの確かめの窓の「次回から確かめずに開く」。fps も c） |
| overlay.close | overlay | escape, q, p | escape | App.swift:1420・1432 |
| overlay.up | overlay | up, k | | :1421・1429 |
| overlay.down | overlay | down, j | | :1422・1428 |
| overlay.pick | overlay | return | | :1423 |
| overlay.nextProject | overlay | } | | :1430 |
| overlay.prevProject | overlay | { | | :1431 |
| overlay.closeLegend | overlay | l | | :1433 |
| overlay.findNext / overlay.findPrev | overlay | —（emacs は ctrl+s / ctrl+r、wordstar は ctrl+l / —） | | 15.12。ファイル内検索の窓では打った語を下へ / 上へ探す。ほかの一覧では次 / 前の行 |
| overlay.slot1〜overlay.slot10 | overlay | —（fps は 1〜9・0。0 が 10 番） | | 依頼 I の I6（15.8）。セッションの一覧の中だけ: その番号のセッションへ（session.slotN と同じ）。ほかの一覧では何もしない（入力欄のある一覧では数字を打てる。今どおり） |
| overlay.assign1〜overlay.assign10 | overlay | —（fps は opt+1〜opt+9・opt+0） | | 依頼 I の I6（15.8）。セッションの一覧の中だけ: 選んでいる行のセッションをその番号に。キーを外しても、⌥ 数字は overlay.slot に落ちない（`KeyMap.hit` の overlay の道） |
| review.approve | review | a | | :1523 |
| review.sendBack | review | d | | :1523 |
| review.hold | review | u | | :1523 |
| canvas.pageUp | canvas | pageup | | SpecCanvas.swift:762 |
| canvas.pageDown | canvas | pagedown | | :763 |
| app.quit | global | q, cmd+q | cmd+q | App.swift:1450・1509 |
| app.help | global | ? | ? | :1507 |
| project.switcher | global | p, cmd+shift+p | | :1443・1483 |
| project.next / project.prev | global | } / { | | :1484・1485 |
| app.next / app.prev | global | （なし。fps は cmd+shift+s / cmd+shift+w。I4、15.4） | | 新 |
| mode.tree / mode.screens / mode.changes | global | t / s / c | | :1486-1488 |
| focus.next / focus.prev | global | tab / shift+tab | | :1464-1467 |
| cursor.up | global | up, k | | :1470・1482 |
| cursor.down | global | down, j | | :1471・1481 |
| cursor.left / cursor.right | global | left / right | | :1472・1473 |
| item.open / item.fold | global | return / space | | :1474・1475 |
| fold.open / fold.close | global | —（vim は z o / z c） | | 15.11。折りたたみを開く / 閉じる（item.fold は開閉を替える） |
| attention.next | global | —（fps は space） | | 依頼 I の I8 で足した（章 11 の 5m。押し続けは効かない） |
| page.top / page.bottom | global | home / end | | :1477・1476 |
| page.halfDown / page.halfUp | global | —（vim は ctrl+d / ctrl+u） | | 15.11。半画面送る（繰り返す） |
| page.down / page.up | global | —（emacs は ctrl+v, space / opt+v, delete、wordstar は ctrl+c / ctrl+r） | | 15.12。1 画面送る（コードと一覧は 2 行、spec の表示と構成図は 1 割を残す。繰り返す） |
| page.cancel | global | —（emacs は ctrl+g、wordstar は ctrl+u） | | 15.12。検索で動いた直後は探し始めた場所へ戻る。構成図にフォーカスがあれば board.deselect と同じ。どちらでもなければ警告音 |
| line.start / line.end | global | 0 / $ | | :1515・1516 |
| noise.toggle | global | z | | :1489 |
| file.quickOpen | global | o, ctrl+p, cmd+p | | :1443・1458・1490 |
| chain.slot1 … chain.slot9 | global | "1", cmd+1 … "9", cmd+9 | | :1454・1491 |
| jump.binding / jump.test | global | b / T | | :1492・1519 |
| history.back | global | [, cmd+[ | | :1447・1493 |
| history.forward | global | ], cmd+] | | :1448・1494 |
| find.open | global | /, cmd+f | | :1444・1495 |
| find.next | global | n, cmd+g | | :1445・1496 |
| find.prev | global | N, cmd+shift+g | | :1445・1497 |
| find.forward / find.backward | global | —（emacs は ctrl+s / ctrl+r） | | 15.12。ファイル内検索の窓を下へ / 上へ探す形で開く。検索の直後は次 / 前の一致へ（押し続けは効かない） |
| find.project | global | F, cmd+shift+f | | :1444・1498 |
| goto.line | global | :, cmd+l | | :1446・1499 |
| change.next / change.prev | global | . / , | | :1500・1501 |
| editor.open | global | e, cmd+opt+e | | :1451・1502 |
| location.copy | global | y, cmd+opt+c | | :1452・1503 |
| spec.toggleView / diff.toggleView / peek.open | global | m / v / w | | :1504-1506 |
| tab.close | global | x | | :1508 |
| tab.closeOrWindow | global | cmd+w | | :1449 |
| column.rail / column.nav / column.both | global | r / R / Z | | :1510・1511・1514 |
| screen.next | global | J, shift+down | | :1469・1512 |
| screen.prev | global | K, shift+up | | :1468・1513 |
| file.next / file.prev / tab.next / tab.prev / tab.reopen | global | （classic は既定なし。fps は 15.1 の表） | | 15.3（I3） |
| tab.list | global | —（emacs は ctrl+x b, ctrl+x ctrl+b、wordstar は ctrl+k t） | | 15.12。開いているタブの一覧（直前に見ていたタブが先、今のタブは最後） |
| board.toggle / legend.open / board.changedOnly | global | g / l / f | | :1517・1518・1520 |
| board.relatedOnly | global | i | | 章 11 の 5i |
| tag.next / tag.prev | global | > / < | | :1521 |
| board.scrollStart / board.scrollEnd | global | H / L | | :1522 |
| board.zoomIn | global | cmd+plus, cmd+= | | :1441 |
| board.zoomOut / board.zoomReset / board.zoomFit | global | cmd+- / cmd+0 / cmd+opt+0 | | :1441 |
| board.map | global | —（fps は shift+m、ラベル ⇧M） | | 依頼 I の I14 で足した（章 11 の 5l。全体図と、もう一度で戻る。繰り返さない） |
| board.deselect | board | escape | | 依頼 D の Esc で足した（章 11 の 5h.4。e36b0bf では構成図の Esc は警告音） |
| chat.toggle | global | C | | 依頼 G（12 の 5.1）。チャットの欄を開く・閉じる（状態の帯の「チャット C」のクリックも同じ） |
| chat.send / chat.newline | chat | return（fps は cmd+return） / shift+return | | 依頼 G。return はテンキーの Enter（keyCode 76）も同じキー。fps の chat.send は依頼 I の I5 で cmd+return に移した（15.6） |
| chat.focus | global | — | | 依頼 G。既定のキーなし（12 の 10 節の 3）。欄を開いて入力欄へ |
| chat.leave | chat | escape | | 依頼 G。ページへフォーカスを戻す（欄は開いたまま） |
| chat.edit.cut / .copy / .paste / .selectAll / .undo / .redo | chat | cmd+x / cmd+c / cmd+v / cmd+a / cmd+z / cmd+shift+z | | 依頼 G。メニューは「終了 ⌘Q」だけなので、入力欄の編集をここで持つ |
| chat.attachImage | chat | — | | 依頼 J の J2（12 の 13.1）。「画像」のボタンと同じ。既定のキーは classic・fps とも無し（keys.json で付けられる）。欄が閉じている時と帯だけの形の時は警告音。送っている間は、警告音と送れない理由の行の「送っている間は画像を足せません」（J2b） |
| chat.addPlace | global | —（fps は shift+y, mouse3） | | 依頼 I の I9（12 の 12 節）。今のページで選んでいる場所（I9b: ボタンでは押した時のポインタの下の場所）を、チャットの入力欄に言葉で足す。別のプロジェクトのタブでは断る |
| chat.sendLeave | chat | —（fps は return） | | 依頼 I の I5（15.6、12 の 15 節）。送って、送れた時だけページへ戻る |
| chat.sendFromPage | global | —（fps は cmd+return） | | 依頼 I の I5。ページにいたまま、開いている欄の入力欄の文を送る。欄が閉じている・文が空の時は警告音 |
| session.slot1〜session.slot10 | global | —（fps は 1〜9・0。0 が 10 番） | | 依頼 I の I5。その番号のセッションへ（もう一度ですぐ押すと入力欄へ） |
| session.assign1〜session.assign10 | global | —（fps は opt+1〜opt+9・opt+0） | | 依頼 I の I5。今の送り先をその番号に |
| session.previous / session.nextWaiting | global | —（fps は q / shift+q） | | 依頼 I の I5。直前の番号 / 次の回答待ち・返事あり |
| session.list | global | —（vim は space s） | | 15.11。セッションの一覧を開き、閉じるまで出したまま（session.board は押している間だけ） |
| session.follow | global | —（fps は shift+o） | | 依頼 I の I13（15.7）。チャットの送り先のセッションが書き換えるファイルを、1 つのタブで追って開く。もう一度で止める。別のプロジェクトのタブでは断る |
| feed.toggle | global | — | | 依頼 I の I10（15.9）。隅の通知の列を出す・隠す（× と見出しの「通知」と同じ）。既定のキーは classic・fps とも無し（keys.json で付けられる）。別のプロジェクトのタブの上でも効く |
| input.cancel | waiting | escape（emacs は ctrl+g, escape、wordstar は ctrl+u, escape） | escape | 15.12。途中の物をやめる: 続きのキーを待っている間・話している間（15.10）・よく使う文の札（12 の 14）。その間だけ引く |
| chat.talk（押している間） | global | —（fps は t, T, mouse4） | | 依頼 I の I7（15.10、12 の 18 節）。押している間に聞き取り、離すと送る。取り消しの Esc は表に無い（受け口の前の口で取る） |
| session.board（押している間） | global | —（fps は tab。focus.next と組） | | 依頼 I の I6 で予約から操作になった。押している間、セッションの一覧を出す（15.8）。別のプロジェクトのタブでも開く |
| board.freeLook（押している間） | board | —（fps は opt、ラベル ⌥） | | I11 で予約から操作になった（章 11 の 5n。⌥ を押している間、ポインタの下の部品を右の欄に出す。15.5）。別のプロジェクトのタブでも行う（12 の 2.1。2.6） |
| chat.wheel（押している間） | global | — | | I12。fps だけ V（⇧V）。押している間、よく使う文を札で並べ、向きで選んで離すと送る（章 12 の 14。15.5） |
| pointer.jump | pointer | cmd+click | | SpecCanvas.swift:717・752・758・799・822、VerifyBoard.swift:1711、Code.swift:1187（3.5.7） |
| pointer.zoom | pointer | cmd+wheel | | SpecCanvas.swift:512（3.5.7） |
| pointer.panel | pointer | rightclick | | SpecCanvas.swift の rightMouseDown・mouseDown（構成図だけ。3.5.7。依頼 H で足した。章 11 の 5k） |

固定のキーをほかの操作に付けられない範囲:
- cmd+q はどの scope でも付けられない。
- escape は overlay と dialog の、ほかの操作に付けられない。
- `?` は review・board・global の、ほかの操作に付けられない。

予約の id はキーを持たず、合わせの対象にならない（D9）。表の自己確認（10.3 の `KEYCHECK`）: 並びが `KeyAction.allCases` と同じ、探す道（dialog・overlay・page・canvas・chat）ごとに既定の同じキーが 2 つの操作に無い（page の道は review・board・global を合わせ、dialog の道は app.quit の固定のキーと dialog を見る。チャットの欄の読むだけの箱の道（`box`）は、scope をまたいで `KeyMap.boxActions` の 3 つ（chat.toggle・chat.leave・chat.edit.copy）を見る。12 の 5.2、keys-b）、予定のキーが読めて、その探す道の既定で使っていない、固定のキーがその操作の既定にあって付けられない範囲のほかの操作の既定に無い、既定のキーが全部読める、`Chord.parse` と `label` が見本（3.5.3）のとおり。I2 から: 同じキーの重なりと予定のキーの確かめは、押している間の操作どうしと、ほかの操作どうしで別に見る（押した時の操作と同じキーは組。15.5）。押している間の操作の既定と予定に ⌘ で始まるキーが無い（`KEYCHECK hold-cmd`）。⌥ だけの形が押している間の操作にだけあり、マウスのボタンが窓（dialog・overlay）と canvas の操作に無い（`KEYCHECK forms`）。I2b から: 既定と予定のキーで、押した時の操作と押している間の操作が同じキーに付いた組を、探す道ごとに表の順に並べる（`KEYCHECK pairs <道> <キー> <押した時の操作> <押している間の操作>`、無ければ `KEYCHECK pairs none`。fps は `page tab focus.next session.board` だけ、classic は none）。組は許されるが、新しくできたら表の期待に出るようにするため。

#### 3.5.3 キーの書き方（`Chord.parse`）

- `+` で区切る。最後がキーで、その前が修飾。空の部分があれば読めない（`cmd++` など）。
- 修飾の名前（大文字・小文字を区別しない）:
  - `cmd`・`command`
  - `ctrl`・`control`
  - `opt`・`option`・`alt`
  - `shift`
- 名前のあるキー（大文字・小文字を区別しない）:
  - `escape`（`esc` も可）。keyCode 53。
  - `return`（`enter` も可）。keyCode 36 と 76。
  - `tab` 48、`space` 49、`delete` 51。
  - `up` 126、`down` 125、`left` 123、`right` 124。
  - `home` 115、`end` 119、`pageup` 116、`pagedown` 121。
  - `plus` は文字の `+`。
  - `click`・`wheel`・`rightclick` は pointer の操作だけで、`click` は pointer.jump、`wheel` は pointer.zoom、`rightclick` は pointer.panel（3.5.7）。`RightClick` も読める（小文字にしてから比べる）。`right+click`（`right` は修飾でない）と `rclick` は読めない。
  - `mouse3`〜`mouse8`（大文字・小文字を区別しない）はマウスのボタン（NSEvent の `buttonNumber`＋1。I2、15.5）。修飾を付けられる（`cmd+shift+mouse3`。合わせ方はキーと同じ lead の決まり）。`mouse2`・`mouse9`・`mouse04` は読めない。
  - `opt`・`option`・`alt` の 1 語だけは、⌥ だけを押している形（押している間の操作だけ。15.5）。ほかの修飾だけの形（`cmd`・`shift+opt`）は読めない。正規形は `opt`。
- 文字のキー: ちょうど 1 字（Unicode のスカラーが 4 つまで。結合文字を何千も付けた 1 字は読めないキー）で、空白・制御文字・`+`・U+F700〜U+F8FF（機能キーの私用の文字。F1 などは今は付けられない）でないもの。大文字・小文字を区別する。
- 正規化:
  - ⌘ が無いとき、`shift+英字` は大文字 1 字にして `shift` を外す（`shift+j` → `J`、`ctrl+shift+p` → ctrl と `P`）。
  - ⌘ があるときは、英字を小文字にして、`shift` は書いたときだけ残す（`cmd+P` → `cmd+p`、`cmd+shift+p` はそのまま）。
  - `shift+` を英字でない文字に付けたら読めない（`shift+1`、`shift+/`）。打った文字が配列で変わるため。
  - 英字とは、大文字と小文字の形が違い、どちらの形もちょうど 1 字のこと（`é` も英字。`ß` は大文字が `SS` なので英字でなく、`shift+ß` は読めない）。
- 正規形（`text`）: 修飾を `cmd`・`ctrl`・`opt`・`shift` の順に `+` でつなぎ、キーの名前を続ける。`+` は `plus` と書く。例: `cmd+shift+p`・`J`・`shift+tab`・`cmd+opt+0`・`ctrl+p`。
- ラベル（`label`）:
  - 前に付ける記号: `(ctrl ? "Ctrl-" : "") + (opt ? "⌥" : "") + (shift ? "⇧" : "") + (cmd ? "⌘" : "")`。
  - 文字のキー: lead があり、大文字の形が 1 字なら、大文字にする。そのうえで lead が ⌃ か ⌥ で、持っている文字が大文字なら、記号に ⇧ を足す。lead が無いか、大文字の形が 1 字でなければ、文字のまま（`j`・`J`・`?`・`Ctrl-ß`）。
  - 名前のあるキー: `Esc`・`Enter`・`Tab`・`Space`・`Delete`・`↑`・`↓`・`←`・`→`・`Home`・`End`・`PageUp`・`PageDown`。
  - マウス: `クリック`・`ホイール`、ボタンは `マウスのボタン 4`（修飾の記号は前に付く: `⇧⌘マウスのボタン 3`）。⌥ だけの形は `⌥`。ボタンと ⌥ だけの形は、文言の種類（3.5.5）では first だけに数える・`右クリック`（修飾は前に付く: `⌥右クリック`・`⇧⌘右クリック`）。
  - 例: `⇧⌘P`・`Ctrl-P`・`⌥⌘E`・`⇧Tab`・`⇧↓`・`⌘Enter`・`⌘+`・`⌥⌘0`・`⌘クリック`。
  - ラベルは配置ごと（`label(_ p: KeyPreset)`）。fps では、lead の無い大文字の英字にも ⇧ を付ける（`J` → `⇧J`。「W」だけでは `w` と見分けにくいため。15.1）。classic は上のまま。
- 続けて押すキー（15.11）は `"g g"`・`"space p"`・`"ctrl+w w"` のように、空白 1 つで区切る（`KeySeq.parse`。2〜4 つ。`Chord.parse` では前から読めない形なので、今までの書き方の意味は変わらない）。
- 見本（`KeyMap.chordSamples`。T18 の `KEYCHECK chords`）: 書いたもの → 正規形 / ラベル。見本ごとに fps のラベルも持ち、表の自己確認はその配置のラベルで比べる（fps で違うのは `J` → `⇧J`、`shift+w` → `W` / `⇧W`。ほかに `w`・`ß`・`{`・`shift+space` の見本もある）。
  - `ctrl+shift+p` → `ctrl+P` / `Ctrl-⇧P`、`opt+E` → `opt+E` / `⌥⇧E`、`opt+e` → `opt+e` / `⌥E`、`Command+Shift+P` → `cmd+shift+p` / `⇧⌘P`
  - `ESC` → `escape` / `Esc`、`shift+tab` → `shift+tab` / `⇧Tab`、`J` → `J` / `J`、`cmd+plus` → `cmd+plus` / `⌘+`、`ctrl+ß` → `ctrl+ß` / `Ctrl-ß`、`alt+enter` → `opt+return` / `⌥Enter`
  - `RightClick` → `rightclick` / `右クリック`、`opt+rightclick` → `opt+rightclick` / `⌥右クリック`、`shift+cmd+rightclick` → `cmd+shift+rightclick` / `⇧⌘右クリック`
  - I2: `mouse4` → `mouse4` / `マウスのボタン 4`、`Mouse8` → `mouse8`、`cmd+shift+mouse3` → `cmd+shift+mouse3` / `⇧⌘マウスのボタン 3`、`opt` と `Alt` → `opt` / `⌥`
  - 読めない: `shift+ß`・`cmd++`・`shift+/`・U+F704（F1 の文字）・`hyper+a`、I2 の `mouse2`・`mouse9`・`mouse04`・`shift+opt`・`cmd`・`right+click`・`rclick`

#### 3.5.4 文脈と探し方

文脈（`KeyContext`、25 種）は受け口が作る。
- `dialog`・`dialog.executing`: `VConfirm.key`（送信・マージの確認ダイアログ。実行中は `dialog.executing`）。
- `overlay`・`overlay.typing`: `keyContext()`（`handleInput` の文脈）。オーバーレイが出ていて、入力欄があり、一覧（`o.table`）が first responder でなければ `overlay.typing`、ほかは `overlay`。
- `page.<nav|code|rail>.<none|file|diff|board|part|review>`: オーバーレイが無いときの `keyContext()`。フォーカス（`Focus`）と、コードの列で表示中のもの（`KeyPage(code.current?.view)`）。
- `page.chat.input`・`page.chat.box`: オーバーレイが無いときの `keyContext()` で、first responder がチャットの欄の view の中（`isDescendant(of: chat)`）のとき。入力欄なら input、ほか（欄の中の読むだけの箱）なら box（12 の 5.2 の 4。依頼 G）。
- `canvas`: `SpecCanvas.keyDown`（PageUp・PageDown）。

合わせ方（`KeyMap.resolve`）:

```text
ev = (key: keyCode が KeyName の表にあれば .named、無ければ .char(charactersIgnoringModifiers ?? "")
            （Caps Lock が入っていて英字なら、⇧ が押されていれば大文字、無ければ小文字にする。15.1）),
     mods: modifierFlags ∩ {cmd, ctrl, opt, shift}, lead: cmd ? cmd : ctrl ? ctrl : opt ? opt : なし
lead(ev, 並び):  キーが合う（.char は ev.lead == cmd なら ev の文字を小文字にして比べる）
                 かつ chord.lead == ev.lead かつ chord.mods ⊆ ev.mods のものから、mods の数の多いもの。
                 同じ数なら並びで先のもの（並び = scope の操作を表の順、各操作のキーの一覧の順）
bare(ev, 並び):  ev の mods を ∩ {shift} にし（lead は無し、文字は打ったまま）、lead(…) をもう一度

dialog(executing): lead(ev, [app.quit の固定のキー]) → executing なら nil → lead(ev, dialog) ?? bare(ev, dialog)
overlay(false):    lead(ev, overlay) ?? bare(ev, overlay)
overlay(true):     キーが escape・return・up・down なら lead ?? bare。ev.lead が cmd か ctrl なら lead だけ。ほかは nil
                   （⌥ の付いた文字は入力欄で文字になるので渡す）
page(f, p):        [f == code && p == review ? review : なし, f == code && p == board ? board : なし, global] の順に lead だけ
canvas:            lead(ev, canvas) ?? bare(ev, canvas)
chat(box: _):      ev がマウスのボタンなら lead(ev, [chat.addPlace のキー]) を先に（I9b。合えば chat.addPlace）
chat(box: false):  lead(ev, chat) ?? lead(ev, [app.quit の固定のキー])
chat(box: true):   lead(ev, [chat.toggle, chat.leave, chat.edit.copy]) ?? lead(ev, [app.quit の固定のキー])
```
- review と board の scope は、code にフォーカスがあるときだけ探す。
- 押し続けた時の OS の繰り返し（`isARepeat`）は、繰り返す印の無い操作では、受け口が受け取って何もしない（ほかへも渡さない）。どちらの配置でも（I の 3.6。15.1）。I2a までは `KeyResolve.dropped` で見た。I2b からは、窓の受け口（`handleInput`。確認ダイアログの間も）が `KeyInput` に渡し、`KeyInput` の決まりで見る: OS の繰り返しに任せるかは `KeyInput.osRepeats` の 1 か所で、チャットの文脈・classic・⌘ を含むキーでは、繰り返す印のある操作が OS の繰り返しで 1 回ずつ動き、ほかは受け取って何もしない。fps のほかの所の動く操作は、OS の繰り返しを受け取り、自分で刻む（15.5）。繰り返しを見るのは `Keys.swift` だけで、ほかのファイルは `.isARepeat` を読まない（3.5.8）。
- 予約の id はキーを持たないので、合わない。pointer の id は resolve では見ない。
- チャットの文脈では、マウスのボタンの押しだけが `chat.addPlace` を引く（`KeyMap.hit` の `.chat` の枝で、キーの探し方より先。I9b）。キーで `chat.addPlace` を引くことはない（入力欄で ⇧Y は「Y」）。変換中のボタンの押しは、窓の受け口が受け口の中へ渡さない（I9c。15.5）。
- chat の文脈は bare の戻りを使わない。入力欄で何にも合わなければ `handleKey`（I2b から `handleInput`）は入力欄へ渡し（`return false`）、箱では食べる（`return true`）。`C`（chat.toggle、global）はページの文脈で合い、入力欄では合わないので「C」の文字が入る。
- board scope は board.deselect（`escape`）だけなので、グリッドで page.code.board だけが page.nav.none と違い、違うのは escape の行（plain と shift。shift は lead が同じで、表の修飾（なし）が押した修飾に含まれるので合う）だけ。page.nav.board・page.rail.board の Esc は何にも合わない（左の一覧と右の列の Esc は今のまま）。
- 合わせの結果は、e36b0bf のキーの判定を写したグリッド（T18 の K-grid.txt）と、上の page.code.board の escape の 1 行のほかは違わない（その 1 行は K-grid.txt の頭の注に書いた）。
- グリッドで足りるのは、`resolve` が見るのが、名前のある keyCode か打った文字と、4 つの修飾（⌘・⌃・⌥・⇧）だけだから。グリッドは、名前のあるキー全部・ASCII の文字全部・16 通りの修飾を、25 の文脈ごとに覆う。

#### 3.5.5 文言の型

キーを含む文言は、表から作る（D10）。既定のキーのときは、前と同じ文字になる。fps の時は、上・下の組（一覧の窓の案内、`?` の 01 の行、構成図の案内）を上・下の順（`w s`）にし、`?` のいちばん上に配置の 1 行を出し（classic の他はどれも出す。emacs・wordstar の文言は 15.12）、`?` の一覧を 15.2 の並びと行の作りにする（15.1・15.2）。

`Sources/Keys.swift` の `KeyText`:

```swift
enum KeyText {
    nonisolated(unsafe) static var probe = false   // シナリオだけが true にする。ラベルの代わりに «id» を返す
    static func k(_ a: KeyAction, _ kind: KeyKind = .first) -> String?
    static func fill(_ t: String) -> String?       // «id» と «id:kind» を埋める。1 つでも埋まらなければ nil
    static func any(_ parts: [String], sep: String = " ") -> String?   // 埋まる部分だけ sep でつなぐ。無ければ nil
    static func duo(_ a: KeyAction, _ ka: KeyKind, _ b: KeyAction, _ kb: KeyKind, field: Bool = false) -> String?   // 2 つのキーを並べる。どちらかが無ければ nil
    static func fieldKind(_ a: KeyAction, _ kind: KeyKind) -> KeyKind?   // 入力欄のある一覧で出す kind（下）
    static func kf(_ a: KeyAction) -> String?   // 入力欄のある一覧の k(a)。fieldKind(a, .first) の kind で
    static func list(_ parts: [(String?, String)], sep: String = " · ", open: String = "", close: String = "") -> String
    static func lead(_ keys: String?, _ text: String) -> String         // "R 一覧"。キーが無ければ "一覧"
    static func paren(_ keys: String?) -> String                         // "（R）"。無ければ ""
    static func slots(_ kind: KeyKind, _ sep: String) -> String?
}
```
- kind ごとに選ぶキー:
  - first: キーの一覧の最初のもの。
  - char: lead が無い文字のキーで、最初のもの。
  - named: 名前のあるキーで最初のもの。修飾は問わない（`⇧↓`）。
  - cmd・ctrl・opt: lead がそれであるキーで、最初のもの。
  - field: 入力欄の中でも効くキー（`Chord.actsInField`、下。マウスの形（click・wheel・rightclick）は入らない）で、最初のもの。KEYLABEL の行（`field='…'`）と印（`«id:field»`）も、ほかの kind と同じ扱い。
- `list` の各部分は「キー + 空白 + 言葉」。言葉が空ならキーだけ。キーが nil の部分は落とす。全部落ちたら `""` を返す。残りがあれば `open + つないだもの + close`。
- `duo`: 2 つのキーがどちらも 1 字の名前のキー（矢印）のときだけ間を空けずにつなぎ（`↑↓`）、そうでなければ空白を 1 つ挟む（`⇧↑ ⇧↓`・`j k`・`⇧Tab Tab`）。field のときは、それぞれの kind を `fieldKind` で選び直し、どちらかが nil なら nil。プローブのときも同じ規則で印をつなぐ。2 つの :named を並べる所（updown・arrows・pfind・ヘルプの 04・27）と、first への戻りはこれを使う。
- 入力欄の中でも効くキー（`Chord.actsInField`）: Esc・Enter・↑・↓ か、⌘・⌃ が先頭のキー。入力欄のある一覧で `resolve` が一覧の操作として見るキーと同じ（3.5.6 の D6）。ほかのキーは入力欄に入る。
- 入力欄のある一覧（quick・find・pfind・goto・tabs）の決まり: `fieldKind(a, kind)` は、a の kind のキーが入力欄の中でも効けば kind、kind が first なら次に、どの種類からでも効く最初のキー（field）、どちらも無ければ nil。kind が named なら、欄で効く最初の名前のキーを探し、それが named の最初のキーなら named（1 つ目の分岐）、欄で効く最初のキー（field）なら field、どちらでもなければ nil（印と KEYLABEL の kind で表せないため。arrows は 2 段目の「下 上」の first に行く）。`kf(a)` は `fieldKind(a, .first)` の kind の `k`（印は `«id»`、後ろのキーなら `«id:field»`）。「選ぶ」（overlay.pick）と「閉じる」（overlay.close）は `kf` で出す。閉じるは Esc が外せないので、いつも何かが出る。選ぶに効くキーが無ければ、その部分（pfind の「結果は … と …」と、find の次・前も。欄から検索を確定できないので、次・前に行けない）を出さない。switcher・help・bind・vsession などの入力欄の無い一覧は、そのまま `k`（q や Tab も効く）。
- first への戻り: :named・:char の組がどれも埋まらないときは、first のキーに戻る。2 つを並べるときは「下 上」の順（文字の型の `j k` と同じ）で、`duo` を使う（updown・arrows・ヘルプの 04）。quick・pfind の arrows は `field: true` で、:named の組はそれぞれ `fieldKind(.named)` で選び直し（2 つとも見つかるときだけ）、戻り先は `fieldKind(.first)`（効く最初のキー）。find の次・前は、Enter で入力欄を閉じた後にページで使うキーなので、欄の決まりを掛けずに :char、無ければ first（`k(.findNext)`・`k(.findPrev)`）。選ぶに欄で効くキーが無ければ、次・前も出さない。ヘルプの 09・10 は、操作ごとに :char、無ければ、その操作に cmd のキーが無いときだけ first（cmd のキーは括弧に出るので、同じキーを 2 度出さない。次・前を ⌥ のキーだけにしても一覧から消えない）。ダイアログの「選ぶ」は :named の `any`、無ければ first の `any`。ヘルプの 27 は duo が埋まらなければ :named の any、それも無ければ first の any（04 と同じ）。
- `slots`: chain.slot1〜9 の kind のラベルが全部そろい、同じ前置きに 1〜9 が続く形なら、`最初 + sep + 最後` を返す（`1 – 9`・`⌘1–⌘9`）。そうでなければ、あるものを空白でつなぐ。無ければ nil。プローブのときも、9 つがそろって同じ前置きに 1〜9 が続く形のときだけ `«chain.slot1:<kind>»<sep>«chain.slot9:<kind>»` を返し（kind が first なら `:first` は付けない）、そうでなければ、あるキーの印を空白でつないで返す。
- 印の形は `«` + id + （kind が first でなければ `:` + kind）+ `»`。
- ラベルは `KeyMap` を作るときに 1 回だけ計算して持つ（`labelOf`）。

`Sources/Keys.swift` の `KeyHints`（キーを含む文の組み立て。画面とシナリオ `VKEYMAP` の両方が同じものを呼ぶ）。共通の部品:
- `updown` = `[duo(.overlayUp,.named,.overlayDown,.named), fill("«overlay.down:char» «overlay.up:char»")]` の埋まるものを `" / "` でつないだもの。どちらも埋まらなければ `duo(.overlayDown,.first,.overlayUp,.first)`。
- `arrows(field:)` = `duo(.overlayUp,.named,.overlayDown,.named, field: field) ?? duo(.overlayDown,.first,.overlayUp,.first, field: field)`。quick・pfind は `field: true`（キーは `fieldKind` で選ぶ）、bindList は `field: false`。
- `nextPrev(_ next: String?, _ prev: String?, sep: " ")`: 両方あれば `[(next + sep + prev, "次・前")]`。片方だけなら `[(next, "次"), (prev, "前")]`（nil の部分は `list` が落とす）。残った 1 つのキーが次も前もするように読めないため。

| 名前 | 中身 | 既定の結果 |
|---|---|---|
| `switcher` | `list([(updown,"で選ぶ"),(k(.overlayPick),"で切り替え")] + nextPrev(k(.overlayNextProject),k(.overlayPrevProject)) + [(k(.overlayClose),"閉じる")])` | `↑↓ / j k で選ぶ · Enter で切り替え · } { 次・前 · Esc 閉じる` |
| `quick` | `list([(arrows(field: true),"選ぶ"),(kf(.overlayPick),"開く"),(kf(.overlayClose),"閉じる")])` | `↑↓ 選ぶ · Enter 開く · Esc 閉じる` |
| `find` | `list([(kf(.overlayPick),"で探す")] + nextPrev(n, p, sep: " / ") + [(kf(.overlayClose),"閉じる")])`。n・p は `k(.findNext,.char)`・`k(.findPrev,.char)`、どちらも無ければ `k(.findNext)`・`k(.findPrev)`（欄の決まりを掛けない）。`kf(.overlayPick)` が nil なら n・p も nil | `Enter で探す · n / N 次・前 · Esc 閉じる` |
| `pfind` | `list([(kf(.overlayPick),"で探す"),("結果は " + arrows(field: true) + " と " + kf(.overlayPick)（どちらかが無ければ nil）,""),(kf(.overlayClose),"閉じる")])` | `Enter で探す · 結果は ↑↓ と Enter · Esc 閉じる` |
| `goto` | `list([(kf(.overlayPick),"で移動"),(kf(.overlayClose),"閉じる")])` | `Enter で移動 · Esc 閉じる` |
| `closeOnly` | `list([(k(.overlayClose),"閉じる")])` | `Esc 閉じる` |
| `bindList` | `list([(arrows(field: false),"選ぶ"),(k(.overlayPick),"で開く"),(k(.overlayClose),"閉じる（いまは 1 件目を開いています）")])` | `↑↓ 選ぶ · Enter で開く · Esc 閉じる（いまは 1 件目を開いています）` |
| `vsession` | `list([(updown,"で選ぶ"),(k(.overlayPick),"で決める"),(k(.overlayClose),"でやめる")])` | `↑↓ / j k で選ぶ · Enter で決める · Esc でやめる` |
| `dialogPlain(pick:)` | `list([(k(.dialogPress),"で押す"),(k(.dialogCopy),"でコピー"),(k(.dialogCancel),"で閉じる")] + (pick ? [(k(.dialogPickTarget),"で送信先を選ぶ")] : []))` | `Enter で押す · y でコピー · Esc で閉じる`（pick のときは後ろに ` · s で送信先を選ぶ`） |
| `dialogPrimary(_ verb:, cancel:, pick:)` | `list([(any(["«dialog.prev:named»","«dialog.next:named»"]) ?? any(["«dialog.prev»","«dialog.next»"]),"で選ぶ"),(k(.dialogPress),"で押す"),(k(.dialogPrimary),verb),(k(.dialogCopy),"でコピー"),(k(.dialogCancel),cancel)] + pick の部分)` | `← → で選ぶ · Enter で押す · ⌘Enter で送信する · y でコピー · Esc でキャンセル` |
| `dialogClosed` | `fill("«dialog.cancel» で閉じる") ?? ""` | `Esc で閉じる` |
| `dialogLink` | `list([(k(.dialogPress),"で押す"),(k(.dialogToggleCheck),"で「次回から確かめずに開く」を切り替える"),(k(.dialogCancel),"でやめる")])`（12 の 4.9 のリンクの窓） | `Enter で押す · c で「次回から確かめずに開く」を切り替える · Esc でやめる` |
| `sessionEnded` | `"送信先のセッションが終了している。" + (k(.dialogPickTarget).map { "\($0) で別のセッションを選ぶか、指示文をコピーして渡す" } ?? "指示文をコピーして渡す")` | `送信先のセッションが終了している。s で別のセッションを選ぶか、指示文をコピーして渡す` |
| `header` | `[(k(.projectSwitcher),"切替"),(k(.fileQuickOpen),"開く"),(k(.appHelp),"ヘルプ")]` の nil でないもの | ヘッダーの 3 組 |
| `welcome` | `list([(k(.modeTree),"ツリー"),(k(.modeScreens),"画面"),(k(.modeChanges),"変更"),(k(.projectSwitcher),"プロジェクト"),(k(.fileQuickOpen),"ファイルを開く"),(k(.appHelp),"キー一覧")])` | `t ツリー · s 画面 · c 変更 · p プロジェクト · o ファイルを開く · ? キー一覧` |
| `noTabs` | `"タブはありません" + (l.isEmpty ? "" : " — " + l)`。l = `list([(k(.fileQuickOpen),"で開く"),(any(["«mode.tree»","«mode.screens»","«mode.changes»"]),"でナビ"),(k(.appHelp),"キー一覧")])` | `タブはありません — o で開く · t s c でナビ · ? キー一覧` |
| `bind(_ rest: String)` | `k(.jumpBinding).map { "\($0) → \(rest)" }`（`String?`。nil ならヒントを出さない） | `b → Sample.swift:12 ほか 2` |
| `statusPointer` | `fill("  ·  «location.copy» で JSON ポインタ")`（nil なら足さない） | `  ·  y で JSON ポインタ` |
| `statusShown` | `fill("（«spec.toggleView» で JSON）") ?? ""` | `（m で JSON）` |
| `statusRaw` | `"  ·  JSON" + (fill("（«spec.toggleView» で表示）") ?? "")` | `  ·  JSON（m で表示）` |
| `statusChatWheel` | `fill("向きを選んで «chat.wheel» を離すと送る · 動かさずに離すと送らない") ?? ""`（chat.wheel の札が出ている間の帯。I12、章 12 の 14。KEYTEXT `status.chatWheel`） | （classic は空。fps は `向きを選んで ⇧V を離すと送る · 動かさずに離すと送らない`） |
| `chainSection`・`chainPrev` | `slots(.first, "–").map { "  \($0) で開く" } ?? ""`・`slots(.first, "–").map { "  ·  \($0) で開く" } ?? ""` | `  1–9 で開く`・`  ·  1–9 で開く` |
| `slotMore(_ n:)` | `fill("（«chain.slot<n>» をくり返すと順に開く）") ?? ""`（チェーンの枠の「… ほか n」の行。キーが無ければ括弧ごと落とす） | `（3 をくり返すと順に開く）` |
| `slotHead(_ n:)` | `k(chain.slot<n>) ?? "<n>"`（チェーンの枠の見出しの数字） | `3` |
| `generated(_ source:)` | `"生成ファイル — 元: \(source)" + (k(.chainSlot3).map { " (\($0) で開く)" } ?? "")` | `生成ファイル — 元: layouts/sample.json (3 で開く)` |
| `navEnterUp`・`navEnterDiff`・`navEnterOnce` | `fill("   «item.open» で元の行を上に出す")` など（nil ならその行を足さない） | `   Enter で元の行を上に出す`・`   Enter で差分`・`   Enter でその 1 回だけ` |
| `navView` | `fill("  «diff.toggleView» で切り替え") ?? ""` | `  v で切り替え` |
| `boardPick` | `cursorUpDown.map { "\($0) → 部品を選ぶ" }`。`cursorUpDown` はヘルプの 04 の上下と同じ: `[duo(.cursorUp,.named,.cursorDown,.named), fill("«cursor.down:char» «cursor.up:char»")]` の埋まるものを空白でつなぎ、どちらも埋まらなければ `duo(.cursorDown,.first,.cursorUp,.first)`。出すのは上下のキーだけ（`←` `→` でも部品を選べるが、ヒントには出さない）。nil ならヒントを出さない（構成図で選択なしのときのステータスバーのヒント。`VText.hintPick` がこれを返す。章 11 の 5h.5） | `↑↓ j k → 部品を選ぶ` |
| `chatMark`・`chatClose` | `fill("チャット «chat.toggle»") ?? "チャット"`・`fill("閉じる «chat.toggle»") ?? "閉じる"`（状態の帯の印と、チャットの欄の上の閉じる。12 の 1.4。キーが外されたらキーの部分を出さない） | `チャット C`・`閉じる C` |
| `chatEmpty` | `fill("まだ何も送っていない。右の欄に書いて «chat.send» で送る。よく使う文は押すとすぐ送る。") ?? ChatText.empty`（やりとりが空の時。12 の 1.5） | `まだ何も送っていない。右の欄に書いて Enter で送る。よく使う文は押すとすぐ送る。` |
| （I9、I9b）`chat.addPlace` のヘルプの行 | `k(.chatAddPlace, .first).map { row([([$0] + placeButtons).joined(separator: " ")], "選んでいる場所（ボタンではポインタの下の場所）をチャットの入力欄に足す") }`（キーが無ければ行ごと出さない。`placeButtons` は 2 つ目からのマウスのボタンのラベル。目印の形でもラベルのまま（ボタンはどの種類のキーでもない。`ctrlClick` と同じ）。`KeyHints.helpRows()` のチャットの 2 行の次。12 の 12.5） | `⇧Y マウスのボタン 3  選んでいる場所（ボタンではポインタの下の場所）をチャットの入力欄に足す`（fps） |
| （I5）セッションの番号のヘルプの行 | 部分ごとに作る（`KeyText.sessionKeys`。番号・⌥ 数字は「同じ修飾＋その番号の数字」が 10 個そろえば `1〜9・0`・`⌥1〜⌥0` に縮める。プローブでは印のまま）。最初にある部分がキーの欄、残りは「· 」で文の後ろに。どの部分もキーが無ければ行ごと出さない（15.6） | `1〜9・0  番号のセッションへ（もう一度ですぐ押すと入力欄へ）· ⌥1〜⌥0 で今の送り先をその番号に · q 直前 · ⇧Q 次の回答待ち`（fps） |
| （I5）注の行 | キーの欄は空。番号のキーがある時だけ | `⇧WASD で走っている途中は、⇧ を離してから数字を押す。よく話すセッションは、左手の届く 1〜4 に割り当てる` |
| （I13）`session.follow` のヘルプの行 | `k(.sessionFollow, .first).map { row([$0], "チャットの送り先のセッションが書き換えるファイルを追って開く（もう一度で止める）") }`（キーが無ければ行ごと出さない。`chat.addPlace` の行の次。15.7） | `⇧O  チャットの送り先のセッションが書き換えるファイルを追って開く（もう一度で止める）`（fps） |
| （I13）`followStopped`・`followChip` | `fill("追うのを止めました · «session.follow» でまた追う") ?? "追うのを止めました"`（止めた時の帯）・`fill("追っている間は場所を添えません（«chat.addPlace» で足せます）") ?? "追っている間は場所を添えません"`（追っている間のチャットの添える場所の行）。15.7 | `追うのを止めました · ⇧O でまた追う`・`追っている間は場所を添えません（⇧Y で足せます）`（fps） |
| `chatHint` | `"ここに書く" + list([(k(.chatSend), "で送る"), (k(.chatNewline), "で改行")], sep: "・", open: "（", close: "）")`（入力欄の案内。12 の 1.5） | `ここに書く（Enter で送る・⇧Enter で改行）` |
| `helpRows()` | 下 | ヘルプの 31 行（fps の既定では、I8 の `attention.next` の行、I4 のアプリの行、I5 のセッションの番号の 2 行、I9 の `chat.addPlace` の行、I13 の `session.follow` の行、I3 のファイル・タブの行、I11 の `board.freeLook` の行、I12 の `chat.wheel` の行が足されて 40 行。15.2。chat.wheel の行は、そのキーがある時だけ足す（章 12 の 14）。ファイル・タブの行は、そのキーがある時だけ足す。15.3） |

ヘッダーのモードのタブ（`ModeTabs`）は、名前の後に `KeyText.k(.modeTree)` などを付ける（キーが無ければ名前だけ）。チェーンの枠の見出しの数字（`Nav.swift`）は `KeyHints.slotHead(n)`（slots と同じく、枠のキーを付け替えたときに「… で開く」の行と見出しが合う）。

K2b で、構成図・部品の詳細・レビュー・spec の画面の文言も表から作る。既定のキーでは前と同じ文字になる。
- `VText`（`VerifyBoard.swift`）: `boardKeys`・`partKeys` は `KeyText.list(…, open: "（", close: "）")`。`boardFailed`・`partGone`・`boardGitFailed`・`boardNoGit`・`partGoneGit` の最後の文は `KeyText.fill("«board.toggle» で閉じます。")` など（キーが無ければ文ごと落とす）。`sideNavHide`・`sideNavShow`・`sideRailHide`・`sideRailShow` は `"左の一覧を隠す" + KeyText.paren(KeyText.k(.columnNav))` など、`colsNav`・`colsRail` は `KeyText.lead`。`hoverButton` は `"変更箇所のみ表示" + KeyText.paren(…)`、`hoverRelated` は `"関連する部品のみ表示" + KeyText.paren(KeyText.k(.boardRelatedOnly))`（章 11 の 5i）。`changedOnlyKey`・`relatedOnlyKey`・`partOpenKey` はボタンに描くキー（無ければ描かず、幅からも外す）。`hintPart`・`hintToggle`・`hintSpec`・`hintBFind`・`hintT` は `String?`（`KeyText.fill`）、`hintTo`・`hintDetail`・`hintB` は `KeyText.k(…).map { … }`。`hintB`・`hintBFind`・`hintT` は前の `"  ·  "` を持たず、`hintJoin(_ p: String?...)` が空でない部分を `"  ·  "` でつなぐ（6.7）。`moreLines` の `（Enter で spec へ）`、`legendHint` も型から。構成図で選択なしのときのヒント `hintPick`（依頼 D）も、K5 から表で作る（`KeyHints.boardPick`。上の KeyHints の表）。
- `VReviewText`（`VerifyReview.swift`）: `kLayer` の最後の文、`requestMore` の `（Space で開く）`、`requestFold`、`statusKeys`（キーが 1 つも無ければ `""`）、`hitsHint`（= `KeyHints.bindList`）。レビューのボタンのキーは `VDecision.keyAction`・`keyLabel`。
- `KeyHints`（spec の画面）: `specFold(open:more:)`（`▴ 折りたたむ（Space）`・`▸ ほか n 件 — Space で開く`）、`specTransitionsNote`、`specInspector(_ at: String?)`（`  ·  Enter → file:line`・`  ·  Enter → JSON`、キーが無ければ `""`）、`specMethodsKeys`（`（見出しで Space）`）、`specChip`（`b で開く`、無ければチップを出さない）、`specDrawn`（`（b で開く）`）、`specInclude`（`b で開きます。`）、`specBindingNote`。

`helpRows() -> [(keys: String, desc: String)]`（`?` の一覧）:
- 行ごとに `row(_ groups: [String?], _ desc: String, alt: [String?] = [], tail: String = "", drop: Bool = false)` で作る。
- keys = `groups.map { $0 ?? "—" }.joined(separator: "  ")`。desc を「/」で位置に分けていない行（03・06・10・29）は `drop` で、キーの無いグループを「—」にせずに落とす。どのグループにもキーが無ければ「—」を 1 つ出す。
- desc = `desc` に、alt の nil でないものが 1 つでもあれば `"（" + 空白でつないだもの + tail + "）"` を足す。
- 印の 2 行（`AI  (AI)`・`● N  ……  (AI)`）は、キーでないので今の文字のまま置く。
- `openHelp` は、各行を keys・タブ・desc の形にする（later-c C3）。段落の形は、タブ位置 1 つと同じ字下げで、どちらも `helpColumn`（keys の一番広い幅を `Fonts.uiMono` で描いて測り + 16 pt、本文の幅の 45% まで）にそろえる。説明はその欄の中で折り返す。45% を超える keys の行は、タブで次のタブ位置へ進む（説明の欄を残すため）。テキストとしては `keys + "\t" + desc`。

| # | groups | desc | alt / tail |
|---|---|---|---|
| 01 | `k(.projectSwitcher,.char)`, `k(.projectNext)`, `k(.projectPrev)` | プロジェクト一覧 / 次 / 前 | `k(.projectSwitcher,.cmd)` |
| 02 | `k(.modeTree)`, `k(.modeScreens)`, `k(.modeChanges)` | ツリー / 画面 / 変更 | |
| 03 | `any(["«focus.next»","«focus.prev»"])`（drop）。focus.prev だけにキーがあるときは `k(.focusPrev)` と desc「右の列 → コード → ナビ」 | ナビ → コード → 右の列 | |
| 04 | `cursorUpDown`: `[duo(.cursorUp,.named,.cursorDown,.named), letterPair(.cursorUp,.cursorDown)]` の埋まるものを空白でつないだもの（どちらも無ければ `firstPair`。classic は下・上、fps は上・下）, `k(.itemOpen)`, 左・右: `[any(["«cursor.right:named»","«cursor.left:named»"]), letterPair(.cursorLeft,.cursorRight)]` の埋まるもの（classic は右・左 `→ ← l h`、fps は左・右 `← → a d`。どちらも無ければ `any(["«cursor.right»","«cursor.left»"])`、fps は左・右の順）, `k(.itemFold)` | 移動・開く・開閉 | |
| 05 | `k(.noiseToggle)` | 折りたたんだ雑音を見せる | |
| 06 | `k(.fileQuickOpen,.char)`, `k(.fileQuickOpen,.ctrl)`（drop） | ファイルを開く | `k(.fileQuickOpen,.cmd)` |
| 07 | `slots(.char, " – ")`（fps で無ければ `slots(.first, "–")`） | チェーンの枠（もう一度で枠の次） | `slots(.cmd, "–")`（fps で列が最初のキーの時は、最初のキーと ⌘ のキーが違う枠の ⌘ のキーだけ。9 つ全部が違えば `slots(.cmd, "–")`） |
| 08 | `k(.jumpBinding)` | バインディングへ | `k(.pointerJump)` |
| 09 | `ck(.historyBack)`, `ck(.historyForward)`（`ck(a)` = `k(a,.char) ?? (k(a,.cmd) == nil ? k(a,.first) : nil)`） | 戻る / 進む | `k(.historyBack,.cmd)`, `k(.historyForward,.cmd)` |
| 10 | `ck(.findOpen)`, `ck(.findNext)`, `ck(.findPrev)`（drop） | ファイル内検索 | `k(.findOpen,.cmd)`, `k(.findNext,.cmd)`, `k(.findPrev,.cmd)` |
| 11 | `k(.findProject,.char)` | プロジェクト内検索 | `k(.findProject,.cmd)` |
| 12 | `k(.gotoLine,.char)`, `k(.changeNext)`, `k(.changePrev)` | 行へ / 次・前の変更 | `k(.gotoLine,.cmd)` |
| 13 | `k(.editorOpen,.char)` | エディタで開く | `k(.editorOpen,.cmd)` |
| 14 | `k(.locationCopy,.char)` | path:line をコピー | `k(.locationCopy,.cmd)` |
| 15 | `k(.specToggleView)`, `k(.peekOpen)` | spec: 表示 ↔ JSON / 長い行・項目の全文を覗く | |
| 16 | `k(.diffToggleView)` | AI の差分: まとめ ↔ 時系列 | |
| 17 | `k(.boardToggle)`, `k(.legendOpen)` | 構成図を開く・閉じる / 凡例 | |
| 18 | `k(.itemOpen)`, `k(.jumpTest)` | 構成図: 部品の詳細 / 部品の詳細: spec の行・テストへ | |
| 19 | `k(.boardChangedOnly)`, `k(.boardRelatedOnly)`, `k(.tagNext)`, `k(.tagPrev)`, `k(.boardScrollStart)`, `k(.boardScrollEnd)` | 構成図: 変更箇所のみ表示 / 関連する部品のみ表示 / 次・前のタグ / 横の左端・右端 | |
| 20 | `k(.boardDeselect)` | 構成図: 選択を外す（図の何もない所のクリックでも） | |
| 21 | `k(.pointerPanel)` | 構成図: 選択はそのままで、その部品の実装と検証を出す。後ろに括弧を 1 つ: `KeyText.ctrlClick()` + `も`（⌃ と、そのキーの修飾を `Chord.label` の順に、それから `クリック`。キーが右クリックでないか無ければ出さない）と、`k(.boardDeselect)` + ` で戻る` を `。` でつなぐ（無い方は出さず、両方無ければ括弧も無い。probe でも ⌃クリックの文字はそのまま。依頼 H。章 11 の 5k.5） | （alt を使わない） |
| （I11） | `k(.boardFreeLook, .first)`。キーが無ければ行ごと出さない（classic の既定ではこの行は無く、番号は上のまま） | 構成図: 押している間、ポインタの下の部品を右の欄に出す（章 11 の 5n） | |
| 22 | `k(.reviewApprove)`, `k(.reviewSendBack)`, `k(.reviewHold)` | レビュー: 承認 / 差し戻し・依頼 / 保留（もう一度で外す） | |
| 23 | `k(.chatToggle)` | チャットの欄を開く・閉じる | |
| 24 | `k(.chatSend)`, `k(.chatNewline)`, `k(.chatLeave)` | チャットの入力欄: 送る / 改行 / ページへ戻る | |
| 25・26 | 印の 2 行（今の文字のまま） | 今のまま | |
| 27 | `[duo(.cursorLeft,.named,.cursorRight,.named) ?? any(["«cursor.left:named»","«cursor.right:named»"]), fill("«cursor.left:char» «cursor.right:char»")]` の埋まるものを空白でつないだもの（どちらも無ければ `any(["«cursor.left»","«cursor.right»"])`。classic でも左・右の順 `←→ h l`）, `k(.lineStart)`, `k(.lineEnd)` | 横に 8 桁 / 行頭 / いまの行だけ行末まで | |
| 28 | `k(.columnRail)`, `k(.columnNav)`, `k(.columnBoth)` | 右の列 / 左の一覧 / 両方を出す・隠す | |
| 29 | `nextPrev(n, p, sep: "  ")` の最初のキーのある部分（drop）。n・p は向きごとに `k(.screenNext,.char) ?? k(.screenNext,.named)` など | 部分の言葉（`次・前`・`次`・`前`）+ `の画面`。キーがどれも無ければ `次・前の画面` | 文字のキーがある向きの `k(.screenNext,.named)`, `k(.screenPrev,.named)` / tail ` も`（キーが 1 つだけなら `K  前の画面（⇧↑ も）`） |
| 30 | `k(.pointerZoom)`, `k(.boardZoomIn)`, `k(.boardZoomOut)`, `k(.boardZoomReset)` | 構成図: 拡大・縮小 / 元の縮尺。`k(.boardMap)` があれば、かっこの後に ` · <キー> で全体図（もう一度で戻る）`（章 11 の 5l。classic の既定にはキーが無いので、classic の行は変わらない） | `k(.boardZoomFit)` / tail ` で全体` |
| 31 | `k(.appHelp)`, `k(.tabClose)`, `k(.appQuit,.char)` | キー一覧 / タブを閉じる / 終了 | `k(.tabCloseOrWindow)`, `k(.appQuit,.cmd)` |
| （I8） | `k(.attentionNext, .first)`。キーが無ければ行ごと出さない（classic の既定ではこの行は無く、番号は上のまま） | 次に見る所へ（構成図は赤の部品、変更の一覧は新しい変更） | |

I8 の行は、キーがある時、classic では 04 の次、fps では 01（移動の行）の次に入り、その後の行の番号が 1 つずつ下がる（fps の既定では `help#02`。章 11 の 5m）。I11 の行は、キーがある時、classic でも fps でも 21（右クリック）の次に入り、その後の行の番号が 1 つずつ下がる（fps の既定では `help#35`）。

fps では（15.2 の作り）: 01・11・12・13・14・31 の英字のグループは `kk(a, .char)`（英字のキーが無ければ最初のキー）、かっこは `ka(a, .cmd)`（列が最初のキーを出していて、それが ⌘ のキーと同じなら外す）。09・10 の `ck` は、⌘ のキーがあっても最初のキーに戻す（そのキーは `ka` でかっこから外れる）。06 は英字と ⌃ のキーがどちらも無ければ最初のキー（⌘ のキーと同じならかっこから外す）。07 は上の表のとおり。並びは 15.2。

#### 3.5.6 keys.json

キーは `keys.json` で変えられる（D11〜D13）。起動したときに 1 回だけ読む。書かない。見張らない。

- 置き場所: `--keys FILE`、無ければ `<state-dir>/keys.json`。シナリオでは `--keys` があるときだけ読む（試験が依頼者の keys.json を読まないため）。
- 読む時: `applicationDidFinishLaunching` で、`VStore.configure(opts)` の後、`MainController(opts)` の前に `keymap = KeyMap.load(opts)`（ヘッダーの文言は MainController を作るときに表から取る）。
- 形: `{"format":"jui-codeview-keys","version":1,"preset":"fps","repeat":{…},"bindings":{"<id>":["<キー>",…]}}`。一番外のほかの名前（`comment` など）は黙って無視する。`preset`（配置）は 15.1、`repeat`（fps の繰り返しの速さ）は 15.5。`bindings` は、選んだ配置の既定の上に当てる。
- 読み方（`KeyMap.load`。`Prefs.swift` が prefs.json を読む形と同じ）:
  - path が無い → `off`。見られない（`stat`）か開けない → ファイルがあれば `unreadable`、無ければ `missing`。
  - 先に場所で見て（`stat`。リンクはたどる）、ふつうのファイルでなければ（FIFO・デバイス・フォルダ）開かずに `unreadable`。それから待たずに開き（`O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC`）、同じ記述子でもう一度見て（`fstat`。見てから開くまでの間に置き換わっても、こちらが本当の確かめ）、ふつうのファイルでないか、大きさが 256 KiB（`KeyMap.fileLimit`）を超えれば `unreadable`。FIFO や `/dev/zero` を指しても、窓が出る前に止まらない。
  - JSON でない、または一番外が object でない → `unreadable`。`format` が `jui-codeview-keys` でない → `format`。`version` が整数で無いか 1 より大きい（無いときも）→ `newer`。
  - `bindings` が無い → `ok`（何も変えない）。`bindings` が object でない → `format`。それ以外 → `ok` で、`bindings` を当てる。
  - `unreadable`・`format`・`newer` のときは既定を使い、問題を 1 つ出す。`missing`・`off` のときは何も出さない。
- `bindings` の当て方（`KeyMap.apply`）。順に:
  1. 知っている id を表の順に見る。知らない名前は、名前の順で最後に見る。知らない id は `unknown-id`、予約の id は `reserved` で、使わない。文字の配列でない（`"z"`、数を含む配列など）は `not-a-list`、読めないキーが 1 つでもあれば `bad-chord`（最初の読めないキーを文に書く。キーボードの操作にマウスの形（`click`・`wheel`・`rightclick`）を書いた時と、その逆、マウスの操作にほかの形（pointer.jump に `wheel`、pointer.zoom に `click`、pointer.panel に `cmd+click`）を書いた時も `bad-chord`）、pointer の操作にクリックかホイールの形で ⌘ を含まないものを書けば `pointer-needs-cmd`（右クリックは ⌘ が要らない）、マウスでは効かない修飾（⌃、pointer.zoom の ⇧）を含む形を書けば `pointer-mods`（3.5.7）で、どれも既定のまま。I2 から（15.5）: ⌥ だけの形を押している間でない操作に書いた時、マウスのボタンを窓（dialog・overlay）か canvas の操作に書いた時も `bad-chord`（読めないキーとマウスの形の確かめの後）、押している間の操作に ⌘ で始まるキーを書けば `hold-cmd`（pointer-mods の後）。1 つの id は、この順で最初の問題だけを出す。同じキーが 2 つあれば、黙って 1 つにする。同じ名前を bindings に 2 回書いた時は、どちらか一方だけが使われ、知らせは出ない（JSON を読む所で 1 つになる）。
  2. 書いたキーのうち、ほかの操作の固定のキーで、付けられない範囲（3.5.2）のものは `fixed` で外す。残りが既定を全部置き換える。全部外れて空になってもよい（`[]` は固定のキー以外を外す）。
  3. 同じ scope の中の重なりを解く。表の順に操作 A を見て、A のキーの順に、同じ scope でそのキーを持つほかの操作を探す。ファイルに書いた操作の中で、表の順に最初のものが勝つ。負けた操作が既定でそのキーを持っていたなら `conflict-default`、ファイルに書いていたなら `conflict-file`。負けた側からそのキーを外す。押している間の操作と押した時の操作は重ならない（同じキーの 1 つずつは組。15.5）ので、重なりは押している間の操作どうしと、ほかの操作どうしで別に解く。重なりは、操作ごとのキーの書いた形の Set で比べる（長いファイルでもキーを 1 つずつ比べない）。scope をまたぐ重なりは探す順（3.5.4）で前が効き、知らせない（D12）。ただし、チャットの欄の読むだけの箱が見る `KeyMap.boxActions`（chat.toggle・chat.leave・chat.edit.copy）の間は、scope が違っても同じ scope と同じに解いて知らせる。箱はこの 3 つを 1 つの列で引くので、どれが効くかが表の並びで黙って決まり、もう一方が影で隠れるため（12 の 5.2、keys-b）。
     続けて押すキーの始まりと、ほかのキーの重なりも、ここで解く（15.11）。
  4. ファイルに書いた操作が自分の固定のキーを書いていなければ、一覧の後ろに足し、`fixed-kept` を出す。
- 入力欄のある一覧（quick・find・pfind・goto・tabs）では、overlay の操作のうち Esc・Enter・↑・↓ と、⌘・⌃ の付いたキーだけが効く。ほかのキー（space・tab・←→・Home・End・PageUp・PageDown・delete、⌘・⌃ の無い文字）は入力欄に入る（D6）。overlay の操作にそういうキーを書いても、問題にはしない（ほかの一覧では効く）。
- 問題の並び: ファイルの結果（preset の問題もここ。15.1）→ repeat の問題（15.5）→ 1・2・4 を操作ごとに表の順（知らない id は名前の順で最後）→ 3 の重なり（続けて押すキーの重なりはその後で、keys.json の 2 つの重なりが先。15.11）。
- 標準エラー（`log()`）: 起動のたびに `KEYMAP read=<readAs> path=<path|->` を 1 行。そのすぐ後に `KEYMAP preset=<fps|classic|vim|emacs|wordstar> from=<keys.json|default|scenario>` を 1 行（15.1）。path= は行の残り全部で、制御文字だけを `\u{XX}` にする（`KeyMap.shownPath`。40 字の切りはせず、空白はそのまま）。問題ごとに `KEYMAP problem=<code> id=<id|-> chord=<…> <文>`。chord の欄は、unknown-id・reserved・not-a-list は `-`、fixed・bad-chord・pointer-needs-cmd・pointer-mods は書いたままのキー、fixed-kept は残した固定のキーの正規形、conflict-default・conflict-file は重なったキーの正規形、ファイルの結果（unreadable・format・newer）は `id=- chord=-`。hold-cmd は書いたままのキー。bad-repeat は id が `repeat.<項目>` で chord が書いた値（数は短い形、ほかは JSON の形）、知らない項目は `id=repeat.<名前> chord=-`、object でない repeat と repeat-classic は `id=repeat chord=-`（15.5）。空の欄は `""`（`chord=""`）。1 件の問題は必ず 1 行で、id・chord の欄は 1 語になる。
- 書いたまま出す文字（読めないキー、知らない名前。`KeyMap.shown`）: 制御文字（`CharacterSet.controlCharacters`）と空白は `\u{XX}`（16 進の大文字、2 桁以上）にし、40 文字を超えれば 40 文字までで切って `…` を付ける（`\u{XX}` の途中では切らない）。知らせの文と、標準エラー・`VERIFY keymap problem=…` の id・chord の欄の両方。例: `ctrl+\u{20}a\u{01}bbbbbbbbbbbbbbbbbbb…`（次の `\u{01}` が 40 字目にまたがるので、その手前で切る）、`board\u{20}toggle`。
- 問題の文（キーはラベルで書く。読めないキーは書いたまま「」で囲む）:

| code | 文 |
|---|---|
| unreadable | キーの設定（keys.json）を読めませんでした。既定のキーを使っています。 |
| format | キーの設定（keys.json）の形式が違います。既定のキーを使っています。 |
| newer | キーの設定（keys.json）はこの版より新しい形式です。既定のキーを使っています。 |
| preset（15.1） | キーの設定（keys.json）の preset「wasd」はこの版にありません。classic の配置を使っています。（配置の名前は、その起動の既定。文字列でないものは JSON の形で「null」など） |
| unknown-id | 「board.toogle」という操作はありません。この指定は使っていません。 |
| reserved | board.relatedOnly はまだ使えない操作です。この指定は使っていません。 |
| not-a-list | noise.toggle の指定がキーの一覧（[ ] で囲んだ形）になっていません。既定のキーのままにしています。 |
| bad-chord | find.open の「ctl+f」はキーとして読めません。find.open は既定のキーのままにしています。 |
| bad-chord（マウスの操作に、ほかの形かキーボードのキー） | pointer.zoom にはホイールの形（例: cmd+wheel）だけを書けます。「cmd+click」は使えないので、既定のままにしています。（例は既定のキー。pointer.jump は「クリックの形（例: cmd+click）」、pointer.panel は「右クリックの形（例: rightclick）」） |
| bad-chord（キーボードの操作に、マウスの形） | board.toggle にはキーボードのキーだけを書けます。「cmd+click」は使えないので、既定のままにしています。 |
| bad-chord（⌥ だけの形を、押している間でない操作に。15.5） | tab.close には「opt」（修飾キーだけの形）は書けません。修飾キーだけの形は、押している間の操作だけに書けます。tab.close は既定のままにしています。 |
| bad-chord（マウスのボタンを、窓の操作に。15.5） | overlay.close は窓の中の操作なので、マウスのボタン（「mouse3」）は書けません。窓が出ている間は、ボタンでは何もしません。overlay.close は既定のままにしています。 |
| bad-chord（マウスのボタンを、canvas の操作に。15.5） | canvas.pageDown はキーでだけ動く操作なので、マウスのボタン（「mouse5」）は書けません。canvas.pageDown は既定のままにしています。 |
| bad-chord（続けて押すキーを、書けない操作に。15.11） | overlay.close には続けて押すキー（「z z」）は書けません。書けるのは、ページで押した時に効く操作（docs/keys.md の効く所が global・review・board で、「押している間」でないもの）だけです。overlay.close は既定のままにしています。 |
| pointer-needs-cmd | pointer.jump の「opt+click」は ⌘ を含まないので使えません。pointer.jump は既定のままにしています。 |
| pointer-mods | pointer.zoom の「cmd+shift+wheel」は、マウスでは効かない修飾キー（⌃、ホイールでの ⇧）を含むので使えません。pointer.zoom は既定のままにしています。 |
| hold-cmd（15.5） | chat.talk は押している間の操作なので、⌘ で始まるキー（「cmd+t」）は書けません。⌘ を押している間は、キーを離したことが届かないためです。chat.talk は既定のキーのままにしています。 |
| fixed（⌘Q） | ⌘Q は終了のキーなので、ほかの操作には使えません（history.back）。 |
| fixed（Esc） | Esc は閉じるためのキーなので、ほかの操作には使えません（overlay.pick）。 |
| fixed（?） | ? はキー一覧を出すキーなので、ほかの操作には使えません（history.forward）。 |
| fixed-kept | ⌘Q は外せないので、残しています（app.quit）。（Esc・? も同じ形） |
| conflict-default | w を tab.close に使うため、peek.open から外しました。 |
| conflict-default（続けて押すキーの始まり。15.11） | g は「gg」（page.top）の始まりなので、board.toggle には使えません。board.toggle から外しました。 ／ Space を item.fold に使うため、Space で始まる「Space a」「Space d」「Space u」「Space p」 ほか 18 件は使えません。（外した操作が続く。1 つのキーで外した分は 1 件にまとめる） |
| conflict-file | i が column.rail と column.nav の両方に指定されています。column.rail に使います。 |
| bad-repeat（15.5） | keys.json の repeat の delay「0.01」は使えません。0.05〜2 秒の数で書いてください。delay は既定の 0.2 秒のままにしています。（fastAfter も秒の形。rate・fastRate は「keys.json の repeat の rate「"20"」は使えません。1 秒あたりの回数（1〜100）で書いてください。rate は既定の 20 回のままにしています。」の形。知らない項目は「keys.json の repeat に「speed」という項目はありません。この指定は使っていません。」、object でない repeat は「keys.json の repeat が { } で囲んだ形になっていません。繰り返しの速さは既定のままにしています。」） |
| repeat-classic（15.5） | keys.json の repeat は fps の配置だけで効きます。classic では OS の繰り返しを使っています。 |

- `?` の一覧の知らせ（`KeyHints.notice()`）: 問題が無ければ `[]`。あれば 1 行目が `keys.json について`、続けて `・<文>` を最初の 5 件まで、6 件以上なら `ほか <残りの数> 件`。`openHelp` は、空でなければ本文の前に置く（各行 `Pal.vOrangeText`・`Fonts.ui`、最後に空の行を 1 つ）。classic でない時は、その上に配置の 1 行（15.1）。高さは本文から測り、窓に入りきらなければ窓に入る高さにして縦に送る（15.12）。
- 読めて問題が無ければ、画面には何も出さない（標準エラーの `KEYMAP read=ok` だけ。6 節の 6）。

#### 3.5.7 マウス

マウスの ⌘ も表の項目にする（D14）。pointer.jump（既定 `cmd+click`）と pointer.zoom（既定 `cmd+wheel`）。依頼 H で、構成図の右クリックの pointer.panel（既定 `rightclick`。章 11 の 5k）を足した。scope は pointer で、マウスの所だけが見る（キーの探す道には入らない）。

- `KeyMap.pointer(_ a: KeyAction, _ e: NSEvent) -> Bool`: 押した修飾（⌘・⌃・⌥・⇧）が、a のキーのどれか 1 つの修飾を全部含めば true。押した修飾が多くても合う（前の `contains(.command)` と同じく、⇧ などが増えても合う）。例: pointer.jump が `cmd+opt+click` のとき、⌘ だけのクリックは false、⌥⌘ のクリックと ⇧⌥⌘ のクリックは true。
  - 右クリックのキー（`rightclick`）は、イベントが右ボタン（`.rightMouseDown`）か、⌃ 付きの左ボタン（macOS では ⌃クリックが右クリックの代わり）のときだけ合う。⌃ はポインタのキーに書けない（pointer-mods）ので、⌃クリックで押した ⌃ を外さなくても合うかどうかは変わらない。`click`・`wheel` は今と同じくイベントの種類を見ない（`flagsChanged` から指の形のカーソルを決める所がそのまま動く）。例: pointer.panel が `opt+rightclick` のとき、修飾なしの右ボタンは false、⌥・⌥⌘ の右ボタンは true、⌥ の左ボタンは false、⌃⌥ の左ボタンは true。
  - イベントの種類（`.type`）を見るのも `KeyMap.pointer` の中だけにする。ただし `.type` は試験の決まり（3.5.8 の `KEY_SOURCE_BANNED`）には足さない（`.type ==` は `App.swift` の `e.type == .keyDown` などでも使っている）。レビューで見る。
- `KeyMap.pointerFlags(_ a: KeyAction) -> NSEvent.ModifierFlags`: 最初のキーの修飾。シナリオの合成のクリック（`SpecApp.swift` の `click`）に使う。
- keys.json（3.5.6）: 操作ごとに形が決まっている（`KeyMap.pointerForm`: 既定のキーの形）。pointer.jump は `…+click`、pointer.zoom は `…+wheel`、pointer.panel は `…+rightclick` だけで、違う形とキーボードのキーは `bad-chord`。クリックとホイールで ⌘ を含まない形は `pointer-needs-cmd`（右クリックは、修飾が無くても選択を変えないので ⌘ が要らない）。マウスでは効かない修飾を含む形は `pointer-mods`: ⌃（macOS では ⌃クリックが右クリックの代わりになる）と、pointer.zoom の ⇧（マウスのホイールでは ⇧ で横の送りに変わり、拡大の量が 0 になる）。pointer.jump の ⇧・⌥ は使える。どれも使わず、既定のまま。キーボードの操作に `click`・`wheel` を書いた時も `bad-chord`。
  - こうしないと、たとえば pointer.zoom に `cmd+click` を書くと、ぶつかりで pointer.jump から ⌘クリックが外れる（conflict-default。09 の K-5 の K4b の赤）。
- 呼ぶ所（どれも `Keys.swift` の外では修飾を読まない。3.5.8）:

| 所 | 中身 |
|---|---|
| `SpecCanvas.scrollWheel` | `keymap.pointer(.pointerZoom, e)` で構成図の拡大・縮小。拡大と送りに分ける前に、`SpecCanvas.wheelWay`（純粋な関数。`phase`・`momentumPhase`・`dx`・`dy`・今の動きの行き先（縦・横・拡大）・このイベントで pointer.zoom の修飾が構成図で押されているか・横に送れるか（`maxOffsetX > 0`）から、このイベントの行き先（拡大・縦・横・何もしない）と新しい動きの行き先と、`zoomAcc` を消すか（動きの始まり）を返す。表は T18 の 16）で決める。トラックパッド・Magic Mouse の動き（phase か momentumPhase を持つイベント）は、量のある最初のイベントで、向きと一緒に「拡大か送りか」を決める（`abs(dx) > abs(dy)` なら横の送り、そうでなく pointer.zoom の修飾が押されていれば拡大、どちらでもなければ縦の送り）。`.began`・`.mayBegin` で量に関係なく決め直し（`scrollAxis` と `zoomAcc` を消す。どちらの道でも、`maxOffsetX` が 0 でも）、慣性の `.ended`・`.cancelled` で消す（慣性の `.began` では消さない）。消えるまでは、⌘ を押しても離しても変えない（修飾を読むのは決める時だけ）。拡大の動きは、途中で横や縦の量 0 のイベントが混じっても拡大のまま。拡大の動きの慣性は使わない（何もしない。指を離した後も拡大が続くと、止めた大きさを通り過ぎるため）。送りの動きの慣性は、⌘ を押していても、その動きの向きで送る。phase の無いイベント（マウスのホイール）は、今までどおりイベントごとに決める: pointer.zoom が合い `scrollingDeltaY` が 0 でないときに拡大（横だけの回し、マウスのホイールの ⇧ は、修飾が無いときと同じ送り）。拡大の量（`zoomWheel`）: 細かい量のイベント（`hasPreciseScrollingDeltas`）は `dy / 10` を `zoomAcc` にためて 1 段（10 %）ずつ。細かい量を持たないイベント（マウスのホイール）は `zoomAcc` を使わずに 1 目盛りを 1 段にし（`dy` の符号だけ）、`zoomAcc` を 0 にする（トラックパッドで拡大した後の端数が残ると、次のホイールの 1 目盛りが逆向きに飲まれるため）。K7 で決めた（依頼 F の K4c・K6・K7 で、⌘ のホイールとトラックパッドの行き先を変えた。10 の 2.10） |
| `VerifyBoard.swift` の `verifyMouseDown`（部品の詳細のダブルクリック） | 2 回目のクリックが `keymap.pointer(.pointerJump, e)` でないときだけ、当たり判定をし直さずに 1 回目の項目を開く（6.8 の 5。main の 96ccc7d の merge で入った） |
| `SpecCanvas.mouseDown`（構成図・部品の詳細でないページ） | `keymap.pointer(.pointerJump, e)` で、型の中のスキーマ名はその定義へ、ほかは `b` と同じ |
| `SpecCanvas.rightMouseDown`（依頼 H） | 構成図で `keymap.pointer(.pointerPanel, e)` なら、`clickItem = nil`・`relatedPress = nil`（ボタンを押した後の右クリックの次の左クリックを、ボタンの 2 回目にしない。章 11 の 5k.1）、フォーカスを構成図に移して（`makeFirstResponder(self)`・`focus = .code`）、`verifyPanelClick(e)`。ほかのページと、合わないときは `super.rightMouseDown`（今のまま） |
| `SpecCanvas.mouseDown` の構成図の ⌃クリック（依頼 H） | `focus = .code` の次、`zoomClick` と ⌘クリックより先に、構成図で `keymap.pointer(.pointerPanel, e)` なら `clickItem = nil`・`relatedPress = nil` と `verifyPanelClick(e)`。構成図の ⌃⌘クリックも右の欄へ行く（pointer.jump の `b` には進まない）。ほかのページの ⌃クリックは今のまま左クリック |
| `SpecCanvas`・`SpecInspector` の `linkCursor(_ held: Bool)`・`mouseMoved`・`flagsChanged` | 指の形のカーソルは `keymap.pointer(.pointerJump, e)` のとき |
| `SpecInspector.mouseDown` | `keymap.pointer(.pointerJump, e)` でスキーマ名の定義へ |
| `VerifyBoard.swift` の `verifyMouseDown` | `keymap.pointer(.pointerJump, e)` で `bindingJump`（構成図・部品の詳細の ⌘クリックが通るのはここ） |
| `Code.swift` の `mouseDown` | `keymap.pointer(.pointerJump, event)` で `bindingJump` |
| `SpecApp.swift` の合成のクリック | `modifierFlags: keymap.pointerFlags(.pointerJump)` |

- `SpecCanvas.scrollWheel` は、構成図でないページでは、残っている拡大の行き先（z）を縦（v）として `wheelWay` に渡す。拡大の動きの途中でページが変わった時（`⌘[` など）に、残りのイベントが拡大の道で何もせずに `zoomAcc` だけをためないため。K6 までの「ほかのページは縦に送る」と同じ動き（K7b で決めた）。
- `?` の一覧の 08 の括弧と 30 の最初のグループは `k(.pointerJump)`・`k(.pointerZoom)`（既定では `⌘クリック`・`⌘ホイール`）。21 の行は `k(.pointerPanel)`（既定では `右クリック`）で、括弧は `KeyText.ctrlClick()` に `も` と、`k(.boardDeselect)` に ` で戻る` を `。` でつないだもの（無い方は出さず、両方無ければ括弧は付かない。3.5.5）。
- キャンバスに `menu`・`menu(for:)` を付けない。付けると、⌃クリックと右クリックはメニューが先に取り、右の欄は替わらなくなる（章 11 の 5k.1）。

#### 3.5.8 コードの決まり

- キーを読むのは `Sources/Keys.swift` だけ（D2）。ほかのファイルでは `.keyCode`・`.characters`・`.charactersIgnoringModifiers`・`.modifierFlags`・`.specialKey`・`.contains(.command/.option/.control/.shift)`・`performKeyEquivalent`・`addLocalMonitorForEvents`・`addGlobalMonitorForEvents`・`interpretKeyEvents`・`override func keyUp`・`.cgEvent`・`CGEventSource`・`charactersByApplyingModifiers`・`.flags`・`CGEventFlags`・`tapCreate`・`keyboardEventKeycode`・`GetCurrentKeyModifiers`（`GetCurrentEventKeyModifiers` も）・`forKey: "modifierFlags"`（`forKeyPath:` も。値は `modifierFlags`・`keyCode`・`characters`・`charactersIgnoringModifiers`・`specialKey`。`:` と `"` の間の空白は、タブも含めて問わない。型は `forKey(Path)?:\s*"(modifierFlags|keyCode|characters(IgnoringModifiers)?|specialKey)"`）・`.buttonNumber`・`pressedMouseButtons`・`.isARepeat`（押し続けの繰り返しは `Keys.swift` だけが見る。15.1。I1c から）・`.keyState`（キーがまだ押されているかの読み。`KeyInput.keyState` は fileprivate で、シナリオは `KeyFake.takeKeyState()` を呼ぶ。15.5。点の後ろだけを見るので、`takeKeyState` と、チャットのシナリオの手順の名前 `"keyState"` には当たらない。I2e から）を使わない（NSEvent の後ろの CGEvent・その時の修飾の状態・修飾を当てた文字・CGEvent の修飾、イベントの見張り・CGEvent のキーの番号・Carbon の修飾の状態・名前で引く値も、キーや修飾を読む道になるため。マウスのボタンの番号と押されているボタンは、右クリックを `KeyMap.pointer` の外で読む道になるため（11 の 5k）。それぞれに自己確認の見本を置く）。`charactersByApplyingModifiers` は、Swift では `characters(byApplyingModifiers:)` と書くので `.characters` で捕まる（この形はセレクタの文字列などで名前を書いた時に捕まる）。自己確認は、Swift の書き方の見本が `.characters` の形だけで見つかることも見る。
- マウスのボタンの番号は `Keys.swift` の `KeyMap.button(_:)` で読み、keys.json の `mouseN` の N（`buttonNumber` + 1。ホイールボタンは 3）を返す（依頼 C のタブの列のホイールボタンが呼ぶ。依頼 I の I2 で、マウスのボタンの読み方を `Keys.swift` に寄せる入口）。
- 空でない `keyEquivalent:` はメニューの「コード閲覧を終了」の行だけ。`override func keyDown` は `SpecCanvas` の 1 つだけ。`SpecCanvas` に `override func keyDown` が無ければ違反（`SpecCanvas.swift:0: no override func keyDown`）。
- T18 がソース（`Sources/*.swift`）を読んで確かめる（`run-verify.py` の `key_source_rule`）。数えるのは行で、1 行に 2 つ当たっても 1 件。`//` で始まる行は見ない。
- マウスの ⌘ の 11 行（12 か所。main の 96ccc7d の merge で入った部品の詳細のダブルクリックの 1 行を含む）は、3.5.7 で表の項目（pointer.jump・pointer.zoom）にしたので、マウスの許す行は無い。許す行（`KEY_SOURCE_ALLOWED`）は、T18 の 14 のシナリオがホイールのイベントに修飾を付ける `KeysScenario.swift` の 2 行（ホイールのイベントを作る `turn` の引数の行と `cg.flags = flags`）だけで、違反は全部 0 件。`turn` は `scenarioWheel`（`KeysScenario.swift` の上の段の関数）の中にあり、`VSTRIP` の `S-wheelLine`（章 11 の 5j.11）のイベントも同じ関数で作る。T18 の 15 が、`key_source_rule` のすぐ後で、`KEY_SOURCE_ALLOWED` がこの 2 行（`KEY_SOURCE_ALLOWED_T18` に別に書いたもの）と、行ごとの数で同じことを確かめる（`key_source_allowed_check`。`Counter` で比べ、並びは問わない）。許す行の仕組み（中身で 1 回ずつで、同じ中身の行が 2 つあれば 2 つ目は違反。使われずに残った許す行も違反（`<ファイル>:0: allowed line not used: <行>`））は残し、自己確認の見本で試す。
- 決まりを試す自己確認（`key_source_self_check`）: メモリ上の見本で確かめる。禁止の正規表現のどれもが、自分の見本の 1 行だけに当たること（`.contains(.option)`・`addGlobalMonitorForEvents` など、ほかの書き方の見本は別に置き、それも 1 件ずつ見つかること）。禁止の形 1 つにつき 1 行が 1 件ずつ見つかること、1 行に 2 つあっても 1 件、`Keys.swift` の中と `//` の行は 0 件、許す行を別のファイルに置くと 1 件、同じファイルに 2 つ置くと 2 つ目の 1 件、SpecCanvas の 2 つ目の `keyDown` とほかのファイルの `keyDown` が 1 件ずつ、SpecCanvas に `keyDown` が無ければ `SpecCanvas.swift:0: no override func keyDown`、「コード閲覧を終了」でない `keyEquivalent:` が 1 件、使われない許す行が 1 件。T18 の 15 の比べ方も試す: 許す 2 行を逆の順にしても通り、1 行を 2 回にするとその行が 1 回多いと出る。通らなければ T18 は赤。

#### 3.5.9 試験

11.2 の T18（`python3 tools/run-verify.py ui T18`）。

## 4. 描画の語彙

### 4.1 色（`Base.swift` の `Pal` に足す）

モックは明るい見た目だけなので、暗い見た目の値をここで決める。コントラストは、文字とマークはページの地（`Pal.bg`: 暗 `1E1F24`、明 `FFFFFF`）に対する値（WCAG の式）。暗い値は明るい値と同じかそれ以上にしてある。

| 名前 | `dyn(暗, 明)` | 使う所 | コントラスト（明 / 暗） |
|---|---|---|---|
| `Pal.vBlue` | `dyn(0x7FC4E0, 0x1F5F7A)` | 検証済みの塗り、検証の段の文字、テスト範囲の注記 | 7.1 / 8.5 |
| `Pal.vOnBlue` | `dyn(0x15181C, 0xFFFFFF)` | 青い塗りの上の文字 | `vBlue` の上で 7.1 / 9.2 |
| `Pal.vTier` | `dyn(0x1F3540, 0xE4EEF2)` | 検証の段の地 | `vBlue` の文字が 6.0 / 6.6 |
| `Pal.vTierSoft` | `dyn(0x1B2A31, 0xEEF4F6)` | 専用のテストのない部品の段の地、選んだ行の箱 | `vBlue` の文字が 6.4 / 7.6 |
| `Pal.vOrange` | `dyn(0xF08A3C, 0xC2560B)` | オレンジの丸・塗り、マークの線 | 4.5 / 6.6 |
| `Pal.vOrangeText` | `dyn(0xF5A05A, 0xA8470A)` | オレンジの文字 | 5.9 / 7.9 |
| `Pal.vOrangeBg` | `dyn(0x3A2416, 0xFBE9DC)` | 検証なしの縞、注意の箱の地 | `vOrangeText` の文字が 5.0 / 7.0 |
| `Pal.vGrey` | `dyn(0x9AA3B0, 0x7E8590)` | 斜線の濃い方、未計測の枠 | 3.7 / 6.5 |
| `Pal.vHatch` | `dyn(0x2A2D35, 0xE3E6EA)` | 斜線の薄い方 | `vGrey` との比 3.0 / 5.4 |
| `Pal.vInk2` | `dyn(0xC2C7CF, 0x444B55)` | 2 番目の文字 | 8.8 / 9.7 |
| `Pal.vInk3` | `dyn(0x9AA3B0, 0x5C6370)` | 3 番目の文字（見出しの小さな字、列の名前） | 6.0 / 6.5 |
| `Pal.vFadeTop` | `dyn(0x24252B, 0xF1F2F4)` | 部品の詳細だけ（構成図では使わない） | — |
| `Pal.vFadeLine` | `dyn(0x50535D, 0xAEB4BD)` | 帯の破線、畳んだ行の枠、「影響がない部品」の破線の枠（章 04） | 2.1 / 2.15 |
| `vFaintAlpha()` | 暗い 0.30 / 明るい 0.40 | 選択に関係のない部品を描く層の透明度（章 11 の 5h.3） | — |
| `vFaintLineAlpha` | 0.18 | 薄い線の層の透明度（章 11 の 5h.2） | — |
| `vWeakLineAlpha` | 0.55 | 弱い線の層の透明度（章 11 の 5g.8・5h.2） | — |
| `Pal.vOKSoft` | `dyn(0x35596A, 0xB9D0DA)` | 章 04 の下の欄の帯の「呼び出し元のテストで検証」（文字を載せない） | — |
| `Pal.vBtnLine` | `dyn(0x50535D, 0xC3C8CF)` | 章 04 の副のボタンの枠、太枠でない部品の枠、無効なボタンの枠 | — |

今ある色をそのまま使う所:

| モックの色 | 使う色 | 理由 |
|---|---|---|
| `#15181C`（文字、箱の枠、タグの地、ボタンの地） | `Pal.fg`（暗 `DCDDE1`、明 `1F2328`） | アプリの文字の色。暗い地で出せる最大は白の 16.4 で、モックの 17.8 には届かない。明 15.8 / 暗 12.1 |
| `#FFFFFF`（箱の上段、タグの文字） | `Pal.bg` | 暗い見た目では入れ替わる |
| `#D5D9DF`・`#E1E4E8`（区切りの線） | `Pal.chromeLine` | 今の表の線。進み具合の空の部分、帯の未計測（章 04） |
| `#F6F7F9`（アプリ全体の帯の地） | `Pal.bgGen` | 同じ値 |
| `#ECEEF1` と `#444B55`（「テストなし」の札） | `Pal.chip` と `Pal.chipText` | 今の中立の札。`Pal.chip` は無効なボタンの塗りにも使う（文字は `Pal.vInk2`。章 04） |
| `#EEF4F6`（選んだ行の地）と行の枠 | 今の選択の帯（`Pal.sel` と左の `Pal.mMod` の線） | 部品の詳細の表は今の文書の表と同じ選び方にする |
| `#7A818C`（矢印） | 今の線の色（`Pal.comment` の透明度、強い線は `Pal.mMod`） | 線の色と太さは今のまま（線の形と描き方は章 11 の 5g.8） |

### 4.2 文字

今ある `SF`（`SpecModel.swift:157`）と `Fonts`（`Base.swift:116`）だけを使う。

| 使う所 | 文字 | 色 |
|---|---|---|
| ページの題（画面の名前、部品の名前） | `SF.title` | `Pal.fg` |
| 部品の詳細の見出しの説明（6.2）と、その下の `… 続きを表示` | `SF.body`（`mdAttr`）、続きは `SF.small` | `Pal.vInk2`、続きは `Pal.mMod` |
| 題の横の数（`部品 10（うち検証なし 1）`）、合計の行、説明の文 | `SF.body` | `Pal.vInk2`（合計の状態の名前は `Pal.fg`） |
| 記録の行、お知らせ | `SF.small` | `Pal.vInk2` |
| 列の名前、帯の題、テスト範囲の注記、右の欄の小さな見出し | `SF.smallBold` | `Pal.vInk3`（テスト範囲の注記は `Pal.vBlue` か `Pal.vOrangeText`） |
| 箱の題（人が書いた文があるとき） | `SF.bodyBold` | `Pal.fg` |
| 箱の題（識別子だけのとき） | `SF.monoBoldS` | `Pal.fg` |
| 箱の 2 行目（識別子） | `SF.monoSmall` | `Pal.vInk2` |
| 下段の名前（分岐テスト、検証なし） | `SF.smallBold` | `Pal.vBlue`、検証なしは `Pal.vOrangeText` |
| 下段の 2 行目 | `SF.small`（検証なしは `SF.smallBold`） | `Pal.vInk2`、検証なしは `Pal.vOrangeText` |
| タグ（変更・新規）、札 | `SF.chip` | タグは `Pal.bg`（地は `Pal.fg`） |
| 節の見出し | `SF.h2` | `Pal.fg` |
| 右の欄の題 | `SF.h2` | `Pal.fg` |
| 右の欄の小見出し | `SF.h4` | `Pal.fg` |
| 表の見出し | `SF.smallBold` | `Pal.comment`（今の表と同じ） |
| 条件・期待結果のキーと値 | `SF.monoSmall` | キー `Pal.decl`、` = ` `Pal.comment`、値 `Pal.fg` |
| 人が書いた文（notes・intent・meaning・除外の理由。`**` と `` ` `` の描き方は表の下） | `SF.body` | `Pal.fg` |
| 4 項目の下の 1 行 | `SF.smallBold` | 状態ごと（6.3） |
| ボタン | `SF.bodyBold`（キーの表示は `Fonts.uiMono`） | `Pal.bg`（地は `Pal.fg`） |

**人が書いた文の `**` と `` ` ``**（部品の詳細のページ）: 部品の説明（`label`）・`notes`・`intent`・`meaning`・除外の理由（`excluded.reason`）は、spec に書かれた文か、`{"md": …}` で texts.yaml から引いた文で、Markdown の `**…**` と `` `…` `` を含むことがある。部品の詳細のページ（左のページ、右の欄、`w` で開く全文）では、どこに出しても記号そのものは出さない。新しい描き方は足さず、spec の表示の関数（`SpecModel.swift` の `mdInline`・`mdAttr`・`oneLine`）を使う。ダンプ（10.3）は、描くのと同じ関数で作った文字を出す。説明の大きさと色は 6.2・6.1 で決める。

| 出す所 | 関数 |
|---|---|
| 見出しの説明（6.2 の 1）と、見出しの部分の `w` の全文（6.1） | `vPartDesc`（`mdAttr`） |
| 表の `notes`（6.3 の分岐の条件、6.4 のケースの意図）と、行の `w` の全文の `notes` | `mdAttr`（今のまま） |
| note だけの行の条件（6.3） | `vNoteCell`（`mdAttr`、600 文字まで） |
| 除外の理由: 6.3 の対象外の行、6.4 のレスポンスの一覧と「別のテストで検証」の列 3、6.6 の 7 の箱 | `vReasonText`（`mdAttr`） |
| 右の欄の `notes`（6.6 の 1） | `vPanelNote`（`mdAttr`、色 `Pal.vInk2`） |
| 6.8 の画面テストのケースの `説明`（ケースの `notes`） | `mdAttr`（色 `Pal.fg`）。`vPairs` の `rich` で渡す。無いときの `Pal.vInk3` の文（`uiNoDesc`・`uiDescFileBad`・`uiDescNoSummary`）は `mdAttr` を通さず、パスを書いたとおりに出す |
| 行の `w` の全文で、`cond` の後ろに続ける `meaning` | `mdInline`（`SF.small`・`Pal.vInk2`） |
| 表の `cond` の `meaning`（1 行、80 文字まで） | `oneLine`（今のまま） |
| spec の該当箇所（6.6 の 9）、仕様にない分岐・雑音・ミュータントの抜粋 | そのまま（記号も中身の一部。仕様にない分岐・雑音の表の 1 行の抜粋だけは前から `oneLine`） |

`*`（1 つ）・`_`・リンクは、spec の表示と同じく扱わない（書かれたまま出る）。閉じていない `**` と `` ` `` は、spec の表示と同じく、そこから後ろが太字・コードの字になる。構成図（章 11 の 5・5d）は今のまま。

### 4.3 `SPrim` に足すもの（`SpecModel.swift:345`）

```swift
enum K { case text, fill, stroke, chip, edge, rule, mark, pbox }   // mark と pbox が新しい
var sub: UInt8 = 0     // 種類ごとの下位の種類（下の表）
var v: CGFloat = 0     // pbox: 上段の高さ
var tag: Int32 = -1    // mark: VerifyPage.markRows の添字（どの行のマークか）。-1 = 行を指さない
```

| 種類 | `sub` | 意味 |
|---|---|---|
| `.mark` | `VMark.rawValue` | 状態のマーク（4.4）。`r` が大きさ、`radius` が角 |
| `.pbox` | `VBoxStyle.rawValue` | 部品の箱（4.5）。`r` が全体、`v` が上段の高さ、`dashed` は畳んだ行の破線 |
| `.chip` | 0 = 今のまま、1 = 塗りつぶしのタグ | 1 のとき地は `p.c` をそのまま塗り、文字は `p.a` の色のまま |
| `.edge` | 0 = 今のまま（右向きの矢）、2 = 折れ線（構成図の線） | 2 のとき、`pts` は置き方が返した点の全部（2 点以上。y に `top` を足した値）。`r` は点の全部を囲む矩形を上下左右に 6 広げたもの。`ea`・`eb` は両端の項目、`dashed` は推定の線。矢の頭は長さ 6、線の左右へ 3.5 ずつの三角で、今の右向きの頭と同じ形を、最後の線分の向き（右・下・左）に合わせる。描き方は章 11 の 5g.8。`sub` が 0 の描き方（spec の図の曲線）と `sinkEdges` は変えない。1（下向きの矢）は使わなくなる |

`SpecVisual` に足す入れ方（`SpecCanvas.swift:42-59` の並び）:

```swift
func addMark(_ m: VMark, _ r: NSRect, radius: CGFloat = 2, item: Int = -1, row: Int32 = -1)
func addPBox(_ r: NSRect, top: CGFloat, style: VBoxStyle, dashed: Bool = false, item: Int)
func addTag(_ s: String, x: CGFloat, y: CGFloat, item: Int = -1) -> CGFloat   // 幅を返す
```

### 4.4 状態のマーク

```swift
enum VMark: UInt8 { case solid, half, hatch, ring, hollow, alert, gap }
func drawVMark(_ m: VMark, in r: NSRect, radius: CGFloat)   // SpecCanvas・VerifyPanel・LegendView が同じ関数で描く
```

大きさは 3 つ。四角 = 10 × 10 pt・角 2、4 項目の帯 = 40 × 10 pt・角 3、凡例の見本 = 28 × 16 pt・角 4。並べるときの間は、四角は 3 pt（1 つ進むごとに 13 pt）、帯は 3 pt（43 pt）。

| `VMark` | 見た目 | 描き方 | 使う所 |
|---|---|---|---|
| `solid` | 塗りつぶし | 角丸の矩形を `Pal.vBlue` で塗る | 検証済み、4 項目の OK |
| `half` | 半分の塗りつぶし | 角丸で切り抜き、`Pal.bg` で塗り、左上の三角（左上・右上・左下の 3 点）を `Pal.vBlue` で塗る。切り抜きを外し、0.5 pt 内側の角丸を `Pal.vBlue` の 1 pt の線で描く（12 節の P1 の結果。枠を 1.5 pt にすると、塗っていない側が小さくなり、塗りつぶしと見分けにくい） | テストが効いていない |
| `hatch` | 斜線 | 角丸で切り抜き、`Pal.vHatch` で塗る。その上に `Pal.vGrey` の 2 pt の線を、左上から右下への向き（傾き 45 度）で、線と線の間が直角に測って 4 pt になるように引く（x 方向には 5.657 pt ごと。始点は `(r.minX + k, r.minY)`、終点は `(r.minX + k + r.height, r.maxY)`、`k = -r.height, -r.height + 5.657, …` を `k < r.width` の間） | 検証対象外、4 項目の対象外 |
| `ring` | 丸 | 1 pt 内側の楕円を `Pal.bg` で塗り、`Pal.vOrange` の 2 pt の線で描く | 仕様にない分岐 |
| `hollow` | 枠だけ | 0.75 pt 内側の角丸を `Pal.vGrey` の 1.5 pt の線で描く。塗らない | 未計測、4 項目の未計測 |
| `alert` | オレンジの塗りつぶし | 角丸の矩形を `Pal.vOrange` で塗る | テストなし・失敗 |
| `gap` | オレンジの枠 | 角丸を `Pal.bg` で塗り、1 pt 内側の角丸を `Pal.vOrange` の 2 pt の線で描く | 4 項目の「欠けている」 |

対応:

- `VState` → `VMark`: `verified` → `solid`、`ineffective` → `half`、`excluded` → `hatch`、`unspecified` → `ring`、`unmeasured` → `hollow`、`broken` → `alert`。
- `VCheck` → `VMark`（`vCheckMark(_ c: VCheck, rowExcluded: Bool)`）: `ok` → `solid`、`ng` → `gap`、`unknown` → `hollow`、`na` → `rowExcluded ? hatch : hollow`。`rowExcluded` は行の `state == .excluded`（note だけの行、除外の行、検証対象外のプラットフォームだけを指す行）。検証対象外でない行に `na` は来ない（章 02 の 6.2。検出が `not_applicable`（適用できるミューテーションがない）の項目は `unknown` になり、設計の決定 I5 のとおり未計測として枠だけで描く）。
- 画面テストのケースと API のレスポンスも `VRow.state` をそのまま使う（画面テスト: 成功 = `verified`、失敗 = `broken`、未実行 = `unmeasured`。レスポンス: 対応する分岐あり = `verified`、除外 = `excluded`、対応する分岐がない = `broken`、判定できない = `unmeasured`。この割り当ては章 02 が行う）。

### 4.5 部品の箱（上下 2 段）

```swift
enum VBoxStyle: UInt8 { case tests, soft, none, plain }
// tests: 下段に四角（地 vTier）／ soft: 専用のテストのない部品（地 vTierSoft）／ none: 検証なし（縞とオレンジの破線）／ plain: 1 段だけ（畳んだ行とその中身）
```

描くのは 1 つの関数で、`SpecCanvas`（`.pbox`）と凡例が同じものを呼ぶ。

```swift
func drawVBox(_ r: NSRect, top s: CGFloat, style: VBoxStyle, dashed: Bool, mocked: Bool)
```

`.pbox` の描き方（`r` = 全体、`s = p.v` = 上段の高さ、角 10）:

1. 薄く描くかは描く側が決め、箱ごと層に入れる（章 11 の 5h.3。`drawVBox` に `faded` は無い）。`mocked` = `verify.mocked.contains(p.item)`。凡例の見本は false。
2. 線の色 `L` = `Pal.fg`（構成図は種類の色の 45 %）。上段の地 `T` = `Pal.bg`（種類の色のある箱は `tint.fill`）。下段の地 `B` = `tests` は `Pal.vTier`、`soft` は `Pal.vTierSoft`。
3. 全体の角丸（0.75 pt 内側、角 10）で切り抜き、上の `s` pt を `T`、残りを `B` で塗る。`none` の下段は、`Pal.bg` で塗った上に `Pal.vOrangeBg` の 6 pt の帯を、右上から左下への向き（傾き 45 度）で、直角に測って 12 pt ごとに引く（`none` の下段も、選択に関係がなければ箱ごと薄く描く。章 11 の 5h.3）。切り抜きを外す。
4. 段の境の線: `y = r.minY + s` に 1 pt。色は `L`、`none` は `Pal.vOrange` の破線 `[4, 3]`。
5. 枠: `tests`・`soft` は全体の角丸を `L` の 1.5 pt で描く。`mocked` のときは破線 `[4, 3]`。`none` は上段の 3 辺（左下 → 左上の角 → 右上の角 → 右下）を `L` の 1.5 pt の実線、下段の 3 辺（境の右端 → 右下の角 → 左下の角 → 境の左端）を `Pal.vOrange` の 1.5 pt の破線 `[4, 3]` で描く。
6. `plain`: `s = r.height`。全体を `Pal.bg` で塗り、`Pal.vFadeLine` の 1 pt で描く。`p.dashed` のときは破線 `[4, 3]`。

箱の中の文字・四角・タグは別の `SPrim` で、箱の後に入れる。どれも箱の `item` を持つ。ラベルは行き先の部品の `item` を持つ。

### 4.6 タグ・帯・線

- **タグ**（変更・新規・今回の変更あり）: 高さ 16 pt（`chipH`）、左右の余白 5 pt、角 4。`.chip` の `sub = 1`、`c = Pal.fg`、文字は `attr(文言, Pal.bg, SF.chip)`。
- **テスト範囲の注記**: 枠は描かない（章 11 の 5g）。範囲は、選択に関係のない部品を薄く描くこと（章 11 の 5h）と、範囲の中の箱どうしを結ぶ強い線で示す。注記の文は 5.6、場所は 4.7。
- **アプリ全体の帯**: `.fill`（`Pal.bgGen`、角 14）＋ `.stroke`（`Pal.vFadeLine`、1 pt、破線 `[4, 3]`、角 14）＋ `.text`（題）。帯の 3 つは箱と線より前に `prims` に入れる（5.5 の 7。後に入れると不透明な塗りが沈めた線を隠す）。
- **線（矢印）**: 置き方（章 11 の 5g）が返した点の並びを結ぶ、縦と横だけの折れ線（`.edge` の `sub = 2`。4.3）。描き方（角の丸 5、矢の頭、推定の線の破線 `[4, 3]`、薄い線・弱い線・強い線の順に、重なる線を 1 本に見せる描き方、画素への合わせ方）は章 11 の 5g.8。強さは、描くときに次の式で決める:
  - `strong = vp.scopeOn && v.lit.contains(p.ea) && v.lit.contains(p.eb)`（部品を選んでいて、両端がテスト範囲 `S` の中にある線）。`scopeOn` は 5.6 の 1 と 4 で決める。画面から ViewModel への線も同じ式（画面の箱を選んでいて、メソッドが範囲の中なら強い）。
  - 段は `vp.lineTier(v, a, b)`（章 11 の 5h.2）: 上の式で強い線、そうでなければ、選択が部品でないとき（`scopeOn == false`）・両端が関係のある部品（`near`）・選んだ部品に触れる線は弱い線、ほかは薄い線。強い線は `Pal.mMod` の 1.8 pt、弱い線は `Pal.comment` の 1 pt を層 0.55、薄い線は同じ色・太さを層 0.18 で描く。

### 4.7 `SpecCanvas.draw`（`SpecCanvas.swift:461`）の順

1. 地を `Pal.bg` で塗る（今のまま）。
2. `ctx.translateBy(x: -v.offsetX, y: -v.offsetY)`。`vis = dirty.offsetBy(dx: v.offsetX, dy: v.offsetY)`。
3. 箱でない項目を選んでいれば、今の選択の帯（今のまま）。
4. 欠番（テスト範囲の枠は描かない。章 11 の 5g）。
5. `prims` を順に描く（今のまま）。ただし薄くする条件（`:479`）は `v.verify == nil` のときだけ。構成図では、章 11 の 5h.3 の部品は箱・文字・四角・タグ・印・ラベルをまとめて薄く描く（回の最後に、下地 → 層 1 つ）。構成図の折れ線（`.edge` の `sub == 2`）は、1 本ずつ描かない。`sub == 2` の `.edge` のうち `prims` の中で最初に出てくる 1 つの所で、矩形が見えている範囲に重なる折れ線の全部を、3 回に分けて描く（1 回目は薄い線の全部、2 回目は弱い線の全部、3 回目は強い線の全部。章 11 の 5g.8・5h.2）。その 1 つ自身の矩形が見えている範囲に重なるかどうかは問わない。全体が見えている範囲の外にある折れ線は、パスに入れなくてよい。残りの折れ線は、それ自身では何も描かない。`sinkEdges` が線を箱の前へ移しているので、線は箱の下、帯の地の上になる。段は、このとき 4.6 の `lineTier` で決める。
6. 欠番（注記は 9 の後に描く）。
7. 選んだ箱の輪郭。`v.verify?.kind` が `.board` のときは、`rect.insetBy(dx: -4, dy: -4)`、角 13、`Pal.fg` の 2.5 pt（ページにフォーカスがないときは透明度 0.55）。それ以外は今のまま。構成図では、輪郭を描いた後に、**選んだ箱のタグ（`変更`・`新規`）をもう 1 度描く**。タグは箱の上の辺をまたぐ（5.4）ので、輪郭（箱の上端の 4 pt 上を通る 2.5 pt の線）がタグの文字の上を横切る。タグを後から描けば、線はタグの下になり、文字が欠けない。
8. `ctx.restoreGState()`。
9. **足す**: 構成図で `v.offsetY > verify.colHeadY` のとき、上端に高さ `colHeadH + 8` の帯を `Pal.bg` で塗り、列の名前を `x = colX[i] - v.offsetX`、`y = 4` に描き、帯の下端に `Pal.chromeLine` の 0.5 pt の線を引く（列の名前が送っても見える）。
   **足す（テスト範囲の注記）**: 構成図で `v.verify?.caption` があれば、拡大・縮小のボタンと同じ行（章 11 の 5a のボタン。`Sources/VerifyZoom.swift` の `zoomButtons()` と同じ `y`、高さ 18）の左、`x = 16` に 1 行で描く。ページを縦・横に送っても、ウィンドウの同じ場所に残る。図の縮尺が何 % でも、注記は 100 % の大きさで描く（拡大・縮小のボタンと同じ）。幅は、拡大・縮小のボタンの地の左端の 12 pt 手前まで。入らなければ末尾を `…` で切る。
   - 注記の後ろに `Pal.bg` の地を敷く。大きさは注記の幅 + 左右 6、角 4。線も影も付けない。テスト範囲を示している間（`caption` がある間）だけ描く。注記のまわりに、ほかのものは描かない。
   - 拡大・縮小のボタンを描かないとき（行がウィンドウの下に出るとき。`zoomButtons()` が空を返すとき）は、注記も描かない。
   - 描く順は、列の名前の地（9）、注記の地と注記、拡大・縮小のボタンの順。
   - 注記はクリックを受けない（下の箱が選ばれる）。
   - 切れた注記の全文を読む別の場所は、この変更では作らない。選んだ箱が注記の下に隠れていても、箱を出すために送ることはしない。
10. 縦の位置の棒（今のまま）。**足す**: `maxOffsetX > 0` のとき、下端に同じ色・同じ太さ（3.5 pt）の横の棒。縦の棒（`SpecCanvas.swift:492-498`）を横にした式: `len = max(24, bounds.width * bounds.width / v.width)`、`x = (bounds.width - len) * (v.offsetX / max(1, maxOffsetX))`、`NSRect(x: x + 2, y: bounds.height - 6, width: len - 4, height: 3.5)`、角 1.75、色 `Pal.comment` の透明度 0.35。

### 4.8 列の名前

```swift
let colTitles = ["画面", "ViewModel", "UseCase・ヘルパークラス", "Repository", "API（OpenAPI）"]
```

`SF.smallBold`・`Pal.vInk3`、幅は `colW`、2 行まで折り返す（それでも入らなければ末尾を切る）。`colHeadH` は 5 つのうち最も高いもの。部品が 1 つも無い列も名前は出す。

## 5. 構成図

### 5.1 ページの構成

`buildBoardVisual(_ vs: VScreen) -> SpecVisual` は、`SpecVisual(rel: vs.specRel, isComponent: false)` に `verify = VerifyPage(.board)`、`blocks = [(.board, -1)]`、`crumbLead = [vs.title, "構成図"]` を入れ、部品ごとに項目を 1 つ作る。

| `SItem` の項目 | 部品（`kind = "part"`） | 「契約のないメソッド」の行（`kind = "vgroup"`） |
|---|---|---|
| `line` | `part.places.first?.line ?? 1` | 中の最初の部品の `places.first?.line ?? 1` |
| `title` | `part.name` | `契約のないメソッド` |
| `section` | 列の名前（`colTitles[part.column]`、帯は `アプリ全体`） | `ViewModel` |
| `detail` | 1 行目 `label`（あれば）、続けて 5.9 の「検証結果」の文と「テスト範囲」の 3 行（`w` と `/` が使う） | `groupClosed` の文と、中の部品の `name` と `分岐なし`・`未計測` を 1 行ずつ |
| `target` | `part.fallback` | nil |
| `enter` | nil（Enter は 6.7 の `verifyActivate` が扱う） | nil |
| `boxed` | `true` | `true` |
| `col` | `part.column` | 1 |
| `next`・`prev` | `vs.edges` から | 空 |
| `toggles` | -1 | `verify.restGroup = v.group(folded: true)` |
| `w` の題（`peekKind`、2.3） | `部品` | `契約のないメソッド` |

「契約のないメソッド」の項目は、そのようなメソッドが 1 つ以上あるときだけ作る（5.4）。中の部品は、それぞれ部品の項目（左の列）を持つ。

ページは上から、見出しの部分（5.2）、列の名前、箱と線（5.4・5.5）、アプリ全体の帯、下の余白 28 pt。すべて `layoutBoard(width:y:)`（`Sources/VerifyBoard.swift` の `extension SpecVisual`）が `prims` に入れる。

### 5.2 見出しの部分

`x = 16`、`hw = max(360, width - 32)`、`y = 20` から。

1. **題**: `vs.title`（`SF.title`）。その右 12 pt に `部品 10（うち検証なし 1）`（`SF.body`・`Pal.vInk2`、題の下端から 4 pt 上にそろえる）。部品の数は `vs.parts.count`（畳んだ行の中のメソッドも 1 つずつ数える）。検証なしは `vs.noneCount` で、0 なら `（うち検証なし 0）` を出さない。題・数・ボタンが 1 行に入らないときは、数を次の行（`x`、題の下 2 pt）に送る。
2. **ボタン「変更箇所のみ表示」**: 右端にそろえる。高さ 26 pt、左右の余白 12 pt、角 6。文言の後ろ 6 pt にキー `f`（`Fonts.uiMono`）。`verify.toggleRect` に矩形を入れる。

   | 状態 | 地 | 枠（1.5 pt） | 文言 | キー |
   |---|---|---|---|---|
   | 切 | `Pal.bg` | `Pal.fg` | `Pal.fg` | `Pal.lineNo` |
   | 入 | `Pal.fg` | `Pal.fg` | `Pal.bg` | `Pal.bg`（透明度 0.7） |
   | 押せない（切で、タグのある部品がない） | `Pal.bg` | `Pal.vFadeLine` | `Pal.vInk3` | `Pal.vFadeLine` |
   | `f` が入で、出している部品にタグが無い時（例: 「関連する部品のみ表示」の時。`f` を入れたまま作り直した後のモデルにタグが無い時も。章 11 の 5i の E12） | `Pal.fg` | `Pal.fg` | `Pal.bg` | `Pal.bg`（透明度 0.7） |

   入の間は、タグのある部品が無くても入の色のまま（入っていることが見え、押せば切れるため）。押せない見た目にするのは、切でタグのある部品が無い時だけ。

   **ボタン「関連する部品のみ表示」**（章 11 の 5i.4）: 「変更箇所のみ表示」の左 8 pt に置く。形（高さ 26 pt、左右の余白 12 pt、角 6、枠 1.5 pt、文言の後ろ 6 pt にキー `i`）と色は「変更箇所のみ表示」の、タグがある時と同じ（切: 地 `Pal.bg`、枠と文言 `Pal.fg`、キー `Pal.lineNo`。入: 地 `Pal.fg`、文言 `Pal.bg`、キー `Pal.bg`（透明度 0.7））。押せない見た目は作らない（押せるかは選択で変わり、選択では置き直さないため）。キーが無い時（keys.json で外した時）は、キーを描かず幅も取らない。`verify.relatedRect` に矩形を入れる。題の幅は `hw - 2 つ目のボタンの幅 - 8 - 1 つ目のボタンの幅 - 12`。ただし 40 pt より狭くしない。40 pt に満たない時は、題を 40 pt の 1 行にして末尾を … で切る（章 11 の 5i.4）。数を次の行に送る条件にも、2 つ目のボタンの幅と間の 8 pt を入れる。

3. `y += max(題の高さ, 26) + 8`。数を次の行に送ったときは、さらに `数の行の高さ + 2` を足す。
4. **合計の行**: `分岐・ケース・レスポンス 33 件:`（`SF.body`・`Pal.vInk2`）に続けて、6 つの状態を固定の順（検証済み、テストが効いていない、テストなし・失敗、未計測、検証対象外、仕様にない分岐）で並べる。1 つは「マーク（10 × 10）＋ 6 pt ＋ `検証済み 28`」で、次との間は 18 pt。数が 0 の状態も出す（文字は `Pal.vInk3`）。`hw` に入らなければ折り返す（行の高さ 20 pt）。数は `vs.counts()`（1.2。`rows` の `state` を数え、`unspecified` の件数を「仕様にない分岐」に足したもの。`alsos` は数えず、`elsewhere` の行は `rows` に無いので入らない）。合計は `total`。
5. **説明の文**（`SF.body`・`Pal.vInk2`、`hw` で折り返す）: `各部品は、上段が実装、下段がその実装の検証（テスト）。下段の小さな四角は、分岐 1 件ごとの検証状態を表す（青は、仕様・テスト・検出・最新の 4 項目が揃った「検証済み」）。` に続けて、プラットフォームの文（`テストは iOS・Android・Web の 3 プラットフォームで実行する。` ／ 2 つなら `テストは iOS・Android の 2 プラットフォームで実行する。` ／ 1 つなら `テストは Web で実行する。`）。
6. `vs.changeLabel` があれば `変更: <changeLabel>`（`SF.small`・`Pal.vInk2`）。続けて**記録の行**（8.2）と**お知らせ**（8.3）。それぞれの間は 4 pt。
7. `y += 16` が列の名前の上端（`colHeadY`）。箱の上端は `top = colHeadY + colHeadH + 20`。

モックの「表示の粒度」の並びは出さない（今いる所はパンくずが示す）。

### 5.3 列の幅と横の送り

```
W     = floor(width)
R     = API の箱からアプリ全体の帯の箱への線があれば 2、無ければ 0
G     = min(44, max(24, floor((W - 552 - R) / 4)))
We    = max(W, 552 + 4 * G + R)
colW  = max(104, min(220, floor((We - 32 - 4 * G - R) / 5)))
gap   = min(52, max(G, floor((We - 32 - 5 * colW - R) / 4)))
盤の幅 = 32 + 5 * colW + 4 * gap + R
colX[i] = 16 + i * (colW + gap)        // i = 0…4
```

- `width` 1100 で `colW` 178・`gap` 44、1342 以上で 220・52（列の幅の上限は 220。余った幅は右に残る）。既定のウィンドウ（ページの幅 約 952、右の欄 300）では `width` は約 652 で、`colW` は 104、`gap` は 24（帯への線が無い画面は 25）。盤の幅は 650（同 652）で、`width` に収まる。
- `width < 650`（帯への線が無い画面は 648）では盤の幅がページより広い。このときだけ横に送れる。
  - `SpecCanvas.maxOffsetX = max(0, v.width - bounds.width)`、`setOffsetX(_:)` は `0…maxOffsetX` に収めて `needsDisplay`。
  - `scrollWheel`: `dx`・`dy` を今と同じ換算で取る。行き先は `SpecCanvas.wheelWay`（純粋な関数。`phase`・`momentumPhase`・`dx`・`dy`・今の動きの行き先（縦・横・拡大）・このイベントで pointer.zoom の修飾が構成図で押されているか・横に送れるか（`maxOffsetX > 0`）から、このイベントの行き先（拡大・縦・横・何もしない）と新しい動きの行き先と、`zoomAcc` を消すか（動きの始まり）を返す。表は T18 の 16）が決める。トラックパッドの動き（`e.phase` か `e.momentumPhase` を持つイベント）は、**動きの始まりで向き（と拡大か送りか。3.5.7）を決め、その動きの終わり（慣性があれば `momentumPhase` の `.ended`・`.cancelled`、無ければ次の動きの始まり）まで同じ向きだけ送る**（`.began` のイベントは `dx`・`dy` が 0 のことが多いので、向きは、その動きの中で最初に `dx` か `dy` が 0 でないイベントで決め、`abs(dx) > abs(dy)` なら横。`.began`・`.mayBegin` で量に関係なく決め直す）（縦に送っている途中の、指の少しの横の動きで構成図が横に動かないようにする。12 節の P3）。向きは拡大と送りに分ける前に、拡大かどうかと一緒に決める: ⌘ を押したまま縦に始めた動きは、途中で縦の量が 0 のイベントが混じっても、⌘ を離しても拡大のまま（その慣性は何もしない）。横に始めた動きは ⌘ でも横に送り、送りの動きは途中や慣性で ⌘ を押しても送りのまま（3.5.7）。`phase` を持たないマウスのホイールは、イベントごとに `abs(dx) > abs(dy)` なら横、そうでなければ縦。`maxOffsetX == 0` のときは、拡大のほかは縦だけ（向きの決め直しと消しは同じく行う）。
  - 部品を選んだとき（`SpecHost.select` の `reveal`）: 縦の処理の後、`r.minX < v.offsetX + 8 || r.maxX > v.offsetX + 幅 - 8` なら `setOffsetX(r.minX - 16)`。
  - `H`・`L`（`verifyScrollX(toEnd:)`。3.2）: 構成図なら左端・右端へ送って true（送る幅が無くても true）。構成図でなければ false（呼んだ側が警告音）。`.review`（章 04）でも false。
- `verifyScrollX`・`verifyToggleChangedOnly`・`verifyNextChange`（5.8）、`verifyJump`・`verifyTestJump`・`verifyHint`（6.7）での「検証ページ」は `code.current?.visual?.verify != nil`（構成図・部品の詳細）だけを指す。`isVerify`（2.1）は `.review` でも真だが、これらの関数はそれを使わない。`.review` では `verifyJump`・`verifyNextChange`・`verifyScrollX`・`verifyToggleChangedOnly` は false、`verifyHint` は nil、`verifyTestJump` は警告音だけ（ヒントは入れない）。
- 見出しの部分も同じ座標で送られる。

### 5.4 箱の中身と大きさ

箱の幅は `colW`、中の幅は `iw = colW - 20`。大きさは 2 通り（通常・密）。どちらにするかは置き方が決める（章 11 の 5g.6 の P0: いちばん箱の多い列の箱の数が 8 を超えるとき、または通常の高さで置いた閉じた図の下端が 1800 pt を超えるとき、ページ全体を「密」にする。「契約のないメソッド」は閉じた 1 つとして数える。帯は数えない）。そのため `layoutBoard` は、どの箱も通常と密の両方の高さを測って置き方に渡す。高さは 0.5 の倍数に切り上げ、切り上げた分は下段の高さに足す。高さを測る `plan` と `boxTitle` は、密かどうかを引数で受け取る（`vp.dense` を読まない。章 11 の 5g.10）。高さで密になる画面では、ウィンドウの幅で密かどうかが変わることがある。

| | 通常 | 密 |
|---|---|---|
| 上段 | 題 ＋ 2 行目（1 行）。高さ `max(56, 7 + 題の高さ + (2 行目があれば 2 + 14) + 7)` | 題だけ、2 行まで。高さ 44（12 節の P2 の結果。1 行・高さ 30 では、共有の fixture の `home` で題を切った箱が 10 % を超えた） |
| 下段（四角） | 名前の行（1 行 16、入らなければ 2 行 30）＋ 5 ＋ 四角。高さ `max(50, 6 + 名前の行の高さ + 5 + 段数 * 13 - 3 + 8)` | 四角だけ。高さ `max(26, 8 + 段数 * 13 - 3 + 8)` |
| 下段（文だけ） | 名前の行（1 行 16、入らなければ 2 行 30）＋ 2 ＋ 2 行目（2 行まで）。高さ `max(50, 6 + 名前の行の高さ + 2 + 2 行目の高さ + 8)` | 1 行。高さ 26 |
| 箱の間（同じ列の上下。いちばん狭いとき） | 14 | 14 |
| 畳んだ行の高さ / その中身 1 つの高さ・間 | 34 / 26・6 | 26 / 26・6 |

**上段**

- 題（`label` があるとき。密では使わない）: `vHeadline(label)` を `SF.bodyBold` で **1 行**。`vHeadline` は `oneLine(label, max: 60)` の、最初の `。`（全角の句点）より前の部分（句点が無い、または句点の前が空なら全体）。人が書いた文の先頭の 1 文を切り出すだけで、文は作らない（例: `登録の送信。RegisterUseCase を呼ぶ。` → `登録の送信`）。幅に入らなければ末尾を `…` で切る（`sPara(1.5, mode: .byTruncatingTail)`）。
- 題（`label` が無いとき、と密のとき）: `breakable(name)` を `SF.monoBoldS` で、`sTightPara`、通常も密も 2 行まで（3 行目からは切り、2 行目の末尾を `…`。密の上段の高さは、題が 1 行でも 44 のまま。箱の高さがそろい、縦に同じ間隔で読める）。API は `name` の先頭のメソッド（`POST`）を今の図と同じ `chipColor` の色にする。
- 題の高さ: `label` があるときは `linesH(題, 1)`、無いときは `min(textSize(題, 幅).height, linesH(題, 2))`（`SpecCanvas.swift:10・32`）。`SF.bodyBold` の 1 行は約 16 pt、`SF.monoBoldS` の 2 行は約 30 pt なので、通常の上段は式の上でも常に 56 になる（箱の高さは文の長さに依らない）。
- 2 行目: `label` があるときだけ `breakable(name)` を `SF.monoSmall`・`Pal.vInk2`・`sTightPara` で 1 行（末尾を `…` で切る）。画面の部品で `missing` のときは `name` の後ろに `（ファイルがありません）`。`label` が無い画面の部品（`metadata.displayName` が無い）で `missing` のときは、2 行目を `（ファイルがありません）` だけで出す（2 行目が無いと、レイアウトのファイルが無いことが箱に出ない）。
- タグ: `part.tag` があれば、箱の上の辺をまたぐ位置に置く（右端 `r.maxX - 8`、縦の中心が `r.minY`。下地は今と同じ塗り）。題の幅はタグがあっても `iw` のまま（箱の中の右上に置くと、既定のウィンドウの幅（`iw` 84）では題が 3 文字ほどしか出ない）。`.changed` は `変更`、`.new` は `新規`。箱の間 14 の中に収まる（タグは上へ 8）。
- 題を切った箱（`label` の 1 行に入らなかった、識別子が決めた行数に入らなかった）の数を `verify.truncated` に数える（10.3）。2 行目を切った箱は数えない。

**下段**

| `part.verify` | 箱の種類 | 名前の行 | 続き | 密のときの 1 行 |
|---|---|---|---|---|
| `.tests(.branch)` | `tests` | `分岐テスト` | 四角 | 四角 |
| `.tests(.unit)` | `tests` | `単体テスト` | 四角 | 四角 |
| `.tests(.screen)` | `tests` | `画面テスト` | 四角 | 四角 |
| `.tests(.response)` | `tests` | `レスポンスのカバレッジ` | 四角 | 四角 |
| `.tests(.appUnit)` | `tests` | `共通処理テスト` | 四角 | 四角 |
| `.tests(…)` で `rows` も `unspecified` も空 | `tests` | 上と同じ | `ケースなし` | `<名前>: ケースなし` |
| `.byCallers(c)`、`c` が 1 つ以上 | `soft` | `呼び出し元のテストで検証` | `<c[0] の name> のテスト範囲内`（2 つ以上なら `<c[0] の name> ほか n 件のテスト範囲内`） | `呼び出し元のテストで検証` |
| `.byCallers(c)`、`c` が空 | `soft` | `呼び出し元のテストで検証` | `記録のテスト範囲内（呼び出し元は不明）` | `呼び出し元のテストで検証` |
| `.none` | `none` | `検証なし` | `仕様にない分岐: <プラットフォームごとの数>`（`unspecified` が 0 件なら `専用のテストがない`） | `検証なし（仕様にない分岐: <プラットフォームごとの数>）`、0 件なら `検証なし`。1 行に入らなければ末尾を `…` で切る |
| `.noBranch` | `soft` | `分岐なし` | `専用のテストはない` | `分岐なし` |
| `.unmeasured` | `soft` | `未計測` | `記録がない` | `未計測` |

**プラットフォームごとの数**（設計の決定 Q16）: 章 02 の `unspecifiedCounts`（1.2 の写し）を `<名前> <数>` にして `・` でつないだもの（例 `iOS 2・Android 2・Web 2`、Web だけなら `Web 2`）。0 件のプラットフォームは出さない。仕様にない分岐は、プラットフォームごとの記録の 1 件を 1 つと数える（同じ分岐でも 3 つのプラットフォームで実行されていなければ 3 つ）。

**下段の文の折り返し**（T17 の静止画で直した）: 名前の行（`呼び出し元のテストで検証`・`レスポンスのカバレッジ` など）は、幅に入らなければ 2 行まで折り返す（それでも入らなければ 2 行目の末尾を切る）。続き（2 行目）も 2 行まで折り返す。どちらも、切る形の段落（`.byTruncatingTail` だけ）にしない: AppKit は切る形の段落を 1 行で組むので、2 行分の高さを取っても 1 行しか出ない。折り返す段落にして、最後の行だけ切る（`truncatesLastVisibleLine`）。既定のウィンドウ（`colW` 104）で、検証の種類と「仕様にない分岐」の数が読めることが要る。列の名前（4.8）も同じ（2 行まで折り返す）。

四角と丸を描くのは箱の種類が `tests` の部品だけ（`soft`・`none` の部品は文だけで、四角も丸も描かない）。四角は `rows` の 1 件に 1 つ（`VRow.state` のマーク。`elsewhere` の行は `rows` に無いので描かない。設計の決定 Q17）、続けて `unspecified` の 1 件に 1 つ（`ring`）。`rows` が空で `unspecified` がある `tests` の箱は、名前の行の下に丸だけを並べる。1 段に入る数は `floor((iw + 3) / 13)`。400 個を超える部品は 399 個まで描き、その次に `+n`（`SF.small`・`Pal.vInk2`）を書く。四角の `SPrim.tag` は `verify.markRows` の添字（`unspecified` の行のキーは `"unspec:" + id`）。

**「契約のないメソッド」の行**: `kind == .method` で `verify` が `.noBranch` か `.unmeasured` の部品をまとめる。1 つ以上あれば、ViewModel の列の最後に `plain`・破線の箱を 1 つ置く。文言は `▸ 契約のないメソッド 23 件（分岐なし 20・未計測 3）`（開いているときは `▾`）、`SF.small`・`Pal.vInk2`。開くと、その下に中身を `plain`・実線の箱で並べる（左に `name`（`SF.monoSmall`）、右端に `分岐なし` か `未計測`（`SF.small`・`Pal.vInk3`））。はじめは閉じている。開いても、破線の箱は同じ場所に同じ大きさで残る（文言の `▸` が `▾` になるだけ）。中身は箱の下 6 pt から、高さ 26、間 6。

### 5.5 置き方と線

`layoutBoard` の手順。位置を決めるのは `placeBoard`（`Sources/BoardPlacement.swift`。規則は章 11 の 5g、正は `tools/board-layout/layout_ref.py`）で、`layoutBoard` は大きさを測って渡し、返った位置で描く。`layoutBoard` の中で位置を決め直さない。

1. 5.2 の見出しの部分を置く（`prims` に入れる）。5.3 で列を決める。列の名前を `colHeadY` に置く。
2. `vs.parts` の 1 つごとに、5.4 の高さを通常・密の両方で測る（0.5 の倍数に切り上げ、切り上げた分は下段の高さに足す）。帯へ入る線の `label` の幅は、`SF.body` で測った幅を整数に切り上げて 2 を足した値。帯の題の幅は、`SF.smallBold` で測った幅を整数に切り上げた値（何も足さない）。測った値は、ページ（`VerifyPage`）が `colW` ごとに覚える。縮尺・選択・開閉・「変更箇所のみ表示」では測り直さない。
3. 入力を作る（章 11 の 5g.6）。部品の id は、モデルの id（`VPart.id`）をそのまま使う。「契約のないメソッド」の行と中身の大きさ、帯の題の幅は、その行や帯が無い構成図でも入れる。`vs.edges` のうち、前提の外の線は渡さない（今のモデルでは無い）。渡さなかった線は描かない。「契約のないメソッド」が開いていれば `open = true`。入力は、開閉のどちらでも中身とその線を全部持つ。
4. 置き方の結果を得る。同じ入力（ページの幅は `colW`・`gap` に置き換えて比べる）の結果を覚えていれば、それを使う。無ければ `placeBoard` を呼ぶ。選択・ホバー・縮尺・「変更箇所のみ表示」・送りでは呼び直さない。「関連する部品のみ表示」の入・切では入力が変わるので、覚えた結果が無ければ置く（章 11 の 5i.3）。覚える場所と数、置き方が走るときは章 11 の 5g.10。`placeBoard` が投げたとき（今のモデルが作る構成図では起こらない）は、5〜7 を行わない。1 で置いた見出しの部分と列の名前はそのままにして、構成図が来るはずだった所（x 16、y `top`）に、1 行の文 `構成図を配置できませんでした。`（`SF.body`・`Pal.vInk3`。13 節の `boardNotPlaced`）を置く。箱・線・帯・ラベルは置かない（部品の項目の `rect` は `.zero`）。`height = top + 文の高さ + 28`。ログに `VERIFY board placement failed: <理由>` を 1 行出す（10.3）。
5. 返った箱の矩形に `top` を足して、項目の `rect` に入れる。閉じているときの「契約のないメソッド」の中身は、今と同じく `rect = .zero`。`vp.dense` は返った `dense` で、箱を描く前に入れる。`vp.bandRect` は 6 の帯の地の矩形（帯が無ければ `.zero`）、`vp.bandParts` は帯の箱の数。`vp.laidEdges` は `[[CGPoint]?]` で、`vs.edges` と同じ添字に、置き方が返したその線の点の並び（`top` を足す前の値。`VDUMP edge` の `pts` はこの値）を入れる。置き方に渡さなかった線と、閉じた「契約のないメソッド」の中身の線は `nil`（4 で `placeBoard` が投げたときは、全部の線が `nil`）。今の `(from:to:dashed:kind:)` の組と `kind` は使わない（`VDUMP edge` の名前と `solid`・`dashed` は、`vs.edges` の線から出す）。
6. **アプリ全体の帯**（`column == 5` の部品があるとき）: 帯の地は `x = 8`、`y = top + 返った帯の y`、幅 `盤の幅 - 16`、高さは返った値。題 `アプリ全体: 画面のテスト範囲に含まれない部品` を `(20, 帯の上端 + 12)` に置く。箱とラベルは返った矩形。ラベルは `SF.body`・`Pal.vInk3`、1 行で、幅に入らなければ末尾を `…` で切る。`label` が空の文字列の線には、ラベルを描かない。
7. **`prims` に入れる順**: (a) 帯の `.fill`・`.stroke`・題（帯があるとき）、(b) ここで `let mark = prims.count` を覚える、(c) 箱（`.pbox`）と箱の中の文字・四角・タグ、「契約のないメソッド」の行とその中身、帯のラベル、(d) 線（`vs.edges` の順）、(e) `sinkEdges(from: mark)`（線は箱の下、帯の地の上に描かれる）。弱い線と強い線の順は、ここでは決めない（描くときに決める。4.7 の 5）。

   **線**: `vs.edges` の 1 本ごとに、置き方が点を返した線を入れる（畳まれた中身の線と、3 で渡さなかった線は入れない）。どの線も、返った点の並びを結ぶ折れ線 1 本（`.edge` の `sub = 2`。`ea` = 出発、`eb` = 行き先、推定なら `dashed`。4.3）。画面から ViewModel への線も同じ（幹の `.rule` は使わない）。同じ道を通る線は、描き方（章 11 の 5g.8）で 1 本に見える。
8. `height = top + 返った下端 + 28`（下端は、箱・線・帯のいちばん下）。

メソッドが多い画面でも線は減らさない。ページは縦に送り、列の名前は上に残る（4.7 の 9）。

### 5.6 テスト範囲の示し方と、箱を薄くする規則

`VerifyPage.computeScope(_ v: SpecVisual)` を、`computeLit` が呼ばれる所（選択が変わったとき、配置し直したとき）で行う。

1. `tagged` = タグのある部品の項目。選んでいる項目が部品でなければ（「契約のないメソッド」の行、または選択なし）: `v.lit` = すべての部品の項目、`mocked = []`、`near = []`、`scopeOn = false`、注記なし。終わり。
2. 選んでいる部品を `P` とする。範囲の中の部品の id の集まり `S` は、下の表を上から見て最初に当てはまる行:

   | `P` | `S` |
   |---|---|
   | `verify == .byCallers(c)` で `c` が 1 つ以上 | `c` の最初の部品の `S`（その部品を選んだときと同じ） |
   | `verify == .byCallers(c)` で `c` が空 | `P` だけ |
   | `kind == .screen` で `verify == .tests(.screen)` | 列 0〜3 のすべての部品 |
   | `scope.measured` | `scope.real` |
   | `kind == .method` で `verify` が `.tests`（記録なし） | `P` と、`P` から線（宣言・推定）をたどって着く列 2・3 の部品 |
   | それ以外（ヘルパークラス、API、アプリ全体、検証なし、分岐なし（画面テストのケースが無い画面を含む）、未計測） | `P` だけ |

3. `v.lit` = `S` の部品の項目。`mocked` = `P.scope.mocked` の `apiPart` の項目（`.byCallers` は最初の呼び出し元のもの。`c` が空なら空）。`near` = `relatedIds(P)` の項目（その中に「契約のないメソッド」の中のメソッドが 1 つでもあれば、見出しの行も。章 11 の 5h.1）。
4. `scopeOn = true`。`scopeOrange = (P.verify == .none)`。枠は作らない（箱が段にそろわないので、範囲を 1 つの四角で囲めない。依頼者は箱を囲む線を足さないことを望んでいる）。範囲は、選択に関係のない部品を薄く描くこと（章 11 の 5h）と、範囲の中の箱どうしを結ぶ線が強くなること（4.6）で示す。
5. 注記（`SF.smallBold`。色は `Pal.vBlue`、`scopeOrange` のときは `Pal.vOrangeText`）。下の表を上から見て、最初に当てはまる行を取る:

   | `P` | 注記 |
   |---|---|
   | メソッド、記録の範囲あり、モックあり | `onSubmit のテスト範囲: 範囲内は実コードで動き、POST /members はモック`（操作は `・` でつなぎ、3 つ目からは `ほか n 件`） |
   | メソッド、記録の範囲あり、モックなし | `onEmailChanged のテスト範囲: 範囲内は実コードで動く` |
   | メソッド、記録なし | `onSubmit のテスト範囲（記録なし）: 生成の仕様では HTTP だけがモック` |
   | `.byCallers`、呼び出し元 1 つ | `onSubmit のテスト範囲内で、実コードのまま実行される` |
   | `.byCallers`、2 つ以上 | `onSubmit ほか n 件のテスト範囲内で、実コードのまま実行される` |
   | `.byCallers`、呼び出し元が空 | `記録のテスト範囲内で、実コードのまま実行される（呼び出し元は不明）` |
   | ヘルパークラス（単体テストあり） | `単体テストの範囲: PasswordStrength のみ` |
   | 検証なし | `検証なし: どのテストでも実行されない分岐がある（Web 2）`（かっこの中は 5.4 のプラットフォームごとの数。`unspecified` が 0 件なら `検証なし: 専用のテストがない`） |
   | API | `レスポンスのカバレッジ: 定義された 5 種を onSubmit の分岐と照合する`（対応するメソッドが 1 つでなければ `…5 種を分岐と照合する`） |
   | アプリ全体 | `共通処理テストの範囲: ApiClient のみ` |
   | 画面で `.tests(.screen)` | `画面テストの範囲: 画面から Repository まで実コード` |
   | 分岐なし（画面テストのケースが無い画面を含む） | `分岐なし: 専用のテストはない` |
   | 未計測 | `未計測: 記録がない` |

6. 注記の場所: 図の上、拡大・縮小のボタンと同じ行の左（4.7）。1 行。ウィンドウに固定で、図を送っても、縮尺を変えても、同じ場所に同じ大きさで見える。`P` が帯の中の部品でも同じ場所。長ければ末尾を `…` で切る。

**薄く描く規則**: `vp.faint(v, 項目)`（章 11 の 5h.3: `scopeOn && !near.contains(項目)`、または「変更箇所のみ表示」でタグがない。選んだ部品は薄くしない）。「契約のないメソッド」の行とその中身も同じ規則。箱ごと（文字・四角・タグ・印も）薄く描く。

注記は図の上に重ねて描く（4.7）。

### 5.7 選択・ヒットテスト・ホバー

- **最初の選択**（読み込みの後、持ち越す選択がないとき。`cleared` のときは選ばない。新しく開いたときに選ぶかは `VerifyPage.opensSelected`。章 11 の 5h.6）: 今の `order`（列ごとに上から）で、次のどれかに当たる最初の部品。`verify == .none`、`unspecified` が 1 件以上、`rows` に `broken`・`ineffective`・`unmeasured` がある。無ければ ViewModel の列の最初の部品。それも無ければ最初の部品。
- **キー**: `j`・`k`・`↑`・`↓` は今の `SpecHost.move`（`order` の順: `col` の順、同じ列は上から、上端が同じなら左から（2.3 の `order` の変更）。帯（`col` 5）は最後）。`←`・`→` は今の `SpecHost.horizontal`（線の上流・下流で、最も上のもの。無ければ警告音）。同じ列の中の上下の順は置き方が決めるので、`j`・`k` の行き先は章 11 の 5g の位置に従う。「契約のないメソッド」の行は、開いていても 1 つの項目のまま（下に中身が続く）。選択なしの最初の矢印・`j`・`k` は前の選択に戻る（章 11 の 5h.5）。最初の選択は、今と同じく幅 1100・閉じた状態で置いた順で決める（列 2〜4 の中の順は幅で変わることがあるので、見えている順のいちばん上とは限らない）。
- **ヒットテスト**: 部品は今の `hit`（点を含む最も小さい項目の矩形）。四角は `markAt(_ q: NSPoint) -> Int32?`: `prims` のうち `.mark` で `tag >= 0`、`r.insetBy(dx: -1.5, dy: -1.5)` が点を含むものの `tag`。線と注記はヒットテストに入れない。箱の 4 pt の余白・タグ・右上の印・拡大・縮小のボタンとその地の板・注記の地の板・上に残る列の名前・注記の行より上の見出しの部分は、選択を外すかを決めるときだけ見る（章 11 の 5h.4）。
- ⌘クリックは pointer.jump（3.5.7）。
- **右クリック**（構成図の ⌃クリックも。pointer.panel。章 11 の 5k）: 選択は変えずに、右の欄だけを替える（`verifyPanelClick`）。`clickCount` は見ない。フォーカスは構成図に移る。当たる所:

  | 当たる所 | 動き |
  |---|---|
  | 選んでいない部品の箱 | 右の欄をその部品にする（もう出ていれば何もしない） |
  | 選んでいる部品の箱 | 右の欄を選択の部品に戻す（出ていなければ何もしない） |
  | 部品の印（`markAt`） | その印の行を、その部品の選んだ行（`pickRow`）にする。それから、その部品で上の 2 行と同じ動き |
  | 「契約のないメソッド」の行 | 何もしない（部品ではない） |
  | 拡大・縮小のボタン（`zoomRects`）、「変更箇所のみ表示」のボタン（`toggleRect`） | 何もしない |
  | 選択を外さない所（`keepsSelection`。章 11 の 5h.4） | 何もしない |
  | 何もない所 | 右の欄を選択の部品に戻す |

  構成図でないページ（部品の詳細・spec の表示・変更のレビュー）は `super.rightMouseDown` に渡し、⌃クリックも今のまま左クリック。ファイル・差分の文字の view（AppKit の文字のメニュー）、右の欄、オーバーレイの下（`Scrim`）の右クリックも今のまま（章 11 の 5k.0 の表）。
- **クリック**（`SpecCanvas.mouseDown`、`v.verify?.kind` が `.board` のとき）:
  1. `makeFirstResponder(self)`、`focus = .code`（今のまま）。
  1b. 構成図で `keymap.pointer(.pointerPanel, e)`（⌃クリック。⌃⌘クリックも）なら `verifyPanelClick` で終わり（章 11 の 5k.1。拡大・縮小のボタンと ⌘クリックより前）。
  2. 直前に同じページで「関連する部品のみ表示」を押していて、`clickCount` が 2 以上で `NSEvent.doubleClickInterval` の中なら、当たり判定をせずに `verifyToggleRelatedOnly()`（ダブルクリックの 2 回目。1 回目で送りが動いているため。章 11 の 5i.4）。`relatedRect` の中なら `verifyToggleRelatedOnly()`（構成図でなければ警告音。章 11 の 5i.2）。どちらも、押した後にそのクリックの位置でホバーとカーソルを直す（`verifyMouseMoved`）。終わり。`toggleRect` の中なら `verifyToggleChangedOnly()`。終わり。
  3. 四角の上なら、その部品を選び（`reveal: false`）、`pickRow[部品の id] = 行のキー`。ダブルクリックなら `openPart(…, row: 行のキー)`。終わり。
  4. 部品の上なら選ぶ。`⌘` クリックは `b` と同じ、ダブルクリックは `Enter` と同じ。「契約のないメソッド」の行の 1 回のクリックは開閉（今の `toggles` の動き）。「契約のないメソッド」の行のダブルクリックは、1 回目の開閉だけで `Enter` にはしない（`opensOnClick`。`Enter` もその行を開閉するので、2 回目で閉じ直さないため）。
  5. 何もない所は選択を外す（`verifyDeselect`）。選択が無ければ、右の欄の部品を終える（`verifyEndPanel`。章 11 の 5k.2）。外さない所は章 11 の 5h.4 の一覧。
- **部品の詳細のページのクリックとカーソル**: クリックは、`hit` より前に 6.2 の `moreRect` を見る。中なら `verifyShowMore()` で終わり。`moreRect` の上ではカーソルを指の形にする（ボタンと同じ `handShown` の扱い。判定は、構成図のボタンと同じ `verifyPressable(at:)`）。部品の詳細は縮尺が無いので、`moreRect` はページの座標のまま。
- **ホバー**: 見た目は変えない（描き直さない）。`mouseMoved` で `hoverInfo(at:) -> String?` を求め、`controller.verifyHover(_:)` に渡す。前と違うときだけ `hoverHint` を入れ替えて `updateStatus()`。`mouseExited` で nil にして `updateStatus()`。
  - 「関連する部品のみ表示」のボタンの上: `関連する部品のみ表示（i）`。カーソルは下と同じく指の形（`verifyPressable(at:)` が `relatedRect` も見る）。
  - ボタンの上: `変更箇所のみ表示（f）`。カーソルは指の形（`NSCursor.pointingHand.set()` と `handShown = true`。ボタンの外へ出たら、今の `linkCursor` と同じく `handShown` のときだけ `NSCursor.arrow.set()`）。
  - 四角の上: `onSubmit 分岐 3: テストが効いていない`（`<部品の name> <行の呼び名>: <状態の名前>`。行の呼び名は 6.1 の表の `title`）。丸（仕様にない分岐）は `<部品の name> <ファイル名>:<行>: 仕様にない分岐（<プラットフォームの名前>）`（例 `onSubmit RegisterViewModel.ts:60: 仕様にない分岐（Web）`）。
  - それ以外: nil。
  - 追跡の範囲は今と同じ（キーのウィンドウのときだけ）。

### 5.8 変更箇所のみ表示

- 状態は `VerifyPage.changedOnly`（タブごと。作り直しても持ち越す）。はじめは切。`openBoard(changedOnly: true)` で入にして開ける。
- `f` は board.changedOnly（3.5.2）。
- `verifyToggleChangedOnly() -> Bool`（`f` とボタン）: 構成図でなければ false（`f` では呼んだ側が警告音。`.review` でも false）。タグのある部品が 1 つも無ければ警告音を鳴らし、`hoverHint = "この画面に変更箇所はありません"` にして `updateStatus()`、true。あれば `changedOnly.toggle()`、`v.layout(width: v.laidWidth)`（ボタンの見た目が変わる）、描き直し、`updateStatus()`、true。
- 入のとき、タグのない部品は章 11 の 5h.3 の規則で薄く描く。選択、テスト範囲の注記と強い線、箱と線の位置は変わらない。
- タグが何を指すかは、見出しの部分の `変更: <changeLabel>` の行（5.2 の 6。説明の文の後、記録の行の前）で示す。
- `verifyNextChange(_ dir: Int) -> Bool`（`>`・`<`）: 検証ページ（`code.current?.visual?.verify != nil`。構成図・部品の詳細だけ。5.3）でなければ false（呼んだ側が警告音）。`.review` でも false。構成図: `order` の中で、今の選択より後（前）の、タグのある部品を選ぶ（選択なしなら端から探す）。部品の詳細: 項目の並びの中で、タグのある行（`vrow`）で同じ。無ければ警告音。検証ページなら true を返す。

### 5.8a 関連する部品のみ表示

- `i` は board.relatedOnly（3.5.2。章 11 の 5i）。見出しのボタン（5.2 の 2）も同じ動作。
- 状態は `VerifyPage.relatedOf`（起点の部品の id。nil は切）と `shownIds`（出す部品）。タブごとに持ち、はじめは切。prefs には書かない。作り直しでは、起点の部品が新しいモデルにある時だけ持ち越し、出す部品は求め直す（2.6 の 4）。持ち越した選択が隠れていれば（持ち越すものが無く、最初に選ぶ部品が隠れている時も同じ）起点の部品を選び、見える所へ送る。起点が閉じた「契約のないメソッド」の中にあれば、その枠を開いてから送る（`selectPart` と同じ）。
- `verifyToggleRelatedOnly() -> Bool`: 構成図でなければ false（`i` では呼んだ側が警告音。`.review` でも false）。切の時は、選んでいる部品を起点にして、出す部品を `relatedIds(起点) ∪ {起点}` に決める（その後の選択では変えない）。見出しの行を選んでいる時と何も選んでいない時は警告音だけ（ヒントは出さない）。入の時はいつでも切る。どちらも今の幅で置き直し、選んでいる箱の画面の上での高さを保つ（`toggleFold` と同じ）。保てない時は `select` の見せ方で見える所へ送る。縮尺は変えない。
- 入のとき、置き方の入力は出す部品と両端が出す部品にある線だけになり、残った部品が今の規則で置き直されて上に詰まる。入力の `name` は `<画面の id>#related:<起点の部品の id>`。見出しの部分は画面全体の値のまま。ステータスバーに `  ·  関連する部品のみ（N 件中 M 件）`（2.7）。
- 入の間、`f` を入れる時の確かめ（5.8 の「タグのある部品が 1 つも無ければ」）と「変更箇所のみ表示」のボタンの見た目は、出している部品のタグで見る（章 11 の 5i の E12）。切るのはいつでもできる。「変更箇所のみ表示」が入なら、出している部品にタグが無くても、ボタンは入の色のまま（5.2 の表）。
- 薄く描く規則（5.6、章 11 の 5h.3）は変えない。選択を外しても絞り込みは切らない。隠れている部品を選ぶように頼まれた時（`selectPart`）は、先に切ってから選ぶ。検索（`/`・`n`・`N`）は隠れている部品を探さない。
- くわしくは章 11 の 5i（決めたことは 5i.1、状態は 5i.2、置き方の入力と描くものは 5i.3）。

### 5.9 右の欄「選択中の部品」

**`SpecHost`（`SpecCanvas.swift:706`）の一般化**

今の右の欄は `let side = SpecAttrPanel()` の 1 つで、レイアウトの部品を選んだときだけ出る。これは変えずに、欄をもう 1 つ持つ。

```swift
let partSide = VerifyPanel()            // Sources/VerifyBoard.swift
var partSideWant: CGFloat = 300         // 構成図での幅（境目を引くと変わる。起動している間だけ覚える）
var rowSideWant: CGFloat = 380          // 部品の詳細での幅
enum SideKind { case none, attr, verify }
var sideKind: SideKind {
    guard let v else { return .none }
    if let vp = v.verify {
        switch vp.kind {
        case .board: return bounds.width >= 650 + 260 ? .verify : .none
        case .part: return bounds.width >= 420 + 300 ? .verify : .none
        default: return .none
        }
    }
    if let s = v.sel, v.items[s].node != nil { return .attr }
    return .none
}
```

- `sideW`（`:745`）: `.attr` は今の式。`.verify` は、構成図なら `min(max(partSideWant, 260), bounds.width - 650)`、部品の詳細なら `min(max(rowSideWant, 300), bounds.width - 420)`。`.none` は 0。
- `init`（`:728-729`）: `partSide.host = self`、`addSubview(partSide)`（`side` の次）。`sideDiv.onDrag` は `sideKind` を見て、`.attr` なら `sideWant`、`.verify` なら構成図は `partSideWant`、部品の詳細は `rowSideWant` に入れる。
- `layout`（`:771`）: `side.isHidden = sideKind != .attr`、`partSide.isHidden = sideKind != .verify`。どちらも同じ矩形。
- `show`（`:786`）: `partSide.invalidate()` を足す。
- `select`（`:804`）: 欄の出し入れの判定を `side.isHidden == (sideKind == .attr) || partSide.isHidden == (sideKind == .verify)` にする。末尾で `partSide.invalidate()`。
- 検証ページでは、部品や行を選んでいなくても欄は出たまま（幅が変わるたびに配置し直さないため）。ページが狭くて欄を出せないとき（上の `650 + 260`、`420 + 300` に足りないとき）は欄なしで、構成図では同じ内容を `Enter`（部品の詳細）と `w` で読める。部品の詳細では、選んだ行の検証結果が、一覧のその行のすぐ下に出る（6.8）。
- シナリオ `ATTR` が読む `h.side`（`SpecApp.swift:300`）は今のまま。

**`VerifyPanel`**

`SpecAttrPanel` と同じ作り: `clipsToBounds = true`、描くときは `dirty` を `bounds` で切る、中身は「描く命令の並び」（文字・塗り・線・マーク・ボタン）を幅と選択から作って覚え、自分で縦に送る（`offset`、`scrollWheel`）。選択か幅が変わったら作り直す（構成図では、作り直しの鍵は `(出す部品 = vp.panelItem(v), 選択, 幅, ページ)`。送りを 0 にするのは、出す部品かページが替わったときだけ。出した物（部品の id、無ければ行の鍵、どちらも無ければ項目の番号。行が増えたり減ったりしても、送りが戻ったり、別の行で残ったりしない）とページ（タブの identity と `pageKey` の組。2 つのプロジェクトで同じ画面を開いても混ざらない。タブは弱い参照で持つので、閉じた後に同じ番地でできたタブにも渡らない）は、`invalidate()` で消さずに別に覚えて比べるので、塊の開閉や同じ部品の作り直しでは送りを戻さない。章 11 の 5k.4）。地は `Pal.chrome`、左端に `Pal.chromeLine` の 0.5 pt の線。左右の余白 16 pt、上 16 pt（構成図と部品の詳細で同じ。6.5・6.6 も同じ余白）。押せる所（ボタン、行）は矩形と動きの組で覚え、`mouseDown` で当たりを見る（`mouseDown` は先に `rebuildIfNeeded()` を呼ぶ。右クリックや Esc で出す部品が替わった直後、まだ描く前のクリックが、前の部品の押せる所に当たらないため。章 11 の 5k）。

構成図での中身（上から。間は 16 pt、同じ組の中は 4 pt）。選んでいる項目が部品でないとき（選んでいない（章 11 の 5h）ときも同じ）は 1〜2 の代わりに、文言の表の `panelEmpty`（コードでは `VText.panelNone`）`部品を選ぶと、ここに実装と検証が出ます`（`SF.small`・`Pal.vInk3`）だけ。

1. `選択中の部品`（`SF.smallBold`・`Pal.vInk3`）。右の欄に右クリックした部品が出ているとき（章 11 の 5k）は、代わりに 2 行: `右クリックした部品`（`Fonts.uiSmallBold`・`Pal.mMod`）と、その下に `選択中: <名前>（Esc で戻る）`（`Fonts.uiSmall`・`Pal.vInk3`、下に 8 pt）。`board.freeLook` を押している間にポインタの下の部品が出ているとき（章 11 の 5n）は、1 行目が `ポインタの下の部品`、2 行目が `選択中: <名前>`（括弧は付けない）。名前は選択の部品の name、「契約のないメソッド」の行を選んでいればその行の名前、選択が無ければ `なし`。括弧は `board.deselect` の最初のキーで作り、キーが無ければ付かない。2〜7 は右の欄の部品（`vp.panelItem(v)`）のもの。
2. 題・種類・説明は章 11 の 5d のとおり（題は `name`、その下に種類、説明は本文の大きさで 6 行まで、超えたら `… 続きを表示`。`layoutPanelTitle`）。種類の文言:

   | `kind` | 種類の文言 |
   |---|---|
   | `screen` | `画面（レイアウト）` |
   | `method` | `ViewModel のメソッド` |
   | `useCase` | `UseCase` |
   | `helper` | `ヘルパークラス` |
   | `repository` | `Repository` |
   | `api` | `API（OpenAPI の定義）` |
   | `appWide` | `アプリ全体` |

   `tag == .new` のときは後ろに `（今回の変更で追加）`。`verify == .noBranch` のときは後ろに `（分岐なし）`。
3. 2 段の箱（枠 `Pal.fg` 1.5 pt、角 10。余白は上下 10・左右 12）。
   - 上段（地 `Pal.bg`）: `実装`（`SF.smallBold`・`Pal.vInk3`）、その下に実装の行（`SF.body`）:
     - `impl` があるとき: `iOS 86 行・Android 91 行・Web 78 行`（`endLine - startLine + 1`。あるプラットフォームだけ）。
     - API: `定義されたレスポンス 5 種（201・409・422・500・503）`（`rows` の `title`。9 つ目からは `ほか n 種`）。
     - 画面: `レイアウト register.json`。
     - `impl` が無いとき: `実装の範囲は未計測`。
   - 下段（地は `Pal.vTier`、`.none` は `Pal.vOrangeBg`、`.byCallers`・`.noBranch`・`.unmeasured` は `Pal.vTierSoft`。境は `Pal.fg` の 1 pt）: `検証`（`SF.smallBold`・`Pal.vInk3`）、検証の名前（`SF.bodyBold`、`Pal.vBlue`、`.none` は `Pal.vOrangeText`）、補足（`SF.small`・`Pal.vInk2`）:

     | `verify` | 検証の名前 | 補足 |
     |---|---|---|
     | `.tests(.branch)` | `分岐テスト（branchContracts）` | テストの数の文（下） |
     | `.tests(.unit)` | `単体テスト（unitContracts）` | テストの数の文 |
     | `.tests(.screen)` | `画面テスト` | テストの数の文 |
     | `.tests(.response)` | `レスポンスのカバレッジ（contracts coverage）` | `定義されたレスポンスごとに、対応する分岐があるかを確認する` |
     | `.tests(.appUnit)` | `共通処理テスト（app contracts spec の unitContracts）` | テストの数の文 |
     | `.byCallers(c)`、`c` が 1 つ以上 | `呼び出し元のテストで検証` | `専用のテストはない。<c の name を ・ でつなぐ。4 つ目からは ほか n 件> のテスト範囲内で実行される` |
     | `.byCallers(c)`、`c` が空 | `呼び出し元のテストで検証` | `専用のテストはない。記録の上では、どれかのテストの範囲内で実行される（呼び出し元は spec の線から決まらない）` |
     | `.none`（メソッド） | `検証なし` | `分岐の仕様（branchContracts）がない` |
     | `.none`（それ以外） | `検証なし` | `専用の単体テスト（unitContracts）がない` |
     | `.noBranch` | `分岐なし` | `専用のテストはない` |
     | `.unmeasured` | `未計測` | `記録がないので、分岐の有無とテスト範囲は分からない` |

     テストの数の文: `rows` のうち対象外でない行（`state != .excluded`）の数を `r`、それらの行の `platforms.count` の和を `t`、有効なプラットフォームの数を `p`、`rows` のうち対象外の行の数を `x` として、`t == r * p` なら `7 分岐 × 3 プラットフォーム ＝ 21 テスト`、そうでなければ `7 分岐・19 テスト（プラットフォームを限定した分岐がある）`。`elsewhere` の行は `rows` に無いので、どれにも数えない。`x > 0` なら後ろに `（検証対象外の 1 分岐はテストなし）`。「分岐」の所は、単体テスト・画面テスト・共通処理テストでは `ケース`。
4. 行の一覧。見出し（`SF.h4`）は、`.tests(.branch)` は `分岐の仕様（レビュー対象）`、`.tests(.unit)`・`.tests(.screen)`・`.tests(.appUnit)` は `ケースの仕様（レビュー対象）`、`.tests(.response)` は `レスポンスの定義（レビュー対象）`。`rows` が無く `unspecified` だけがある部品（`.none` など）は `仕様にない分岐（レビュー対象）`。行は「マーク（10 × 10、上端から 4 pt 下）＋ 8 pt ＋ 文」（`SF.body`、2 行まで、末尾を切る）、間は 7 pt。文は:
   - 分岐: `<条件の 1 行> → <期待結果の 1 行>`（期待結果は `SF.bodyBold`）。1 行の形は 6.3 の「1 行にするとき」。
   - 対象外の行: `500 → 検証対象外（spec で除外）`、`unreachedOps` の行: `api.fetchSettings → 検証対象外（spec で除外）`、note だけの行: `<note の文> → 検証対象外`、検証対象外のプラットフォームだけを指す行（`isOffPlatform`）: `<条件の 1 行> → 検証対象外（<why>）`（`<why>` はその行の `VRow.why`。章 02 の 6.4 の 3 の (a) `このアプリにないプラットフォーム向け` か (b) `この画面の対象外のプラットフォーム向け`）。`part.elsewhere` の行は出さない。
   - ケース: `<ケース名>`、`notes` があれば ` — <notes>`。
   - レスポンス: `201 → 対応する分岐あり（onSubmit）`、`500 → 検証対象外`、`404 → 対応する分岐がない`、`429 → 未計測`。
   - 仕様にない分岐（`unspecified`、`ring`）: `Web RegisterViewModel.ts:60 <抜粋>`（先頭にプラットフォームの名前）。
   - `tag` があれば行の末尾にタグ。`pickRow` の行は地を `Pal.vTierSoft` にする。
   - 12 行まで出し、残りは `ほか n 件`（`SF.small`・`Pal.vInk3`）。行をクリックすると `openPart(…, row:)`。
   - `rows` も `unspecified` も空のときは、見出しの代わりに文を 1 つ（`SF.body`・`Pal.vInk2`）: `.byCallers` で `c` が 1 つ以上かつ `scope.measured` なら `専用の仕様はない。<呼び出し元> のテストが、この部品をモックにせず実コードのまま実行する。`、それ以外は `専用の仕様はない。`。
5. `検証結果`（`SF.h4`）と 1 文（`SF.body`）: すべて検証済みなら `4 分岐すべて検証済み`。そうでなければ `8 分岐: 検証済み 6・テストが効いていない 1・検証対象外 1`（0 でない状態だけ、5.2 の順）。`unspecified` があれば続けて `仕様にない分岐 Web 2`（5.4 のプラットフォームごとの数）。数は `VPart.counts()`（`elsewhere` は `rows` に無いので数に入らない）。行が無い部品は 3 の補足と同じ文。
6. `テスト範囲`（`SF.h4`）と 3 行（左に名前 `SF.body`・`Pal.vInk3`、右に値 `SF.body`）:

   | 名前 | 値 |
   |---|---|
   | `実コードで動く` | `scope.measured` なら `scope.real` の部品の `name` を列の順に ` → ` でつなぐ。そうでなければ `未計測（生成の仕様では HTTP だけがモック）`。レスポンスのカバレッジは `なし（定義と分岐の照合のみ）` |
   | `モック` | `scope.mocked` があれば `POST /members のレスポンス（default・error_409・error_422・error_503）` を 1 つずつ。`measured` で空なら `なし（通信しない）`。`measured` でなければ `未計測` |
   | `範囲外` | メソッドで画面の部品に行があれば `画面の描画は画面テスト`。`scope.appStatuses` があれば `401・426 は共通処理テストで検証`。両方あれば `、` でつなぐ。どちらも無ければ `なし` |

7. ボタン（幅いっぱい、高さ 32、角 8、地 `Pal.fg`、文字 `Pal.bg`・`SF.bodyBold`、右にキーの表示 `Enter`）: `.tests(.branch)` は `分岐の一覧と検証結果を開く`、ケースを持つ部品は `ケースの一覧と検証結果を開く`、API は `レスポンスの一覧と検証結果を開く`、それ以外は `部品の詳細を開く`。押すと `openPart`。

## 6. 部品の詳細

### 6.1 ページの構成と最初の選択

`buildPartVisual(_ vs: VScreen, _ id: String) -> SpecVisual`（`Sources/VerifyPart.swift`）は、`verify = VerifyPage(.part(id))`、`crumbLead = [vs.title, 列の名前]` を入れ、今の文書と同じブロック（見出し・文・表）でページを作る。左（ページ）は「見出しの部分 → 一覧の表 → 補助の節」、右の欄（`VerifyPanel`、幅は 5.9）は「テスト範囲 → 選択中の行の検証結果」。選んだ行の検証結果は、左の一覧のその行のすぐ下にも、短くして出す（6.8）。下の欄（`SpecInspector`）は使わない。

- 項目（`SItem`）は下の表のとおり。`H` = 見出しの部分の `line`（`places.first?.line ?? 1`）。`enter` はどの項目も nil（Enter は 6.7 の `verifyActivate` が扱う）。

  | 項目 | `kind` | `line` | `title` | `section` | `detail` | `w` の題（`peekKind`、2.3） |
  |---|---|---|---|---|---|---|
  | 見出しの部分 | `parthead` | `H` | 部品の `name` | 列の名前（帯は `アプリ全体`） | `vPartDesc(p, color: Pal.fg)`（`label` を `mdAttr` で描いたもの。空か無ければ nil。6.2 の説明を切らずに全部） | `部品` |
  | 節の見出し | `section`（今と同じ。畳める） | `H` | 節の題（`分岐の一覧` など。件数は含めない） | 節の題 | nil | `節` |
  | 文 | `text` | `H` | 節の題 | 節の題 | 文の全文 | `説明` |
  | 表の行（`VRow` 1 つ） | `vrow` | `max(1, specLine)` | 行の呼び名: `分岐 3`・`ケース <名前>`・`レスポンス 201`・`500（検証対象外）`（`unreachedOps` の行は `api.fetchSettings（検証対象外）`、`part.elsewhere` の行は `<op> · <status>（別のテストで検証）`） | 部品の `name` | 条件・期待結果の全部（組の数も値の長さも切らない。表の `vKV`（5 組まで）や右の欄の `vKVLine`（120 文字まで）とは別に、全部を出す形を使う）、`cond` の `meaning`（表の `vKV` と同じ位置に、切らずに全部。表は 80 文字まで）と `notes` | `分岐`・`ケース`・`レスポンス`・`検証対象外の行` |
  | 仕様にない分岐 | `vunspec` | `VUnspec.line`（コードの行） | `<ファイル名>:<行>` | `仕様にない分岐` | プラットフォーム、種類、抜粋 | `仕様にない分岐` |
  | ミュータント | `vmutant` | `VMutantInfo.line`（コードの行） | `<演算子> <ファイル名>:<行>` | `検出されなかったミュータント` | プラットフォーム、`before`、`after`、結果 | `ミュータント` |
  | 雑音 | `vnoise` | `VUnspec.line`（コードの行） | `<ファイル名>:<行>` | `雑音として数えていない分岐` | プラットフォーム、種類、抜粋、理由 | `数えていない分岐` |
  | 呼び出し元 | `vcaller` | その部品の `places.first?.line ?? 1` | その部品の `name` | `呼び出し元のテスト` | その部品の 5.9 の 5 の文 | `呼び出し元` |
  | 「ほか N 件」 | `fold`（今と同じ） | `H` | `ほか N 件` | 節の題 | nil | `ほか` |

  `<ファイル名>` は `rel` の最後の `/` より後ろ。パンくず（2.7）は `section` と、それと違えば `title` を出すので、表の行は `onSubmit › 分岐 3`、節の見出しは `分岐の一覧` だけになる。
- 節の見出しの右の `キー · 行 n`（`SpecCanvas.swift:102-104`）は、キーが空のとき描かないようにする（検証ページの節はキーを持たない）。
- **最初の選択**: `row` が渡されていればその行（2.4 の `selectRow`）。無ければ、一覧の表の上から `broken`・`ineffective`・`unmeasured` の最初の行。無ければ仕様にない分岐の最初の行。無ければ一覧の最初の行。行が 1 つも無ければ見出しの部分。
- 行を選ぶたびに右の欄を作り直す（`partSide.invalidate()`）。左のページも配置し直し、選んだ行のすぐ下にその行の検証結果を出す。クリック・ダブルクリック・送りは 6.8 の 4・5。

### 6.2 見出しの部分（`.partHead`）

`layoutPartHead(x0:W:y:)`。`x0 = 28`、`W = max(360, width - 52)`（今の文書と同じ）。

1. 題: `name`（`breakable` を通す。`SF.title`・`Pal.fg`・`sTightPara`、`W` で折り返す）。`owner` がある部品（メソッド）だけ、右 12 pt に `RegisterViewModel.onSubmit`（`SF.mono`・`Pal.vInk2`）。`owner` が無い部品は、識別子が題と同じ文字になるので出さない。その右 10 pt（識別子が無ければ題の右 12 pt）にタグ（`.changed` は `今回の変更あり`、`.new` は `今回の変更で追加`）。1 行に入らなければ、識別子とタグを次の行へ送る。`y += 高さ + 10`。
   説明（`label` が空でないときだけ）: `vPartDesc(p, color: Pal.vInk2)`（`label` を `mdAttr(…, font: SF.body)` で描いたもの）を `W` で折り返して出す。`**…**` は太字、`` `…` `` はコードの字になり、記号は出ない。空行は 5 pt の間になる。6 行を超えるときは、高さを 6 行目の下端までにし、6 行目より後は描かない。その下 4 pt に `… 続きを表示`（`VText.showMore`。`SF.small`・`Pal.mMod`）を出す。その矩形（`moreRect`）は描いた文字の幅だけで、全幅にしない。`y += 説明の高さ（続きの行があれば + 4 + その高さ）+ 10`。行の数は、その時の幅で折り返した行の数（空行の間は数えない）。
   `… 続きを表示` をクリックすると、選択は変えずに、見出しの部分の全文を `w` と同じ表示で開く（6.7）。上に乗るとカーソルは指の形（5.7）。見出しの部分の項目の矩形は、題の上 4 pt から、説明（続きの行を含む）の下端の 4 pt 下まで。説明が無ければ、今と同じく題だけ。
   説明の文には長さの決まりが無く、Markdown で何段落にもなりうる。そのため題は部品の名前にし、説明は本文の大きさで出す（章 11 の 5d の右の欄と同じ考え方）。
2. 2 枚の箱（余白は上下 14・左右 16、角 12、枠 `Pal.fg` 1.5 pt、中の行の間 3 pt）。
   - `W >= 700` で、分岐テストの部品: 左から「実装の箱（幅 `(W - 154) / 2`）」「つなぎ（幅 130、左右に 12 の間）」「検証の箱」。
   - それ以外で `W >= 480`: 2 枚を横に（幅 `(W - 12) / 2`、間 12）。
   - `W < 480`: 縦に（間 8）。
   - **実装の箱**（地 `Pal.bg`）: `実装`（`SF.smallBold`・`Pal.vInk3`）／ 種類（5.9 の 2 の文言。`SF.h3`）／ 実装の行（5.9 の 3 の上段と同じ。`SF.body`・`Pal.vInk2`）／ 行を持つ部品だけ `コードを読むのは、検証が不十分な分岐の該当箇所だけでよい`（`SF.small`・`Pal.vInk3`）。
   - **つなぎ**: 縦の中ほどに `テストは spec から生成`（`SF.smallBold`）、その下 4 pt に `Pal.fg` の 2 pt の横の線（幅いっぱい）、その下 4 pt に `branchContracts`（`SF.monoSmall`・`Pal.vInk2`）。どれも中央にそろえる。つなぎを出さない幅のとき、分岐テストの部品は検証の箱の最後の行に `テストは spec から生成（branchContracts）` を足す。
   - **検証の箱**（地は 5.9 の 3 の下段と同じ）: `検証` ／ 検証の名前（`分岐テスト`・`単体テスト`・`画面テスト`・`レスポンスのカバレッジ`・`共通処理テスト`・`呼び出し元のテストで検証`・`検証なし`・`分岐なし`・`未計測`。`SF.h3`、色は 5.9 と同じ）／ 補足（5.9 の表の補足）／ 行を持つ部品はプラットフォームごとに 1 行（`SF.small`・`Pal.vInk2`）:

     使う記録は、アプリ全体の部品（`kind == .appWide`）は `vs.appRecords[platform]`、ほかは `vs.records[platform]`。プラットフォームは `vs.platforms` の順（アプリ全体の部品は `appRecords` にあるもの）。

     | そのプラットフォームの記録 | 行 |
     |---|---|
     | 最新 | `Web: ハッシュ 25e9879 · 12/02 10:14 · 7 テスト成功`。失敗があれば `… · 6 成功・1 失敗`、スキップがあれば後ろに `・1 スキップ`、テストが無い行があれば後ろに `・1 テストなし`。数は、この部品の `rows` のうち対象外でない行と、その `alsos` の `results[platform].test` を数えたもの（`passed` = 成功、`failed` = 失敗、`skipped` = スキップ、`missing` か nil = テストなし） |
     | 古い | `Android: 記録が古い（入力ファイル 2 件が変更）· 11/30 09:12` |
     | 無い | `iOS: 記録なし` |
     | 読めない | `iOS: 記録を読めない` |
     | 画面テスト（ハッシュを持たない） | `Web: 12/02 09:58 · 5 成功`（失敗・スキップがあれば上と同じ形で足す）。結果が無ければ `iOS: 結果なし` |
     | レスポンスのカバレッジで、`records[p].api == .fresh` | `Web: ハッシュ 25e9879 · 12/02 10:14` |
     | レスポンスのカバレッジで、`records[p].api == .stale` | `Web: OpenAPI の文書が記録と違う（openapi.json）。レスポンスは未計測`（かっこの中は `apiChanged` の先頭、2 件以上なら ` ほか n 件` を足す） |
     | レスポンスのカバレッジで、それ以外 | 上の「古い」「無い」「読めない」と同じ |

     日時は `vDateText(date, "MM/dd HH:mm")`（章 02 の 2.6、13 節。ローカルの時刻の `MM/dd HH:mm`。`fmt` は日本時間に固定されているので使わない。設計の決定 Q33）。
   - `y += 箱の高さ + 12`。
3. 内訳（行を持つ部品だけ）: `8 分岐の内訳`（`SF.bodyBold`。ケースなら `4 ケースの内訳`、レスポンスなら `5 レスポンスの内訳`。数は `rows` の数）に続けて、数が 0 でない状態を 5.2 の順で「マーク ＋ `検証済み 6`」、間 18 pt、折り返す。数は `VPart.counts()`。`unspecified` があれば最後に `仕様にない分岐 Web 2`（5.4 のプラットフォームごとの数）。`part.elsewhere` が空でなければ、続けて `別のテストで検証（by: unit）3 件`（`SF.small`・`Pal.vInk3`。6.4 の畳んだ節と同じ数）。`y += 行の高さ + 6`。

### 6.3 一覧の表

**表の仕組みに足すもの**

```swift
struct DMarks { var marks: [VMark]; var bar = false; var label: NSAttributedString?; var caption: NSAttributedString? }
// DCell.marks(DMarks)。bar = false は四角（10 × 10、13 pt ごと）、true は帯（40 × 10、43 pt ごと）
```

`layoutTable`（`SpecCanvas.swift:156`）の変更:

1. 列の幅: `t.fixed` が空でなければ、今の自然な幅の計算の代わりに、`fixed[c]` がある列はその幅、残りの列は `(W - 16 * (n - 1) - 固定の幅の和)` を `weights[c]`（無ければ 1）の比で分ける。
2. 見出し: 文字にタブがあれば、タブの位置を 43・86・129 pt にした段落で描く（4 項目の名前を帯の上にそろえる）。
3. セル `.marks(m)`: `x = xs[c] + 字下げ`、`y0 = y + 5 + 3`。帯は `i` 番目を `(x + i * 43, y0, 40, 10)`・角 3。四角は 1 段の数 `per = max(1, floor((幅 + 3) / 13))` で `(x + (i % per) * 13, y0 + (i / per) * 13, 10, 10)`・角 2。マークの高さ `mh` は帯 10、四角 `段数 * 13 - 3`。`label` はマークの右 6 pt、`y + 5` に。`caption` は `(x, y0 + mh + 6)` に幅いっぱいで。セルの高さは `3 + mh + (caption があれば 6 + その高さ)`。
4. `cellNaturalW`: `.marks(m)` は、帯なら 169、四角なら `min(数, 11) * 13 - 3 + (label があればその幅 + 6)`。
5. 部品の詳細で、その行の項目が `sel` で、`kind` が 6.8 の 1 のものなら、セルを置いた後に 6.8 の 3 の検証結果を置く。その高さを、行の下の線・行の矩形・次の行の位置に足す。木の段の線は行の高さのまま。

**条件・期待結果の書き方**

spec の `when`・`then` のキーと値をそのまま並べる。人が書いた文（`notes`、`cond` の `meaning`）は添えるが、文を作ることはしない。

- `vKV(_ pairs: [(String, JNode)], meaning: [String: String]) -> NSAttributedString`: 1 組を 1 行に `キー = 値`。
  - 値（`vValue(_ n: JNode, depth: Int = 0) -> String`。`when`・`then` の値そのものが `depth = 0`）:
    - 文字列: `"…"` で囲む（空文字が `""` と見える）。`\`・`"`・改行・タブは `\\`・`\"`・`\n`・`\t`。エスケープした後で 60 文字を超えるものは 59 文字 ＋ `…` で切って閉じる（`"abc…"`）。入れ子の中の文字列も同じ。
    - 数・真偽は spec に書かれたとおり、null は `null`。
    - 配列: `depth >= 2` なら `[…]`。そうでなければ要素を `vValue(e, depth + 1)` にして `, ` でつなぎ `[ ]` で囲む。6 つまでで、7 つ目以降があれば `, …` を足す。空は `[]`。
    - オブジェクト: `depth >= 2` なら `{…}`。そうでなければ `k: vValue(v, depth + 1)`（キーは囲まない）を書かれた順に `, ` でつなぎ `{ }` で囲む。8 つまでで、9 つ目以降があれば `, …` を足す。空は `{}`。
    - 全体が 80 文字を超えたら 79 文字 ＋ `…`。
    - 例: `"@register_email_required"` → `"@register_email_required"`、`["502", "503"]` → `["502", "503"]`、`{"a": {"b": {"c": 1}}, "d": [1, [2, 3]]}` → `{a: {b: {…}}, d: [1, […]]}`。
    - 今の `SpecSource.compact`（`SpecModel.swift:403`）とは、入れ子の文字列を囲む点、`depth` の数え方（ここは値そのものを 0 段目とし、2 段目の配列・オブジェクトを省く）が違う。`compact` は変えない。
  - キーが `cond` で、その名前（先頭の `!` を除く）の `meaning` があれば、値の後ろに `  — <meaning>`（`SF.small`・`Pal.vInk2`、`oneLine(…, max: 80)`）。
  - 6 組を超えたら 5 組まで出し、次の行に `… ほか n 件`（`SF.small`・`Pal.vInk3`）。全部は `w` と右の欄で読める。
  - 1 組も無ければ `—`（`Pal.vInk3`）。
- **1 行にするとき**（右の欄の一覧、選択中の行の先頭）: `vKVLine(pairs)` = `キー = 値` を `, ` でつなぎ、120 文字を超えたら 119 文字 ＋ `…`。
- `notes` は 600 文字を超えたら 599 文字 ＋ `…`（全部は `w`）。`mdAttr` で描く。除外の理由（`excluded.reason`）も `mdAttr` で描く（4.2）。

**分岐の表**（契約のあるメソッド）

`head = ["", "条件", "期待結果", "仕様\tテスト\t検出\t最新"]`、`fixed = [44, nil, nil, 172]`、`weights = [1, 1, 1.3, 1]`。畳まない（行が 55 あっても全部出す）。

| 列 | 中身 |
|---|---|
| 1 | `.marks`: `VRow.state` のマーク 1 つ、`label` = `VRow.title`（`SF.monoSmall`・`Pal.vInk3`） |
| 2 条件 | `notes` があれば 1 行目に（`SF.body`）、続けて `vKV(when)`。`alsos` があれば最後に `alsoStatuses: 429・503`（`SF.monoSmall`・`Pal.vInk2`） |
| 3 期待結果 | `vKV(then)`。`tag` があれば 1 行目の末尾にタグ（文字の地の色で描く: `.backgroundColor: Pal.fg`、文字 `Pal.bg`・`SF.chip`、前後に細い空白） |
| 4 | `.marks`（帯 4 つ）と `caption` |

- 対象外の行（`rows` の中の `kind == .excluded` の行）: 条件は `excludedOutcomes = <操作> · <ステータス>`、期待結果は `検証対象外（spec で除外）`（`SF.bodyBold`）の下に `by = "<excluded.by>"`（例 `by = "unreachable"`）と理由（`vReasonText`。4.2）。`<操作>` は `VRow.key`（章 02 の 4.7 の `x:<op>:<status>`）の 2 つ目の部分に `api.` を付けたもの、`<ステータス>` は `title`。`unreachedOps` の行（`key` が `u:` で始まる。`title = "api.<op>"`）は、条件が `unreachedOps = api.<op>`、期待結果は同じ。
- `part.elsewhere` の行はこの表に入れない（`rows` に無い。6.4 の「別のテストで検証（by: unit）」の節）。
- note だけの行: 条件は note の文（`vNoteCell`。`mdAttr`、`SF.body`・`Pal.vInk2`。4.2）、期待結果は `検証対象外（note だけの行）`。
- 検証対象外のプラットフォームだけを指す行（`isOffPlatform`）: 条件・期待結果は分岐の行と同じに出し、帯の下の 1 行を `検証対象外（<why>）`（`<why>` はその行の `VRow.why`。章 02 の 6.4 の 3 の (a) `このアプリにないプラットフォーム向け` か (b) `この画面の対象外のプラットフォーム向け`。設計の決定 Q18）にする。

**4 項目は、表ではプラットフォームをまとめて 1 組、右の欄でプラットフォームごと。** 理由: 表の右の幅は帯 4 つ分（172 pt）で、プラットフォームごとに 12 個並べると条件と期待結果の幅が半分以下になり、3 段に積むと 55 行の表が 3 倍の高さになる。レビューで先に要るのは「どの項目が欠けているか」で、どのプラットフォームかは選んだ行で読めば足りる。プラットフォームで違いがあることは、帯の下の 1 行にプラットフォームの名前を出して隠さない。

- 帯の 4 項目は章 02 の `VRow.items`（プラットフォームと `alsos` をまとめたもの。章 02 の 6.4）をそのまま使う。この章では集め直さない。章 02 の 6.2 は検出の `not_applicable` を `unknown` にするので、テストの行の項目が `na` になることは無い（`na` は検証対象外の行だけ）。
- `naOnly`（理由の文に使う）: 行の `items.detect == .unknown` で、検出が `unknown` になった全部のプラットフォーム（`platforms` のうち `checks[p].detect == .unknown` のもの）で `results[p].detected == "not_applicable"` のとき、検出の項目が `naOnly` に入る。ほかの項目は入らない。
- 帯のマークは `vCheckMark(<その項目>, rowExcluded: state == .excluded)`（4.4）。検証対象外でない行に `na` は来ないので、検出が `not_applicable` の行の「検出」は `unknown` として枠だけ（未計測）で描かれる。
- 帯の下の 1 行（`SF.smallBold`）:

  | `VRow.state` | 文言 | 色 |
  |---|---|---|
  | `verified` | `4 項目すべて OK` | `Pal.vBlue` |
  | `ineffective` | `「検出」が欠けている` | `Pal.vOrangeText` |
  | `excluded`、`isOffPlatform` | `検証対象外（<why>）`（その行の `VRow.why`） | `Pal.vInk2` |
  | `excluded`、それ以外 | `検証対象外（テストなし）` | `Pal.vInk2` |
  | `broken`、テストが `ng` | `テストがない: iOS・Android`（`ng` のプラットフォーム。全部なら `テストがない`） | `Pal.vOrangeText` |
  | `broken`、それ以外 | `最新の実行で失敗: Web`（最新が `ng` のプラットフォーム） | `Pal.vOrangeText` |
  | `unmeasured` | `未計測: <項目>`（`VRow.items` が `unknown` の項目の名前を `仕様・テスト・検出・最新` の順に `・` でつなぐ。`naOnly` に入る項目は名前の後ろに `（適用できるミューテーションがない）`。例 `未計測: 検出・最新`、`未計測: 検出（適用できるミューテーションがない）`。未計測の行には `unknown` の項目が必ず 1 つ以上ある） | `Pal.vInk2` |

### 6.4 種類ごとの違い

見出しの部分（6.2）と右の欄はどの種類にもある。ページの節は次のとおり。節の見出しは `SF.h2`、件数を後ろに付ける（今の `h2(_:count:)` と同じ形）。

| 部品 | 節（上から） |
|---|---|
| ViewModel のメソッド（契約あり） | 分岐の一覧 → 別のテストで検証（by: unit） → 仕様にない分岐 → 検出されなかったミュータント → 雑音として数えていない分岐 |
| ヘルパークラス・アプリ全体（unitContracts あり） | ケースの一覧 → 仕様にない分岐 → 検出されなかったミュータント → 雑音として数えていない分岐 |
| 画面 | ケースの一覧（画面テスト） |
| API | レスポンスの一覧 |
| UseCase・Repository（呼び出し元のテストで検証） | 呼び出し元のテスト（呼び出し元が 1 つ以上のときだけ） → 仕様にない分岐 |
| 検証なし・分岐なし・未計測（メソッド、ヘルパークラス、UseCase、Repository） | 仕様にない分岐 → 雑音として数えていない分岐。どちらも無ければ文 `この部品には、一覧に出す分岐もケースもない。` |

中身が 0 件の節は出さない。

- **分岐の一覧**: 見出しの下に文を 2 つ。`レビューで読むのは「条件」と「期待結果」だけ。右の 4 項目がすべて揃っていれば、その分岐は検証済み。`（`SF.body`・`Pal.vInk2`）と、`4 項目: 仕様（spec に定義がある）／テスト（iOS・Android・Web 用を生成済み）／検出（ミューテーションテスト: わざとバグを入れるとテストが失敗する）／最新（最新の実装と同じハッシュでテストが成功している）`（`SF.small`・`Pal.vInk3`。プラットフォームの名前は有効なものだけ）。表は 6.3。
- **ケースの一覧**（単体テスト・共通処理テスト）: 文は `レビューで読むのは「ケース」と「意図」だけ。右の 4 項目がすべて揃っていれば、そのケースは検証済み。` と、上の 4 項目の文の「テスト」を `テスト（iOS・Android・Web 用のテストがある）` にしたもの。`head = ["", "ケース", "意図", "仕様\tテスト\t検出\t最新"]`、`fixed = [20, nil, nil, 172]`、`weights = [1, 1, 1.3, 1]`。列 1 はマークだけ、列 2 はケース名（`SF.mono`・`Pal.decl`）、列 3 は `notes`（意図。無ければ `—`）、列 4 は 6.3 と同じ。
- **ケースの一覧**（画面テスト）: 文は `画面テストはミューテーションテストの対象外。四角は最新の結果だけを表す（青: 成功、オレンジ: 失敗、グレーの枠: 未実行）。`。`head = ["", "ケース", "最新の結果"]`、`fixed = [20, nil, nil]`。列 3 は今の札（`.chips`）でプラットフォームごとに `iOS 成功`（`Pal.vBlue`）・`Android 失敗`（`Pal.vOrange`）・`Web 未実行`（`Pal.comment`）。4 項目の帯は出さない。
- **レスポンスの一覧**: 文は `定義されたレスポンスごとに、対応する分岐があるかを確認する。青い四角は、対応する分岐があるレスポンスを表す。`。`head = ["", "ステータス", "状態", "対応する分岐"]`、`fixed = [20, 80, nil, nil]`。状態は `verified` → `対応する分岐あり`、`excluded` → `検証対象外` と次の行に `by = "…"`・理由（`vReasonText`。4.2）、`broken` → `対応する分岐がない`、`unmeasured` → `未計測`（`notes` に理由があれば次の行に）。対応する分岐は `onSubmit 分岐 7`（`SF.mono`・`Pal.decl`）、無ければ `—`。4 項目の帯は出さない。
- **別のテストで検証（by: unit）**（設計の決定 Q17）: `part.elsewhere` の行（`excludedOutcomes` のうち `by: "unit"`。章 02 の 4.7 の 2）。はじめは畳んである（`h2(folded: true)`）。見出しは `別のテストで検証（by: unit）` に件数。文は `別のテスト（単体テスト）で検証されているため、分岐テストを作らない結果。四角にも数にも入れない。`。`head = ["操作", "ステータス", "理由"]`、`weights = [1, 0.6, 2]`。列 1 は `api.<op>`（`SF.mono`・`Pal.decl`）、列 2 はステータス（`SF.mono`）、列 3 は `excluded.reason`（`vReasonText`。空なら `—`）。行の項目は 6.1 の表の `vrow`（Enter で spec のその行）。
- **呼び出し元のテスト**: 文は `専用のテストはない。次のメソッドのテストが、この部品をモックにせず実コードのまま実行する。`。`head = ["呼び出し元", "分岐テスト"]`。1 行 = 呼び出し元の部品。列 1 は `name`（`SF.monoBold`・`Pal.decl`）、列 2 は `.marks`（その部品の `rows` のマークを全部）。
- **仕様にない分岐**: 文は `コードに分岐があるのに spec に定義がなく、どのテストでも実行されない。テストの追加か、分岐の削除を依頼する。`。`head = ["", "場所", "種類", "コード", ""]`、`fixed = [20, nil, nil, nil, 70]`、`weights = [1, 1, 1, 2, 1]`。列 1 は `ring`、列 2 は `RegisterViewModel.ts:60`（ファイル名と行。`SF.mono`）、列 3 は種類（下の表）、列 4 は抜粋（`SF.monoSmall`、1 行、120 文字で切る）、列 5 はプラットフォームの札（`iOS`・`Android`・`Web`。今の中立の札 `Pal.chip`）。行は `unspecified` の並び（プラットフォームの順、記録の順）で、見出しの件数の後ろに 5.4 のプラットフォームごとの数（`仕様にない分岐 2（Web 2）`）。`tags` に `defensive` があれば文字を `Pal.vInk3` にし、列 3 の後ろに `（到達しない前提）`。21 行目からは今の「ほか N 件」で畳む（`foldAfter: 22`）。

  | `kind` | 種類の文言 |
  |---|---|
  | `if-then` | `if の中` |
  | `if-else` | `else の中` |
  | `if-implicit-else` | `if が成り立たないとき（else なし）` |
  | `switch-case` | `switch の case` |
  | `switch-default` | `switch の default` |
  | `guard-else` | `guard の else` |
  | `catch` | `catch` |
  | `ternary-then` | `三項演算子の真の側` |
  | `ternary-else` | `三項演算子の偽の側` |
  | `logical-rhs` | `&&` ・ `\|\|` の右辺 |
  | `closure` | `クロージャ` |
  | `line-partial` | `行の一部（どの側かは分からない）` |

- **検出されなかったミュータント**: 文は `この部品の範囲に入れたバグのうち、どのテストも失敗しなかったもの。`。`head = ["演算子", "場所", "変更", "結果", ""]`。列 1 は演算子（下の表）、列 2 は `ファイル名:行`、列 3 は `<before> → <after>`（`SF.monoSmall`、それぞれ 40 文字で切る）、列 4 は `survived` → `テストで実行されたが、どのテストも失敗しない`、`no_coverage` → `どのテストも実行しない`、列 5 はプラットフォームの札。`foldAfter: 12`。

  | `operator` | 文言 |
  |---|---|
  | `guard_off` | `guard_off（早期 return を無効にする）` |
  | `cond_negate` | `cond_negate（条件を反転する）` |
  | `rel_swap` | `rel_swap（比較演算子を入れ替える）` |
  | `logic_swap` | `logic_swap`（`&&` と `\|\|` を入れ替える） |
  | `literal` | `literal（定数を入れ替える）` |
  | `field_drop` | `field_drop（状態の書き込みを 1 つ落とす）` |
  | `call_drop` | `call_drop（呼び出しを 1 つ落とす）` |

- **雑音として数えていない分岐**: はじめは畳んである（`h2(folded: true)`）。`head = ["場所", "種類", "コード", "理由"]`。理由は `VUnspec.suppressed`。件数にも四角にも数えない。

### 6.5 右の欄: テスト範囲

上から（左右の余白 16。5.9 と同じ。間 10）。

1. `テスト範囲`（`SF.h2`）。
2. 文（`SF.body`・`Pal.vInk2`）: `このテストが実コードで動かす部品と、モックに置き換える部分。` 分岐の行を選んでいるときは続けて `分岐 3 のテストで実行される部品を強調している（spec の操作と構成図の線から推定）。`
3. 破線の箱（`Pal.vBlue` の 2 pt の破線 `[6, 4]`、角 14、地は `Pal.vBlue.withAlphaComponent(0.08)`、余白は上下 10・左右 12）:
   - `範囲内: 実コードで動く`（`SF.smallBold`・`Pal.vBlue`）。
   - `scope.real` の部品を列の順に 1 行ずつ（余白 上下 8・左右 12、角 8、枠 1.5 pt）。行と行の間に `↓`（`SF.small`・`Pal.vInk3`、中央）。左に `name`（`SF.bodyBold`）と短い種類（`ViewModel`・`UseCase`・`ヘルパークラス`・`Repository`・`画面`。`SF.small`・`Pal.vInk2`）、右にマークの文字（`SF.smallBold`）。
   - 強調する行: 地 `Pal.bg`、枠 `Pal.fg`、マークの文字 `分岐 3 で実行`（`Pal.vBlue`）。強調しない行: 地 `Pal.vFadeTop`、枠 `Pal.vFadeLine`、マークの文字なし。
   - **強調する部品**（分岐の行 `R` を選んでいるとき）: この部品 `P` 自身と、`R.ops` のうち `called == true` の操作 `o` それぞれについて、`o` の API の部品 `A`（`P.scope.mocked` のうち `op == o` の要素の `apiPart`。無ければその操作は数えない）への道の上にある `scope.real` の部品。「道の上にある」= `vs.edges`（宣言・推定の両方。向きのとおり）で `P` から `X` へ、`X` から `A` へたどり着ける。共有アプリの `onSubmit` の分岐 4（`api.createUser` を呼ぶ）では `onSubmit`・`RegisterUseCase`・`UserRepository`、分岐 3（操作を挙げない）と分岐 1（`not-called`）では `onSubmit` だけ。行を選んでいないとき、分岐の行でないときは、すべて強調の見た目でマークの文字なし。
   - 章 02 の 4.8 では、メソッドから UseCase への線は推定の線で、メソッドから Repository への宣言の線は UseCase を通る道があれば外されるので、宣言の線だけでは `onSubmit` から先へたどれない。そのため推定の線も使う。強調は「このテストで実行されるはず」の推定で、行ごとのカバレッジ（記録に無い）ではない。
   - `scope.measured` でないとき: 箱の中は `未計測（生成の仕様では HTTP だけがモック）`（`SF.small`・`Pal.vInk2`）と、5.6 の表の `S` の部品を強調しない見た目で。
4. `scope.mocked` があれば `↓ ここから先はモック`（`SF.smallBold`・`Pal.vInk3`、中央）と、モック 1 つごとに破線 `[4, 3]` の行（地 `Pal.bg`、枠 `Pal.fg` 1.5 pt）: `モック`（`SF.bodyBold`）＋ `POST /members のレスポンス（default・error_409・error_422・error_503）`（`SF.small`・`Pal.vInk2`）。右のマークの文字は、`R.ops` に `(その操作, true)` があれば `分岐 3 で実行`（`Pal.vBlue`）、`(その操作, false)` があれば `呼ばれない`（`Pal.vInk3`）、無ければなし。
5. `Pal.chromeLine` の線の下に `範囲外: 別のテストで検証`（`SF.smallBold`・`Pal.vInk3`）と行（左 `SF.body`、右 `SF.bodyBold`・`Pal.vBlue`）: 画面の部品に行があれば `画面の描画` — `画面テスト`、`scope.appStatuses` があれば `401・426 の共通処理` — `共通処理テスト`。どちらも無ければ 5 を出さない。

メソッド以外の部品では 3 の箱の中が変わる: 単体テスト・共通処理テストは自分の 1 行だけ、API は `なし（定義と分岐の照合のみ）`、画面は列 0〜3 の部品（マークの文字なし）。

### 6.6 右の欄: 選択中の行の検証結果

テスト範囲の下、`Pal.chromeLine` の線で区切る。見出し（`SF.h2`）は行の種類で `選択中の分岐の検証結果`・`選択中のケースの検証結果`・`選択中のレスポンスの検証結果`。行を選んでいないときは見出しの下に `行を選ぶと、ここに検証結果が出ます`（`SF.small`・`Pal.vInk3`）だけ。

同じ検証結果を、左の一覧の選んだ行のすぐ下にも出す（6.8）。左は右の欄より短く、出す項目と順は 6.8 の 2。見出しより後の中身は、6.8 の 6 の `vResultBody` で作る。

項目は「名前（`SF.body`・`Pal.vInk3`、左の列。幅は最も長い名前）＋ 値（右の列）」、間は 8 pt。

1. 先頭: 枠の札（`Pal.fg` の 1 pt、角 4、高さ 18、`SF.smallBold`）に 6.1 の表の行の呼び名（`分岐 3`、`ケース <名前>`、`レスポンス 201`、`500（検証対象外）`）と、`<vKVLine(when)> → <vKVLine(then)>`（`→` の後ろは `SF.bodyBold`、3 行まで）。`notes` があればその下に（`vPanelNote`。`mdAttr`、色は `Pal.vInk2`。4.2）。
2. `ミューテーション`: プラットフォームごとに 1 件。

   | `results[platform].detected` | 値 |
   |---|---|
   | `yes` | `Web: guard_off（早期 return を無効にする） RegisterViewModel.ts:58`、次の行に `「<before>」→「<after>」`（`SF.monoSmall`、それぞれ 60 文字で切る） |
   | `no` | `Web: 試したミュータント 4 件のどれでも、この行のテストは失敗しなかった` |
   | `not_applicable` | `Web: 未計測（適用できるミューテーションがない）`（設計の決定 I5） |
   | `unknown`、または記録は最新だがこの行のキーが記録に無い（`detected` が nil で、ミューテーションの記録が `fresh`） | `Web: 未計測（未実行）`。ただし、その記録が途中で打ち切られたもの（`complete` が偽。章 02 の `incomplete`）なら `Web: 未計測（未実行。ミューテーションテストが途中で打ち切られた）` |
   | nil（そのプラットフォームの mutation が fresh でない） | `records[platform].mutation` が `missing` なら `Web: 未計測（記録がない）`、`stale` なら `Web: 未計測（記録が古い）`、`unreadable` なら `Web: 未計測（記録を読めない）` |

3. `バグを入れた結果`: プラットフォームごとの札（高さ 20、左右の余白 8、角 6、`SF.smallBold`、間 6、折り返す）と、その下に判定の 1 行（`SF.bodyBold`）。

   | `detected` | 札 | 見た目 |
   |---|---|---|
   | `yes` | `iOS 失敗` | 地 `Pal.vBlue`、文字 `Pal.vOnBlue` |
   | `no` | `iOS 成功のまま` | 地 `Pal.bg`、枠 `Pal.vOrange` 2 pt、文字 `Pal.vOrangeText` |
   | テストが無い（`checks[platform].test == .ng`） | `iOS テストなし` | 地 `Pal.chip`、文字 `Pal.chipText` |
   | `not_applicable`・`unknown`・nil | `iOS 未計測` | 地なし、枠 `Pal.vGrey` 1.5 pt、文字 `Pal.vInk2` |

   札は上の表を上から見て最初に当てはまる行（テストが無いときは `detected` によらず `テストなし`）。

   | 札の並び | 判定 | 色 |
   |---|---|---|
   | すべて失敗 | `3 プラットフォームとも失敗（バグを検出できている）`（1 つなら `Web で失敗（バグを検出できている）`） | `Pal.vBlue` |
   | すべて成功のまま | `3 プラットフォームとも成功のまま（バグを検出できていない）`（1 つなら `Web で成功のまま（バグを検出できていない）`） | `Pal.vOrangeText` |
   | すべてテストなし | `検証していない` | `Pal.vInk2` |
   | すべて未計測 | `未計測` | `Pal.vInk2` |
   | 混ざっている | `失敗: iOS・Android ／ 成功のまま: Web`（失敗、成功のまま、テストなし、未計測の順で、あるものだけ） | 成功のままがあれば `Pal.vOrangeText`、無ければ `Pal.vInk2` |

4. `ミューテーションの実行`: プラットフォームごとに `Web 12/02 10:20`。打ち切られた記録は後ろに `（時間の上限で打ち切り。残りは未計測）`。無ければ `iOS 記録なし`、古ければ `Android 記録が古い`、読めなければ `iOS 記録を読めない`。（モックの「実装前の失敗」の代わり。）
5. `最新の実行`: プラットフォームごとに 1 行。

   | 記録 | 値 |
   |---|---|
   | 最新・成功 | `Web: 成功（ハッシュ 25e9879、12/02 10:14）` |
   | 最新・失敗 | `Web: 失敗（ハッシュ 25e9879、12/02 10:14）`、次の行から `failure`（`SF.monoSmall`、4 行まで） |
   | 最新・テストが無い | `iOS: テストがない` |
   | 最新・スキップ | `Web: スキップ` |
   | 古い | `Android: 記録が古い（12/01 18:02 の結果。入力ファイルが変わっている）` |
   | 無い | `iOS: 記録なし` |
   | 読めない | `iOS: 記録を読めない` |
   | 最新だが、記録にこの行が無い（`test == nil`） | `Web: 記録にこの行がない` |
   | 対象外の行 | 1 行だけ `この分岐のテストはない` |

   「最新」「古い」「無い」「読めない」は `records[platform].run`（アプリ全体の部品は `appRecords`）。

6. `4 項目`: 1 行目に項目の名前（`仕様`・`テスト`・`検出`・`最新`、`SF.smallBold`・`Pal.vInk3`、帯の位置にそろえる）、続けてプラットフォームごとに「名前（`SF.body`、幅 64）＋ 帯 4 つ」。
7. 対象外の行: 箱（枠 `Pal.fg` 1.5 pt、角 10、余白 上下 10・左右 12）に `除外理由`（`SF.bodyBold`）、`by: <excluded.by>`（`SF.mono`。例 `by: unreachable`、`unreachedOps` の行は `by: unreachedOps`）、理由（`excluded.reason` を `vReasonText` で。空なら出さない）。検証対象外のプラットフォームだけを指す行（`isOffPlatform`）は、`除外理由` の下にその行の `VRow.why`（`このアプリにないプラットフォーム向け` か `この画面の対象外のプラットフォーム向け`）だけ（設計の決定 Q18）。note だけの行は `note だけの行` だけ。
8. `alsos` があるとき `alsoStatuses`（`SF.h4`）と、1 つごとに「マーク ＋ `429` ＋ 状態の名前」。
9. `spec の該当箇所`（`SF.h4`）と、等幅の箱（地 `Pal.bgGen`、角 8、余白 上下 10・左右 12、`SF.monoSmall`）に `specText` の先頭 14 行。続きがあれば `… ほか n 行（Enter で spec へ）`。

行の種類ごとに出す項目:

| 行 | 出す項目 |
|---|---|
| 分岐、単体テスト・共通処理テストのケース | 1〜9（7 は対象外の行だけ） |
| 対象外の行（除外・`unreachedOps`・検証対象外のプラットフォーム向け）、note だけの行 | 1、5、6、7、9 |
| 画面テストのケース | 1、5（`成功`・`失敗`・`未実行` と日時。ハッシュは出さない）、`画面テストはミューテーションテストの対象外`（`SF.small`・`Pal.vInk3`） |
| レスポンス | 1、`状態`（プラットフォームごとに 1 行、下）、7（検証対象外のとき） |
| `part.elsewhere` の行 | 1、7（`by: unit` と理由）、9 |
| 仕様にない分岐、雑音 | 札 `仕様にない分岐`（雑音は `数えていない分岐`）、`場所`、`種類`、`抜粋`（5 行まで）、`プラットフォーム`、雑音は `理由` |
| ミュータント | `演算子`、`場所`、`変更前`、`変更後`、`結果`、`プラットフォーム` |
| 呼び出し元 | その部品の 5.9 の 5（検証結果の 1 文） |
| 見出しの部分・節・文・「ほか N 件」 | 見出しの下に `行を選ぶと、ここに検証結果が出ます` だけ |

**レスポンスの行の `状態`**: プラットフォームごとに `results[platform].state` で、`Web: 対応する分岐あり（onSubmit 分岐 4）`（`responseOf` があるとき。無ければかっこを付けない）、`Web: 検証対象外`、`Web: 対応する分岐がない`、`Web: 未計測（<results[platform].why>）`。`records[platform].api == .stale` のときは `Web: 未計測（OpenAPI の文書が記録と違う）`（= その行の `results[platform].why` をそのまま出す形）。

### 6.7 飛び先

`verifyActivate()`（Enter・ダブルクリック）、`verifyJump() -> Bool`（`b`・`⌘` クリック）、`verifyTestJump()`（`T`）。

| 選んでいるもの | Enter | `b` | `T` |
|---|---|---|---|
| 構成図の部品 | 部品の詳細を開く | 実装: `impl` のプラットフォームごとの `(rel, startLine)`。`impl` が空なら `fallback`（今の `specJump` に任せる） | `tests` のプラットフォームごとの場所 |
| 「契約のないメソッド」の行 | 開閉 | 警告音 | 警告音 |
| 分岐・ケースの行 | spec のその行（生の JSON） | そのプラットフォームに `killer` があれば `(killer.rel, killer.line)`、無ければ部品の実装 | `results[platform].testLoc` |
| 対象外の行・note だけの行・`part.elsewhere` の行 | spec のその行 | 部品の実装 | 警告音 |
| レスポンスの行 | `responseOf` に分岐があれば、その分岐の行を選んだ部品の詳細を開く（下の「レスポンスから分岐へ」）。無ければ spec のその行 | OpenAPI の操作（`fallback` = `.api`） | 警告音 |
| 画面テストのケース | テストのファイルのその行 | レイアウトのファイル | テストのファイルのその行 |
| 呼び出し元の行 | その部品の詳細を開く | その部品の実装 | その部品のテスト |
| 仕様にない分岐・ミュータント・雑音の行 | コードのその行 | コードのその行 | 警告音 |
| 見出しの部分・節の見出し・文 | spec の、部品の行 | 部品の実装 | 部品のテスト |
| 「ほか N 件」の行（`fold`） | 開閉（今の `SpecHost.activate` のまま。2.3） | 警告音 | 警告音 |
| 読み込み中・作れない・部品がない（8.1）のページ | 警告音 | 警告音 | 警告音 |

- **レスポンスから分岐へ**: `responseOf = (method, branch)` で `branch` が nil でないとき、`vs.parts` のうち `kind == .method` で `name == method` の部品 `M` を探し、`M.rows` のうち `kind == .branch` で `VRow.branch == branch` の行 `R` を探す。両方あれば `openPart(app:screen:part: M.id, name: M.name, row: R.key, change: d.vChange)`。`M` が無ければ警告音、`R` が無ければ行を指定せずに `M` の詳細を開く。

- 「spec のその行」は今の `specEnter` と同じ動き: 今のページを `recordPage()` で積み（2.5）、`specPreferRaw` に（プロジェクトと `rel` の組の `specRawKey` で）入れ、`openRawSpec(specRel, line: specLine, frac: 0.3)`。
- `b` と `T` は場所を `Hit`（`rel`・`line`・`text` = プラットフォームの名前）にして、`ios`・`android`・`web` の順で今の `openHits` に渡す（1 件目を開き、2 件以上なら下に選ぶ一覧）。題は `onSubmit の実装`・`onSubmit 分岐 3 の実装`・`onSubmit 分岐 3 のテスト`。移る前のページは `openFile` が `recordPage()` で積む（2.5）。
- 構成図で右の欄に右クリックした部品が出ているとき（章 11 の 5k.3）は、`verifySelection()` がその部品（`.part`）を返すので、Enter・`b`・`T`・ヒント（と依頼 G のチャット）はその部品に向く。`verifyJump`・`verifyTestJump`・`verifyLocation`（`e`・`y`・`g`）・`peekSpecItem`（`w`・「… 続きを表示」）・`SpecHost.activate`（選択が無いときと、「契約のないメソッド」の行を選んでいるときの Enter）も同じ項目（`vp.panelItem(v)`）を見る。`b` で場所が無く `target` があれば、その部品の行き先（`specJump(s)`）。選択が無くても `T` はその部品のテストへ行く。
- この節の「検証ページ」は `code.current?.visual?.verify != nil`（構成図・部品の詳細）だけを指す（5.3）。`.review` では `verifyJump` は false（`specJump` が `reviewJump()` を呼ぶ。章 04）、`verifyHint` は nil、`verifyTestJump` は警告音だけ（ヒントは入れない）。
- `verifyJump` は、検証ページでなければ false。場所が 1 つも無く、その項目（`panelItem`。右の欄の部品か選択）に `target` があれば、`specJump(s)` を呼んで true（`specJump` が `fallback` を探す）。false になるのは、部品の詳細のレスポンス・ケースの行で `target` があるときだけ。場所も `target` も無ければ警告音で true。
- `verifyTestJump()`: 検証ページでなければ警告音だけ（ヒントは入れない）。構成図で選択も右の欄の部品も無ければ警告音だけ（ヒントは入れない。11 の 5h.5・5k.3）。検証ページで場所が無いときは警告音、`hoverHint = "テストがありません"`、`updateStatus()`。
- ステータスバーのヒント `verifyHint() -> String?`（検証ページでなければ nil）。`b` の部分 = 場所があれば `b → RegisterViewModel.ts:51`（`<ファイル名>:<行>`。2 件以上なら後ろに ` ほか n`）、場所が無く `target` があれば `b → 実装を探す`、どちらも無ければ無し。`T` の部分 = テストの場所があれば `T → テスト`。部分（`Enter →`・`b →`・`T →`）は空でないものだけを `  ·  ` でつなぐ（`VText.hintJoin`）。キーは «item.open»・«jump.binding»・«jump.test»（3.5.5）。部分が 1 つも無ければ空の文字（nil にしない。nil は「検証ページでない」の意味）。
  - 構成図の部品: `Enter → 部品の詳細` ＋ `b` の部分 ＋ `T` の部分。
  - 「契約のないメソッド」の行、「ほか N 件」の行: `Enter → 開閉`。
  - spec の行へ行く行（分岐・ケース・対象外・note・`part.elsewhere` の行、レスポンスで分岐の無いもの）: `Enter → spec の行` ＋ `b` の部分 ＋ `T` の部分。
  - レスポンスで分岐のあるもの: `Enter → onSubmit 分岐 4` ＋ `b` の部分。
  - 画面テストのケース: `Enter → <ファイル名>:<行>` ＋ `b` の部分 ＋ `T` の部分。
  - 呼び出し元の行: `Enter → onSubmit の詳細` ＋ `b` の部分 ＋ `T` の部分。
  - 仕様にない分岐・ミュータント・雑音の行: `Enter → RegisterViewModel.ts:60` ＋ `b` の部分。
  - 見出しの部分・節の見出し・文: `Enter → spec の行` ＋ `b` の部分 ＋ `T` の部分。
  - 構成図で選択なし: `↑↓ j k → 部品を選ぶ`（`VText.hintPick`）。
  - 構成図で右の欄に右クリックした部品（選択があってもなくても。章 11 の 5k.4）: `Enter → RegisterUseCase の詳細`（`VText.hintDetail(<名前>)`）＋ その部品の `b` の部分 ＋ `T` の部分。
  - 読み込み中・作れない・部品がないのページ: 空文字。
- 部品の詳細の見出しの `… 続きを表示`（6.2）のクリックは `verifyShowMore()`。選択は変えずに、見出しの部分の全文を `w` と同じ表示で開く（`peekSpecItem(<見出しの部分の添字>)`）。

### 6.8 一覧の行の下: 選んだ行の検証結果

部品の詳細では、左の一覧で選んでいる行のすぐ下に、その行の検証結果を出す。目を右の欄へ動かさずに、その行が何を確かめていて、最新の実行がどうだったかを、ひと目で読めるようにするためである。出すのは選んでいる 1 行の下だけ。右の欄（6.5・6.6）は今のまま。右の欄を出さない狭い幅（5.9）でも出す。

1. **出す行**
   - 選んでいる項目の `kind` が `vrow`・`vunspec`・`vnoise`・`vmutant`・`vcaller` のとき。
   - 当たる表は 9 つ: 分岐の一覧、別のテストで検証（by: unit）、ケースの一覧（単体テスト・共通処理テスト）、ケースの一覧（画面テスト）、レスポンスの一覧、呼び出し元のテスト、仕様にない分岐、検出されなかったミュータント、雑音として数えていない分岐。
   - 見出しの部分・節の見出し・文・「ほか N 件」を選んでいるときは出さない。

2. **中身**: 6.6 のうち、その行の種類の項目を、同じ関数・同じ字・同じ色で出す。ひと目で読めるように、右の欄より短くする。
   - 番号の付いた項目の順: 5 `最新の実行` → 3 `バグを入れた結果`（札と判定の 1 行）→ 2 `ミューテーション` → 6 `4 項目` → 7 `除外理由` → 8 `alsoStatuses`。7・8 はあるときだけ。
   - 出さないもの:
     - 4 `ミューテーションの実行` と 9 `spec の該当箇所`。spec は `Enter` で開く。
     - 1 の札。
     - `<when> → <then>`: `kind` が `branch`・`note` の行（表の行が出している）。
     - `notes`: `kind` が `branch`・`note`・`unitCase` の行（表の行が出している）。
     - 仕様にない分岐・雑音の札。
     - 6.6 の見出しと `行を選ぶと、ここに検証結果が出ます`。
   - `<when> → <then>`・`notes` の後の 4 pt の空きは、書いたものがあるときだけ。

   | 行 | 出す項目（上から） |
   |---|---|
   | 分岐 | 5、3、2、6、8 |
   | 単体テスト・共通処理テストのケース | `<when> → <then>`、5、3、2、6、8 |
   | 対象外の行、note だけの行 | （`kind` が `excluded` なら `<when> → <then>`・`notes`）、5、6、7、8 |
   | 画面テストのケース | 名前と値の組 `説明` と `最新の実行`（5 と同じ値。名前の列をそろえる）。その下に `画面テストはミューテーションテストの対象外`（`SF.small`・`Pal.vInk3`）。`説明` はケースの `notes`（`descriptionFile` の `summary` と `description` が両方あれば、`summary`、改行、`description` の順）で、`mdAttr`（`Pal.fg`）で描く（右の欄と同じく `**` と `` ` `` を消す。4.2）。無いときは、`テストのファイルに書かれていない`。`descriptionFile` を書いているのに使えないときは、`説明のファイル（<値>）を読めない`、または `説明のファイル（<値>）に summary が書かれていない`。どれも `Pal.vInk3`（`sa` のまま、パスを書いたとおりに出す） |
   | レスポンス | （`<when> → <then>`・`notes`）、`状態`、7（検証対象外のとき） |
   | `part.elsewhere` の行 | （`<when> → <then>`・`notes`）、7（右の欄と同じく、`by:` と理由） |
   | 仕様にない分岐、雑音 | `場所`、`種類`、`抜粋`、`プラットフォーム`、雑音は `理由` |
   | ミュータント | `演算子`、`場所`、`変更前`、`変更後`、`結果`、`プラットフォーム` |
   | 呼び出し元 | その部品の 5.9 の 5（検証結果の 1 文） |

   - 値は検証結果の幅で折り返し、行の数では切らない。
   - 切るのは 6.6 が切る所だけ: `<when> → <then>` は 3 行、2 の変更前・変更後は 60 文字、5 の失敗の文は 4 行。
   - 説明は行の数では切らない（右の欄の `notes` と同じく、`mdAttr` の決まり（1 行 4000 文字・Markdown の形）に従う）。

3. **置き方**（`layoutTable`、セルを置いた後）
   - 左端 `bx`: `t.fixed` の 1 つ目に値があれば 2 列目の左端、無ければ `x0 + 16`。
   - 幅: `min(x0 + W - bx, 760)`。
   - 行の下端に `Pal.chromeLine` の 0.5 pt の線を引き、中身は行の下端 + 8 から置く。
   - 高さは「中身の下端 − 行の下端」を切り上げて + 2。行の下の線・行の矩形・次の行の位置は、その高さだけ下がる。
   - 行の矩形が検証結果を含む。なので、選択の帯と左の棒は両方にかかり、検証結果の上を押してもその行を選ぶ。
   - 木の段の線は行の高さのまま。
   - 中身は `VerifyPage.under` に `VOp` の列で持ち、`draw` が prims の後に `vDraw` で描く。

4. **選択が動いたとき**: 部品の詳細では、選択が変わるたびにページ全体を配置し直す（`VerifyPage.laidSel` が `sel` と違えば配置し直す）。
   - キー（`reveal` が真で `frac` が無い）: 送りの位置はそのままで配置し直す。続けて、行と検証結果を合わせた矩形が画面の上下 8 pt の内側に全部入っていれば送らない。入っていなければ、矩形の高さが画面の 6 割以下なら行の上端を上から 3 割に、超えれば上から 12 pt に置く（`SpecHost.select` の reveal。ページの端では、そこまで）。
   - キーで選択が変わらないとき（最後の行で `j`、`Home` を 2 回、ほかに当たる項目の無い検索の `n` など）: 配置し直さない。行と検証結果を合わせた矩形が少しでも画面に見えていれば送らない。何も見えていなければ、前の規則で、行だけが見えるように送る（同じ規則を、検証結果を含まない行だけの矩形で見る）。ホイールで長い検証結果を読んでいて行が上に隠れたときに、キーを押しても行の所へ戻されないようにするため。
   - クリック: 押した行が画面の同じ高さに残るように配置し直す（`relayoutIfNeeded` の基準）。ページの上端・下端で止まるときは、そこまで。
     - そのうえで、検証結果の下端が画面の下から 8 pt の内側に無ければ、入るだけ下へ送る。
     - 行の上端は、上から 8 pt より上へは送らない。
   - `frac` 付き: 今のまま。
   - 選択が変わらない `reveal` が偽の `select`（最初に開いたとき、作り直しの持ち越し）: 配置し直さず、送らない。
   - 選んだ項目の矩形が `.zero` のとき（畳んだ節の中）: 配置し直さない。選択は、今と同じく、幅か畳みが変わるまで移らない。
   - 前に出ていないタブで選択だけが変わったときは、次に描くときに配置し直す。
   - 畳みで選択が近くの項目へ移ったときは、もう 1 回配置する。

5. **ダブルクリック**: 2 回目のクリック（pointer.jump でない。3.5.7）は当たり判定をし直さない。
   - 1 回目のクリックで選んだ項目に、`Enter` と同じ動きをする。`SpecCanvas.clickItem` が、1 回目のクリックの項目（何も無い所なら nil）と時刻とページ（`SpecVisual`）を持つ。
   - 1 回目が何もない所なら、2 回目も何もしない。
   - 1 回目を使うのは、2 回目の時刻が、1 回目を離した時刻から `NSEvent.doubleClickInterval` 以内で、ページが同じときだけ。違うとき（窓が手前に無くて 1 回目が届かなかった、別のページだった）は、前の形で、当たった行を選んで開く。
     - `clickItem` の時刻は、押した時刻で入れ、その押しを離したとき（`SpecCanvas.mouseUp`。`clickItem` を作った押しの離しだけ）に離した時刻へ替える。1 回目を長めに押しても、システムは 2 回目を `clickCount` 2 にするので、押した時刻から数えると当たり判定し直しに入り、1 回目で動いた行の別の spec が開くことがあるため。
   - `SpecHost.show` と、早く返る所（`… 続きを表示` の行、ズームのボタン）では、`clickItem` を消す。構成図の右クリックと ⌃クリック（依頼 H）では、`clickItem` と「関連する部品のみ表示」のボタンの 1 回目（`relatedPress`）を消す。
   - 1 回目で開閉する行（畳みの行（`kind` が `fold`）と、畳みのある見出しの行（`kind` が `section`。by: unit の見出しも）。`opensOnClick`）は、2 回目では開かない（`activate` しない）。1 回目で開閉しているので、開いてすぐ閉じたり、畳んだ後に生の spec へ移ったりしないようにするため。`… 続きを表示` の行と同じ。
   - 1 回目が届かなかったとき（窓が後ろ）は、これらの行のダブルクリックは選ぶだけ（開閉も `activate` もしない）。

6. **作り**
   - 6.6 の見出しより後の中身は、自由関数 `vResultBody(_ wr: VOpWriter, _ v: SpecVisual, _ vp: VerifyPage, rowCall: ((VRow) -> String)?)` が作る。
   - 右の欄は、`rowCall` に行の呼び名を作る関数を渡す。左は nil を渡す。
   - 左か右かは、この関数の中の 1 か所（`left = rowCall == nil`）で決める。番号の付いた項目の順もそこで決める（左は 5・3・2・6・7・8、右は 2〜9）。
   - `part.elsewhere` の行の 7 は、左も右も、今の右の欄と同じ形（`by:` と理由）で書く。
   - `vPairs` は、値を薄く出す組の番号 `dim` を受ける。`rich` の組は、値をその `NSAttributedString` のまま出す（画面テストのケースの説明。4.2）。

7. **変えないもの**: 表の列・見出し・行の並び・ほかの行、右の欄、最初の選択（6.1）、キーの意味、飛び先（6.7）、パンくず、`w`、構成図・凡例・spec と OpenAPI のページ・変更のレビュー。ただし、構成図の「契約のないメソッド」の行のダブルクリックは、1 回目の開閉だけで `Enter` にはしない（`opensOnClick` がその行にも当たる。5.7 の 4）。

## 7. 凡例

ヘルプと同じオーバーレイに載せる。実際の描画と同じ関数（`drawVMark`、`drawVBox`）で見本を描く。

**`Overlay`（`App.swift:123`）に足すもの**

```swift
var content: NSView? { didSet { oldValue?.removeFromSuperview(); if let c = content { addSubview(c) }; needsLayout = true } }
var contentHeight: CGFloat = 0
```

- `layout`（`:187`）: `content?.frame = NSRect(x: 16, y: 40, width: bounds.width - 32, height: bounds.height - 70)`、`scroll.isHidden = bodyText != nil || content != nil`。
- `move`（`:213`）: 先頭に `if let l = content as? LegendView { l.scroll(by: CGFloat(d) * 40); return }`。

**`openLegend()`**（`Sources/VerifyLegend.swift`）

1. `overlay?.kind == "legend"` なら `closeOverlay()` して終わり。
2. `Overlay(kind: "legend", title: "凡例 — どのページでも、同じ形は同じ意味を表す。", withInput: false, hintText: "↑↓ / j k で送る · l か Esc で閉じる")`、`preferredWidth = 960`。
3. `LegendView` を `content` に入れて `present`。`LegendView.build(width: o.frame.width - 32, platforms:)`（プラットフォームは、表示中の検証ページの `VScreen.platforms`、無ければ 3 つ全部）の後、`o.contentHeight = lv.contentH`、`o.frame = overlayFrame(o)`。

**`LegendView`**: `VerifyPanel` と同じ作り（描く命令の並び、`clipsToBounds`、自分で縦に送る `offset`・`scrollWheel`・`scroll(by:)`）。地は塗らない（オーバーレイの地 `Pal.overlay` が見える）。幅 `w >= 840` なら 2 列（列の幅 `(w - 24) / 2`、左の列に節 1〜3、右の列に節 4〜6）、それより狭ければ 1 列。節は「題（`SF.h2`）、10 pt、中身、22 pt」。`contentH` は高い方の列の高さ。

**節 1 `部品: 実装と検証のセット`**: 見本の箱 3 つ（幅 150、通常の大きさ、4.5 と同じ描き方）を横に並べ（入らなければ折り返す）、それぞれの下に文（`SF.body`）。

| 見本 | 文 |
|---|---|
| 上段 `メール入力`／`onEmailChanged`、下段 `分岐テスト` と青い四角 4 つ | **通常の部品**: 上段が実装、下段がその検証（テスト）。2 段で 1 つの部品。 |
| 上段 `全角→半角変換`／`EmailNormalizer`、下段（縞）`検証なし`／`仕様にない分岐: Web 2`（構成図の箱と同じ書き方。5.4） | **検証なし**: 分岐があるのに、専用のテストがない実装。構成図では常に強調表示する。 |
| 上段 `登録処理`／`RegisterUseCase`、下段 `呼び出し元のテストで検証`／`onSubmit のテスト範囲内` | **呼び出し元のテストで検証**: 専用のテストはない部品。呼び出し元のテストが、モックにせず実コードのまま実行する（記録の範囲で確かめる）。 |

**節 2 `分岐の検証状態: 四角 1 つが分岐 1 件`**: 4 列の表（マーク、状態、意味、レビューでの対応。見出しは `SF.smallBold`・`Pal.vInk3`）。

| マーク | 状態 | 意味 | レビューでの対応 |
|---|---|---|---|
| `solid` | 検証済み | 検証の 4 項目（仕様・テスト・検出・最新）がすべて揃っている | 仕様を読むだけ |
| `half` | テストが効いていない | テストはあるが、バグを入れても失敗しない（「検出」が欠けている） | テストの修正を依頼 |
| `alert` | テストなし・失敗 | テストが欠けている、または最新の実行で失敗している | テストの追加か、実装の修正を依頼 |
| `hollow` | 未計測 | 記録がない、入力ファイルのハッシュが変わっていて検出か最新を判定できない、または適用できるミューテーションがない | `jsonui-test verify run` と `jsonui-test verify mutate` を実行 |
| `hatch` | 検証対象外 | spec で理由を付けて除外した（excludedOutcomes・unreachedOps）、note だけの行、またはこのアプリにないプラットフォーム向けの行 | 除外理由を確認 |
| `ring` | 仕様にない分岐 | コードに分岐があるのに spec に定義がなく、どのテストでも実行されない | テストの追加か、分岐の削除を依頼 |

表の下に文を 3 つ（`SF.small`・`Pal.vInk3`）: `四角の数は分岐の数（画面テスト・単体テストではケースの数、API ではレスポンスの数）。API の青い四角は、対応する分岐があるレスポンスを表す。部品の規模は、コードの行数ではなく分岐の数で見る。`、`excludedOutcomes のうち by: unit（別のテストで検証）は四角にしない。部品の詳細の畳んだ一覧に出す。` と `画面テストはミューテーションテストの対象外。画面テストの四角は、最新の結果だけを表す（青: 成功、オレンジ: 失敗、グレーの枠: 未実行）。`

**節 3 `検証の 4 項目: すべて揃うと検証済み`**: 幅を 4 等分して、上に帯（高さ 12、角 3、`solid`）、下に名前（`SF.bodyBold`）と説明（`SF.small`・`Pal.vInk2`）。

| 名前 | 説明 |
|---|---|
| 仕様 | spec に分岐が定義されている |
| テスト | 対象のプラットフォームすべて（iOS・Android・Web）にテストがある |
| 検出 | ミューテーションテスト（わざとバグを入れる）で、テストが失敗する |
| 最新 | 最新の実装と同じハッシュでテストが成功している。入力ファイルのハッシュが変わると無効になる |

線で区切って、帯 4 つ（28 × 10）の見本と文を 3 行。

| 帯 | 文 |
|---|---|
| `solid` `solid` `gap` `solid` | 「検出」が欠けている: バグを入れても検出できないテスト |
| `solid` `gap` `hollow` `hollow` | 「テスト」が欠けている: そのプラットフォームのテストがない |
| `solid` `solid` `solid` `hollow` | 「最新」が未計測: 入力ファイルのハッシュが変わったあと、テストが再実行されていない |

**節 4 `テスト範囲: どこまでを実コードで動かすか`**: 6.5 の 3 と同じ破線の箱に `範囲内: 実コードで動く` と見本の札 3 つ（`onSubmit`・`RegisterUseCase`・`UserRepository`。余白 上下 6・左右 10、角 8、枠 `Pal.fg` 1.5 pt、`SF.bodyBold`）。その下に破線の札 `モック（範囲の外側）: API のレスポンスを、モックのシナリオで返す`。右（1 列のときは下）に地 `Pal.bgGen`・角 14 の箱: `範囲外: 別のテストで検証`、`画面の描画 → 画面テスト`、`401・426 → 共通処理テスト`。最後に文（`SF.small`・`Pal.vInk3`）: `範囲内で動くことと、検証されていることは別。検証されているのは、分岐の仕様に書いた期待結果だけ。`

**節 5 `表示の粒度: コードは最後に見る`**: 5 つの札（枠 `Pal.chromeLine` 1 pt、角 10、余白 10。最後の 1 つは破線で地 `Pal.bgGen`）。

| 名前（`SF.bodyBold`） | 説明（`SF.small`・`Pal.vInk2`） |
|---|---|
| アプリ | 左の一覧「画面」（アプリごとの画面の一覧） |
| 画面 | 構成図（部品とその呼び出し関係） |
| 部品 | 部品の詳細（分岐の一覧とテスト範囲） |
| 分岐 | 選んだ分岐の検証結果（4 項目とミューテーションテストの結果） |
| コード | 検証が不十分な分岐の該当箇所だけ |

文: `構成図の列は、常に左から順に、画面 → ViewModel → UseCase・ヘルパークラス → Repository → API。層の位置が固定なので、どこを見ればよいか迷わない。`

**節 6 `色と形`**: 見本（28 × 16）と文。

| 見本 | 文 |
|---|---|
| `solid` | **青**: 検証済み |
| `gap` の中を `Pal.vOrangeBg` で塗ったもの | **オレンジ**: 要確認（検証なし・仕様にない分岐・欠けた項目・テストなし・失敗） |
| `hatch` | **グレーの斜線**: 検証対象外 |
| `hollow` | **グレーの枠**: 未計測 |
| `Pal.fg` の塗り | **黒**（暗い見た目では白）: 今回の変更箇所（「変更」「新規」のタグ） |

文: `色だけに頼らず、塗りつぶし・半分の塗りつぶし・斜線・丸・枠だけの形でも区別する。`

## 8. 空・読み込み中・古い記録

### 8.1 ページごと置き換わる状態

どれも `SpecVisual` を 1 つ作って `doc.visual` に入れる。ブロックは今の `.title` と `.prose` だけ、項目は題と文の 2 つ（`kind` は `"vtitle"`・`"vtext"`、`line` は 1、`section`・`title` は 2.7）。Enter・`b`・`T` は警告音（6.7）。

| 状態 | `VerifyPage.kind` | 題 | 文 |
|---|---|---|---|
| 読み込み中（`loadingVisual(title:)`） | `.loading` | 画面の名前 | `読み込み中…` |
| 作れない（`failedVisual`、構成図。`VStore.load` が nil） | `.failed` | 画面の名前（`app.displayNames[screen] ?? screen`） | `構成図を作れません: 画面の spec として読めません（<rel>）。ファイルが無い、JSON が壊れている、または画面の spec ではありません。g で閉じます。` |
| 作れない（部品の詳細） | `.failed` | 部品の `name`（`doc.vName`。無ければ画面の名前） | `部品の詳細を作れません: 画面の spec として読めません（<rel>）。ファイルが無い、JSON が壊れている、または画面の spec ではありません。` |
| 部品が無い（作り直したら無くなっていた） | `.failed` | 部品の `name`（`doc.vName`） | `この部品は spec にありません（<name>）。spec が変わった可能性があります。g で構成図へ。` |

右の欄は `kind` が `.board`・`.part` のときだけ出る（5.9）ので、これらの状態では出ない。

「部品が無い」のページは、git の失敗なしで作ったモデルから作った時、そのモデルを `VerifyPage.goneFrom` に持つ。`verifyTick` のたびに、そのキーで `VStore.models` にあるモデル（無ければページを作ったモデル）が古いかを聞く。古ければモデルを作り直し、別のインスタンスならそれを受け取って、ページを読み直す。部品が戻っていれば部品の詳細に戻る（2.6）。git が失敗したときに作ったモデルから作った時は `retryKey` を持ち、そのキーの待ちが終わるまで読み直さない（章 02 の 8.4.1 の 5）。

### 8.2 記録の行（構成図の見出しの部分）

`記録`（`SF.smallBold`・`Pal.vInk3`）に続けて、有効なプラットフォームごとに 1 つ（間は空白 3 つ、`SF.small`）。使う記録は `vs.records`（画面の記録）。`hw` に入らなければ、プラットフォームの切れ目で折り返す（1 つのプラットフォームの文の途中では折り返さない。次の行は `記録` の幅だけ字下げする）。日時は `vDateText(date, "MM/dd HH:mm")`（章 02 の 2.6、13 節）。

| `VRecState.run` | 文言 | 色 |
|---|---|---|
| `fresh` | `Web ハッシュ 25e9879 · 12/02 10:14` | `Pal.vInk2` |
| `stale` | `Android 古い（12/01 18:02）` | `Pal.vOrangeText` |
| `missing` | `iOS なし` | `Pal.vInk3` |
| `unreadable` | `iOS 読めない` | `Pal.vOrangeText` |

`run == .fresh` のときは、後ろに検出の記録を足す: `fresh` → ` · 検出 12/02 10:20`（打ち切りなら ` · 検出 12/02 10:20（打ち切り）`）、`stale` → ` · 検出 古い`、`missing` → ` · 検出 なし`、`unreadable` → ` · 検出 読めない`。

### 8.3 お知らせ（記録の行の下）

1 件 1 つの箱（地 `Pal.bgGen`、角 3、左に 2.5 pt の線、余白 上下 4・左 12、`SF.small`・`Pal.fg`、間 4 pt。今の texts.yaml の文と同じ見た目）。左の線は「注意」が `Pal.vOrange`、「案内」が `Pal.vGrey`。下の順で、当てはまるものを全部出す。

| 条件 | 種類 | 文言 |
|---|---|---|
| `gitFailure` がある（章 02 の 8.4.1。git が失敗したときに作ったモデル） | 注意 | `git からの読み取りに失敗しました（ls-tree、終了コード 1）。図の一部が欠けている可能性があります。自動で読み直します。`（かっこの中は `<git の語>、時間切れ`・`<語>、出力が大きすぎる`・`<語>、起動できない`・`<語>、終了コード n`。最初の失敗のもの。サブモジュールのツリーで失敗したときは、そのツリーのもの） |
| `!storeFound`、またはすべてのプラットフォームが `missing` | 案内 | `検証の記録がありません。「検出」と「最新」は未計測です。記録は jsonui-test verify run で作成します（検出は jsonui-test verify mutate）。` |
| 一部のプラットフォームだけ `missing` | 案内 | `記録がありません（iOS）。jsonui-test verify run で作成します。` |
| `run == .stale`（プラットフォームごと） | 注意 | `記録が古い（Android）: 入力ファイル 2 件が変わっています（RegisterViewModel.kt ほか 1 件）。jsonui-test verify run で更新します。`（1 件なら `入力ファイル 1 件が変わっています（RegisterViewModel.kt）`） |
| `run == .fresh` で `mutation == .missing` | 案内 | `検出の記録がありません（Web）。jsonui-test verify mutate で作成します。` |
| `run == .fresh` で `mutation == .stale` | 注意 | `検出の記録が古い（Web）: 入力ファイルが変わっています。jsonui-test verify mutate で更新します。` |
| `mutation == .fresh` で `!mutationComplete` | 案内 | `ミューテーションテストは時間の上限で打ち切られています（Web）。残りの分岐の「検出」は未計測です。` |
| `api == .stale`（プラットフォームごと。run の状態によらない。run が missing・unreadable なら api も同じ値なので、この行は出ない） | 注意 | `OpenAPI の文書が記録と違います（Web: openapi.json）。API のレスポンスは未計測です。jsonui-test verify run で更新します。`（かっこの中のファイルは `apiChanged` の先頭、2 件以上なら ` ほか n 件` を足す） |
| アプリ全体の部品があり、`storeFound` で、画面の記録のどれかが `missing` でなく、`appRecords` がすべて `missing` | 案内 | `アプリ全体の部品（app contracts spec）の記録がありません。jsonui-test verify run で作成します。` |
| アプリ全体の部品があり、`appRecords[q].run == .stale`（プラットフォームごと） | 注意 | `アプリ全体の部品の記録が古い（Android）: 入力ファイル 2 件が変わっています（ApiClient.kt ほか 1 件）。jsonui-test verify run で更新します。`（1 件なら `入力ファイル 1 件が変わっています（ApiClient.kt）`） |
| `vs.problems` の 1 件ごと | 注意 | その文（章 02 の 6.1 が作る。例: `記録を読めません（register.web.run.json: 記録が JSON として読めません）。この記録は無いものとして扱います。`） |
| `hasDataFlow && !hasBranchContracts` | 案内 | `この spec には branchContracts がありません。ViewModel のメソッドは「契約のないメソッド」にまとめています。` |
| `!hasDataFlow` | 案内 | `この spec には dataFlow がありません。構成図に出せる部品は画面とヘルパークラスだけです。` |

かっこの中のファイル名は `changed`（`apiChanged`）の先頭の要素の、最後の `/` より後ろ（`（ファイルがない）` などの付記はそのまま残す）。`ほか n 件` の n は要素の数 − 1。同じ種類のお知らせが複数のプラットフォームに当たるときも、プラットフォームごとに 1 件ずつ出す。

git が失敗してモデルを作れなかった時（章 02 の 8.4.1 の 5）は、ページの文を次にする（spec のせいにしない）。どれも、待ちが終わってから自動で読み直す。

- 構成図: `構成図を作れません: git からの読み取りに失敗しました（cat-file、時間切れ）。自動で読み直します。g で閉じます。`
- 部品の詳細: `部品の詳細を作れません: git からの読み取りに失敗しました（cat-file、時間切れ）。自動で読み直します。`
- git が失敗したときに作ったモデルに、その部品が無い: `この部品を表示できません: git からの読み取りに失敗しました（ls-tree、時間切れ）。自動で読み直します。g で構成図へ。`

変更のチェックアウトのフォルダに `.git` が無くてモデルを作れなかった時（章 02 の 9 節。`VStore.lostCheckout(doc.vChange)` が nil でない）は、ページの文を次にする（spec のせいにしない）。文は `VText.failedText` で選び、git の失敗の文より先に選ぶ。`retryKey` は入れない。`.git` が戻れば、次の `verifyTick` で作り直す（2.6 の 3）。

- 構成図: `構成図を作れません: <フォルダ> に .git がありません。worktree を削除した後に残ったフォルダかもしれません。g で閉じます。`
- 部品の詳細: `部品の詳細を作れません: <フォルダ> に .git がありません。worktree を削除した後に残ったフォルダかもしれません。`

部品のページには、上の表の注意を出さない（構成図だけ）。

記録が無くても、古くても、構成図と部品の詳細は開く。そのとき「検出」と「最新」は未計測（グレーの枠）で、検証済み（青）にはならない。「仕様」と「テスト」は spec と生成済みのファイルから決まるので出る。

## 9. 端の場合

| 場合 | 動き |
|---|---|
| spec に `dataFlow` も `branchContracts` も `unitContracts` も無い | 構成図は画面の部品 1 つ。8.3 の案内。右の欄は画面の部品 |
| 部品が 1 つも無い列 | 列の名前だけ出る。その列への線は無い |
| `metadata.layoutFile` のファイルが無い | 画面の箱の 2 行目に `（ファイルがありません）`。`b` は警告音 |
| 生成済みのテストが無い（プラットフォームごと） | その行の「テスト」が欠け、状態は「テストなし・失敗」（章 02 の判定）。`T` はあるプラットフォームだけ |
| spec の JSON が壊れている・8 MB を超える・画面の spec でない | 8.1 の「作れない」のページ。タブは残る。直れば次の見直し（最前面のとき、おおよそ 10 秒ごと。2.6）で作り直す。spec をコミットのツリーから読む変更の構成図・部品の詳細がこのページになった時は、コミットの中の spec は変わらないので直らないが、`verifyTick` のたびに git を起こして読み直しを試す（今回は扱わない） |
| 記録の JSON が壊れている・`format` や `version` が違う | その記録は無いものとして扱い、8.3 の注意（章 02 の `problems`）。ほかのプラットフォームの記録は使う |
| 記録の入力ファイルが 1 つでも変わった・無くなった | そのプラットフォームは `stale`。「最新」と「検出」は未計測。8.2 と 8.3 に出る |
| 行が 400 を超える部品 | 四角は 399 個と `+n`。表は全部出す |
| メソッドが 8 を超える画面 | 密の配置（5.4）。縦に送る |
| ページが 650 pt より狭い | 構成図は横に送れる（5.3）。右の欄は出ない（5.9） |
| 構成図を置けなかった（`placeBoard` が投げた。今のモデルが作る構成図では起こらない） | 見出しの部分と列の名前の下に、`構成図を配置できませんでした。` の 1 行だけを出す（5.5 の 4）。箱・線・帯は出ない |
| 文字が長い（識別子 60 文字、値 2,000 文字） | 箱の題は 2 行で末尾を切る。値は 60・80 文字で切る（6.3）。全部は `w` |
| 開いている間に spec・テスト・記録が変わる | 最前面のとき、次の見直し（おおよそ 10 秒ごと。間隔は保証しない。2.3 の `startTimers`）か、ウィンドウがキーになったとき・タブを切り替えたときに作り直す。選択（部品の id・行のキー）、送り、「変更箇所のみ表示」、畳み（構成図は「契約のないメソッド」の開閉、部品の詳細は節の題で。2.6 の 4）は持ち越す。選んでいた部品・行が無くなれば最初の選択 |
| 作り直しの途中でタブを閉じる・別の作り直しが始まる | 古い結果は捨てる（2.6 の 3） |
| 記録を書いている最中に読む | 記録は一時ファイルから rename で置き換わるので、古いものか新しいものの全体が読める（章 01）。この章の側の扱いは無い |
| 部品の詳細を開いたまま、その部品がモデルから消える（spec から消した、記録だけにある部品の記録が全部古くなった、sub spec が読めなくなった） | 8.1 の「部品が無い」のページ。タブは残る。部品が戻れば（spec を戻した、記録がまた最新になった、sub spec が読めるようになった）、次の見直し（最前面のとき、おおよそ 10 秒ごと。2.6）で部品の詳細に戻る。同じキーのモデルを作っている途中に見直した時は、その次の見直しになることがある。新しく開いたタブ（閉じて開き直した時も）は、`VStore.models` にあるモデルを確かめずに受け取り、古いかを最初に聞くのは、その後の最初の見直しである（モデルのあるページも同じ。今回は扱わない）。戻った部品の詳細は、開き直した時と同じ形で出る（最初の選択は 6.1、畳みは既定）。持ち越すのは「変更箇所のみ表示」と `pickRow` だけ。拾うのは、`isStale` が比べるもの（一覧の署名・`deps`・`subGits`・`gitFiles`。章 02 の 8.4）に出る変化である。app contracts spec を書き込みの途中（先頭 4,096 バイトに `"app_contracts_spec"` がまだ無い時）に読んだためにその spec の部品が消えた場合は、`candidates()` がその spec を `deps` に足さないので、ほかの入力が変わってモデルを作り直すまで戻らない（構成図も同じ。今回は扱わない） |
| 構成図を開いたまま、プロジェクトを切り替える | タブは今と同じく残る。そのタブは「別のプロジェクトで開いたタブ」（`!current.apps.contains { $0 === d.vApp }`。2.6）になり、`verifyTick`・`loadVerify` は何もせず、`g`・Enter（畳む・開くを除く）・`b`・`T`・⌘⌥E・`e` は警告音（何も開かない。`[`・`]` は今のプロジェクトの履歴だけを使う。12 の 2.1）、右の列はチェーンを出さない |
| sub spec を開いて `g` | 親の画面の構成図を開く（モデルが親に直し、タブの `rel` は 2.6 の 6 で親の spec に直る）。親から開いた構成図のタブが既にあればそちらを出す |
| OpenAPI の文書だけが変わった | 画面の記録は最新のまま。API の部品の四角だけが未計測になり、記録の行（6.2）とお知らせ（8.3）に出る |
| `excludedOutcomes` に `by: "unit"` の行がある | 四角にも数にも入れず、部品の詳細の畳んだ節「別のテストで検証（by: unit）」に出す（6.4） |
| シナリオ（ウィンドウを出さない） | クリックは `mouseDown(with:)` を直接呼ぶ（`vClick`）。ホバーは `hoverInfo(at:)` を直接呼ぶ（`vHover`。10.1） |

## 10. シナリオと計測

### 10.1 シナリオの名前・設定・起動の形

`Scenario.steps()`（`Scenario.swift:86`）に 9 つ足す。関数は `extension Scenario` として、`VBOARD`・`VKEYS`・`VSTALE`・`VRACE`・`V1` は `Sources/VerifyBoard.swift`、`VPART` は `Sources/VerifyPart.swift`、`VLEGEND` は `Sources/VerifyLegend.swift`、`VGITFAIL`・`VGONE` は `Sources/VerifyProbe.swift` に置く。どれも最初に `vTrace = true` を立て、設定に `VERIFY.tags` があれば `c.vScenarioChange` を作る（下）。

```swift
case "VBOARD": vBoardStills { self.ready() }
case "VPART": vPartStills { self.ready() }
case "VLEGEND": vLegendStills { self.ready() }
case "VKEYS": vKeys { self.ready() }
case "VSTALE": vStale { self.ready() }     // T11。--assume-frontmost で流す
case "VRACE": vRace { self.ready() }       // T12。新しいプロセスで最初に開く画面で流す
case "VGITFAIL": vGitFailPage { self.ready() }   // V2-24（章 02 の 8.4.1）。--assume-frontmost で流す。Sources/VerifyProbe.swift
case "VGONE": vGoneBack { self.ready() }         // V2-25（2.6 の「部品が無い」ページ）。--assume-frontmost で流す。Sources/VerifyProbe.swift
case "V1": vOne { self.ready() }           // 1 ページだけ開いて計測（環境変数 V1_PAGE = board | part | large）
```

キーの割り当て（3.5）の試験のシナリオ `VKEYMAP`（11.2 の T18）は `Sources/KeysScenario.swift` に置く（`case "VKEYMAP": vKeymap { self.ready() }`）。環境変数 `V_KEYMAP_PHASE` が無いときの既定の流れは、`VDUMP begin VKEYMAP-grid` の後にグリッド（10.3 の `KEYGRID`）を出し、`VDUMP begin VKEYMAP-table` の後に操作の表（10.3 の `KEYTABLE`・`KEYLABEL`・`KEYCHECK`）を出し、`VDUMP begin VKEYMAP-wheel` の後にホイールの行き先の表（10.3 の `KEYWHEEL`）を出し、`VDUMP begin VKEYMAP-text` の後にキーを含む文言（10.3 の `KEYTEXT`）を出し、`VDUMP begin VKEYMAP-probe` の後に同じ並びを `KeyText.probe` で出して（終わったら `KeyText.probe = false` に戻す。ヘルプは text でも probe でも `?` で開き、overlay.help はその開いたヘルプのヒントから取る）、`VDUMP begin VKEYMAP-live` の後に、本物の画面で `keyContext()` が作る文脈（10.3 の `VERIFY keyctx`）を出す。`resolve` を呼ぶだけで `perform` は呼ばない所と、画面のキーを押す所があり、どちらも `y`・⌘C は押さない（クリップボードに触れない）。`V_KEYMAP_PHASE` があるときは、グリッドなどは出さずに、`VERIFY keymap: read=<readAs>`、問題ごとの `VERIFY keymap problem=…`、`VDUMP begin VKEYMAP-table` と `KEYTABLE` の行、`VDUMP begin VKEYMAP-phase` を出してから、段の手順だけをする（errors・files・rebind・statedir・texts・pointer。3.5.5〜3.5.7 と 11.2 の T18 の 9〜14）。texts の段は、`VDUMP begin VKEYMAP-labels` と `KEYLABEL` の行（付け替えた表のラベル）を出してから、既定の流れと同じく text と probe を出す。

環境変数 `V_SHORT=1` のとき、`VBOARD` は 10.2 の手順 1〜3 だけ、`VPART` は手順 1 と、その後の `V_WINDOW`・`V_ROWS`（10.2）だけを流して終わる（変えたサンプルの試験に使う）。

**設定**: シナリオの設定は `tools/verify-fixture.py`（章 09 の 3.1）が `<出力フォルダ>/scenarios.json` に書く（中身は章 09 の 3.3）。この章が読むのはその `VERIFY` の塊（キーは `cfg.str("VERIFY.spec")` の形で読む。部品は `VPart.name`、行は `VRow.title` で指すので、id の形に依らない）と、`V1` の計測に使う `SPEC` の塊。`scenarios.example.json` にも同じ塊を足す。

```json
"VERIFY": {
  "spec": "docs/screens/json/register.spec.json",
  "method": "onSubmit", "row": "3", "excludedRow": "500",
  "helper": "PasswordStrength", "noTests": "EmailNormalizer", "passThrough": "RegisterUseCase",
  "api": "POST /members", "appWide": "ApiClient",
  "large": "docs/screens/json/home.spec.json",
  "noRecord": "docs/screens/json/login.spec.json",
  "tags": { "changed": ["onSubmit", "onEmailChanged", "POST /members"], "new": ["EmailNormalizer"],
            "rows": { "onSubmit": ["500"] }, "label": "feat/register-409" }
}
```

- `spec`・`large`・`noRecord` はリポジトリの一番上からの rel。`large`: メソッドのいちばん多い画面の spec。`noRecord`: 記録のない画面の spec。
- `tags`: タグの試験用の変更（V2 だけで試験するため。設計の決定 I14）。下の `VScenarioChange` が読む。無ければタグは出ない（変えたサンプル (c)）。
- 記録の置き場所のキー（`store`）は持たない（設計の決定 I13）。置き場所は起動の引数 `--verify-dir`、画面テストの結果は `--results-dir` で渡し、ビューアは本来の手順（章 01・02）で store key を計算して読む。
- シナリオは今までどおり何も書かない。送信もマージもしない（この章の画面にその操作は無い）。

**`VScenarioChange`**（`Sources/VerifyBoard.swift`、`--scenario` のときだけ作る。章 09 の 3.4 と同じもの）:

```swift
struct VScenarioChange: VChangeRef {
    let id = "scenario"
    let label: String                                  // VERIFY.tags.label
    let changed: [String], new: [String]               // VPart.name
    let rows: [String: [String]]                       // VPart.name → VRow.title
    func files(_ p: Project) -> VFiles { VDiskFiles(p)! }   // 見ているツリー
    func tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?)
                                                       // changed・rows は .changed、new は .new。キーは章 02 の 7 節の形。failure は nil
}
// MainController に足す: var vScenarioChange: VChangeRef?（シナリオが VERIFY.tags から作る。2.4 の changeForSpec が使う）
```

**起動の形**（どのシナリオも同じ）:

```sh
python3 tools/verify-fixture.py build/fixtures/verify --case all
#   標準出力の repo=・verify=・results=・scenario=・key=・hash7.<screen>.<platform>= を控える
TZ=Asia/Tokyo SCENARIOS=<scenario> python3 tools/measure.py <シナリオ名> [--frontmost] [--appearance light --suffix=-light] \
  --no-viz --no-actions --verify-dir <verify> --results-dir <results> <repo>
```

- `measure.py` は `--scenario`・`--scenario-config <scenario>`・`--shots`・`--state-dir <環境変数 MEASURE_STATE、無ければ build/state>` を自分で付け、残りの引数をそのまま渡す（`tools/measure.py:68-72`）。`<repo>` はビューアが開くフォルダになる（`Options.parse` の `-` で始まらない引数）。`tools/measure.py` は V3 が `MEASURE_STATE` を読む 1 行を足すほかは変えない（章 04 の 12）。この章のシナリオは `MEASURE_STATE` を使わない。
- `--no-actions` は V3 が足す引数で（章 04 の 12、章 10 の 3 節）、V3 の前は `Options.parse` が読み飛ばす（`-` で始まる知らない引数は無視される。`App.swift:37`）。
- 日時を比べる試験は `TZ=Asia/Tokyo` で流す（設計の決定 Q33。記録の時刻 `01:14Z` が `12/02 10:14` と出る）。

**シナリオが使う関数**:

| 関数 | 動き |
|---|---|
| `vOpenBoard(_ rel:, then:)` | `specOpen(rel, line: nil)`、`key("g")`（タグは `changeForSpec` が `vScenarioChange` を返す）、`VerifyPage.kind` が `.loading` でなくなるまで 0.05 秒ごとに待つ（10 秒で打ち切り、`VERIFY timeout` を出して先へ） |
| `vSelect(_ name:)` | `VPart.name` が同じ部品を `selectPart` で選ぶ。無ければ `VERIFY no part <name>` |
| `vSelectScreen()` | `kind == .screen` の部品を選ぶ |
| `vSelectGroup()` | 「契約のないメソッド」の行（`kind == "vgroup"` の項目）を選ぶ。無ければ `VERIFY no group` |
| `vSelectRow(_ title:)` | 部品の詳細で、`VRow.title` が同じ行を `selectRow` で選ぶ。無ければ `VERIFY no row <title>` |
| `vOpenPart(_ name:, row:, then:)` | `openPart(…, name: name, change: c.vScenarioChange)` を呼び、読み込みを待つ。`row` は `VRow.title` |
| `vClick(_ p:, count:, mods:)` | `SpecCanvas.mouseDown(with:)` を合成したイベントで直接呼ぶ（ウィンドウを出さないシナリオでは押下が届かないため。今の `cmdClickLink` と同じ） |
| `vHover(_ p:)` | `hoverInfo(at:)` を呼び、`controller.verifyHover` に渡し、10.3 の「ホバー」の行を出す |
| `vPasteboard(_ then:)` | `key("y")` を送り、コピーされるはずの文字列を `VERIFY pasteboard '<文字列>'` で出す。**シナリオの実行中は、コピーの処理（`vCopy`）がクリップボードを読まず、書かず、渡された文字列をこの行で出すだけにする**（試験する人のクリップボードに触らない。読んで戻す形にすると、コピーが働かなかった時に、試験する人のクリップボードの中身がログに出てしまう） |
| `vState(_ tag:)`・`vStateAt(_ tag:, width:)`・`vDump(_ tag:)`・`vDumpAt(_ tag:, width:)` | 10.3 |
| `vButtons(_ tag:)` | `VDUMP begin <tag>` と `VDUMP buttons` の 1 行だけを出す（置き方の入力は出さないので、V2-26 の図の一覧は増えない。章 11 の 5i.5） |
| `vHitKind(_ p:)` | 構成図でその点のクリックが当たる物を、`verifyMouseDown` と同じ判定で、ダブルクリックの守りの後の順に返す（`button`・`item`・`keep`・`none`。章 11 の 5i.6） |

### 10.2 シナリオの手順と静止画（`STATE` の名前）

`shot(名前)` は撮る前に `vState(名前)` を出す。手順の番号は 11.2 の試験が「どの行を見るか」で使う。

**`VBOARD`**（試験 T1〜T5・T9・T10・T13 の (c)・T14）

1. `vOpenBoard(VERIFY.spec)`。`vDump("VBOARD-1")`、`shot("VBOARD-1-default")`（最初の選択）。
2. `vDumpAt("T1", width: 1100)`。
3. `key("f")`、`vState("VBOARD-1-f")`。`changedOnly=1` になったときは `key("f")` で戻す。（`V_SHORT=1` はここで終わる）
4. `method`・`passThrough`・`noTests`・`helper`・`api`・`appWide` の順に `vSelect`、続けて `vSelectScreen()`。1 つ選ぶごとに `vStateAt("T2-<設定のキー>", width: 1100)`（画面は `T2-screen`）。 1 つ選ぶごとに、`vStateAt` の後で `vLook("T2-<キー>")`（画面は `vLook("T2-screen")`。10.3、章 11 の 5h.9）。
   続けて `vRelatedSteps`（「関連する部品のみ表示」の手順。章 11 の 5i.6、09 の V2-31。行の札は `V2-31-0`〜`V2-31-none`。絞り込みは、検索の後に Esc を 2 回押して切る（`V2-31-esc1`・`V2-31-esc2`。フォーカスがページに無ければ `VERIFY V2-31 no focus` で、`i` で切る））。最後に、絞り込みと `f` を切り、画面を選び、ホバーを消し、送りを手順の前に戻すので、後ろの手順の値は変わらない。
5. 静止画: `VBOARD-2-method`（`method` を選ぶ。青い注記）、`VBOARD-3-no-tests`（`noTests`。オレンジの注記）、`VBOARD-4-pass-through`、`VBOARD-5-api`、`VBOARD-6-app-wide`（注記は図の上の行）、`VBOARD-7-screen`。
6. `VBOARD-8-changed-only`: `method` を選び `key("f")`。
7. `VBOARD-9-narrow` の前に: `vLook("VBOARD-8")`、`passThrough` を選んで `vLook("VBOARD-8-pass")`、`method` を選び直す。
   続けて `VBOARD-9-narrow`: `key("f")` で戻し、ウィンドウの中身を 940 × 700 にして `layoutRoot()`（右の欄なし、横に送れる。左の一覧は幅の約 34 % で残り、`canvas` の幅は約 621 になって、盤の幅 650 より狭い。ウィンドウの最小の幅は 900）。`shot`。続けて `key("L")`、`vState("VBOARD-9-L")`、`key("H")`、`vState("VBOARD-9-H")`。1440 × 900 に戻す。
8. `VBOARD-10-large-top`: `VERIFY.large` の構成図（密の配置）。`vDump("VBOARD-10")`、続けて `vLook("VBOARD-10")`。画面を選んで `vLook("VBOARD-10-screen")`、前の選択に戻す。
9. `VBOARD-11-large-group`: `vSelectGroup()`、`key(" ", code: 49)`、`vDump("VBOARD-11")`、続けて `vLook("VBOARD-11")`。開いた中のメソッドを 1 つ選んで `vLook("VBOARD-11-inner")`、`vSelectGroup()` で戻す。続けて、「契約のないメソッド」の行の上端から 6 pt 下の横の真ん中の点（`vCanvasPoint`）で、`vDump("VBOARD-11dbl0")`、時刻 t に 1 回目、t + 0.1 に 2 回目、`vDump("VBOARD-11dbl")`・`vState("VBOARD-11dbl")`。続けて `key(" ", code: 49)` で開き直す（この手順の静止画は前と同じ）。
   続けて、静止画を撮らない手順 `vRelatedHome`（「関連する部品のみ表示」を大きい見本で。章 11 の 5i.6、09 の V2-31。行の札は `V2-31-h0pre`〜`V2-31-h4`）。最後に、畳みを閉じたまま作り直し（`c.loadVerify`）、新しいページを待ってから（`vWait`）戻す。戻す時は、見出しの行を選び直し、畳みを開いたまま、ホバーを消し、ポインタの形を矢印に戻し（ボタンを押すと指の形になるため）、送りを手順の前に戻す。この手順は作り直しを待つので、静止画の手順の列（`vSteps`）の外で、`VBOARD-11-large-group` の後、`VBOARD-12-large-end` の前に呼ぶ。
10. `VBOARD-12-large-end`: `key("", code: 119)`（最後の部品）。
11. `VBOARD-13-no-record`: `VERIFY.noRecord` の構成図。
12. `VERIFY.restScreen` が `"1"` のとき（09 の case `rest`、実行 `VBOARD-rest`）は、上の手順の代わりに、`VERIFY.spec` の構成図を開いて画面を選び、`vLook("VBOARD-rest-screen")` を出すだけ。見出しの行が無ければ `VERIFY no heading row`（外れに数える）。

**`VPART`**（試験 T7・T8・T9）

1. `vOpenPart(method)`。`vDump("VPART-1")`、`shot("VPART-1-method")`（最初の選択）。見出しの説明を切ったページ（`VDUMP title` の `more=1`）では、続けて次をする（`V_SHORT=1` でもする）。描いた `… 続きを表示` の文字（`prims` の `.text`）の矩形の中央について `VERIFY VPART-more-hand: hand=<0|1>`（`verifyPressable(at:)`）を出す。点の取り方は T13 が印から点を取るのと同じ。同じ点をクリックし（T13 と同じ `vClick`）、`vState("VPART-more")`、窓を閉じる。`vState("VPART-more")` の後に `VERIFY VPART-more-peek: title='<開いた表示の題>' body=<全文が見出しの部分の detail と同じなら 1>` を出す。描いた文字が見つからなければ `hand=-` を出し、クリックはしない。`V_SHORT=1` のときは、ここで下の段落を行って終わる。
2. `VPART-2-row`:
   - `vSelectRow("1")`・`vDump("T7-row1")`、`vSelectRow("4")`・`vDump("T7-row4")`。
   - 6.8 のクリックの確かめ。2 回押す。
     - 押す点は、行の上端から 6 pt 下・横の中央のページの点。`vCanvasPoint` で canvas の点に直してから `vClick` する。
     - 送るのは `setOffset`。届かないときは、そこまで送る。
     - (a) 送らない側: 行 4 を選んだまま（`T7-row4` の後）、行 5 の上端が上から 200 pt に来るように送り、行 5 を押す。
       - 押すと行 4 の検証結果が消え、行 5 はページの上で上がる。それでも押した行が画面の同じ高さに残ること（`relayoutIfNeeded` の基準）を、この場面で見る。
       - `VERIFY VPART-clickpos: before=<押す前の、行 5 の上端の画面での高さ> after=<押した後の同じ値>` を出す。続けて `vState("VPART-click")`・`vDump("VPART-click")`。
     - (b) 送る側: `vResize(1440, 640)` で窓を低くする。行 6 の上端が上から `H − 80`（H は canvas の高さ）に来るように送り、行 6 を押す。
       - 窓を低くするのは、押した行の上の検証結果（行 5 の分）が消えて行が上がっても、検証結果が下にはみ出すようにするため。
       - `VERIFY VPART-clickpos2: before=<n> after=<n>`（行 6 の上端）を出す。続けて `vState("VPART-click2")`・`vDump("VPART-click2")`。
       - `vResize(1440, 900)` で戻す。
   - `order` で最初の `vmutant` の項目を選び（`SpecHost.select`）、`vDump("T7-mutant")`。
   - 続けて `Home`（見出しの部分を選ぶ）、`vDump("T7-home")`。`VERIFY T7-homepos: top=<その vmutant の行の上端> next=<同じ表で次の行の上端>`（ページの値）を出す。
   - `vSelectRow(row)` に戻す。
3. `VPART-3-excluded`: `vSelectRow(excludedRow)`、`vDump("VPART-3")`。
   - その `shot` の後で、6.8 の 5 のダブルクリックを確かめる（`vPartDoubleClicks`）。押す点は手順 2 と同じ取り方で、行の上端を上から 200 pt に送ってから取る。`vClick` の時刻は、指定が無ければその時の `systemUptime`。どの場面も、2 回のクリックには、時刻 t（その時の `systemUptime`）と t + 0.1 をはっきり渡す（(c)・(f) は下のとおり）。spec の行を開いた場面の後は、`[` で部品の詳細へ戻る。流す順は (a)・(b)・(c)・(e)・(f)・(d)・(g)。
   - (a) 行 5 を押し、同じ点に 2 回目（`clickCount` 2）を送る。`vState("VPART-dbl")`。
   - (b) 何も無い所（canvas の x = 2 で、上から 100 pt から 10 pt ごとに見て、`hit` が無い最初の点）で、`vState("VPART-dblnone0")`、1 回目、2 回目、`vState("VPART-dblnone")`。
   - (c) 行 2 を時刻 t に押し、行 5 に 2 回目を時刻 t + `NSEvent.doubleClickInterval` + 0.2 で送る。`vState("VPART-dbltime")`。
   - (e) 行 5 を時刻 t に押し、行 2 の点へ 2 回目を t + 0.1 で送る。`vState("VPART-dblhit")`。2 回目を当たり判定し直さないので、行 5 の spec の行が開く。
   - (f) 行 5 を時刻 t に押し、t + `NSEvent.doubleClickInterval` + 0.3 に離す（`vRelease`。`leftMouseUp` を `SpecCanvas.mouseUp` へ送る）。行 2 の点へ 2 回目を t + `NSEvent.doubleClickInterval` + 0.4 で送る。`vState("VPART-dbllong")`。離した時刻から数えるので、行 5 の spec の行が開く。
   - (d) 行 2 を時刻 t に押し、`g` で構成図へ移り、`vOpenPart(method)` で戻ってから、行 5 に 2 回目だけを t + 0.1 で送る。`vState("VPART-dblpage")`。
   - (g) 最初の、畳みのある開いた見出しの行（`kind` が `section`。`all` では `分岐の一覧`）の上端を上から 200 pt に送り、上端から 6 pt 下の横の真ん中の点で、`vDump("VPART-dblhead0")`・`vState("VPART-dblhead0")`、t に 1 回目、t + 0.1 に 2 回目、`vDump("VPART-dblhead")`・`vState("VPART-dblhead")`。続けて t + `NSEvent.doubleClickInterval` + 1 にもう 1 回押して開き直す。見出しが無ければ `VERIFY no open heading`。
4. `VPART-4-helper`〜`VPART-9-app-wide`: `helper`・`noTests`・`passThrough`・`api`・画面の部品・`appWide` の詳細を開き、それぞれ `vDump("VPART-<番号>")` と `vState("VPART-<番号>")`。
   - 最初の選択が見出しの部分なら、`order` で最初の、6.8 の 1 の項目を選び、`vDump("VPART-<番号>c")` と `vState("VPART-<番号>c")` を出す（`all` では `VPART-6` の呼び出し元の行）。
   - その後で `shot`。
5. `VPART-10-no-record`: `VERIFY.noRecord` の、最初の契約のあるメソッドの詳細（今のまま）。

`V_SHORT=1` のとき、手順 1 の後に次を行う。環境変数 `V_WINDOW=<幅>x<高さ>` があれば、`vResize` でウィンドウの中身をその大きさにする。続けて `V_ROWS=<題>,<題>,…` の行を順に `vSelectRow` で選び、1 つごとに `vDump("VPART-row-<題>")` と `vState("VPART-row-<題>")` を出す（09 の V2-23・V2-29）。`V_FOLD=1` なら、続けて最初の畳みの行（`kind` が `fold`）の上端を上から 200 pt に送り、手順 2 と同じ点の取り方で、時刻 t に 1 回押して `vDump("VPART-fold1")`・`vState("VPART-fold1")`、同じ点に 2 回目を t + 0.1 で送って `vDump("VPART-fold2")`・`vState("VPART-fold2")` を出す（09 の V2-29）。

**`VLEGEND`**（試験 T15）: `VLEGEND-1-top` = `VERIFY.spec` の構成図の上で `key("l")`、`vDump("VLEGEND-1")`。ウィンドウの中身を 900 × 560 にして `vDump("VLEGEND-narrow")`、1440 × 900 に戻す。`VLEGEND-2-end` = `LegendView.scroll(by: 10000)`。

**`VKEYS`**（試験 T6・T13・V2-32、10.4 の選択の時間）: 11.2 の T6 の表の手順を上から順に送り、1 つ送るごとに `vState("VKEYS-<手順の番号>")`。`y` の手順は `vPasteboard`。T6 の後で:
1. 選択の時間: 構成図で `onSubmit` を選び、`j` を 20 回送り（末尾で止まってもよい）、`VERIFY select max=N ms` を出し、`vSelect("onSubmit")` で戻す。
2. T13: `onSubmit` の最初の四角の中心で `vHover`、同じ点を `vClick(count: 2)` して `vState("T13-dbl")`、`key("[")`。`toggleRect` の中心で `vHover`、`vClick(count: 1)` して `vState("T13-btn")`。
3. V2-30（章 11 の 5h.9 の手順の表。`vClearSteps`）: 選択を外す前と後の `vDump`・`vState`・`vLook`。外すのは Esc（`key("\u{1b}", code: 53)`）と、図の何もない所のクリックの両方（手順 1・10・11 はどちらでも外す）。
4. 部品の詳細の選択の時間: 3 の後で（四角が無くて 2 と 3 を飛ばしたときも）`vOpenPart(method)` を開く（`all` では `onSubmit`。fixture でいちばん行の多い部品の詳細）。ページにフォーカスを置き、`Home` を送る（`key("", code: 115)`）。`selectMs` を空にする。`j` を 20 回、`k` を 20 回送る（端で止まってもよい）。`VERIFY select part median=N.N ms max=M.M ms n=K` を出す（`selectMs` の中央値・最大・数。ms は小数 1 桁。数が偶数なら、中央値は真ん中の 2 つの平均）。部品の詳細を開けなかったときは `VERIFY select part -` を出す（09 の V2-29 が、行があり `K` が 0 より大きいことを見る）。
5. タブを閉じる（試験 V2-32）: 4 の後で、3 の前に出していた構成図をまた出し（無いか閉じていれば `VERIFY no board` で終える）、`vTabsClose`（`Sources/VerifyWide.swift`）。順番・手順と `VTABS` の行の形は章 11 の 6 節。待ちは入れない。

**`VSTRIP`**（試験 V2-33 と、V2-32 の止まったポインタの下の ×）: `vStrip`（`Sources/VerifyStrip.swift`）。タブの列を横に送る（章 11 の 5j.10〜5j.16）と、止まったポインタの下に来た選んでいるタブの × を隠す（章 11 の 5j.2）。手順と `VSTRIP` の行の形は章 11 の 6 節。`run-verify.py` が暗い見た目と明るい見た目で 1 回ずつ起動する。待ちは静止画だけ。

`VERIFY.panelSteps` が `"1"` のとき（09 の V2-34、実行 `VKEYS-panel`、case `rest`、`V_SHORT=1`）は、`vKeys` は上の手順を流さずに、`vBegin()` の後で `vPanelSteps` だけを流す（章 11 の 5k.6 の表。手順 0〜21、手順 20 は依頼 E が入っているときだけ）。右クリックは `vRightClick`（右ボタンのイベントを作り、`rightMouseDown` に直に渡す。システムには送らない）、右の欄の中のクリックは `vPaneClick`、部品の点は `vPartPoint`（箱の中心）。待つのは `vWait` の条件（読み込みと、手順 1 のステータスの文）だけ。`e` は押さない。`y` は `vPasteboard`。

**`VSTALE`**（試験 T11）: `vOpenBoard(VERIFY.spec)`、`vState("VSTALE-before")`、`shot("VSTALE-wait")`（`STATE VSTALE-wait` を出して合図を待つ。外のスクリプトはこの間に fixture のファイルを書き換える。10.4）。合図の後 `c.verifyTick()` を呼び、`VERIFY built` が出るまで 0.1 秒ごとに待つ（10 秒で打ち切り、`VERIFY timeout`）。`vState("VSTALE-after")`、`vDump("VSTALE-after")`。

**`VRACE`**（試験 T12。そのプロセスで最初に開く画面でないと、読み込みがキャッシュから同期で戻って競合が起きない）: `specOpen(VERIFY.spec)`。同じメインループの 1 回の中で `c.toggleBoard()` と `key("x")` を続けて呼ぶ。2 秒待って `vState("VRACE-1")`。続けて `key("g")`、`key("g")` を間を空けずに送り、2 秒待って `vState("VRACE-2")`。

**`VGITFAIL`**（試験 V2-24。`Sources/VerifyProbe.swift`）: 最初の待ち時間を 30 秒にし、変更を HEAD の親から HEAD まで（`VMODEL` の `change=commit` と同じ）にして、`gitRead` の失敗の規則（02 の 8.4.1 の `gitfail` と同じ形）を場面ごとに入れ替える。1) spec の blob の `cat-file` が時間切れの構成図、`verifyTick` を時計そのままと、待ちが終わる所まで時計を進めた後に 1 回ずつ。2) 記録の置き場所の rev-parse が時間切れの構成図、同じく 2 回。3) 失敗を外し、`loadVerify` の直後に `verifyTick`（読み直しの数 `VGF same loads=`）。4) 部品のページを開き、spec の blob が読めない状態で作り直す。5) 置き場所が読めない状態で作ったモデルに無い部品のページを開く。各場面で `VGF <場面> page=board|part|failed text='…' retryKey= n= notice= items=` と、`verifyTick` の後は `VGF tick <場面> builds=`。

**`VGONE`**（試験 V2-25。`Sources/VerifyProbe.swift`）: `vOpenBoard(VERIFY.spec)`、`vOpenPart(VERIFY.noTests)`（記録だけにある部品）で部品の詳細を開き、`VGONE open …` を出す。`shot(名前)` で合図を待つ間に、外のスクリプトがファイルを書き換える（10.4）。待つのはページの状態で、回数ではない（10 秒で打ち切り、`VERIFY timeout`）。1) `VGONE-remove`: spec の末尾に改行を 1 つ足す（3 つのプラットフォームの実行記録が古くなり、部品がモデルから消える）。`verifyTick` を呼び、`.failed` を待って `VGONE gone …`。2) 何も変えずに `verifyTick` を 1 回呼び、`VGONE same loads= gens=`（`loadVerify` の回数と、そのキーの世代番号の動き）。3) `VGONE-other`: `web/src/viewmodels/RegisterViewModel.ts` の末尾に改行を足す（部品は無いまま、入力だけが変わる）。`goneFrom` が別のモデルに替わるのを待って `VGONE other … renewed=`。4) 2 と同じで `VGONE same2 …`。5) ファイルは変えずに、`models` からそのキーのモデルを消して `VStore.load` で作らせ（ページを作ったモデルとは別のインスタンスが `models` に入る）、`verifyTick` を続けて 2 回呼んで `VGONE store taken= loads= gens=`。6) spec のファイルのタブを前に出してから `VGONE-late`: 3 と同じファイルの末尾に改行をもう 1 つ足す。合図の後、`models` からそのキーのモデルを消し、`loadVerify`、部品のタブを前に出す、`verifyTick` の順に続けて呼び、`VGONE late loads= renewed=`。7) `VGONE-restore`: 1 の改行を取り除く（3 のファイルを入力に持たない 2 つのプラットフォームの実行記録がまた最新になり、部品が戻る）。`.part` を待って `VGONE back …`。8) `VGONE-break`: spec の末尾に `{` を足す（JSON として読めない）。`.failed` を待って `VGONE broken …`。9) `VGONE-fix`: その `{` を取り除く。`.part` を待って `VGONE fixed …`。ページの行の形は `VGONE <場面> page=part|board|loading goneFrom=<0|1>`、`.failed` は `VGONE <場面> page=failed text='…' retryKey=<0|1> goneFrom=<0|1>`。

**`V1`**: `V1_PAGE` のページ（`board` = `VBOARD-2` の場面、`part` = `VPART-2`、`large` = `VBOARD-10`）を開き、`shot("V1")`。

明るい見た目は今と同じく `--appearance light --suffix=-light` で流す。

### 10.3 ログとダンプ

どれも `say`（標準出力）。数値は pt を整数に丸める（`VDUMP edge` の `pts` と `VLAYOUT` の 3 行は除く。下に書く）。`vTrace` が偽（シナリオでない）ときは出さない。

| 行 | いつ | 形 |
|---|---|---|
| 作った | `loadVerify` が終わるたび | `VERIFY built <board\|part> <screen> parts=N rows=N unspecified=N items=N in N ms (model N ms)`。`in` はメインスレッドでページを作った時間、`model` は `VStore.load` を呼んでから戻るまで |
| 捨てた | 2.6 の 3 で捨てたとき | `VERIFY dropped <pageKey>` |
| 配置した | 検証ページの `layout(width:)` | `VERIFY laid out <board\|part> width=N prims=N boxes=N edges=N marks=N placed=<0\|1> place=<ms> in N ms`。`edges=` は、置き方が点を返した線の数。`placed=1` は、この配置で `placeBoard` を呼んだこと（覚えた結果を使ったときは 0）、`place=` はその時間（ms。小数 1 桁。呼ばなかったときは 0）。部品の詳細のページでは `placed=0 place=0` |
| 配置できなかった | 構成図の配置で `placeBoard` が投げたとき（5.5 の 4） | `VERIFY board placement failed: <理由>`。`<理由>` は、フックが `VLAYOUT FAILED` の後ろに出すのと同じ語（章 11 の 5g.12。1 行で、id の中の行の終わりと `\` の書き方も 5g.12 と同じ） |
| 状態 | `vState(tag)`・`vStateAt` | 下 |
| ホバー | `vHover` | `VERIFY hover <x>,<y>: <文字列か ->` |
| 開いた | `openBoard`・`openPart` | `VERIFY open <pageKey> shown in N ms` |
| 選択の時間 | `VKEYS` が `j` を 20 回送った後 | `VERIFY select max=N ms`（`VerifyPage.selectMaxMs`。2.3 の `SpecHost.select`） |
| 部品の詳細の選択の時間 | `VKEYS` の手順 4 | `VERIFY select part median=N.N ms max=M.M ms n=K`、部品の詳細を開けなければ `VERIFY select part -`（`VerifyPage.selectMs`。選択が変わった `select` だけを数える。6.8 の配置し直しと `computeScope` を含む。右の欄の作り直しと描画は含まない） |
| クリックの位置 | `VPART` の手順 2 | `VERIFY VPART-clickpos: before=<n> after=<n>`（2 回目は `VPART-clickpos2`） |
| キーの送りの位置 | 11.2 の T6 の手順 5 | `VERIFY VKEYS-5kpos: before=<n> after=<n>`（行 4 の上端の、画面での高さ。`k` を送る前と後）。`VERIFY VKEYS-5jpos: before=<n> after=<n>`（最後の項目の上端の、画面での高さ。`j` を送る前と後）。`VERIFY VKEYS-5rpos: before=<n> after=<n>`・`VERIFY VKEYS-5npos: before=<n> after=<n>`（行 4・行 1 の上端の、画面での高さ。検索の `n` を送る前と後） |
| 見出しへ移った後の行の位置 | `VPART` の手順 2 | `VERIFY T7-homepos: top=<y> next=<y|->`（`T7-mutant` で選んだ行の上端と、同じ表で次の行の上端。ページの値） |
| ペーストボード | `vPasteboard` | `VERIFY pasteboard '<文字列>'` |
| タブの列 | VKEYS の T13 の後（章 11 の 6 節） | `VTABS <tag> n=<n> active='<題>' titles='<題を \| で>' close=<x>,<y> <w>x<h> inside=<0\|1> marks=<番号を , で> screenView=<spec\|board>` |
| タブの列の送り | `VSTRIP`（章 11 の 6 節） | `VSTRIP <tag> n=<n> active=<番号\|-> w=<n> off=<n> max=<n> moved=<n> left=<0\|1> right=<0\|1> btn=<0\|1>,<0\|1> hot=<-1\|0\|1> first=<番号\|-> last=<番号\|-> al=<n\|-> ar=<n\|-> fl=<n\|-> lr=<n\|-> aw=<0\|1\|-> gap=<n> marks=<番号を , で>[ <手順ごとの値>]`（手順ごとの値は章 11 の 6 節）。`VSTRIP skipped n=<n> files=<n>` |
| 右の欄 | `vPanel(tag)`（V2-34） | `VERIFY panel <tag>: part=<名前\|-> head='<1 行目\|->' sub='<2 行目\|->' footer='<ボタンの文\|->'`（`VerifyPage.panelNote`。右の欄が最後に書いたもの。読む前に `displayIfNeeded` で、作り直しの印があるときだけ描かせる。空の文だけのときは全部 `-`）。右の欄が出ていなければ `VERIFY V2-34 no pane`（外れ） |
| V2-34 の行き先 | `vPanelSteps` | `VERIFY V2-34 peek '<題>'`、`VERIFY V2-34 carried before=<id>`・`VERIFY V2-34 carried after=<id\|->`、`VERIFY V2-34 <b\|T\|loc\|g> want=<…> sel=<…>`・`VERIFY V2-34 T0 want=<…>`（押す前にモデルから求めた、右の欄の部品と選択の行き先。`<ファイル名>:<行>` か `<rel>:<行>`）、`VERIFY V2-34 mark want=<行> before=<行\|->`・`VERIFY V2-34 mark pick=<行\|->`、`VERIFY V2-34 ctrl-part want=<部品>/<行>`。押せない・待てないときは `VERIFY V2-34 no …`（外れ） |
| キーのグリッド | `VKEYMAP` の `VKEYMAP-grid`（11.2 の T18） | `KEYGRID <文脈> <キー> <修飾>=<id> …`（id のあるキーだけ）、`KEYGRID <文脈> same-as <前の文脈>`、`KEYGRID sum <文脈> events=1824 bound=<N>`。作れなかった事象は `KEYGRID error <文脈> <キー> <修飾>` |
| キーの表 | `VKEYMAP` の `VKEYMAP-table`（11.2 の T18） | `KEYTABLE <id> scope=<s> keys='<正規形を空白でつないだもの>'`（固定があれば ` fixed='<…>'` を足す。予約は `keys='' reserved planned='<…>'`。並びは `KeyAction.allCases`）、`KEYLABEL <id> first='<l>' char='<l>' named='<l>' cmd='<l>' ctrl='<l>' opt='<l>' field='<l>'`（ある kind だけ。キーのある id だけ）、`KEYCHECK order ok`・`KEYCHECK duplicates none`・`KEYCHECK planned-free ok`・`KEYCHECK fixed ok`・`KEYCHECK defaults parsed`・`KEYCHECK chords ok`（3.5.2 の表と 3.5.3 の見本の自己確認。違えば、その違い。予定のキーが読めなければ `KEYCHECK planned-free <id> <予定> unreadable`、見本と違えば最初の 1 つを `KEYCHECK chords <書いたもの> text=<…> label=<…>`） |
| キーを含む文言 | `VKEYMAP` の `VKEYMAP-text`・`VKEYMAP-probe`（11.2 の T18） | `KEYTEXT <名前> <文>`。text は既定のラベルで埋めた文、probe は `KeyText.probe` で `«id»`・`«id:kind»` の印にした文（3.5.5）。ヘルプの行（`help#NN`）は、text では `?` で開いた本文の行（keys・タブ・desc の形。later-c C3。keys.json の知らせ（3.5.6）の行は除く）、probe では `KeyHints.helpRows()` の `<keys> | <desc>`。`overlay.help` は、text でも probe でも `?` で開いたヘルプのヒント。「関連する部品のみ表示」のボタンのホバーとキーは `hover.relatedOnly`・`button.relatedOnly`（`button.changedOnly` の次。章 11 の 5i）。サンプルの引数は架空の名前 |
| ホイールの行き先 | `VKEYMAP` の `VKEYMAP-wheel`（11.2 の T18 の 16） | 並びごとに `KEYWHEEL <名前> side=<0\|1> axis=<v\|h\|z\|->`（axis は並びごとに与える、前の動きが残した行き先。並びの間では持ち越さない。z は拡大）、続けてイベントごとに `KEYWHEEL <名前> <番号> <種類> zoom=<0\|1> dx=<n> dy=<n> -> <zoom\|vertical\|horizontal\|none> axis=<v\|h\|z\|->`（zoom はそのイベントで pointer.zoom の修飾が構成図で押されているか。`zoomAcc` を消すときは後ろに ` reset`）。種類は `-`（phase の無いマウスのホイール）、`begin`・`maybegin`・`change`・`end`・`cancel`（phase の `.began`・`.mayBegin`・`.changed`・`.ended`・`.cancelled`）、`mbegin`・`momentum`・`mend`・`mcancel`（momentumPhase の `.began`・`.changed`・`.ended`・`.cancelled`）。3.5.7・5.3 |
| 既定のキーの読めない所 | 標準エラー（どの起動でも） | `KEYMAP bad-default <配置> <id> <chord>`（3.5.2。配置は classic か fps。読めない既定のキーは捨てる） |
| keys.json | `VKEYMAP` の段（11.2 の T18 の 9〜14） | `VERIFY keymap: read=<readAs>`、`VERIFY keymap problem=<code> id=<id\|-> chord=<…\|-> text='<文>'`（3.5.6）、`VERIFY keymap notice '<行>'`（errors の段。`?` の本文の最初の空の行まで）、`KEYMATCH <文脈> <キー> <修飾> <id\|->`（rebind の段。`KeyGrid.match` で `resolve` だけ）、texts の段では `VDUMP begin VKEYMAP-labels` と `KEYLABEL`、`VDUMP begin VKEYMAP-text`・`VDUMP begin VKEYMAP-probe` と `KEYTEXT` の行（キーを付け替えた表で）。errors と statedir の段は、ビューアの標準エラーの `KEYMAP` で始まる行も見る（`keymap_run` が `build/verify-out/ui-<rid>.stderr.txt` に取る）。標準エラーには `KEYMAP read=<readAs> path=<path\|->`、`KEYMAP preset=<fps\|classic> from=<keys.json\|default\|scenario>`（15.1）と `KEYMAP problem=<code> id=<id\|-> chord=<…> <文>`（errors の段は `K-errors-stderr.txt` と完全一致、statedir の段は `KEYMAP read=off path=-` と `KEYMAP preset=classic from=scenario` の 2 行だけを見る（`KEYMAP_SCENARIO_STDERR`）。ほかの段は捨てる） |
| 配置の選び方・繰り返す印・Caps Lock | `VKEYMAP` の `VKEYMAP-preset`・`VKEYMAP-repeat`・`VKEYMAP-caps`（11.2 の T18 の 17。15.1） | `KEYPRESET launch-default=<classic\|fps>`（この版の既定）、`KEYPRESET launch scenario=0 read=off -> <配置> from=default`（起動の道 `KeyPreset.forLaunch` の結果）、`KEYPRESET def=<classic\|fps> scenario=<0\|1> read=<readAs> written=<JSON の形\|-> -> <配置> from=<keys.json\|default\|scenario>`（あれば ` problem=preset chord=<…\|->`）。`KEYREPEAT repeat <id> …`（繰り返す操作を表の順に）、`KEYREPEAT <文脈> <キー> repeat=<0\|1> -> <id\|-> <done\|dropped>`（id が無ければ後ろは無し）。`KEYCAPS <配置> <文脈> '<文字>' <修飾> caps=<0\|1> -> <id\|->` |
| fps の配置 | `VKEYMAP` の fps の段（11.2 の T18 の 18。15.1） | `VKEYMAP-grid`（`KEYGRID`）、`VKEYMAP-fulltable`（`KEYTABLE`・`KEYLABEL`・`KEYCHECK`）、`VKEYMAP-text`・`VKEYMAP-probe`（`KEYTEXT`。fps では `KEYTEXT help.top <配置の 1 行>` が `help#01` の前に入る）、`VKEYMAP-held`（`VERIFY KEYMAP-fps-<0\|1-g-held\|2-g>: …`。押し続けた `g` と 1 回の `g` の後の状態） |
| マウスの ⌘ | `VKEYMAP` の pointer の段（11.2 の T18 の 14） | `VERIFY pointer match flags=<修飾> -> <true\|false>`（作っただけのクリックのイベントが pointer.jump に合うか）、`VERIFY pointer hit=<same\|other>`（合成のクリックの前に、クリックする所の項目が部品の項目と同じか）、`VERIFY pointer wheel flags=<名前> zoom=<前> -> <後>`（構成図のビューに直接渡したホイールの前と後の、拡大の目標 `targetPct`。名前は `-`・`cmd`・`cmd+sideways`・`cmd+down`（マウスのホイール）と、`cmd+began`・`cmd+changed`・`cmd+changed-sideways`・`cmd+ended`・`cmd+momentum-began`・`cmd+momentum-ended`・`cmd+changed-after-notch`・`changed-off-board`（phase を CGEvent の欄に入れたトラックパッドの動き）。cmd+sideways とトラックパッドの動きは、`-> <後>` の後ろに ` x=<前> -> <後>`（構成図の横の位置 `offsetX`）。どの行も、その後ろに ` at=p`（ビューが受け取った点 `convert(e.locationInWindow, from: nil)` が、構成図の見えている所の真ん中 p と 0.5 pt 以内で合う。合わなければ ` at=(<x>, <y>) not p (<x>, <y>)`）。トラックパッドの動きは、` at=` の後ろ（行の最後）に ` got=<phase>/<慣性の phase> precise=<0\|1> dx=<n> dy=<n>`（ビューが受け取った NSEvent の phase の名前（無ければ `-`）、`hasPreciseScrollingDeltas`、`scrollingDeltaX`・`scrollingDeltaY`）。イベントを作れないか、画面が無い（`NSScreen.screens` が空）ときは `VERIFY pointer wheel flags=<名前> no event`。CGEvent を NSEvent にできないときは、ビューには渡さず `at=-`）、`VERIFY pointer zoomed <pct>`（拡大が当たった後の `VZoom.pct`。10 秒待っても変わらなければ `VERIFY timeout` の後に今の値）、`VERIFY pointer off-board moved=<n>`（構成図を閉じた後の spec のページで、`changed-off-board` の前と後の縦の位置 `offsetY` の差。spec のページは位置を覚えているので、始まりの位置でなく差を出す）。`VERIFY pointer panel type=<right\|left> flags=<-\|opt\|cmd+opt\|ctrl+opt> -> <true\|false>`（作っただけの右ボタン・左ボタンのイベントが pointer.panel（入力では `opt+rightclick`）に合うか。章 11 の 5k.5）。3.5.7 |
| 押している間の操作 | `VKEYMAP` の `VKEYMAP-hold`（11.2 の T18 の 20。15.5） | `KEYHOLD <場合> problem=<code> id=<id> chord=<…> text='<文>'`・`KEYHOLD <場合> KEYTABLE …`（予約の 4 つを本物にしたメモリの上の表に bindings を当てた結果）、`KEYHOLD press <文脈> <キー> <修飾> -> tap=<id\|-> hold=<id\|->`・`KEYHOLD press <文脈> mouse<N> <修飾> -> …`（`KeyMap.press`）、`KEYHOLD modifiers <文脈> <修飾> -> <id\|->`（⌥ だけ） |
| fps の繰り返しの速さ | `VKEYMAP` の repeat の段（11.2 の T18 の 22。15.5） | `KEYTIMING delay=<秒> rate=<回/秒> fastRate=<回/秒> fastAfter=<秒>`（その起動の `keymap.timing`） |
| キーの受け口 | `VHOLD` の `VHOLD-pure`（09 の V2-38。15.5） | `VHOLD scene <名前>`（I2d から、場面の始めに `KeyFake.down` を空にした後に、残っているキーを ` down=<キーの番号>` で足す。空にした後なので、ふだんは何も足されない。空にする行を外すと、前の場面で離しの無いまま残ったキーが出る）、事象ごとに `VHOLD <時刻> <事象>`（受け口が受け取った時は ` taken`）、タイマーで起きたことは `VHOLD <時刻> timer <行>`、窓を離れたら `VHOLD <時刻> away <理由>`。決めたことの行は `TAP <id>`・`HOLD down <id>`・`HOLD up <id>`・`HOLD cancel <id> reason=<resign\|deactivate\|sleep\|menu\|otherKey>`・`LONG <id>`・`REPEAT <id> n=<回数> at=<押してからの秒、小数 3 桁>`・`BUSY`（`KeyOut.line`）。最後に `VHOLD end` |
| キーの文脈 | `VKEYMAP` の `VKEYMAP-live` | `VERIFY keyctx <tag>: <文脈>`（`keyContext()` の名前。3.5.4） |

`vState` の 1 行:

```
VERIFY <tag>: page=<board|part|loading|failed|file> screen=<id> sel=<部品の name>[/<行の title>] lit=<N>
  scope=<0|1> strong=<N> tone=<blue|orange|-> caption='<注記>' changedOnly=<0|1> relatedOnly=<0|1> dense=<0|1>
  board=<w>x<h> canvas=<w>x<h> offset=<x>,<y> side=<幅|0> truncated=<N> selVisible=<0|1> panel='<右の欄の部品の name|->'
  totals=<検証済み>/<効いていない>/<テストなし・失敗>/<未計測>/<対象外>/<仕様にない分岐>
  record=<ios:fresh,android:missing,web:stale の形。有効なプラットフォームの順> tabs=<N> overlay=<kind|-> focus=<page|other>
  doc=<表示中のタブの rel の最後の部分>:<行> view=<view|raw|-> tab='<今のタブの題>' crumb='<パンくずの全部を › でつなぐ>' status='<ステータスバーの左の文字>'
```

（実際は 1 行。`scope` は `scopeOn`（真なら 1、偽なら 0）。`relatedOnly` は「関連する部品のみ表示」が入なら 1（構成図でない時も出す。章 11 の 5i.5）。`strong` は、4.6 の式で強くなる線の本数（置き方が点を返した線のうち）。`selVisible` は選んだ項目の矩形が `offset` と `canvas` の大きさの中に入っているか（部品の詳細で行の下に検証結果を出しているときは、行だけの部分で見る。6.8）。`doc` の行は、ファイルのページはキャレットのファイルの行、spec の文書・検証ページは選んでいる項目の `line`。`view` は spec の文書なら `view`、生の JSON なら `raw`、それ以外は `-`。`panel` は、構成図で右の欄に右クリックした部品があれば（`vp.panelShown()`）その name、ほかは `-`（章 11 の 5k）。`page` と `doc` 以外は、検証ページでないときは `-` か 0。）

`vStateAt(tag, width)` は、表示中の `visual` を `layout(width:)` でその幅に配置し、`computeScope` をやり直し、`vState(tag)` を出し、元の幅に配置し直す（`board` はその幅のもの。`canvas`・`side` はウィンドウのまま）。

`vLook(tag)`（章 11 の 5h.9）は次の 2 行を出す。どちらも幅に依らない。右の欄に右クリックした部品が出ているときだけ、3 行目を出す（章 11 の 5k。`ring` は描いた枠 `VDrawn.panelRing` がその項目か、`faint` はモデルの薄さ）。

```
VLOOK <tag>: sel=<vSelName> faint=<名前,…|-> lines=<強>/<弱>/<薄>
VLOOK <tag> drawn: faint=<名前,…|-> boxes=<N> alpha=<%.2f|-> lines=<強>/<弱>/<薄>
VLOOK <tag> panel: part=<名前> ring=<0|1> faint=<0|1>
```

- 1 行目はモデルから出す（`vp.faint`・`vp.lineTier`。矩形が `.zero` でない項目と、`laidEdges` が nil でない線だけを数える）。
- 2 行目は `vDrawAll()`（`vp.drawn = VDrawn()` にして、今のキャンバスの幅のままページ全体を区切って `cacheDisplay` で描き、送りを戻す。プロセスも待ちも使わない）の後の `vp.drawn` から出す。`boxes` は `faint ∪ clear` の数、`alpha` は `partAlpha`（nil なら `-`）、`lines` は描いた段ごとの数（線は prim の番号で数える）。
- 名前の並びは列の順、同じ列は `vs.parts` の順、見出しの行は最後。出した後で `vp.drawn = nil`。
- `VDUMP part` の `faded` は `vp.faint(v, 項目)`。

`vDump(tag)` は、ピクセルに依らない状態の写し。最初に `VDUMP begin <tag>` を出す（試験はこの行から次の `VDUMP begin` までを見る）。

- 構成図: 盤、見出し、お知らせ、見出しのボタン、置かれている部品を `order` の順に 1 行ずつ、続けて線、畳み、帯。
  ```
  VDUMP board width=<w> colW=<N> gap=<N> boardW=<N> dense=<0|1> truncated=<N>
  VDUMP boardhead title='<題>' count='<部品の数の文>' totals='<合計の行の文字>' platforms='<プラットフォームの文>' change='<変更の行。無ければ ->' records='<記録の行の文字>'
  VDUMP notice <warn|info> '<文>'
  VDUMP buttons changed=<on|off|faded> related=<on|off>
  VDUMP part <name> col=<0…5> rect=<x>,<y> <w>x<h> style=<tests|soft|none|plain> faded=<0|1> mocked=<0|1> tag=<changed|new|-> marks=<文字の並び|->
  VDUMP edge <from の name> -> <to の name> <solid|dashed> pts=<x>,<y> <x>,<y> …
  VDUMP group count=<N> open=<0|1> members=<name:分岐なし|未計測 を , で。5.4 の中身の順>
  VDUMP band y=<y> h=<h> parts=<N>
  VDUMP related of='<起点の部品の name>' shown=<出している部品の数> total=<画面の部品の数>
  ```
  `related` は「関連する部品のみ表示」が入の時だけ出す（帯の行の次、`VLAYOUT` の行より前。章 11 の 5i.5）。入の時、`edge` は両端が出す部品にある線だけ、`group` は出すメソッドだけを数えて並べ、1 つも無ければ `group` の行を出さない。`board`・`boardhead`・`notice` は、入でも画面全体の値のまま。
  `buttons` は、見出しの 2 つのボタンを最後に描いた時の見た目で、使った色から作る（枠が `Pal.vFadeLine` なら `faded`、地が `Pal.fg` なら `on`、ほかは `off`。`related` は地の色）。`changed` は「変更箇所のみ表示」の 5.2 の表の行（`off` 切、`on` 入、`faded` 押せない）、`related` は「関連する部品のみ表示」の切・入（章 11 の 5i の E12）。
  `notice` は 8.3 の 1 件に 1 行（`warn` = 注意、`info` = 案内）。`totals` の文字は、マークを除き、状態の名前と数を空白でつないだもの（例 `分岐・ケース・レスポンス 33 件: 検証済み 28 テストが効いていない 1 …`）。`records` は 8.2 の行の文字（区切りの空白 3 つを含む）。`rect` の y と帯の y は `top` からの差。`marks` は四角を左上から順に 1 文字: `V` 検証済み、`I` テストが効いていない、`B` テストなし・失敗、`U` 未計測、`X` 検証対象外、`O` 仕様にない分岐。

  `VDUMP edge` は、`vs.edges` の線のうち、閉じた「契約のないメソッド」の中身の線を除いた全部を、1 行ずつ出す（`vs.edges` の順）。`pts` の x・y は `VDUMP part` の `rect` と同じ原点（y は `top` からの差）で、縮尺を掛ける前の値。小数 2 桁まで、末尾の 0 は出さない。`laidEdges`（5.5 の 5）が `nil` の線（置き方に渡さなかった線と、`placeBoard` が投げたときの全部の線）は `pts=-`（今のモデルでは出ない）。`VDUMP part` は今のまま整数（四捨五入）で出す。

  シナリオ `VBOARD` は、構成図をダンプするたびに、その `VDUMP` の行の後（次の `VDUMP begin` の行より前）に、次の 3 行をこの順に 1 行ずつ出す（章 11 の 5g.13）。`VLAYOUT input <入力の JSON>`、`VLAYOUT names <JSON のオブジェクト>`、`VLAYOUT layout <出力の JSON>`。入力の `name` は画面の id（`VERIFY` の行の `screen=` と同じ値）。「関連する部品のみ表示」で置いた図では `<画面の id>#related:<起点の部品の id>`（章 11 の 5i.3）。入力と出力の中の部品は id（`VPart.id`）で書き、`VLAYOUT names` は、入力の部品の全部について、id をキー、`VDUMP part`・`VDUMP edge` が出す名前を値にしたもの。この 3 行は、シナリオのダンプの中だけで作る。通常の起動では作らない。
- 部品の詳細: 見出しの部分、表の行、右の欄。
  ```
  VDUMP title text='<題。ゼロ幅の空白を除く>' font=<題の pt を整数に> ident='<識別子。出さなければ ->' desc=<描いた行>/<説明の全部の行> descFont=<説明の地の pt を整数に。説明が無ければ -> marks=<残った ** と ` の数> more=<0|1>
  VDUMP head kind='<種類>' verify='<検証の名前>' note='<補足>' records=<プラットフォームごとの行を | でつなぐ>
  VDUMP row <title> kind=<branch|note|excluded|byunit|unitCase|uiCase|response|unspec|mutant|noise|caller> state=<VState> bars=<4 文字|-> caption='<帯の下の 1 行>' when='<vKVLine>' then='<vKVLine>' tag=<changed|new|->
  VDUMP fold byunit head='<畳んだ一覧の見出しの文字>' open=<0|1>
  VDUMP fold more section='<表の節の見出しの文字>' open=<0|1>
  VDUMP fold head section='<見出しの文字>' open=<0|1>
  VDUMP under <title> kind=<VDUMP row と同じ語> top=<y> row=<h> block=<h> next=<y|-> x=<x> w=<w> text='<文字を | でつないだもの>'
  VDUMP under -
  VDUMP panel scope=<範囲内の name を , で> emphasised=<強調する name を , で> mocked=<操作:マークの文字 を , で> chips=<iOS:失敗,…> verdict='<判定>' mutation='<6.6 の 2 のミューテーションの行を | でつないだもの。行を選んでいなければ空>' note='<6.6 の 1 の notes を描いた文字。行を選んでいない、または notes が無ければ空>'
  VDUMP side text='<文字を | でつないだもの>'
  ```
  `VDUMP title` の値は、最後に置いたときに `layoutPartHead` が入れたもの（`VerifyPage.headDump`）。行の数は、その時の幅で折り返した行の数（空行の間は数えない）。`descFont` は `mdAttr` に渡した地の文字の大きさで、`SF.body` なら 13。太字・コードの部分の大きさではない。`marks` は、描いた説明の文字と、見出しの部分の項目の `detail`（`w` の全文）の文字に残った `**` と `` ` `` の数の合計。説明が無ければ `desc=0/0 descFont=- marks=0 more=0`。

  `bars` は `O` OK、`G` 欠けている、`N` 対象外（斜線）、`U` 未計測（枠だけ。検出の `not_applicable` を含む）。`byunit` は `part.elsewhere` の行（畳んだ節の中でも出す）で、その `caption` は理由の文（`excluded.reason` を `vReasonText` で描いた文字。空なら空）。`fold byunit` の行は、`part.elsewhere` が 1 件以上あるときだけ、`byunit` の行の前に 1 行出す（`head` は 6.4 の「別のテストで検証（by: unit）」の節の見出しの文字。例 `別のテストで検証（by: unit）1 件`）。構成図の `group` の `members` は、畳まれていても全部出す（例 `members=onAppear:分岐なし,onScroll:分岐なし,onDisappear:分岐なし`）。note だけの行の `when` は、表の条件の欄に描いた文字（`vNoteCell`）。`panel` の `note=`、`byunit` の `caption=`、note だけの行の `when=` は、描くのと同じ関数で作った `NSAttributedString` の `string` を、`vDumpText` で 1 行にしたもの。`vDumpText` は `jsonString` の前後の `"` を除いた形で、`\` は `\\`、`"` は `\"`、改行は `\n`、タブは `\t` になる。そのため、この 3 つの欄だけ `"` が `\"` になり、ほかの欄（たとえば `when='data.email = ""'` のように生の `"`）と書き方が違う。`**` と `` ` `` は入らない。`panel` の行が使う行は、右の欄と同じく `part.elsewhere` の行も含む。

  `VDUMP fold more` の行は、表の畳みの行（`kind` が `fold`。「ほか N 件」）ごとに、`VDUMP row` の行の後に 1 行出す。`section` はその表の節の見出しの文字、`open` は表を開いているか（09 の V2-29 の `VPART-fold`）。`VDUMP fold head` の行は、畳みのある見出し（`kind` が `section`）ごとに、`VDUMP fold more` の行の後に 1 行出す。`open` はその見出しの下を開いているか（09 の V2-29 の `VPART-dblhead`）。

  `VDUMP under` は 6.8 の検証結果で、`panel` の行の前に 1 行出す。
  - 検証結果が無ければ `VDUMP under -`。あれば、選んでいる項目のものでなくても出す（題を `vState` の `sel` と比べて、選んでいない行の下に出ている誤りを見つけるため。09 の V2-29）。
  - `title` と `kind` は、その項目の `VDUMP row` の行と同じ。
  - `top` は行の項目の矩形の上端、`row` は行だけの高さ、`block` は検証結果の高さ。
  - `next` は、同じ表で次に置かれた行の上端。無ければ、その表の畳みの行（「ほか N 件」か「折りたたむ」）の上端。どちらも無ければ `-`。
  - `x` と `w` は、検証結果の左端と幅（6.8 の 3 の `bx` と `min(x0 + W - bx, 760)`）。
  - `text` は、検証結果の文字の op の文字列を、置いた順に `|` でつないだもの。文字列の中の `\` は `\\`、`|` は `\|`、改行は `\n` にする。
  - `VDUMP side` は、`panel` の行の後にいつも 1 行出す。
    - `buildPartPanel` を新しい `VOpWriter(x: 16, y: 16, w: 348)` に書かせる。
    - その ops のうち、文字が `VText.selBranch`・`selCase`・`selResponse` のどれかである最初の `.text`（6.6 の見出し）から最後までの文字を、同じ形でつなぐ。6.5 には同じ文字は無い。
    - 右の欄が出ていない幅でも出す。
  - どちらも `row` で始まらないので、`@count … VDUMP row …` には当たらない。
- 凡例: `VDUMP legend columns=<1|2> sections=6 states=6 height=<h>`。

`vDumpAt(tag, width)` は、表示中の `visual` を `layout(width:)` でその幅に配置し、`vDump(tag)` を出し、元の幅に配置し直す。ウィンドウの大きさに依らない期待値を書くために使う。

### 10.4 性能の目標と測り方

「中」は `VERIFY.spec`（共有アプリの `register`。部品 10、行 33）、「多」は `VERIFY.large`（`home`）。設定の `SPEC.mid`・`SPEC.large` は同じ 2 つの spec（章 09 の 3.3）。

| 項目 | 目標 | 測り方 |
|---|---|---|
| メモリ（構成図を開いて 10 秒後） | 同じ spec を文書で開いたときの値 ＋ 5 MB 以内 | `V1_PAGE=board … measure.py V1 --suffix=-board` と `SPEC1_FILE=mid … measure.py SPEC1 --suffix=-v-doc` の `footprint_mb` の差（どちらも 10.1 の起動の形） |
| メモリ（部品の詳細） | 同じく ＋ 5 MB 以内 | `V1_PAGE=part` |
| メモリ（メソッドの多い画面の構成図） | その spec の文書の値 ＋ 5 MB 以内 | `V1_PAGE=large` と `SPEC1_FILE=large` |
| 待機の CPU（30 秒） | 0.01 % 以下（今の spec の表示は 0.004〜0.008 %） | 同じ実行の `idle_cpu_pct` |
| 待機の CPU（最前面とみなす） | 文書を同じ条件で測った値 ＋ 0.02 % 以内（おおよそ 10 秒ごとの見直しの分） | 両方に `--frontmost` |
| ページを作る時間（モデルを受け取ってから。メインスレッド） | 中 30 ms 以下、多 120 ms 以下 | `VERIFY built … in N ms` |
| 配置 1 回 | 中 16 ms 以下、多 60 ms 以下 | `VERIFY laid out … in N ms` |
| 置き方 1 回（覚えた結果を使わない回） | 中 16 ms 以下、多 60 ms 以下 | `VERIFY laid out` の `placed=1` の行の `place=`。fixture では `check_board_layout.py --app … --time`（章 11 の 5g.11） |
| 選択を 1 つ動かす（構成図で。`computeScope` と右の欄の作り直し。描画を除く） | 8 ms 以下 | `VKEYS` の `VERIFY select max=N ms`（`SpecHost.select` の入口から出口まで。10.2） |
| 部品の詳細で選択を 1 つ動かす（6.8 の配置し直しと `computeScope` を含む。右の欄の作り直しと描画は含まない） | 中央値 16 ms 以下（fixture でいちばん行の多い部品の詳細、`all` の `onSubmit`） | `VKEYS` の `VERIFY select part median=N.N ms max=M.M ms n=K`（10.2） |
| 開く操作がメインスレッドを止める時間 | 50 ms 以下（読み込み中のページが出るまで） | `VERIFY open <pageKey> shown in N ms`（`openBoard`・`openPart` の入口から `code.show` の後まで） |
| 待機中の仕事 | タイマーを足さない。描き直しは選択・送り・配置・作り直しのときだけ | コードの確認と、上の待機の CPU |

**試験の駆動**: 合否を判定する試験の駆動は、章 09 の 5.2 の `tools/run-verify.py`（V1 が新設）に一本化する。`run-verify.py` は期待のファイル `tools/fixtures/verify-app-expected/` と出力を比べ、`STATE` の合図に応えて書き換えを行い、ビューアを直接起こす（`measure.py` を通さない）。`model` の部分は V1、`ui` の部分（11.2 の試験）は V2 が置く。VSTALE の書き換え（`STATE VSTALE-wait` で `printf '\n' >> <repo>/web/src/viewmodels/RegisterViewModel.ts`）も、試験では `run-verify.py` が行う。

**`tools/run-verify.sh`**（V1 が置いたもの。V2 は `ui` の受け渡しと、合否を判定しない `perf` を足す）: `tools/run-verify.sh [model|ui] [番号 …]` は引数を `python3 tools/run-verify.py` にそのまま渡すだけ（引数なしは `model` の後に `ui`）。

**`tools/run-verify.sh perf`**: 合否を判定しない。上の性能の目標の行（章 09 の P-1〜P-11）と静止画（章 09 の V2-17）を撮るためだけに使う。手順:

1. `python3 tools/verify-fixture.py build/fixtures/verify --case all` を流し、出力の `repo`・`verify`・`results`・`scenario`・`key` を変数に取る。以下の `measure.py` はすべて 10.1 の起動の形（`TZ=Asia/Tokyo SCENARIOS=<scenario>`、`--no-viz --no-actions --verify-dir <verify> --results-dir <results> <repo>`）。
2. `VBOARD`・`VPART`・`VLEGEND`（暗い見た目、続けて `--appearance light --suffix=-light`）、`VKEYS`、`VRACE` を 1 つずつ別のプロセスで流す。
3. `V1`（`V1_PAGE=board`・`part`・`large`）と `SPEC1`（`SPEC1_FILE=mid`・`large`）の組。
4. `VSTALE`: `measure.py VSTALE --frontmost` を後ろで流し、その出力のファイルに `STATE VSTALE-wait` の行が出るまで 0.2 秒ごとに見て（60 秒で打ち切り）、出たら `printf '\n' >> <repo>/web/src/viewmodels/RegisterViewModel.ts` を行う（`measure.py` が合図を送るまでの 10 秒の間）。`measure.py` の終わりを待つ。
5. 変えたサンプル（11.1）ごとに fixture を作り直して `V_SHORT=1` で流す: (a) `--case none` で `VBOARD`・`VPART`（`--suffix=-none`）。(b) `--case all` の後 `printf '{' > <verify>/<key>/register.ios.run.json` で `VBOARD`（`--suffix=-broken`）。(c) `--case all` の後 `python3 -c` で `<scenario>` から `VERIFY.tags` を消して `VBOARD`（`--suffix=-notags`）。
6. 各実行の出力を `build/logs/run-<シナリオ><suffix>.out` に、最後の 1 行を `build/verify-results.jsonl` に集める。最後に `FINISHED`。

`docs/dev/measure.md`（README の「計測」の節から移した）に、シナリオの名前とこのスクリプトを足す。

## 11. 受け入れ試験

### 11.1 サンプル

章 09 の共有アプリ `tools/fixtures/verify-app`（fixture の役割分担は章 09 の 1 節。設計の決定 I24）を、`tools/verify-fixture.py <出力> --case all` で使い捨てのリポジトリにして使う。記録の `inputs` はスクリプトが置いた実ファイルから計算するので、記録は「最新」になる（章 01 の共有サンプルは架空のソースのハッシュを持ち、木と照合すると必ず「古い」になるので、この章の試験には使わない）。中身はモックの会員登録の画面と同じ。

| 部品（`name`） | 列 | 検証 | 行と状態 |
|---|---|---|---|
| `register.json` | 0 | 画面テスト | ケース 5、すべて検証済み |
| `onSubmit` | 1 | 分岐テスト | 分岐 7 と対象外 1（`500`、`by: "unreachable"`）。分岐 3 がテストが効いていない、ほかの分岐は検証済み。タグ: 変更（行 `500` も変更） |
| `onEmailChanged` | 1 | 分岐テスト | 分岐 4、すべて検証済み。タグ: 変更 |
| `onPasswordChanged` | 1 | 分岐テスト | 分岐 3、すべて検証済み |
| `RegisterUseCase` | 2 | 呼び出し元（`onSubmit`）のテストで検証 | 行なし |
| `EmailNormalizer` | 2 | 検証なし（記録だけが知っている部品） | 仕様にない分岐 2（Web の記録だけ）。タグ: 新規 |
| `PasswordStrength` | 2 | 単体テスト | ケース 4、すべて検証済み |
| `UserRepository` | 3 | 呼び出し元（`onSubmit`）のテストで検証 | 行なし |
| `POST /members` | 4 | レスポンスのカバレッジ | レスポンス 5（`500` が対象外、ほかは検証済み）。タグ: 変更 |
| `ApiClient` | 5 | 共通処理テスト | ケース 2、すべて検証済み |

- プラットフォームは 3 つ。記録は 3 つとも最新。**ハッシュの先頭は固定の値ではなく、スクリプトが出す `hash7.register.<platform>` の行と比べる**（下の期待値の `<hash7.register.ios>` など）。実行は 12/02 10:14、ミューテーションは 12/02 10:20（`TZ=Asia/Tokyo` のとき）。
- `onSubmit` の範囲（`scope.real`）は `onSubmit`・`RegisterUseCase`・`UserRepository`、モックは `createUser`（`POST /members`）。
- 線は 9 本: 画面 → メソッド 3 つ、`onSubmit` → `RegisterUseCase`、`RegisterUseCase` → `UserRepository`、`UserRepository` → `POST /members`、`onEmailChanged` → `EmailNormalizer`、`onPasswordChanged` → `PasswordStrength`、`POST /members` → `ApiClient`（`label` = `401・426`）。
- 箱の題（5.4 の `vHeadline` と識別子）: `会員登録`、`登録の送信`、`メール入力`、`パスワード入力`、`登録処理`、`EmailNormalizer`、`PasswordStrength`、`会員の作成`、`会員作成 API`、`ApiClient`。幅 1100（`iw` 158）ではどれも切られない。既定のウィンドウでは切られる箱がある（`truncated` は問わない。12 節の P2）。
- 「変えたサンプル」（章 09 の 3.5）: (a) 記録のフォルダが空 = `--case none`。(b) `register.ios.run.json` の中身が `{` だけ = `--case all` の後で 1 バイト `{` で上書き。(c) タグなし = `--case all` の後で `scenarios.json` から `VERIFY.tags` を消す。

### 11.2 試験

どれも 10.4 の `run-verify.sh ui`（= `run-verify.py ui`）が流す。各試験の頭に「シナリオ、fixture、見る行」を書く。期待する出力のうち、書いていない項目は問わない。`N ms` と `mem` は比べない。`<hash7.register.ios>` などはスクリプトの出力の値。

**T1 配置（幅 1100）** — `VBOARD`、`all`、`VDUMP begin T1` の後: 期待（`colW = 178`、`gap = 44`、盤の幅 1100）:

```
VDUMP board width=1100 colW=178 gap=44 boardW=1100 dense=0 truncated=0
VDUMP part register.json col=0 rect=16,0 178x106 style=tests faded=1 mocked=0 tag=- marks=VVVVV
VDUMP part onSubmit col=1 rect=238,0 178x106 style=tests faded=0 mocked=0 tag=changed marks=VVIVVVVX
VDUMP part onEmailChanged col=1 rect=238,120 178x106 style=tests faded=1 mocked=0 tag=changed marks=VVVV
VDUMP part onPasswordChanged col=1 rect=238,240 178x106 style=tests faded=1 mocked=0 tag=- marks=VVV
VDUMP part RegisterUseCase col=2 rect=460,0 178x106 style=soft faded=0 mocked=0 tag=- marks=-
VDUMP part EmailNormalizer col=2 rect=460,120 178x106 style=none faded=1 mocked=0 tag=new marks=-
VDUMP part PasswordStrength col=2 rect=460,240 178x106 style=tests faded=1 mocked=0 tag=- marks=VVVV
VDUMP part UserRepository col=3 rect=682,0 178x106 style=soft faded=0 mocked=0 tag=- marks=-
VDUMP part POST /members col=4 rect=904,0 178x106 style=tests faded=0 mocked=1 tag=changed marks=VVVXV
VDUMP part ApiClient col=5 rect=904,414 178x106 style=tests faded=1 mocked=0 tag=- marks=VV
VDUMP band y=370 h=168 parts=1
```

線は 9 行（ダンプは `vs.edges` の順に出す。下の並びは読みやすさのための順で、ダンプの順とは違う。`solid`・`dashed` は `VEdge.inferred` のとおり。試験は順を見ず、両端で突き合わせて `pts` を比べる）:

```
VDUMP edge register.json -> onSubmit solid pts=194,53 238,53
VDUMP edge register.json -> onEmailChanged solid pts=194,53 216,53 216,136 238,136
VDUMP edge register.json -> onPasswordChanged solid pts=194,53 216,53 216,256 238,256
VDUMP edge onSubmit -> RegisterUseCase dashed pts=416,53 460,53
VDUMP edge onEmailChanged -> EmailNormalizer dashed pts=416,173 460,173
VDUMP edge onPasswordChanged -> PasswordStrength dashed pts=416,293 460,293
VDUMP edge RegisterUseCase -> UserRepository solid pts=638,53 682,53
VDUMP edge UserRepository -> POST /members solid pts=860,53 904,53
VDUMP edge POST /members -> ApiClient dashed pts=1082,94 1088,94 1088,382 928,382 928,414
```

最初の選択は `onSubmit`（`faded` はその選択のもの）。箱の高さ 106 = 上段 56（5.4。題の長さに依らない）＋ 下段 50（四角 1 段、または文 1 行）。箱の間は 14（120 = 106 + 14）。帯の上端 370 = いちばん下の箱の下端 346 + 24。帯の頭は 44（ラベルがあるとき。ラベルが無ければ 36 で、帯の高さは 160、`ApiClient` の y は 406、最後の線の終わりは `928,406`）。ラベルの矩形は `934,386` から高さ 18（幅は測った値）。`EmailNormalizer` の下段の 2 行目は `仕様にない分岐: Web 2` の 1 行。

**T2 選択とテスト範囲（幅 1100）** — `VBOARD`、`all`、`VERIFY T2-…` の行:

| 選ぶ部品（tag） | 期待 |
|---|---|
| `onSubmit`（`T2-method`） | `lit=3 scope=1 strong=2 tone=blue caption='onSubmit のテスト範囲: 範囲内は実コードで動き、POST /members はモック'` |
| `RegisterUseCase`（`T2-passThrough`） | `lit=3 scope=1 strong=2 tone=blue caption='onSubmit のテスト範囲内で、実コードのまま実行される'` |
| `EmailNormalizer`（`T2-noTests`） | `lit=1 scope=1 strong=0 tone=orange caption='検証なし: どのテストでも実行されない分岐がある（Web 2）'` |
| `PasswordStrength`（`T2-helper`） | `lit=1 scope=1 strong=0 tone=blue caption='単体テストの範囲: PasswordStrength のみ'` |
| `POST /members`（`T2-api`） | `lit=1 scope=1 strong=0 tone=blue caption='レスポンスのカバレッジ: 定義された 5 種を onSubmit の分岐と照合する'` |
| `ApiClient`（`T2-appWide`） | `lit=1 scope=1 strong=0 tone=blue caption='共通処理テストの範囲: ApiClient のみ'` |
| `register.json`（`T2-screen`） | `lit=8 scope=1 strong=7 tone=blue caption='画面テストの範囲: 画面から Repository まで実コード'` |

`strong` は、T1 の 9 本のうち、両端が `lit` にある線の本数。`T2-method` と `T2-passThrough` の強い線は、`onSubmit` から `RegisterUseCase` への線と、`RegisterUseCase` から `UserRepository` への線。`T2-screen` は、画面からの 3 本と、列 1〜3 の中の 4 本（`UserRepository` から `POST /members` への線と、`POST /members` から `ApiClient` への線は範囲の外）。選択が部品でないときの期待も 1 つ見る: `VERIFY VBOARD-11-large-group`（`home` で「契約のないメソッド」の行を選んだ状態）の行が `scope=0 strong=0 tone=-`。

**T3 合計と見出し** — `VBOARD`、`all`、`VERIFY VBOARD-1-default` と `VDUMP begin VBOARD-1` の後: `totals=28/1/0/0/2/2`、`record=ios:fresh,android:fresh,web:fresh`。

```
VDUMP boardhead title='会員登録' count='部品 10（うち検証なし 1）' totals='分岐・ケース・レスポンス 33 件: 検証済み 28 テストが効いていない 1 テストなし・失敗 0 未計測 0 検証対象外 2 仕様にない分岐 2' platforms='テストは iOS・Android・Web の 3 プラットフォームで実行する。' change='変更: feat/register-409' records='記録   iOS ハッシュ <hash7.register.ios> · 12/02 10:14 · 検出 12/02 10:20   Android ハッシュ <hash7.register.android> · 12/02 10:14 · 検出 12/02 10:20   Web ハッシュ <hash7.register.web> · 12/02 10:14 · 検出 12/02 10:20'
```

`VDUMP notice` の行は 0。

**T4 既定のウィンドウ** — `VBOARD`、`all`、`VERIFY VBOARD-1-default`（1440 × 900）: `side=300`、`dense=0`、`board` の幅 ≦ `canvas` の幅（差は 0〜3。5.3）、`offset=0,…`（横に送れない）。

**T5 狭いウィンドウ** — `VBOARD`、`all`、`VERIFY VBOARD-9-narrow`・`VBOARD-9-L`・`VBOARD-9-H`: `VBOARD-9-narrow` は `side=0`、`board=650x…`、`canvas` の幅が 650 未満（940 × 700 のウィンドウで約 621）。`VBOARD-9-L` は `offset=<650 - canvas の幅>,…`（±1 まで合う。`canvas` の幅は小数を持ち、`canvas` と `offset` が別々に丸められるため）、`VBOARD-9-H` は `offset=0,…`。

**T6 キー** — `VKEYS`、`all`、`VERIFY VKEYS-<番号>`（1 つ送るごとに `vState`）:

| # | 手順 | 期待 |
|---|---|---|
| 1 | spec を文書で開き `g` | `page=board sel=onSubmit tabs=2 tab='register 構成図' crumb='会員登録 › 構成図 › ViewModel › onSubmit'`、`status` が `構成図（g で閉じる · l で凡例）` を含む |
| 2 | `j`、`k` | `sel=onEmailChanged`、`sel=onSubmit` |
| 3 | `m` | 変わらない（`page=board`） |
| 4 | `Enter` | `page=part sel=onSubmit/3 tabs=3 side=380 tab='register › onSubmit' crumb='会員登録 › ViewModel › onSubmit › 分岐 3'`、`status` が `部品の詳細（g で構成図 · l で凡例）` を含む |
| 5 | `j` | `sel=onSubmit/4`。続けて `vDump("VKEYS-5")`（6.8。09 の V2-29）。続けて、検証結果が下にはみ出す場面: `vSelectRow("5")`、行 4 の上端が上から `H − 80`（H は canvas の高さ）に来るように送り（`setOffset`）、`k` を送る。`VERIFY VKEYS-5kpos: before=<押す前の、行 4 の上端の画面での高さ> after=<押した後の同じ値>`、`vState("VKEYS-5k")`・`vDump("VKEYS-5k")` を出す。続けて、キーで選択が変わらない場面（6.8 の 4）: `End` で最後の項目（検証結果のある行）を選び、`vState("VKEYS-5end")` を出す。その上端が上から `H − 120` に来るように送り、`j` を送る（選択は変わらない）。`VERIFY VKEYS-5jpos: before=<押す前の、その行の上端の画面での高さ> after=<押した後の同じ値>`、`vState("VKEYS-5j")`・`vDump("VKEYS-5j")` を出す。続けて、検索の `n` で選択が変わらない場面: 行 4（`VKEYS-5r`）と行 1（`VKEYS-5n`）の順に、`vSelectRow` で選び、その項目の `searchText`（ほかの項目にもあれば `detail` の文字）を、ほかのどの項目の `searchText` にも無いときだけ検索の語にする（無ければ `VERIFY <名前> no term`）。行 4 では、行の上端を画面の上から −(行の高さ + 40) に送る（行は上に隠れ、検証結果は見える）。行 1 では −(行の高さ + 検証結果の高さ + 40) に送る（どちらも上に隠れる。行 4 はページの下の方にあって、そこまで送れない）。`n` を送り（選択は変わらない）、`VERIFY <名前>pos: before=<押す前の、行の上端の画面での高さ> after=<押した後の同じ値>`、`vState(<名前>)`・`vDump(<名前>)` を出し、検索の語を元に戻す。最後に `vSelectRow("4")` で行 4 に戻す。選択は `onSubmit/4` に戻るので、手順 6 は変わらない |
| 6 | `Enter` | `page=file doc=register.spec.json:<分岐 4 の行> view=raw` |
| 7 | `[` | `page=part sel=onSubmit/4` |
| 8 | `b` | `page=file`、`doc` は iOS の実装のファイルで、行は `results["ios"].killer` の行（無ければ `impl["ios"].startLine`）。`overlay=bind`（一覧は 3 件になるが、`vState` に件数は出ないので比べない） |
| 9 | `Esc`、`[` | `page=part sel=onSubmit/4` |
| 10 | `T` | `page=file`、`doc` は `results["ios"].testLoc` のファイルと行、`overlay=bind`（件数は比べない） |
| 11 | `Esc`、`[`、`g` | `page=board sel=onSubmit tabs=5`（spec、構成図、部品の詳細、実装、テスト） |
| 12 | `f` | `changedOnly=1`。`vDump` で `faded=0` は `onSubmit`・`POST /members`（`POST /members` はモックの API で、関係があり、タグもある） |
| 13 | `>` | `sel=onEmailChanged` |
| 14 | `<`、`f` | `sel=onSubmit`、`changedOnly=0` |
| 15 | `.`、`v` | どちらも変わらない（`sel=onSubmit changedOnly=0`。警告音） |
| 16 | `l`、`j`、`l` | `overlay=legend`、`overlay=legend`、`overlay=-`。`focus=page` |
| 17 | `:` | 変わらない（`overlay=-`） |
| 18 | `y` | `VERIFY pasteboard 'docs/screens/json/register.spec.json:<onSubmit の places の先頭の行>'` |
| 19 | `g` | `page=file doc=register.spec.json:<onSubmit の places の先頭の行>`、構成図のタブは無い（`tabs=4`） |
| 20 | `[` | `page=board sel=onSubmit tabs=5` |
| 21 | `x` | `tabs=4`、`page` は直前に見ていたタブ |

**T7 部品の詳細（`onSubmit`）** — `VPART`、`all`、`VDUMP begin VPART-1`・`T7-row1`・`T7-row4` の後。期待（抜粋）:

```
VDUMP title text='onSubmit' font=20 ident='RegisterViewModel.onSubmit' desc=1/1 descFont=13 marks=0 more=0
VDUMP head kind='ViewModel のメソッド' verify='分岐テスト' note='7 分岐 × 3 プラットフォーム ＝ 21 テスト（検証対象外の 1 分岐はテストなし）' records=iOS: ハッシュ <hash7.register.ios> · 12/02 10:14 · 7 テスト成功|Android: ハッシュ <hash7.register.android> · 12/02 10:14 · 7 テスト成功|Web: ハッシュ <hash7.register.web> · 12/02 10:14 · 7 テスト成功
VDUMP row 1 kind=branch state=verified bars=OOOO caption='4 項目すべて OK' when='data.email = ""' then='api.createUser = "not-called", data.emailError = "@register_email_required"' tag=-
VDUMP row 3 kind=branch state=ineffective bars=OOGO caption='「検出」が欠けている' when='data.isSubmitting = true' then='data.isSubmitting = true' tag=-
VDUMP row 500 kind=excluded state=excluded bars=NNNN caption='検証対象外（テストなし）' when='excludedOutcomes = api.createUser · 500' then='検証対象外（spec で除外）' tag=changed
```

行は 8、最初の選択は行 3（`VPART-1` の `vState` が `sel=onSubmit/3`）。`VPART-1` の右の欄: `VDUMP panel scope=onSubmit,RegisterUseCase,UserRepository emphasised=onSubmit mocked=createUser:- chips=iOS:成功のまま,Android:成功のまま,Web:成功のまま verdict='3 プラットフォームとも成功のまま（バグを検出できていない）'`。`T7-row1`: `emphasised=onSubmit mocked=createUser:呼ばれない chips=iOS:失敗,Android:失敗,Web:失敗 verdict='3 プラットフォームとも失敗（バグを検出できている）'`。`T7-row4`（`api.createUser` を呼ぶ行）: `emphasised=onSubmit,RegisterUseCase,UserRepository mocked=createUser:分岐 4 で実行`（6.5 の強調の規則）。

**T8 種類ごと** — `VPART`、`all`、`VDUMP begin VPART-4`〜`VPART-9`: `PasswordStrength` は `kind=unitCase` の行 4（`bars=OOOO`）。`EmailNormalizer` は `VDUMP head … verify='検証なし' note='専用の単体テスト（unitContracts）がない'` と `kind=unspec` の行 2。`POST /members` は `kind=response` の行 5（`bars=-`、`500` が `state=excluded`）。`register.json` は `kind=uiCase` の行 5（`bars=-`）。`RegisterUseCase` は `kind=caller` の行 1（`onSubmit`）。`PasswordStrength` の見出しは `VDUMP title text='PasswordStrength' font=20 ident='-' desc=0/0 descFont=- marks=0 more=0`、`register.json` の見出しは `VDUMP title text='register.json' font=20 ident='-' desc=1/1 descFont=13 marks=0 more=0`。

**T9 記録なし** — `VBOARD`・`VPART`、(a)（`V_SHORT=1`、`--suffix=-none`）: `VERIFY VBOARD-1-default` が `totals=0/0/0/29/2/0`、`record=ios:missing,android:missing,web:missing`。`VDUMP begin VBOARD-1` の後の `part` の行の `marks` に `V` が無い。`boardhead` の `count='部品 9'`（記録だけが知っている `EmailNormalizer` が無い）。`notice` はちょうど 1 行で `VDUMP notice info '検証の記録がありません。「検出」と「最新」は未計測です。記録は jsonui-test verify run で作成します（検出は jsonui-test verify mutate）。'`。`VDUMP begin VPART-1` の後の分岐の行は `bars=OOUU`、`caption='未計測: 検出・最新'`。

**T10 壊れた記録** — `VBOARD`、(b)（`V_SHORT=1`、`--suffix=-broken`）: `record=ios:unreadable,android:fresh,web:fresh`。`notice` はちょうど 1 行で `VDUMP notice warn '記録を読めません（register.ios.run.json: 記録が JSON として読めません）。この記録は無いものとして扱います。'`（文は章 01・02 の文言）。`onSubmit` の四角は `marks=UUIUUUUX`（iOS が未計測なので検証済みの分岐は未計測になり、分岐 3 は Android・Web で検出が欠けているので、強さの順（章 02 の 6.4）でテストが効いていないのまま）。アプリは落ちない（`READY` まで流れる）。

**T11 古い記録と作り直し** — `VSTALE`、`all`（`--frontmost`。10.4 の 4 でファイルを書き換える）: `VERIFY built board register …` が 2 行（開いたときと作り直し）。`VERIFY VSTALE-after` が `record=ios:fresh,android:fresh,web:stale` で、`sel` は `VSTALE-before` と同じ。`VDUMP begin VSTALE-after` の後の `notice` はちょうど 1 行で `VDUMP notice warn '記録が古い（Web）: 入力ファイル 1 件が変わっています（RegisterViewModel.ts）。jsonui-test verify run で更新します。'`。

**T12 競合** — `VRACE`、`all`（新しいプロセス）: `VERIFY dropped board|docs/screens/json/register.spec.json` がちょうど 1 行（最初の `x` の分）で、その前に `VERIFY built board` は出ない。`VERIFY VRACE-1` は `page=file tabs=1`。2 回の `g` の 1 回目はキャッシュから同期で戻るので `VERIFY built board register …` が 1 行出てよい。`VERIFY VRACE-2` は `page=file tabs=1`（構成図のタブは残らない）。落ちない。

**T13 ホバーとクリック** — `VKEYS`、`all`: `VERIFY hover …: onSubmit 分岐 1: 検証済み`。`VERIFY T13-dbl` が `page=part sel=onSubmit/1`。ボタンの上の `VERIFY hover …: 変更箇所のみ表示（f）`、`VERIFY T13-btn` が `changedOnly=1`。(c)（`VBOARD`、`V_SHORT=1`、`--suffix=-notags`）では `VERIFY VBOARD-1-f` が `changedOnly=0` で、`status` が `この画面に変更箇所はありません` を含む。

**T14 メソッドの多い画面** — `VBOARD`、`all`、`VDUMP begin VBOARD-10`・`VBOARD-11` と `VERIFY VBOARD-12-large-end`: `VBOARD-10` に `VDUMP board … dense=1` と `VDUMP group count=4 open=0`。`VBOARD-11` は `open=1` で、`part` の行が `VBOARD-10` より 4 多い。`VBOARD-11dbl0` は `open=1`、`VBOARD-11dbl` は `open=0` で `page=board`（ダブルクリックで開閉が 1 回だけ。5.7 の 4）。`VBOARD-12-large-end` は `selVisible=1`。10.4 の「多」の目標を満たす。`VBOARD-10` と `VBOARD-11` で、列 0〜4 の `VDUMP part` の行は、増えた 4 行のほかは `rect=` が同じ（開閉で列 0〜4 の箱は動かない）。帯の箱（`col=5`）の y と `VDUMP band` の y は、開くと同じ分だけ大きくなる。

**T15 凡例** — `VLEGEND`、`all`: `VDUMP begin VLEGEND-1` の後に `VDUMP legend columns=2 sections=6 states=6 height=…`、`VLEGEND-narrow` の後は `columns=1`。静止画 `VLEGEND-1-top` に 6 つの状態のマークがすべて写っている（目で確かめる）。

**T16 今までの画面が変わらない**（00 の 7.2、章 09 の V2-16）: `python3 tools/verify-fixture.py build/fixtures/verify --case all` が書く `scenarios.json`（`SPEC`・`ATTR`・`API`・`KEYS`・`S3` の塊を含む。章 09 の 3.3）で、`SPEC`・`ATTR`・`API`・`KEYS` を `SCENARIOS=<scenario> python3 tools/measure.py <名前> --suffix=-before|-after --no-viz <repo>`（前のビルドは `CODEVIEW_BIN`）で流し、`build/results.jsonl` の `lines` の `SPEC …`・`ATTR …`・`API …`・`KEY …` の行が同じ（`ms`・`mem` を除く）。続けて `SPEC1_FILE=mid` で `SPEC1` を前後で流し、`footprint_mb` の差が ±1 MB 以内。前後とも新しいオプションは付けない。試験する人の `scenarios.local.json` は使わない。どのシナリオもファイルを書かない（読むだけ）。

**T17 見た目**: `VBOARD`・`VPART`・`VLEGEND` の静止画を暗い見た目と明るい見た目で撮り、設計者がモックと見比べる。確かめる点: 2 段の箱、6 つのマークの形、テスト範囲の注記と強い線、帯、タグ、右の欄の並び。箱・線・ラベルが重なっていないこと。

**T18 キーの割り当て**（3.5。`python3 tools/run-verify.py ui T18`）— `VKEYMAP`、`all`（`V_SHORT=1`）。合格は `VERIFY TEST T18 OK`。クリップボードに触れない（グリッドは `resolve` だけで `perform` を呼ばない）。起こすのは `drive()` のビューアだけ。`time.sleep`・`Thread.sleep` を使わない。

1. `VKEYMAP` を 1 回流す。`VDUMP begin VKEYMAP-grid` の `KEYGRID` の行が `K-grid.txt`（`#` の行を除く）と完全に一致する。`K-grid.txt` は、`handleKey`・`VConfirm.key`・`SpecCanvas.keyDown` を `resolve` と `perform` に分けた K0 のビルドで作った、今の割り当ての記録（依頼 D の Esc で、page.code.board の escape の行だけが変わった。依頼 G のキーで、page の文脈の `'C'` の plain・shift が chat.toggle になり、チャットの欄の 2 つの文脈（page.chat.input・page.chat.box）を canvas の前に足した。この 2 つの塊は 12 の 5.2 の 4 と 3.5.4 から手で書いた。3.5.4 と K-grid.txt の頭の注）。キーは 114 個（名前のあるキー 14、ASCII の 0x20〜0x7E、`¥`・`é`・`あ`・`f1`・空の文字）、修飾は 16 通り、文脈は 25 個。
2. `K-match.txt` の 1 行 `<文脈> <キー> <修飾> <id|->` ごとに、文脈が 25 個のどれか、キーがグリッドの 114 個のどれか、修飾が 16 通りの名前のどれかで（書き間違えた行が `-` のまま通らないため）、グリッドの値が同じ（`same-as` はたどる。無ければ `-`）。
3. `K-ctx.txt` の行が出力の中に順に現れる（`VERIFY keyctx spec: page.code.file` … `VERIFY keyctx part: page.code.part`、続けて部品のページでチャットの欄を開いた `VERIFY keyctx chat: page.chat.input` と、欄の「送る内容」の箱を first responder にした `VERIFY keyctx chatBox: page.chat.box`。依頼 G）。
4. ソースの決まり（3.5.8）: 自己確認（3.5.8 の見本）が通ったうえで、`Sources/*.swift` の違反が 0 件（使われない許す行も無い）。
5. `VDUMP begin VKEYMAP-table` の `KEYTABLE`・`KEYLABEL`・`KEYCHECK` の行が `K-table.txt`（3.5.2 の表から書いたもの。`#` の行を除く）と完全に一致する。1〜4 は、`resolve` が表を読むようになった後もそのまま通る（グリッドは K0 と同じ。依頼 D の Esc の 1 行を除く）。
6. `VDUMP begin VKEYMAP-text` の `KEYTEXT` の行が `K-text.txt`（e36b0bf の文字を手で写したもの。ヘルプの行は keys の後のタブも写す（later-c C3 で空白の詰め物から替えた）。`board.noGit` の行は宿題 5 の C4 で足した）と完全に一致する。ヘルプの 20 行目（Esc。3.5.5）は依頼 D の Esc で、21 行目（右クリック）は依頼 H で、23・24 行目（チャットの欄）は依頼 G のキーで足した行で、e36b0bf には無い（22 行目が e36b0bf の 20 行目、25〜31 行目が e36b0bf の 21〜27 行目）。`panel.back`（右の欄の 2 行目の括弧。依頼 H）も e36b0bf に無い。末尾のチャットの欄の 4 つの文（`chat.mark`・`chat.close`・`chat.empty`・`chat.hint`。3.5.5）も依頼 G で足した。
   `hint.b`・`hint.bFind`・`hint.t` は前の `  ·  ` を外した新しい形で、e36b0bf の文字をそのまま写せない。つないだ形の `hint.joined` が、e36b0bf の `hintPart + hintB(…) + hintT` と同じ文字。`board.pick`（構成図で選択なしのときのヒント。K5）は e36b0bf に無く、依頼 D の `VText.hintPick`（main 8c65eb2 の `↑↓ j k → 部品を選ぶ`）を写したもの。
7. `VDUMP begin VKEYMAP-probe` の `KEYTEXT` の行が `K-probe.txt`（手で印を付けたもの）と完全に一致する。
8. probe の各行の印を `KEYLABEL` のラベルで埋めると、同じ名前の text の行になる。ヘルプの行は `subst(keys) + "\t" + subst(desc)`（later-c C3。前は空白で幅をそろえていた）。印に当たるラベルが無ければ赤。この比べ方も、メモリの中の見本で赤になることを先に確かめる（`key_fill_self_check`: 印を埋めた形が text と違う組と、ヘルプの行を空白で詰めた組が赤、正しい組が緑。通らなければ T18 は赤）。
9. keys.json の段は `keymap_run(rid, phase, keys=None)` で 1 回ずつ起動する（`vwide_run` にならう。`all`、段ごとの state `build/verify-out/state-keymap-<段>`、起動の前にその prefs.json があれば消す、`--no-viz --no-actions`、`V_KEYMAP_PHASE=<段>`）。errors: `run-verify.py` の `KEYMAP_ERRORS_INPUT` を `build/verify-out/keymap/` の `KEYMAP_ERRORS_FILE`（`errors \u0001.json`。空白と制御文字を含む名前で、標準エラーの path= を通す）に置いて `--keys` で読ませ、`VERIFY keymap` で始まる行が `K-errors.txt`（読みの 1 行、問題の 23 行、知らせの 7 行。予約の id の見本の行は無い: main 8f62305 の取り込みで表に予約の id が無くなった（09 の K-1 の試験の空き））と完全に一致し、ビューアの標準エラーの `KEYMAP` で始まる行が `K-errors-stderr.txt`（読みの 1 行、配置の 1 行（`KEYMAP preset=classic from=scenario`。15.1）と問題の 23 行。keys.json の場所は `keymap_path_shown`（制御文字だけ `\u{XX}`）の形で `<keys>` にして比べる。手で写して確かめたもの）と完全に一致し、`KEYTABLE` の 27 行（`KEYMAP_ERRORS_TABLE`）が順に現れ、入力のバイトが変わらない。入力には、制御文字と空白を含む 40 文字を超える読めないキー（tag.next。2 つ目の制御文字の `\u{01}` が 38〜43 字目にまたがるので、その前で切る）、Unicode のスカラーが 5 つの 1 字（board.scrollStart。bad-chord）と 4 つの 1 字（board.scrollEnd。使える）、空のキー（tag.prev。`chord=""`）、空白を含む知らない名前（`board toggle`）を入れる（3.5.6 の書いたまま出す文字）。マウスの操作の、ほかの形（pointer.jump に `cmd+j`・`cmd+wheel`。bad-chord は並びの最初の `cmd+j` を名指す）と ⌘ の無い形（pointer.zoom に `opt+wheel`。pointer-needs-cmd）、キーボードの操作のマウスの形（legend.open に `cmd+click`。bad-chord）、board.changedOnly に `rightclick`（bad-chord）、pointer.panel に `cmd+click`（bad-chord。11 の 5k.5）も入れる（3.5.6・3.5.7）。チャットの欄の箱が scope をまたいで引く 3 つのぶつかり（chat.toggle に `escape`・`cmd+c`。chat.leave と chat.edit.copy から外す conflict-default。12 の 5.2、keys-b）も入れる。
10. files: 12 個のファイル（missing・notjson・notobject・format・newer・noversion・badbindings・ok、ok を空白で 256 KiB ちょうどにした limit、limit へのリンクの link、1 バイト多い big、FIFO の fifo）で 1 回ずつ起動し、ランナーが作る `<名前> read=<x> <code…>` の 12 行と、出てきた `text <code> '<文>'` の 3 行が `K-files.txt` と完全に一致する。ok・limit・link のときは `KEYTABLE board.toggle scope=global keys='G'` が出る。書いたファイルはバイトが変わらない。fifo・link もランナーが作り、最後に消す。
11. rebind: board.toggle を `G`、overlay.close を `escape`・`x`、review.approve を `A`、dialog.copy を `z`、canvas.pageDown を `end` にした入力で、`K-rebind.txt` が順に現れる。page・overlay は動きで（`g` では開かず `G` で開く、`x` でヘルプが閉じ、`q` では閉じずアプリも終わらない）、review・dialog・canvas は `KEYMATCH`（`resolve` だけ）で確かめる。
12. statedir: `build/verify-out/state-keymap-statedir/keys.json` に 11 と同じ中身を置き、`--keys` を付けずに起動すると `VERIFY keymap: read=off` で、`g` で構成図が開く（`K-statedir.txt`）。keys.json のバイトが変わらない。`~/.local/state/jui-codeview` の一覧（`listing()`。名前・大きさ・時刻だけで、中身は開かない）が変わらない。ビューアの標準エラーの `KEYMAP` の行が `KEYMAP read=off path=-` と `KEYMAP preset=classic from=scenario` の 2 行だけ（`KEYMAP_SCENARIO_STDERR`）。同じなら `KEYCHECK statedir same` の 1 行を出し、違えば変わった名前（そのフォルダからの相対）を 10 個まで出して赤（大きさ・時刻・中身は出さない）。
13. texts（13a〜13g）。どれも `VERIFY keymap` で始まる行、`VDUMP begin VKEYMAP-text`・`VDUMP begin VKEYMAP-probe` と `KEYTEXT` の行が期待のファイルと完全に一致し、probe の各行の印をその起動の `KEYLABEL`（`VDUMP begin VKEYMAP-labels`）で埋めると同じ名前の text の行になり（8 と同じ `key_fill_compare`）、入力のバイトが変わらない。期待のファイルは K-text・K-probe（13e・13f は K-fps-text・K-fps-probe）の写しに、変わる行を手で書いたもの（13e〜13g は出力を写さずに書いた）。
   - 13a: `run-verify.py` の `KEYMAP_TEXTS_INPUT`（overlay.up を `shift+up`・`k`、overlay.down を `shift+down`・`j`、overlay.prevProject・find.prev・focus.next・cursor.left・screen.next・pointer.panel を `[]`、find.next を `cmd+g`、file.quickOpen を `o`・`cmd+p`、chain.slot3 を `c`、chat.toggle を `opt+c`）で起動し、`VERIFY keymap` で始まる行、`VDUMP begin VKEYMAP-text`・`VDUMP begin VKEYMAP-probe` と `KEYTEXT` の行が `K-texts-rebind.txt` と完全に一致する（つなぎ方、次・前の分け方、first への戻り、drop、ヘルプの 03・27・29、slotMore・slotHead、キーを外した pointer.panel のヘルプの 21 の「—」と、括弧が「（Esc で戻る）」だけになること（文と probe の両方）、チャットの欄の印・閉じる・ヘルプの 23 行目が `⌥C` になること。chain.slot3 の `c` は mode.changes から外れる（conflict-default）ので、知らせの行も通る）。
   - 13b: `KEYMAP_FALLBACK_INPUT`（dialog.next を `l`、dialog.prev を `h`、overlay.close を `q`、overlay.up を `left`・`k`・`ctrl+p`、overlay.down を `right`・`j`・`ctrl+n`、overlay.pick を `tab`、cursor.up を `opt+k`、cursor.down を `opt+j`、cursor.left を `opt+h`、cursor.right・chain.slot3・screen.next・screen.prev・board.deselect・chat.toggle・chat.send を `[]`、find.next を `opt+g`、find.prev を `opt+shift+g`）で、`K-texts-fallback.txt`。入力欄の決まり（閉じるは後ろの Esc、選ぶは効くキーが無くて落ちる、quick の選ぶは後ろの ⌃N ⌃P を「下 上」で）、入力欄の無い一覧（`q 閉じる`・`Tab で切り替え`・1 字の名前のキー同士を詰めた `←→`）、選ぶが落ちるので find の次・前も落ちる（`Esc 閉じる`）、ヘルプの 10 の first への戻り（`⌥G  ⌥⇧G`）、ヘルプの 04 と構成図の選ぶヒント（board.pick。`⌥J ⌥K → 部品を選ぶ`）の first への戻り（`⌥J ⌥K`）、ダイアログの選ぶの first の any（`h l`）、ヘルプの 27 の first の any、ヘルプの 29 の drop の「—」、キーを外した board.deselect のヘルプの 20 の「—」（文と probe の両方）、キーを外した chat.toggle・chat.send のヘルプの 23・24 の「—」とチャットの欄の 4 つの文（キーの部分を出さない。12 の 1.4・1.5、keys-b）と、21 の括弧が「（⌃クリックも）」だけになり `panel.back` が空になること、slotHead の数字（`3`）を通す。overlay.close の Esc は外せないので残る（fixed-kept の知らせの行も通る）。
   - 13c: `KEYMAP_UPDOWN_INPUT`（overlay.up を `left`・`ctrl+p`、overlay.down を `j`・`ctrl+n`、find.next を `opt+g`、find.prev を `opt+shift+g`、history.forward を `opt+]`）で、`K-texts-updown.txt`。名前のキーの組も文字のキーの組も無いので、updown と arrows（field なし）は「下 上」の first（`j ←`）、quick・pfind は欄で効く最初のキー（`Ctrl-N Ctrl-P`）。選ぶは Enter なので、find の次・前の first（`⌥G / ⌥⇧G`）とヘルプの 10 の first への戻りも通す。history.forward は文字のキーも ⌘ のキーも無いので、ヘルプの 09 は first の `⌥]`（括弧は `⌘[` だけ）。
   - 13d: `KEYMAP_FIELDNAMED_INPUT`（overlay.up を `left`・`up`、overlay.down を `right`・`down`、pointer.zoom を `cmd+ctrl+wheel`、pointer.panel を `cmd+click`）で、`K-texts-fieldnamed.txt`。入力欄の無い一覧は最初の名前のキー（`←→`）、quick・pfind は欄で効く最初の名前のキー（`↑↓`。印は `«overlay.up:field»«overlay.down:field»`）。ホイールの ⌃ は pointer-mods で、知らせの行も通る（ほかの起動に pointer.zoom の空きが無いので、ここで通す）。pointer.panel の `cmd+click` は右クリックの形でないので bad-chord で既定のまま、ヘルプの 21 行目は既定の「⌃クリックも」（右クリックでない形は keys.json では入らないが、「…も」を出さない道は、キーが無い時（`[]`）にも通る（13a）。章 11 の 5k.5）。
   - 13e: `KEYMAP_FPS_CONFLICT_INPUT`（`"preset": "fps"`、peek.open を `B`、editor.open を `cmd+opt+e`、chain.slot3 と find.project を `[]`）で、`K-texts-fps-conflict.txt`。`B` は fps の jump.test の既定なので conflict-default になり、問題の文のラベルが ⇧ 付きの英字（`⇧B を peek.open に使うため、jump.test から外しました。`）で出る。キーの無くなった jump.test は一覧の 30 で「—」（`e  —`）、構成図のヒントのテストへの段は消え、一覧の 18 は `m  ⇧B`。一覧の 19 は最初のキーの `⌥⌘E` で、同じキーはかっこから外れる。26 は「—」（fps の一覧の番号。I8 で 02 に次に見る所への行が、I3 で 05 にファイル・タブの行が、I4 で 07 にアプリの行が入り、G を取り込んで、チャットの 2 行がチェーンの枠の前に、I9 でその次に chat.addPlace の行が入り、I5 でアプリの行の次の 08・09 にセッションの番号の 2 行が入り、I12 で chat.addPlace の次の 13 に chat.wheel の行が入った。チャットの 2 行は 10・11、chat.addPlace は 12）。チェーンの枠は 3 が抜けて `⌘1 ⌘2 ⌘4 … ⌘9`（かっこ無し）、3 の見出しは数字の `3`、生成ファイルの「(⌘3 で開く)」と「ほか n」の文は消える。fps の段（18）とは別の起動。I1c から。
   - 13f: `KEYMAP_FPS_UPDOWN_INPUT`（`"preset": "fps"`、overlay.up・cursor.up を `ctrl+w`、overlay.down・cursor.down を `ctrl+s`、cursor.left を `a`、cursor.right を `d`、chain.slot3 を `opt+3`）で、`K-texts-fps-updown.txt`。上・下は名前のキーの組も英字の組も無いので、最初のキーの組に戻り、fps では上・下の順（`Ctrl-W Ctrl-S`。classic の「下 上」と逆）。一覧の窓・構成図の選ぶ・凡例・レビューの一覧のヒントと、一覧の 01（キーの欄が長くなるので、説明の欄の位置（タブ位置）も変わる）を通す。左・右は英字の組だけなので、一覧の 01 と 03 に `a d` が 1 回だけ出る（15.2。I8 の前は 01 と 02）。チェーンの枠は `⌘1 ⌘2 ⌥3 ⌘4 … ⌘9`、⌘ のキーの無い 3 はかっこに何も残さない（1 枠ずつ。15.2）。fps の段（18）とは別の起動。I1c から。I5 からは、この keys.json の chain.slot3 の `opt+3` が fps の session.assign3 の既定とぶつかるので、ぶつかりの問題の行（`problem=conflict-default id=chain.slot3 chord=opt+3`、「⌥3 を chain.slot3 に使うため、session.assign3 から外しました。」）が入り、session.assign3 はキーが無くなる。そのため一覧の番号の行の ⌥ のキーは「⌥1〜⌥0」にまとまらず、残った 9 つを空白でつなぐ（`sessionKeys` は、10 個のキーがそろって数字の順に並ぶ時だけまとめる）。番号の行の、1 つずつ並べる道を通るのはこの場面だけなので、ぶつかりを消すために keys.json を変えない（I5b、設計者の決め）。
   - 13g: `KEYMAP_SIDES_INPUT`（classic、cursor.left を `h`、cursor.right を `l`）で、`K-texts-sides.txt`。左・右は英字の組だけなので、一覧の 04 は右・左の `l h`、27 は左・右の `h l` が 1 回ずつ出る（15.2）。`l` は legend.open の既定なので conflict-default の知らせ（`l を cursor.right に使うため、legend.open から外しました。`）も通り、一覧の 17 は `g  —`、構成図と部品の詳細の「l で凡例」は消える。I1c から。
14. pointer。先に、pointer.jump を `cmd+shift+click`・`cmd+ctrl+click`、pointer.zoom を `cmd+click` にした入力（`KEYMAP_POINTER_FORMS_INPUT`）で files の段を起動し、`VERIFY keymap` で始まる行と `KEYTABLE pointer.` の行が `K-pointer-forms.txt`（クリックの ⇧ は使えるので、pointer-mods は 2 つ目の `cmd+ctrl+click` を名指す。pointer.zoom は bad-chord。どちらも既定のまま）と完全に一致する。次に、pointer.jump を `cmd+opt+click`、pointer.zoom を `cmd+shift+wheel`（pointer-mods で既定のまま）にした入力で pointer の段を起動する。作っただけのクリックのイベント（⌘、⌥⌘、⇧⌥⌘）が pointer.jump に合うかを出し（`false`・`true`・`true`。余分な修飾も合う）、構成図で部品を選び（`-0`）、`b`（`-1-b`）、Esc と `[` で構成図に戻り（`-2-back`）、その部品の左上から 10 pt の所を ⌘クリック（`-3-cmdclick`）、⌥⌘クリック（`-4-optcmdclick`）する。`K-pointer.txt` が順に現れ、`VERIFY pointer hit=same` が 2 回出る。`-3-cmdclick` の page・sel・tabs・overlay が `-2-back` と同じ（⌘クリックでは何も起きない）。`-4-optcmdclick` の page・doc・overlay が `-1-b` と同じ（⌥⌘クリックは `b` と同じ）。`?` の 08 の行が `（⌥⌘クリック）` で終わる（keys.json の知らせの行を除いてから数える）。その後 `[` で構成図に戻り、構成図のビュー（`SpecCanvas.scrollWheel`）にホイールのイベント（`CGEvent` で作り、送らずに直接渡す）を修飾なしと ⌘ 付きで 1 回ずつ渡すと、拡大の目標が修飾なしでは 100 のまま、⌘ 付きで 110 になり、拡大が当たる（`VERIFY pointer zoomed 110`）。拡大が当たった後（構成図が横にはみ出す）に、構成図を左端に戻してから（横の位置の始まりを毎回同じにするため）、⌘ 付きの横だけの回し（マウスのホイールの ⇧ と同じ）を渡すと、拡大の目標は 110 のままで、構成図が横に 16 pt 送られる（`x=0.0 -> 16.0`）。続けて、トラックパッドの動きを同じように直に渡す（`CGEvent` の `scrollWheelEventScrollPhase`・`scrollWheelEventMomentumPhase` の欄に phase を入れ、量はピクセル。送らない、ポインタを動かさない）。⌘ の began(0,0)・changed(上 10) で 1 段拡大して 120、続く ⌘ の changed(横 5) では拡大のまま横の位置が動かない（`scrollWheel` が答えの行き先を `scrollAxis` に残す）、ended の後の ⌘ の慣性の began(上 10) では大きさが変わらない（拡大の慣性は使わない）。`zoomAcc` を 0.9 にしてから ⌘ の began(0,0)・changed(上 2) を渡すと、大きさは 120 のまま（動きの始まりで `zoomAcc` を消す。消さなければ 1.1 で 1 段上がる）。その端数 0.2 が残ったまま、⌘ のホイールを下に 1 目盛り回すと、すぐ 110 に戻る（ホイールは `zoomAcc` を使わない。使うと -0.8 で飲まれる）。続けて、began の無い ⌘ の changed(上 9) を渡すと、大きさは 110 のまま（ホイールの 1 目盛りが `zoomAcc` を 0 にしている。0 にしなければ 0.2 + 0.9 で 1 段上がる）。最後に、`g` で構成図を閉じ（spec のページ）、`scrollAxis` を拡大（z）にしてから、修飾なしの changed(下 10) を渡すと、縦に 10 pt 送られる（`VERIFY pointer off-board moved=10.0`。構成図でないページでは z を縦として読む）。どのトラックパッドの行にも、ビューが受け取った phase（`got=`）が出る（phase の付いた NSEvent が作れたことの確かめ）。11 の 5k: forms の入力には pointer.panel の `ctrl+rightclick`（pointer-mods）も入れ、pointer の入力では pointer.panel を `opt+rightclick` にして、作っただけの 5 つの押し方（右ボタンの修飾なし・⌥・⌘⌥、左ボタンの ⌥・⌃⌥）が pointer.panel に合うかを出し（`false`・`true`・`true`・`false`・`true`）、⌥右クリックで探した `?` の一覧の行が `（⌃⌥クリックも。Esc で戻る）` で終わることを見る（⌃クリックの代わりは ⌃ を ⌥ の前に書く）。どのイベントも、場所を本物のマウスの場所でなく、構成図の見えている所の真ん中 p にする（拡大の軸がマウスに左右されないため）。ビューに直に渡すイベントは window が nil なので、`locationInWindow` は CGEvent の場所（左上が原点）を、最初の画面の下から数える画面の点に直したもので、窓の原点は引かれない。そのため CGEvent の場所には、画面の点でなく、p を窓の点に直したもの（左上が原点の形: `CGPoint(x: wp.x, y: NSScreen.screens[0].frame.maxY - wp.y)`）を入れ、ビューが受け取った点が p と合うことを `at=p` で見る。
15. ソースの決まり（4）の許す行が、`KeysScenario.swift` の 2 行（14 のホイールのイベントを作る `turn` の引数の行と `cg.flags = flags`）だけ。`turn` は `scenarioWheel` の中にあり、`VSTRIP` の `S-wheelLine`（章 11 の 5j.11）のイベントも同じ関数で作る。`check_keymap` が `key_source_rule` のすぐ後で `key_source_allowed_check` を呼び、`KEY_SOURCE_ALLOWED` が別に書いた `KEY_SOURCE_ALLOWED_T18` と、行ごとの数で同じでなければ赤（`Counter` で比べ、多い行と足りない行を数と一緒に出す。並びは問わない。同じ行が 2 回なら、多い 1 回が出る）。ソースの決まりの自己確認が、2 行を逆の順に渡すと通ることと、1 行を 2 回渡すとその行が 1 回多いと出ることも確かめる。
16. ホイールの行き先（3.5.7・5.3）: `VDUMP begin VKEYMAP-wheel` の `KEYWHEEL` の行が `K-wheel.txt`（手で解いて書いたもの）と完全に一致する。`vKeymapWheel` が `SpecCanvas.wheelWay` に、並びごとのイベント（⌘ の動きで `.began` が `dx`・`dy` とも 0 で来る形、縦の途中に縦の量 0 が混じる形、拡大の動きの終わりと慣性、横で始まって縦の量が混じる形、前の横の向きが残った次の動き、拡大の動きの途中と慣性の途中で ⌘ を離す形、送りの動きの途中と慣性の途中で ⌘ を押す形、慣性の始まり（向きは消さない）、`.mayBegin` の後に動かずに `.cancelled` で終わる形、慣性の取り消し、横に送れない構成図、phase の無いホイールと ⇧ の横、拡大の動きが残した行き先の後のホイール）を、`NSEvent.Phase` にして、イベントごとの zoom と一緒に、並びの中で前の行き先を持ち回って渡す（並びの始まりの行き先は並びごとに与え、並びの間では持ち越さない）。
17. 配置の選び方・繰り返す印・Caps Lock（15.1。純粋な表なので、1 の `VKEYMAP` の起動で出す）: `VDUMP begin VKEYMAP-preset` の `KEYPRESET`、`VKEYMAP-repeat` の `KEYREPEAT`、`VKEYMAP-caps` の `KEYCAPS` の行が、それぞれ `K-preset.txt`・`K-repeat.txt`・`K-caps.txt` と完全に一致する。`KEYPRESET` は `KeyPreset.choose` を、既定が classic と fps の両方（`launchDefault` がどちらでも両方の行が出る）、シナリオか、読みの結果（off・missing・unreadable・format・newer・ok）と書いてあった preset（無し・`"fps"`・`"classic"`・`"FPS"`・`"wasd"`・`""`・`1`・`null`・`["fps"]`・object）の組で引く。「keys.json が無く、シナリオでもない起動では既定（`launchDefault`）」は、シナリオでは通らない道なので、この表（`scenario=0`）と、起動が通る `KeyPreset.forLaunch` を同じ形で引いた `KEYPRESET launch` の 1 行で見る（I-default でこの行が変わる）。`KEYREPEAT` は、表の繰り返す操作の一覧と、OS の繰り返し（`isARepeat`）と 1 回の押しを `KeyResolve.resolve` と `KeyResolve.dropped` に通した結果（ページ・構成図・レビュー・一覧の窓・入力欄・確認の窓・キャンバス）。確認の窓のボタンの移動（`→`・`←`・`Tab`）は繰り返し、戻る・進む（`[`・`]`）と欄の移動（`Tab`）は繰り返さないことも、ここで見る。`KEYCAPS` は、両方の配置の既定で、`w`・`W`・`j`・`J`・`1` と ⌃ の `s`・`S` を、⇧ と Caps Lock の有り無しで引いた結果。
18. fps（15.1）: `{"format":"jui-codeview-keys","version":1,"preset":"fps"}`（`KEYMAP_FPS_INPUT`）を `--keys` で読ませて fps の段を起動する。`VKEYMAP-grid` の `KEYGRID` が `K-fps-grid.txt`、`VKEYMAP-fulltable` の `KEYTABLE`・`KEYLABEL`・`KEYCHECK` が `K-fps-table.txt`、`VKEYMAP-text`・`VKEYMAP-probe` の `KEYTEXT` が `K-fps-text.txt`・`K-fps-probe.txt` と完全に一致し、印をその起動のラベルで埋めると文言になり（6〜8 と同じ確かめ）、名前の並びが同じ。標準エラーの `KEYMAP` の行が `KEYMAP read=ok path=<keys>` と `KEYMAP preset=fps from=keys.json` の 2 行。spec のページで、押し続けた形の `g`（`isARepeat`）では構成図が開かず（`-1-g-held` の page が `-0` と同じ `file`）、1 回の `g` で開く（`-2-g` が `board`）。入力のバイトが変わらない。最後に、README の「既定のキー」の `### fps` と `### classic` の表が、それぞれ fps の段と 1 の起動の `?` の一覧の行（印をラベルで埋めた `KeyHints.helpRows()`。AI の印の 2 行を除く）と、行ごとに同じ（`check_readme_keys`。キーは空白で区切った 1 つずつを `` ` `` で囲み、`—` と、チェーンの枠の `1 – 9` の `–` はそのまま）。
19. preset のほかの値（15.1・3.5.6）: `KEYMAP_PRESET_FILES` の 3 つ（`classic`、知らない名前 `wasd` と bindings の board.toggle `G`、`null`）で files の段を起動し、名前、`VERIFY keymap` の行、`KEYTABLE board.toggle` の行、標準エラーの `KEYMAP` の行を続けたものが `K-preset-files.txt` と完全に一致する（classic は from=keys.json。wasd と null は問題 preset を先頭に出し、シナリオの既定の classic の上に bindings を当てる。wasd のファイルには綴りを誤った id `board.toogle` もあり、その unknown-id の知らせは preset の知らせの後に出る）。入力のバイトが変わらない。
20. 押している間の操作（15.5。純粋な表なので、1 の `VKEYMAP` の起動で出す）: `VDUMP begin VKEYMAP-hold` の `KEYHOLD` の行が `K-hold.txt`（手で書いたもの）と完全に一致する。`KeyGrid.holds` が、予約の行（I7 からは無い。I2 の 4 つのうち board.freeLook は I11 から、chat.wheel は I12 から、session.board は I6 から、chat.talk は I7 から本物の行なので、もとから本物）を本物にした（`KeyMap.apply` の `live`）メモリの上の表に、4 つの場合（fps の予定のキー、問題の出る書き方、重なり、classic）の bindings を当て、問題と、書いた id と focus.next・focus.prev・board.toggle・mode.tree の `KEYTABLE` の行を出し、続けて fps の予定のキーの表で、押した時の操作と押している間の操作（`KeyMap.press`）、⌥ だけ（`KeyMap.modifiersHold`）を引く。⌥ だけは、I11 から scope が board なので、構成図の文脈（`page.code.board`）で board.freeLook に合い、`page.nav.board`・`page.code.file`・`page.nav.none`・`overlay` では合わない（`-`）。 I7 から、チャットの入力欄（`page.chat.input`）の `mouse4` の押しで chat.talk を引く行（`KEYHOLD press page.chat.input mouse4 plain -> tap=- hold=chat.talk`）を足した（ボタンだけは入力欄でも global の押している間の操作を引く。15.10）。
21. マウスのボタン（15.5）: `KEYMAP_MOUSE_INPUT`（fps。`Mouse6`・`shift+mouse8` の書き方、history.back の `mouse5` を tab.close へ、窓・canvas・pointer の操作のボタン、読めない `mouse2`・`cmd+mouse9`、board.freeLook の `mouse4`（I11 の前は予約の id の問題、I11 からは押している間の操作のボタン）。board.freeLook の `mouse4` は、I7 から fps の既定の chat.talk の `mouse4` と scope をまたいで重なるが、知らせず、chat.talk も持ったまま（3.5.6 の 3、D12。構成図では board.freeLook が先に見つかる）。I11b の予約の押している間の操作の `mouse8`（予約の id の問題 `reserved`。chat.wheel・session.board・chat.talk と移した）は、I7 で予約の操作が無くなったので外した。予約の道は試験の空き）で files の段を起動し、`VERIFY keymap` の行と、書いた id と history.back・chat.talk（scope をまたいで残る既定）の `KEYTABLE` の行が `K-mouse.txt` と完全に一致する。入力のバイトが変わらない。
22. fps の繰り返しの速さ（15.5）: `KEYMAP_REPEAT_FILES` の 4 つ（fps で全部の項目が範囲の中、fps で範囲の外・文字・true・知らない名前と上の端の値と綴りを誤った id、fps で object でない repeat、classic で repeat）で repeat の段を起動し、名前、`VERIFY keymap` の行、`KEYTIMING` の行、標準エラーの `KEYMAP` の行を続けたものが `K-repeat-fps.txt` と完全に一致する。入力のバイトが変わらない。
23. vim（15.11）: `KEYMAP_VIM_INPUT`（preset vim だけ）で vim の段を起動する。グリッド・表・文言・印の文言が `K-vim-grid.txt`・`K-vim-table.txt`・`K-vim-text.txt`・`K-vim-probe.txt` と、`KEYSEQ` の行（キーの受け口だけ: 最後まで合った時・途中でやめた時・押し続けた時・ほかの場所）が `K-vim-seqs.txt` と、`KEYLIVE` と `SEQ` の行（窓を通した時: 帯の文、フォーカスと窓とマウス、待つ間に来た文、別のレビューに替わった時、待つ間に止まった行、2 つ続けたプロジェクトの切り替え、半画面（折り返したページとホイールの後も）、折りたたみ、セッションの一覧）が `K-vim-live.txt` と完全に一致する。README の vim の表が一覧の行と同じ。
24. 続けて押すキーの書き方（15.11）: `KEYMAP_SEQS_FILES` の 3 つ（classic で、書ける形・書けない形・重なり。vim で、単独のキーを書いて既定の続けて押すキーが外れる形。vim で、keys.json の 2 つが重なり、外れた方のために既定が外れない形）で files の段を起動し、`VERIFY keymap` の行と、書いた id と board.toggle・item.fold・noise.toggle・page.top・jump.binding の `KEYTABLE` の行が `K-seqs.txt` と完全に一致する。
25. emacs・wordstar（15.12）: 23 と同じ段を、preset emacs だけ・wordstar だけの keys.json で 1 回ずつ起動する（`KEYMAP_LAYOUTS`）。期待は `K-emacs-*.txt`・`K-wordstar-*.txt`（grid・table・text・probe・seqs・live）。`KEYSEQ` は、Ctrl を押したままの 2 つ目のキーとそれを受けない操作、⇧ を押したままのやめるキー、keys.json で替えたやめるキー（emacs の方だけ）、確認の窓・一覧・入力欄での Ctrl のキーも引く。`KEYLIVE` は、帯の文、1 画面送り（コード・一覧・spec）、検索と続きの検索・クリックの後、始めた場所へ戻ること（離れた行・折りたたみの中・構成図）、操作の無い Ctrl のキー、タブの一覧（順・絞り込み・間に閉じたタブと入れ替わったタブ）、入力欄と一覧、構成図の選択。README の 2 つの表が一覧の行と同じ。
- 消すのは、自分が作った入力のファイル（`build/verify-out/keymap/` の下）と statedir の keys.json と、各段の prefs.json だけ（`os.remove`。files の fifo・link も。フォルダは消さない）。T18 の errors と statedir の段は KEYMAP の行を見る。REVIEW の確かめは `KEYMAP read=off path=-` と `KEYMAP preset=classic from=scenario` の 2 行だけを通す（04 の 13。15.1）。

## 12. 要試作

試さないと決められないことは 3 つ。どれも V2 の最初に、ほかの実装より先に確かめる。

**P1 10 pt のマークが 1 倍の画面で見分けられるか**

- 問い: 斜線（2 pt の線、4 pt ごと）と半分の塗りつぶしは、1 倍の画面（アンチエイリアスがかかる）でも、塗りつぶし・枠だけと取り違えない形に見えるか。
- 試し方: `drawVMark` だけを先に作り、凡例の節 2 を 1 倍のビットマップ（`pixelsWide` = pt の幅）と 2 倍のビットマップに描いて、マークの 10 × 10 の範囲の画素を数える小さなコマンドを作る（アプリには残さない）。暗い見た目と明るい見た目の両方。
- 合格: 1 倍・2 倍とも、(1) 斜線のマークの中で `Pal.vGrey` に近い画素と `Pal.vHatch` に近い画素がそれぞれ 25 % 以上、(2) 半分の塗りつぶしのマークの中で `Pal.vBlue` に近い画素が 30〜65 %（三角が 50 %、塗っていない側の枠が約 10 % を足すので、枠のある形では 60 % 前後になる。確かめたいのは、塗っていない所が 3 分の 1 以上残り、塗りつぶしと取り違えないこと）、(3) 枠だけのマークの中央の 4 × 4 が地の色。「近い」= sRGB の 8 ビットの値で、R・G・B のどの成分も差が 24 以内。
- 合格のとき: 4.4 のまま。
- 不合格のとき: 斜線を「2.5 pt の線、5 pt ごと」にし、半分の塗りつぶしの枠を 1 pt にして、もう一度同じ試験をする。それでも (1) が満たせなければ、斜線をやめて「`Pal.vGrey` の塗りに `Pal.bg` の横線 1 本（中央、2 pt）」にし、凡例の文言「斜線」を設計者に確認する。
- **結果（2026-12-02）**: 斜線（4.4 のまま、2 pt の線を 4 pt ごと）と枠だけは、1 倍・2 倍、暗い見た目・明るい見た目のどれも合格。半分の塗りつぶしは、枠 1.5 pt では `Pal.vBlue` が 1 倍 62 %・2 倍 69〜70 %、枠 1 pt では 1 倍 60 %・2 倍 61〜62 %。**採った形**: 斜線は 4.4 のまま。半分の塗りつぶしは枠を 1 pt にする（4.4 の表を直した）。(2) の上の線は、最初 60 % と書いていたが、枠のある形では形から 60 % 前後に決まるので 65 % に直した（1 倍の画素を見て、左上の三角と右下の地の色の三角がはっきり分かれることを確かめた）。

**P2 密の配置で、部品の名前が読めるか**

- 問い: しきい値 8、上段 1 行（高さ 30）で、メソッドのいちばん多い実際の画面の名前が読めるか。
- 試し方: 5.4・5.5 を作った時点で、`VERIFY.large` を既定のウィンドウ（`canvas` の幅 652 前後、`colW = 108`）で開き、`vState` の `truncated` と `VBOARD-10`〜`12` の静止画を見る。共有アプリの `home` はメソッドの名前が短いので、試験する人の実際のプロジェクトのいちばんメソッドの多い画面でも 1 回見る（`scenarios.local.json` の `VERIFY.large` をその spec にして、`V1_PAGE=large` の `V1` を `--no-viz` で流し、`vState` の `truncated` と静止画 `V1` を見る。読むだけ）。この実際の画面で見る半分は設計者が受け取りのときに行い、V2 の完了の条件に入れない（実在のプロジェクトを指す作業は設計者が行う。章 10 の 4 節）。V2 が行うのは共有の fixture の `home` の分だけ。
- 合格: `truncated` が箱の数の 10 % 以下で、設計者が静止画でメソッドを見分けられる。
- 不合格のとき: 密の上段を 2 行（高さ 44）にする。それでも 10 % を超えるなら、密のときだけ右の欄の既定の幅を 260 にする（構成図の幅が 40 pt 広がる。章 11 の 5g.5 の式では、既定のウィンドウで広がった分は列の間に回り、`colW` は 104 のまま）。
- **結果（2026-12-03）**: 共有の fixture の `home`（部品 16、密）を既定のウィンドウ（`canvas` 651、`colW` 107）で開くと、上段 1 行では `truncated=2`（置いた箱 12 と畳んだ中の 4 に対して 12〜17 %）で不合格。分岐のとおり、密の上段を 2 行（高さ 44）にした（5.4 の表を直した）。その後は `VBOARD-10`〜`12` とも `truncated=0`。右の欄を 260 にする次の分岐は使っていない。実際のプロジェクトの画面で見る半分は、設計者が受け取りの時に行う。

**P3 横の送りと縦の送りが混ざらないか**

- 問い: トラックパッドで縦に送っているとき、指の少しの横の動きで構成図が横に動かないか（5.3 は 1 つのイベントごとに大きい方の向きを選ぶ）。
- 試し方: ウィンドウを出した普通の起動で、幅を 1000 pt にして `VERIFY.large` の構成図を 2 本指で上下に 10 回送る（シナリオでは試せない: 出していないウィンドウにホイールは届かない）。
- 合格: 10 回のうち、横に 8 pt 以上動いた回が 0。
- 不合格のとき: 向きを動きの始まりで決めて固定する（`e.phase == .began` のイベントで `abs(dx) > abs(dy)` を見て、`.ended`・`.cancelled` と慣性の終わり（`momentumPhase == .ended`）まで同じ向きだけ送る。`phase` を持たないマウスのホイールは今のまま）。
- **決定（2026-12-03）**: この試作は人の手（トラックパッド）が要り、実装者にも設計者にもできない。試さずに、「不合格のとき」の形（動きの始まりで向きを決めて固定する）を採る（5.3 を直した）。依頼 F の K6 で、向きの固定は拡大と送りに分ける前に置いた（⌘ を押したままの動きも同じ向きに従う。`SpecCanvas.wheelWay`、T18 の 16 の表）。K7 で、拡大か送りかも動きの始まりで決め、動きの間は ⌘ の状態が変わっても変えないことにした（拡大の慣性は使わない。3.5.7）。この形は、問いの失敗（縦に送っている時に横に動く）が作りの上で起こらず、斜めに送れなくなるほかに失うものが無い。受け取りの後、依頼者が実際に使って違和感があれば、その時に直す。

## 13. 文言の一覧

文言は `Sources/VerifyBoard.swift` の `enum VText` に、下の識別子の定数（`{…}` を含むものは引数を取る関数）として置く。`VText` が持つのはこの章の 3 つのファイル（`VerifyBoard.swift`・`VerifyPart.swift`・`VerifyLegend.swift`）の文言だけで、変更のレビュー・送信とマージの文言は章 04・05 がそれぞれのファイルに置く。この 3 つのファイルに日本語の文字列を直接書かない。キーを含む文言は 3.5.5 の型で書く。下の表のキーは既定のキーで埋めた形で、識別子の横に型を書く。プラットフォームの名前は `ios` → `iOS`、`android` → `Android`、`web` → `Web`（章 02 の `vPlatformName`）、つなぐ字は `・`。理由の文（`VRow.why`・`VRowResult.why`）は章 02 の 6.12 の文をそのまま出す。

**日時**（設計の決定 Q33）: この章では整形の関数を作らない。日時は章 02 の 2.6 の `vDateText(_ d: Date, _ format: String) -> String`（ローカルの時刻、`en_US_POSIX`、メインスレッドだけ）で書く。この章の書式は `vDateText(d, "MM/dd HH:mm")`。今の `fmt`（`Base.swift:22`）は日本時間に固定されているので、検証ページでは使わない。試験は `TZ=Asia/Tokyo` で流す（10.1）。

**状態・列・タグ**

| 識別子 | 文言 |
|---|---|
| `stVerified` | 検証済み |
| `stIneffective` | テストが効いていない |
| `stExcluded` | 検証対象外 |
| `stUnspecified` | 仕様にない分岐 |
| `stUnmeasured` | 未計測 |
| `stBroken` | テストなし・失敗 |
| `colScreen` | 画面 |
| `colViewModel` | ViewModel |
| `colUseCase` | UseCase・ヘルパークラス |
| `colRepository` | Repository |
| `colAPI` | API（OpenAPI） |
| `colApp` | アプリ全体 |
| `tagChanged` | 変更 |
| `tagNew` | 新規 |
| `tagChangedLong` | 今回の変更あり |
| `tagNewLong` | 今回の変更で追加 |
| `ckSpec` / `ckTest` / `ckDetect` / `ckFresh` | 仕様 / テスト / 検出 / 最新 |

**タブ・パンくず・ステータスバー・ヘルプ**

| 識別子 | 文言 |
|---|---|
| `tabBoard` | {screen} 構成図 |
| `tabPart` | {screen} › {name} |
| `pageBoard` | 構成図 |
| `pagePart` | 部品の詳細 |
| `statusBoardKeys`（型 `（«board.toggle» で閉じる · «legend.open» で凡例）`） | （g で閉じる · l で凡例） |
| `statusPartKeys`（型 `（«board.toggle» で構成図 · «legend.open» で凡例）`） | （g で構成図 · l で凡例） |
| `statusChangedOnly` | 変更箇所のみ |
| `relatedOnlyOn`（コードでは `VText.relatedOnlyOn(total, shown)`） | 関連する部品のみ（{total} 件中 {shown} 件） |
| `loading` | 読み込み中… |
| `rowBranch` | 分岐 {n} |
| `rowCase` | ケース {name} |
| `rowResponse` | レスポンス {status} |
| `rowExcluded` | {status}（検証対象外） |
| `helpBoard` | 構成図を開く・閉じる / 凡例 |
| `helpPart` | 構成図: 部品の詳細 / 部品の詳細: spec の行・テストへ |
| `helpKeys` | 構成図: 変更箇所のみ表示 / 関連する部品のみ表示 / 次・前のタグ / 横の左端・右端 |
| `hintToPart`（型 `«item.open» → 部品の詳細`） | Enter → 部品の詳細 |
| `hintToSpec`（型 `«item.open» → spec の行`） | Enter → spec の行 |
| `hintToCode`（型 `«item.open» → {file}:{line}`） | Enter → {file}:{line} |
| `hintToggle`（型 `«item.open» → 開閉`） | Enter → 開閉 |
| `hintToRow`（型 `«item.open» → {method} 分岐 {n}`） | Enter → {method} 分岐 {n} |
| `hintToPartOf`（型 `«item.open» → {name} の詳細`） | Enter → {name} の詳細 |
| `hintB`（型 `«jump.binding» → {file}:{line}`） | b → {file}:{line} |
| `hintMore` | ほか {n} |
| `hintFind`（型 `«jump.binding» → 実装を探す`） | b → 実装を探す |
| `hintT`（型 `«jump.test» → テスト`） | T → テスト |
| `hintPick`（`KeyHints.boardPick`。3.5.5） | ↑↓ j k → 部品を選ぶ |
| `titleImpl` | {name} の実装 |
| `titleRowImpl` | {name} {row} の実装 |
| `titleRowTest` | {name} {row} のテスト |
| `titlePartTest` | {name} のテスト |
| `hoverToggle`（型 `変更箇所のみ表示（«board.changedOnly»）`） | 変更箇所のみ表示（f） |
| `hoverRelated`（型 `関連する部品のみ表示（«board.relatedOnly»）`） | 関連する部品のみ表示（i） |
| `hoverMark` | {name} {row}: {state} |
| `hoverRing` | {name} {file}:{line}: 仕様にない分岐（{platform}） |
| `noChanges` | この画面に変更箇所はありません |
| `noTests` | テストがありません |
| `peekPart` / `peekGroup` / `peekSection` / `peekText` / `peekBranch` / `peekCase` / `peekResponse` / `peekExcluded` / `peekUnspec` / `peekMutant` / `peekNoise` / `peekCaller` / `peekMore` | 部品 / 契約のないメソッド / 節 / 説明 / 分岐 / ケース / レスポンス / 検証対象外の行 / 仕様にない分岐 / ミュータント / 数えていない分岐 / 呼び出し元 / ほか |

**構成図: 見出しの部分・箱・帯**

| 識別子 | 文言 |
|---|---|
| `countParts` | 部品 {n} |
| `countPartsNone` | 部品 {n}（うち検証なし {m}） |
| `toggle` | 変更箇所のみ表示 |
| `relatedOnlyButton` | 関連する部品のみ表示 |
| `relatedOnlyKey`（型 `«board.relatedOnly»`。ボタンに描くキー） | i |
| `totalsLead` | 分岐・ケース・レスポンス {n} 件: |
| `explain` | 各部品は、上段が実装、下段がその実装の検証（テスト）。下段の小さな四角は、分岐 1 件ごとの検証状態を表す（青は、仕様・テスト・検出・最新の 4 項目が揃った「検証済み」）。 |
| `explainPlatforms` | テストは {platforms} の {n} プラットフォームで実行する。 |
| `explainPlatform1` | テストは {platform} で実行する。 |
| `changeLine` | 変更: {label} |
| `tierBranch` | 分岐テスト |
| `tierUnit` | 単体テスト |
| `tierScreen` | 画面テスト |
| `tierResponse` | レスポンスのカバレッジ |
| `tierApp` | 共通処理テスト |
| `tierNoCases` | ケースなし |
| `tierNoCasesDense` | {tier}: ケースなし |
| `tierCallers` | 呼び出し元のテストで検証 |
| `tierCallersSub` | {caller} のテスト範囲内 |
| `tierCallersSubMore` | {caller} ほか {n} 件のテスト範囲内 |
| `tierCallersUnknown` | 記録のテスト範囲内（呼び出し元は不明） |
| `tierNone` | 検証なし |
| `tierNoneSub` | 仕様にない分岐: {per} |
| `tierNoneSubZero` | 専用のテストがない |
| `tierNoneDense` | 検証なし（仕様にない分岐: {per}） |
| `perPlatform` | {platform} {n}（`・` でつなぐ。例 `iOS 2・Android 2・Web 2`） |
| `tierNoBranch` | 分岐なし |
| `tierNoBranchSub` | 専用のテストはない |
| `tierUnmeasured` | 未計測 |
| `tierUnmeasuredSub` | 記録がない |
| `layoutMissing` | （ファイルがありません） |
| `marksMore` | +{n} |
| `groupTitle` | 契約のないメソッド |
| `groupClosed` | ▸ 契約のないメソッド {n} 件（分岐なし {a}・未計測 {b}） |
| `groupOpen` | ▾ 契約のないメソッド {n} 件（分岐なし {a}・未計測 {b}） |
| `bandTitle` | アプリ全体: 画面のテスト範囲に含まれない部品 |
| `boardNotPlaced` | 構成図を配置できませんでした。 |

**構成図: テスト範囲の注記**

| 識別子 | 文言 |
|---|---|
| `capMethodMock` | {name} のテスト範囲: 範囲内は実コードで動き、{mocks} はモック |
| `capMocksMore` | ほか {n} 件 |
| `capMethod` | {name} のテスト範囲: 範囲内は実コードで動く |
| `capMethodNoRecord` | {name} のテスト範囲（記録なし）: 生成の仕様では HTTP だけがモック |
| `capCaller` | {caller} のテスト範囲内で、実コードのまま実行される |
| `capCallers` | {caller} ほか {n} 件のテスト範囲内で、実コードのまま実行される |
| `capCallersUnknown` | 記録のテスト範囲内で、実コードのまま実行される（呼び出し元は不明） |
| `capUnit` | 単体テストの範囲: {name} のみ |
| `capNone` | 検証なし: どのテストでも実行されない分岐がある（{per}） |
| `capNoneZero` | 検証なし: 専用のテストがない |
| `capResponse` | レスポンスのカバレッジ: 定義された {n} 種を {method} の分岐と照合する |
| `capResponseAny` | レスポンスのカバレッジ: 定義された {n} 種を分岐と照合する |
| `capApp` | 共通処理テストの範囲: {name} のみ |
| `capScreen` | 画面テストの範囲: 画面から Repository まで実コード |
| `capNoBranch` | 分岐なし: 専用のテストはない |
| `capUnmeasured` | 未計測: 記録がない |

**右の欄「選択中の部品」**

| 識別子 | 文言 |
|---|---|
| `panelTitle` | 選択中の部品 |
| `panelEmpty` | 部品を選ぶと、ここに実装と検証が出ます |
| `panelRightHead` | 右クリックした部品 |
| `panelSelNone` | なし |
| `panelBack` | `KeyText.fill("«board.deselect» で戻る")`（既定では `Esc で戻る`。キーが無ければ nil） |
| `panelSelOf(_ n:)` | `選択中: {n}` + `KeyText.paren(panelBack)`（`選択中: onSubmit（Esc で戻る）`） |
| `panelPeekHead` | ポインタの下の部品（章 11 の 5n） |
| `panelSelOnly(_ n:)` | `選択中: {n}`（括弧を付けない。章 11 の 5n） |
| `freeLookOn` | `KeyText.fill("«board.freeLook» を離すと戻る")`（fps の既定では `⌥ を離すと戻る`。キーが無ければ nil。状態の帯） |
| `kindScreen` | 画面（レイアウト） |
| `kindMethod` | ViewModel のメソッド |
| `kindUseCase` | UseCase |
| `kindHelper` | ヘルパークラス |
| `kindRepository` | Repository |
| `kindAPI` | API（OpenAPI の定義） |
| `kindApp` | アプリ全体 |
| `kindNewSuffix` | （今回の変更で追加） |
| `kindNoBranchSuffix` | （分岐なし） |
| `impl` | 実装 |
| `implLines` | {platform} {n} 行 |
| `implResponses` | 定義されたレスポンス {n} 種（{list}） |
| `implResponsesMore` | ほか {n} 種 |
| `implLayout` | レイアウト {name} |
| `implUnmeasured` | 実装の範囲は未計測 |
| `ver` | 検証 |
| `verBranch` | 分岐テスト（branchContracts） |
| `verUnit` | 単体テスト（unitContracts） |
| `verScreen` | 画面テスト |
| `verResponse` | レスポンスのカバレッジ（contracts coverage） |
| `verApp` | 共通処理テスト（app contracts spec の unitContracts） |
| `verResponseNote` | 定義されたレスポンスごとに、対応する分岐があるかを確認する |
| `verCallersNote` | 専用のテストはない。{callers} のテスト範囲内で実行される |
| `verCallersUnknownNote` | 専用のテストはない。記録の上では、どれかのテストの範囲内で実行される（呼び出し元は spec の線から決まらない） |
| `verNoneMethodNote` | 分岐の仕様（branchContracts）がない |
| `verNoneNote` | 専用の単体テスト（unitContracts）がない |
| `verUnmeasuredNote` | 記録がないので、分岐の有無とテスト範囲は分からない |
| `testsCount` | {r} {unit} × {p} プラットフォーム ＝ {t} テスト |
| `testsCountMixed` | {r} {unit}・{t} テスト（プラットフォームを限定した分岐がある） |
| `testsExcluded` | （検証対象外の {x} {unit}はテストなし） |
| `unitBranch` / `unitCase` / `unitResponse` | 分岐 / ケース / レスポンス |
| `listBranch` | 分岐の仕様（レビュー対象） |
| `listCase` | ケースの仕様（レビュー対象） |
| `listUnspec` | 仕様にない分岐（レビュー対象） |
| `listResponse` | レスポンスの定義（レビュー対象） |
| `thenExcluded` | 検証対象外（spec で除外） |
| `thenNote` | 検証対象外 |
| `thenOffPlatform` | 検証対象外（{why}）（`{why}` はその行の `VRow.why`） |
| `unspecLine` | {platform} {file}:{line} {excerpt} |
| `respCoveredBy` | 対応する分岐あり（{method}） |
| `respCovered` | 対応する分岐あり |
| `respUncovered` | 対応する分岐がない |
| `moreRows` | ほか {n} 件 |
| `noSpecByCaller` | 専用の仕様はない。{caller} のテストが、この部品をモックにせず実コードのまま実行する。 |
| `noSpec` | 専用の仕様はない。 |
| `result` | 検証結果 |
| `resultAll` | {n} {unit}すべて検証済み |
| `resultMixed` | {n} {unit}: {状態 数 を ・ でつなぐ} |
| `resultUnspecified` | 仕様にない分岐 {per} |
| `scope` | テスト範囲 |
| `scopeReal` | 実コードで動く |
| `scopeMock` | モック |
| `scopeOut` | 範囲外 |
| `scopeUnmeasured` | 未計測（生成の仕様では HTTP だけがモック） |
| `scopeCompareOnly` | なし（定義と分岐の照合のみ） |
| `mockEntry` | {method} {path} のレスポンス（{scenarios}） |
| `mockNone` | なし（通信しない） |
| `outScreenLine` | 画面の描画は画面テスト |
| `outAppLine` | {statuses} は共通処理テストで検証 |
| `none` | なし |
| `btnBranch` | 分岐の一覧と検証結果を開く |
| `btnCase` | ケースの一覧と検証結果を開く |
| `btnResponse` | レスポンスの一覧と検証結果を開く |
| `btnPart` | 部品の詳細を開く |

**部品の詳細: 見出しの部分・節・表**

| 識別子 | 文言 |
|---|---|
| `readHint` | コードを読むのは、検証が不十分な分岐の該当箇所だけでよい |
| `generated` | テストは spec から生成 |
| `generatedInline` | テストは spec から生成（branchContracts） |
| `recFresh` | {platform}: ハッシュ {hash} · {date} · {n} テスト成功 |
| `recFreshFailed` | {platform}: ハッシュ {hash} · {date} · {a} 成功・{b} 失敗 |
| `recSkippedSuffix` | ・{n} スキップ |
| `recNoTestSuffix` | ・{n} テストなし |
| `recStale` | {platform}: 記録が古い（入力ファイル {n} 件が変更）· {date} |
| `recMissing` | {platform}: 記録なし |
| `recUnreadable` | {platform}: 記録を読めない |
| `recUI` | {platform}: {date} · {n} 成功 |
| `recUIFailed` | {platform}: {date} · {a} 成功・{b} 失敗 |
| `recUINone` | {platform}: 結果なし |
| `recResponse` | {platform}: ハッシュ {hash} · {date} |
| `recResponseStale` | {platform}: OpenAPI の文書が記録と違う（{file}）。レスポンスは未計測 |
| `moreFiles` | {file} ほか {n} 件 |
| `breakdown` | {n} {unit}の内訳 |
| `secBranches` | 分岐の一覧 |
| `secCases` | ケースの一覧 |
| `secResponses` | レスポンスの一覧 |
| `secCallers` | 呼び出し元のテスト |
| `secUnspecified` | 仕様にない分岐 |
| `secMutants` | 検出されなかったミュータント |
| `secNoise` | 雑音として数えていない分岐 |
| `secByUnit` | 別のテストで検証（by: unit） |
| `introByUnit` | 別のテスト（単体テスト）で検証されているため、分岐テストを作らない結果。四角にも数にも入れない。 |
| `hOp` | 操作 |
| `byUnitCount` | 別のテストで検証（by: unit）{n} 件 |
| `rowByUnit` | {op} · {status}（別のテストで検証） |
| `rowUnreached` | {op}（検証対象外） |
| `emptyPart` | この部品には、一覧に出す分岐もケースもない。 |
| `introBranches` | レビューで読むのは「条件」と「期待結果」だけ。右の 4 項目がすべて揃っていれば、その分岐は検証済み。 |
| `introChecks` | 4 項目: 仕様（spec に定義がある）／テスト（{platforms} 用を生成済み）／検出（ミューテーションテスト: わざとバグを入れるとテストが失敗する）／最新（最新の実装と同じハッシュでテストが成功している） |
| `introCases` | レビューで読むのは「ケース」と「意図」だけ。右の 4 項目がすべて揃っていれば、そのケースは検証済み。 |
| `introChecksCases` | 4 項目: 仕様（spec に定義がある）／テスト（{platforms} 用のテストがある）／検出（ミューテーションテスト: わざとバグを入れるとテストが失敗する）／最新（最新の実装と同じハッシュでテストが成功している） |
| `introUI` | 画面テストはミューテーションテストの対象外。四角は最新の結果だけを表す（青: 成功、オレンジ: 失敗、グレーの枠: 未実行）。 |
| `introResponses` | 定義されたレスポンスごとに、対応する分岐があるかを確認する。青い四角は、対応する分岐があるレスポンスを表す。 |
| `introCallers` | 専用のテストはない。次のメソッドのテストが、この部品をモックにせず実コードのまま実行する。 |
| `introUnspecified` | コードに分岐があるのに spec に定義がなく、どのテストでも実行されない。テストの追加か、分岐の削除を依頼する。 |
| `introMutants` | この部品の範囲に入れたバグのうち、どのテストも失敗しなかったもの。 |
| `hWhen` / `hThen` | 条件 / 期待結果 |
| `hCase` / `hIntent` / `hLatest` | ケース / 意図 / 最新の結果 |
| `hStatus` / `hState` / `hBranch` | ステータス / 状態 / 対応する分岐 |
| `hCaller` / `hCallerTests` | 呼び出し元 / 分岐テスト |
| `hPlace` / `hKind` / `hCode` / `hReason` | 場所 / 種類 / コード / 理由 |
| `hOperator` / `hChange` / `hResult` | 演算子 / 変更 / 結果 |
| `kvMore` | … ほか {n} 件 |
| `alsoLine` | alsoStatuses: {statuses} |
| `whenExcluded` | excludedOutcomes = {op} · {status} |
| `whenUnreached` | unreachedOps = {op} |
| `thenNoteRow` | 検証対象外（note だけの行） |
| `capAllOK` | 4 項目すべて OK |
| `capNoDetect` | 「検出」が欠けている |
| `capExcluded` | 検証対象外（テストなし） |
| `capOffPlatform` | 検証対象外（{why}）（`{why}` はその行の `VRow.why`） |
| `capNoTest` | テストがない |
| `capNoTestOn` | テストがない: {platforms} |
| `capFailedOn` | 最新の実行で失敗: {platforms} |
| `barUnmeasured` | 未計測: {items} |
| `barNASuffix` | （適用できるミューテーションがない） |
| `uiPassed` / `uiFailed` / `uiNotRun` | {platform} 成功 / {platform} 失敗 / {platform} 未実行 |
| `respBranch` | {method} 分岐 {n} |
| `unIfThen` | if の中 |
| `unIfElse` | else の中 |
| `unIfImplicitElse` | if が成り立たないとき（else なし） |
| `unSwitchCase` | switch の case |
| `unSwitchDefault` | switch の default |
| `unGuardElse` | guard の else |
| `unCatch` | catch |
| `unTernaryThen` | 三項演算子の真の側 |
| `unTernaryElse` | 三項演算子の偽の側 |
| `unLogicalRhs` | && ・ \|\| の右辺 |
| `unClosure` | クロージャ |
| `unLinePartial` | 行の一部（どの側かは分からない） |
| `unDefensive` | （到達しない前提） |
| `opGuardOff` | guard_off（早期 return を無効にする） |
| `opCondNegate` | cond_negate（条件を反転する） |
| `opRelSwap` | rel_swap（比較演算子を入れ替える） |
| `opLogicSwap` | logic_swap（&& と \|\| を入れ替える） |
| `opLiteral` | literal（定数を入れ替える） |
| `opFieldDrop` | field_drop（状態の書き込みを 1 つ落とす） |
| `opCallDrop` | call_drop（呼び出しを 1 つ落とす） |
| `mutSurvived` | テストで実行されたが、どのテストも失敗しない |
| `mutNoCoverage` | どのテストも実行しない |

**部品の詳細: 右の欄**

| 識別子 | 文言 |
|---|---|
| `scopeIntro` | このテストが実コードで動かす部品と、モックに置き換える部分。 |
| `scopeIntroRow` | {row} のテストで実行される部品を強調している（spec の操作と構成図の線から推定）。 |
| `scopeIn` | 範囲内: 実コードで動く |
| `markRun` | {row} で実行 |
| `markNotCalled` | 呼ばれない |
| `mockFrom` | ↓ ここから先はモック |
| `mockName` | モック |
| `scopeOutTitle` | 範囲外: 別のテストで検証 |
| `outDraw` | 画面の描画 |
| `outStatuses` | {statuses} の共通処理 |
| `shortViewModel` / `shortScreen` | ViewModel / 画面 |
| `selBranch` | 選択中の分岐の検証結果 |
| `selCase` | 選択中のケースの検証結果 |
| `selResponse` | 選択中のレスポンスの検証結果 |
| `selEmpty` | 行を選ぶと、ここに検証結果が出ます |
| `itMutation` | ミューテーション |
| `mutKilled` | {platform}: {operator} {file}:{line} |
| `mutBeforeAfter` | 「{before}」→「{after}」 |
| `mutNotKilled` | {platform}: 試したミュータント {n} 件のどれでも、この行のテストは失敗しなかった |
| `mutNA` | {platform}: 未計測（適用できるミューテーションがない） |
| `mutUnknown` | {platform}: 未計測（未実行） |
| `mutIncomplete` | {platform}: 未計測（未実行。ミューテーションテストが途中で打ち切られた） |
| `mutNoRecord` | {platform}: 未計測（記録がない） |
| `mutStale` | {platform}: 未計測（記録が古い） |
| `mutUnreadable` | {platform}: 未計測（記録を読めない） |
| `itBug` | バグを入れた結果 |
| `chipFailed` | {platform} 失敗 |
| `chipPassed` | {platform} 成功のまま |
| `chipNoTest` | {platform} テストなし |
| `chipUnknown` | {platform} 未計測 |
| `verdictAllFailed` | {n} プラットフォームとも失敗（バグを検出できている） |
| `verdictOneFailed` | {platform} で失敗（バグを検出できている） |
| `verdictAllPassed` | {n} プラットフォームとも成功のまま（バグを検出できていない） |
| `verdictOnePassed` | {platform} で成功のまま（バグを検出できていない） |
| `verdictNoTest` | 検証していない |
| `verdictUnknown` | 未計測 |
| `verdictMixed` | {失敗: … ／ 成功のまま: … ／ テストなし: … ／ 未計測: … のうち、あるもの} |
| `itMutationRun` | ミューテーションの実行 |
| `mutRunAt` | {platform} {date} |
| `mutRunCut` | （時間の上限で打ち切り。残りは未計測） |
| `mutRunMissing` | {platform} 記録なし |
| `mutRunStale` | {platform} 記録が古い |
| `mutRunUnreadable` | {platform} 記録を読めない |
| `itLatest` | 最新の実行 |
| `latestPassed` | {platform}: 成功（ハッシュ {hash}、{date}） |
| `latestFailed` | {platform}: 失敗（ハッシュ {hash}、{date}） |
| `latestNoTest` | {platform}: テストがない |
| `latestSkipped` | {platform}: スキップ |
| `latestStale` | {platform}: 記録が古い（{date} の結果。入力ファイルが変わっている） |
| `latestMissing` | {platform}: 記録なし |
| `latestUnreadable` | {platform}: 記録を読めない |
| `latestNotInRecord` | {platform}: 記録にこの行がない |
| `latestExcluded` | この分岐のテストはない |
| `latestUI` | {platform}: {成功\|失敗\|未実行}（{date}） |
| `uiNoMutation` | 画面テストはミューテーションテストの対象外 |
| `lDesc` | 説明 |
| `uiNoDesc` | テストのファイルに書かれていない |
| `uiDescFileBad` | 説明のファイル（{path}）を読めない |
| `uiDescNoSummary` | 説明のファイル（{path}）に summary が書かれていない |
| `itChecks` | 4 項目 |
| `exclusionTitle` | 除外理由 |
| `exclusionOffPlatform` | このアプリにないプラットフォーム向け（章 02 の 6.4 の 3 の (a)。表示はその行の `VRow.why` をそのまま出す） |
| `exclusionOffScreen` | この画面の対象外のプラットフォーム向け（章 02 の 6.4 の 3 の (b)。表示はその行の `VRow.why` をそのまま出す） |
| `exclusionNote` | note だけの行 |
| `alsoTitle` | alsoStatuses |
| `specExcerpt` | spec の該当箇所 |
| `specExcerptMore`（型 `… ほか {n} 行（«item.open» で spec へ）`） | … ほか {n} 行（Enter で spec へ） |
| `chipUnspecified` | 仕様にない分岐 |
| `chipNoise` | 数えていない分岐 |
| `respStateLine` | {platform}: {状態}（{method} 分岐 {n}） |
| `respUnmeasured` | {platform}: 未計測（{why}） |
| `respOpenAPIChanged` | {platform}: 未計測（OpenAPI の文書が記録と違う） |
| `respExcluded` | 検証対象外 |
| `itState` | 状態 |
| `itPlace` / `itKind` / `itExcerpt` / `itPlatform` / `itReason` | 場所 / 種類 / 抜粋 / プラットフォーム / 理由 |
| `itOperator` / `itBefore` / `itAfter` / `itResult` | 演算子 / 変更前 / 変更後 / 結果 |

**凡例**

| 識別子 | 文言 |
|---|---|
| `lgTitle` | 凡例 — どのページでも、同じ形は同じ意味を表す。 |
| `lgHint`（型 `«overlay.up:named»«overlay.down:named» / «overlay.down:char» «overlay.up:char» で送る · «overlay.closeLegend» か «overlay.close» で閉じる`） | ↑↓ / j k で送る · l か Esc で閉じる |
| `lg1` | 部品: 実装と検証のセット |
| `lg1Normal` | **通常の部品**: 上段が実装、下段がその検証（テスト）。2 段で 1 つの部品。 |
| `lg1None` | **検証なし**: 分岐があるのに、専用のテストがない実装。構成図では常に強調表示する。 |
| `lg1Callers` | **呼び出し元のテストで検証**: 専用のテストはない部品。呼び出し元のテストが、モックにせず実コードのまま実行する（記録の範囲で確かめる）。 |
| `lg1SampleA` / `lg1SampleB` / `lg1SampleC` | メール入力 / 全角→半角変換 / 登録処理（見本の箱の題） |
| `lg2` | 分岐の検証状態: 四角 1 つが分岐 1 件 |
| `lg2HState` / `lg2HMeaning` / `lg2HAction` | 状態 / 意味 / レビューでの対応 |
| `lg2VerifiedM` / `lg2VerifiedA` | 検証の 4 項目（仕様・テスト・検出・最新）がすべて揃っている / 仕様を読むだけ |
| `lg2IneffectiveM` / `lg2IneffectiveA` | テストはあるが、バグを入れても失敗しない（「検出」が欠けている） / テストの修正を依頼 |
| `lg2BrokenM` / `lg2BrokenA` | テストが欠けている、または最新の実行で失敗している / テストの追加か、実装の修正を依頼 |
| `lg2UnmeasuredM` / `lg2UnmeasuredA` | 記録がない、入力ファイルのハッシュが変わっていて検出か最新を判定できない、または適用できるミューテーションがない / jsonui-test verify run と jsonui-test verify mutate を実行 |
| `lg2ExcludedM` / `lg2ExcludedA` | spec で理由を付けて除外した（excludedOutcomes・unreachedOps）、note だけの行、またはこのアプリにないプラットフォーム向けの行 / 除外理由を確認 |
| `lg2UnspecifiedM` / `lg2UnspecifiedA` | コードに分岐があるのに spec に定義がなく、どのテストでも実行されない / テストの追加か、分岐の削除を依頼 |
| `lg2Note` | 四角の数は分岐の数（画面テスト・単体テストではケースの数、API ではレスポンスの数）。API の青い四角は、対応する分岐があるレスポンスを表す。部品の規模は、コードの行数ではなく分岐の数で見る。 |
| `lg2ByUnitNote` | excludedOutcomes のうち by: unit（別のテストで検証）は四角にしない。部品の詳細の畳んだ一覧に出す。 |
| `lg2UINote` | 画面テストはミューテーションテストの対象外。画面テストの四角は、最新の結果だけを表す（青: 成功、オレンジ: 失敗、グレーの枠: 未実行）。 |
| `lg3` | 検証の 4 項目: すべて揃うと検証済み |
| `lg3Spec` | spec に分岐が定義されている |
| `lg3Test` | 対象のプラットフォームすべて（{platforms}）にテストがある |
| `lg3Detect` | ミューテーションテスト（わざとバグを入れる）で、テストが失敗する |
| `lg3Fresh` | 最新の実装と同じハッシュでテストが成功している。入力ファイルのハッシュが変わると無効になる |
| `lg3NoDetect` | 「検出」が欠けている: バグを入れても検出できないテスト |
| `lg3NoTest` | 「テスト」が欠けている: そのプラットフォームのテストがない |
| `lg3FreshUnknown` | 「最新」が未計測: 入力ファイルのハッシュが変わったあと、テストが再実行されていない |
| `lg4` | テスト範囲: どこまでを実コードで動かすか |
| `lg4Mock` | モック（範囲の外側）: API のレスポンスを、モックのシナリオで返す |
| `lg4OutDraw` | 画面の描画 → 画面テスト |
| `lg4OutApp` | 401・426 → 共通処理テスト |
| `lg4Note` | 範囲内で動くことと、検証されていることは別。検証されているのは、分岐の仕様に書いた期待結果だけ。 |
| `lg5` | 表示の粒度: コードは最後に見る |
| `lg5App` / `lg5AppD` | アプリ / 左の一覧「画面」（アプリごとの画面の一覧） |
| `lg5Screen` / `lg5ScreenD` | 画面 / 構成図（部品とその呼び出し関係） |
| `lg5Part` / `lg5PartD` | 部品 / 部品の詳細（分岐の一覧とテスト範囲） |
| `lg5Branch` / `lg5BranchD` | 分岐 / 選んだ分岐の検証結果（4 項目とミューテーションテストの結果） |
| `lg5Code` / `lg5CodeD` | コード / 検証が不十分な分岐の該当箇所だけ |
| `lg5Note` | 構成図の列は、常に左から順に、画面 → ViewModel → UseCase・ヘルパークラス → Repository → API。層の位置が固定なので、どこを見ればよいか迷わない。 |
| `lg6` | 色と形 |
| `lg6Blue` | **青**: 検証済み |
| `lg6Orange` | **オレンジ**: 要確認（検証なし・仕様にない分岐・欠けた項目・テストなし・失敗） |
| `lg6Hatch` | **グレーの斜線**: 検証対象外 |
| `lg6Hollow` | **グレーの枠**: 未計測 |
| `lg6Black` | **黒**（暗い見た目では白）: 今回の変更箇所（「変更」「新規」のタグ） |
| `lg6Note` | 色だけに頼らず、塗りつぶし・半分の塗りつぶし・斜線・丸・枠だけの形でも区別する。 |

**空・読み込み中・古い記録**

| 識別子 | 文言 |
|---|---|
| `failBoard`（型 `…ではありません。«board.toggle» で閉じます。`） | 構成図を作れません: 画面の spec として読めません（{rel}）。ファイルが無い、JSON が壊れている、または画面の spec ではありません。g で閉じます。 |
| `failPart` | 部品の詳細を作れません: 画面の spec として読めません（{rel}）。ファイルが無い、JSON が壊れている、または画面の spec ではありません。 |
| `partGone`（型 `…可能性があります。«board.toggle» で構成図へ。`） | この部品は spec にありません（{name}）。spec が変わった可能性があります。g で構成図へ。 |
| `boardGitFailed`（型 `…自動で読み直します。«board.toggle» で閉じます。`） | 構成図を作れません: git からの読み取りに失敗しました（{語、時間切れ}）。自動で読み直します。g で閉じます。 |
| `partGitFailed` | 部品の詳細を作れません: git からの読み取りに失敗しました（{語、時間切れ}）。自動で読み直します。 |
| `partGoneGit`（型 `…自動で読み直します。«board.toggle» で構成図へ。`） | この部品を表示できません: git からの読み取りに失敗しました（{語、時間切れ}）。自動で読み直します。g で構成図へ。 |
| `boardNoGit`（型 `…残ったフォルダかもしれません。«board.toggle» で閉じます。`） | 構成図を作れません: {path} に .git がありません。worktree を削除した後に残ったフォルダかもしれません。g で閉じます。 |
| `partNoGit` | 部品の詳細を作れません: {path} に .git がありません。worktree を削除した後に残ったフォルダかもしれません。 |
| `recLabel` | 記録 |
| `recLineFresh` | {platform} ハッシュ {hash} · {date} |
| `recLineStale` | {platform} 古い（{date}） |
| `recLineMissing` | {platform} なし |
| `recLineUnreadable` | {platform} 読めない |
| `recDetectAt` | · 検出 {date} |
| `recDetectCut` | · 検出 {date}（打ち切り） |
| `recDetectStale` | · 検出 古い |
| `recDetectMissing` | · 検出 なし |
| `recDetectUnreadable` | · 検出 読めない |
| `noticeGitFailed` | git からの読み取りに失敗しました（{語、時間切れ}）。図の一部が欠けている可能性があります。自動で読み直します。（構成図の注意の先頭。`{…}` は章 02 の `gitFailWhat` の形） |
| `ntNoRecord` | 検証の記録がありません。「検出」と「最新」は未計測です。記録は jsonui-test verify run で作成します（検出は jsonui-test verify mutate）。 |
| `ntNoRecordOn` | 記録がありません（{platforms}）。jsonui-test verify run で作成します。 |
| `ntStale` | 記録が古い（{platform}）: 入力ファイル {n} 件が変わっています（{file} ほか {m} 件）。jsonui-test verify run で更新します。 |
| `ntStaleOne` | 記録が古い（{platform}）: 入力ファイル 1 件が変わっています（{file}）。jsonui-test verify run で更新します。 |
| `ntNoMutation` | 検出の記録がありません（{platform}）。jsonui-test verify mutate で作成します。 |
| `ntMutationStale` | 検出の記録が古い（{platform}）: 入力ファイルが変わっています。jsonui-test verify mutate で更新します。 |
| `ntMutationCut` | ミューテーションテストは時間の上限で打ち切られています（{platform}）。残りの分岐の「検出」は未計測です。 |
| `ntResponsesStale` | OpenAPI の文書が記録と違います（{platform}: {file}）。API のレスポンスは未計測です。jsonui-test verify run で更新します。 |
| `ntAppNoRecord` | アプリ全体の部品（app contracts spec）の記録がありません。jsonui-test verify run で作成します。 |
| `ntAppStale` | アプリ全体の部品の記録が古い（{platform}）: 入力ファイル {n} 件が変わっています（{file} ほか {m} 件）。jsonui-test verify run で更新します。 |
| `ntAppStaleOne` | アプリ全体の部品の記録が古い（{platform}）: 入力ファイル 1 件が変わっています（{file}）。jsonui-test verify run で更新します。 |
| `ntNoContracts` | この spec には branchContracts がありません。ViewModel のメソッドは「契約のないメソッド」にまとめています。 |
| `ntNoDataFlow` | この spec には dataFlow がありません。構成図に出せる部品は画面とヘルパークラスだけです。 |

## 14. モックと違う所（この章の分）

設計の骨子の 9 節に加えて、この章で決めた違い。設計者が静止画で確かめる。

1. 箱の題は、人が書いた文（画面の `displayName`、メソッド・UseCase・Repository の `description`、API の `notes`）があれば、その最初の文（最初の `。` より前）を 1 行目に、識別子を 2 行目に出す。文が無い部品（ヘルパークラスとアプリ全体の部品は `description` を持たない）は識別子だけ。モックの「登録の送信」のような役割の名前は、spec の文の最初の文がそうなっているときだけ出る（文を作らない）。
2. 条件・期待結果は `キー = 値` の並びで、`notes` があれば条件の 1 行目に出す。
3. 「不足しているアサーション」「除外理由と API 定義が矛盾」「期待結果の変更」の箱は出さない（判断を作る元のデータが無い）。対象外の行には `除外理由` の箱を出す。
4. 右の欄と見出しの「うち要確認は 16 行」は出さない（行数の内訳を決める定義が無い）。実装の行数だけを出す。
5. 「呼び出し元のテストで検証」の説明から「バグを入れると呼び出し元のテストが失敗することを確認している」を外した（ミューテーションの範囲は契約のあるメソッドとヘルパークラスで、UseCase・Repository にはバグを入れない）。
6. 凡例の「最新が欠けている」は「最新が未計測」にした（ハッシュが変わった行は未計測になる）。「検証対象外」の説明から contracts baseline を外した（設計の骨子の 3 節の定義に合わせた）。
7. テスト範囲で行ごとに強調する部品は、行の `api.<op>` と構成図の線（宣言・推定）から推定する（6.5）。強調しない部品に「実行されない」とは書かない（行ごとのカバレッジは記録に無い）。
8. 選択に関係のない部品は、箱・文字・四角・タグ・印を層 1 つでまとめて薄く描く（章 11 の 5h.3）。今の Flow 図の文字だけ薄くする描き方とは違う。
9. 「表示の粒度」の並びは出さず、凡例の「アプリ」の説明を「左の一覧『画面』」にした（画面ごとの数を出すアプリの画面は設計の骨子に無い）。
10. 画面テストのテスト範囲の注記はモックの有無を書かない（画面テストが何をモックにするかは記録に無い）。
11. 仕様にない分岐の数は、部品の下段・注記・右の欄でプラットフォームごとに出す（`iOS 2・Android 2・Web 2` の形。設計の決定 Q16）。
12. `excludedOutcomes` のうち `by: "unit"`（別のテストで検証）は四角にも数にも入れず、部品の詳細の畳んだ節に出す（設計の決定 Q17）。
13. 「変更箇所のみ表示」のキーは `f`、次・前のタグは `>`・`<`、横の送りの端は `H`・`L`（今の `v`・`.`・`,`・`0`・`$` は使われているので使わない。設計の決定 Q20）。
14. 部品の詳細の見出しの題は部品の名前（`name`）。人が書いた説明は、その下に本文の大きさで 6 行まで出す。全文は `… 続きを表示` か `w` で読む（6.2）。モックは役割の名前を題にしていたが、spec の説明には長さの決まりが無く、何段落にもなりうるため（2026-12-04、依頼者の言葉「上の説明のフォントがデカすぎる」）。
15. 選んだ行の検証結果は、右の欄に加えて、一覧のその行のすぐ下にも出す（6.8）。モックは右の欄だけで、目を右下へ動かさないと、何を確かめている行かが分からなかった。一覧の下のものは、ひと目で読めるように短くした（最新の実行を先に置き、ミューテーションの実行と spec の該当箇所は右の欄だけ）。

## 15. FPS の配置（依頼 I）

依頼 I の設計は `build/reports/req/I-fps-design.md`（main のチェックアウト。依頼者の言葉と決め、全部の操作、コミットの順はそちら）。ここには、入った分の作りだけを書く。I のコミットごとに節を足す。

### 15.1 2 つの配置（I1）

- 既定のキーの組を 2 つ持つ。今までの **classic** と、左手を WASD に置く **fps**（`KeyPreset`。あとで足した vim は 15.11、emacs と wordstar は 15.12）。表（3.5.2）の各行は classic の既定を持ち、fps で違う時だけ fps の既定（`KeyDef.fps`）を持つ。固定のキー（⌘Q・Esc・?）は両方で同じ。
- **既定の fps は I-default で有効にする。** それまでは、keys.json が無く、シナリオでもない起動の配置も classic（`KeyPreset.launchDefault`。この 1 行だけが既定を決める。起動の道は `KeyPreset.forLaunch` を通る）。main に入るたびに依頼者のアプリを入れ替えるので、途中で fps が既定になると、後のコミットで入る操作（番号・`q`・`⇧WASD` など）のキーが空いたまま、毎日の配置が替わってしまうため。I-default では、この定数と、期待の行（`K-preset.txt` の `KEYPRESET launch-default=` と `KEYPRESET launch scenario=0 read=off -> … from=default` の 2 行）と、README の 3 か所（「既定のキー」の冒頭の「書かない時は classic です。」、見出し `### classic（preset を書かない時）`、「キーの設定」の `preset` の行の「書かない時は classic です。」）だけを替える。ソースで替わるのは `launchDefault` の 1 行だけ。I-default で有効にした（`launchDefault` は `.fps`。keys.json の `preset` があればそちらが先で、シナリオの既定は classic のまま。README の fps の見出しに「preset を書かない時」を移した。09 の V6-37）。
- 選び方（`KeyPreset.choose(def:scenario:read:written:)`。純粋な関数で、T18 の 17 の `KEYPRESET` の表で見る）:
  - keys.json を読めて（`read=ok`）、いちばん外の `"preset"` が `"fps"`・`"classic"`・`"vim"`・`"emacs"`・`"wordstar"` のどれかなら、それ（出どころ `keys.json`）。
  - それ以外は既定。シナリオでは classic（出どころ `scenario`。今のシナリオのキーは全部 classic で書いてあるので、シナリオの既定は I-default の後も classic）。シナリオでなければ `launchDefault`（出どころ `default`）。
  - `"preset"` が配置の名前でない時（大文字の `"FPS"`、空の文字、数・`null`・配列・object も）は、keys.json の問題 `preset` を、問題の並びの先頭に出し、既定を使う。chord の欄は、文字なら書いたまま（`KeyMap.shown`）、文字でなければ `-`。文は「キーの設定（keys.json）の preset「…」はこの版にありません。<既定の配置> の配置を使っています。」（文字でないものは JSON の形）。
  - 読めなかった keys.json（unreadable・format・newer）の preset は見ない。
  - `bindings` は、選んだ配置の既定の上に、今と同じ決まり（3.5.6）で当てる。重なりの問題の文のキーのラベルも、その配置のもの。
- 標準エラー: `KEYMAP read=…` のすぐ後に、どの起動でも `KEYMAP preset=<fps|classic|vim|emacs|wordstar> from=<keys.json|default|scenario>` を 1 行。シナリオで keys.json を読まない起動の標準エラーは、`KEYMAP read=off path=-` と `KEYMAP preset=classic from=scenario` の 2 行（T18 の 12、`tools/review-fixture.py` の標準エラーの確かめ）。
- fps の既定は、I-fps-design の 2.1〜2.4 の fps の列のうち、今ある操作のもの。まだ無い操作（session・chat.talk など。file・tab は I3、app は I4、attention.next は I8 で入った。15.3・15.4）へ移るキーは、その操作のコミットまでどの操作にも付けない（fps では classic から外れるだけになる）。fps で classic と違う既定:

| id | classic | fps |
|---|---|---|
| dialog.down・dialog.up | down, j・up, k | down, j, s・up, k, w |
| dialog.pickTarget | s | p |
| overlay.up・overlay.down | up, k・down, j | w, up, k, ctrl+w・s, down, j, ctrl+s |
| overlay.pick | return | return, e |
| overlay.nextProject・overlay.prevProject | }・{ | }, cmd+shift+d・{, cmd+shift+a |
| review.approve・review.sendBack・review.hold | a・d・u | opt+a・opt+d・opt+s |
| app.quit | q, cmd+q | cmd+q |
| project.next・project.prev | }・{ | cmd+shift+d, }・cmd+shift+a, { |
| mode.tree・mode.screens | t・s | z, Z・x, X |
| cursor.up・cursor.down・cursor.left・cursor.right | up, k・down, j・left・right | w, up, k・s, down, j・a, left・d, right |
| item.open・item.fold | return・space | e, E, return・shift+space |
| attention.next | （なし） | space（I8 で操作になった。章 11 の 5m） |
| line.start | 0 | ^ |
| noise.toggle | z | h |
| chain.slot1〜9 | 1〜9, cmd+1〜9 | cmd+1〜9 |
| jump.test | T | B |
| find.project | F, cmd+shift+f | cmd+shift+f |
| editor.open | e, cmd+opt+e | opt+e, cmd+opt+e |
| peek.open | w | i |
| tab.close・tab.closeOrWindow | x・cmd+w | cmd+w, opt+x・（なし。fps の ⌘W はタブだけを閉じる） |
| column.both | Z | opt+r |
| screen.next・screen.prev | J, shift+down・K, shift+up | J・K（⇧↓ ⇧↑ は file.next・file.prev へ。15.3） |
| file.next・file.prev（I3） | （なし） | S, shift+down・W, shift+up |
| tab.next・tab.prev（I3） | （なし） | D, shift+right, ctrl+tab・A, shift+left, ctrl+shift+tab |
| tab.reopen（I3） | （なし） | cmd+shift+t |
| board.changedOnly | f | F |
| board.relatedOnly | i | f（依頼 E で予約から操作になった。fps の既定は予定だった f。I-fps-design 5.1） |
| board.map | （なし） | shift+m（I14、章 11 の 5l） |
| history.back | [, cmd+[ | [, cmd+[, mouse5（I2。15.5） |
| chat.addPlace | （なし） | shift+y, mouse3（I9・I9b。12 の 12 節） |
| chat.talk（押している間。I7、15.10） | （なし） | t, T, mouse4 |
| session.board（押している間。I6、15.8） | （なし） | Tab を押し続ける（tab。focus.next と組） |
| overlay.slot1〜10・overlay.assign1〜10（セッションの一覧の中。I6、15.8） | （なし） | 1〜9・0・opt+1〜opt+0 |
| board.freeLook（押している間。I11、章 11 の 5n） | （なし） | ⌥ を押し続ける（opt） |
| session.follow（I13。15.7） | （なし） | shift+o |
| chat.wheel（押している間。I12、章 12 の 14） | （なし） | V（⇧V を押し続ける） |

- チャットの操作（依頼 G）の fps の既定は、送るキーのほかは classic と同じ（`C`（fps のラベルは `⇧C`）、`⇧Enter`・`Esc`、編集の ⌘ のキー。J2 の `chat.attachImage` は両方とも無し）。送るキーは I5 から、fps では入力欄の Return が chat.sendLeave（送って入力欄から出る）、⌘Return が chat.send（送って入力欄に残る）。classic は Return が chat.send のまま（15.6）。チャットの操作で繰り返す印を持つのは、chat.newline（⇧Return）・chat.edit.undo（⌘Z）・chat.edit.redo（⇧⌘Z）だけ（ふつうの文字の欄と同じく、押し続けると繰り返す。6j・6k）。入力欄（chat の scope）では、fps でも OS の繰り返しに任せ、I2 の自分で刻む繰り返しを使わない（改行・取り消し・やり直しを、ふつうの文字の欄と同じ速さにするため。6k の設計者の決め。コードは I2 の側で直す。12 の 5.2。I2e で `KeyInput.osRepeats` に入れた）。
- `chat.addPlace`（I9。12 の 12 節）: classic は無し、fps は `⇧Y` とマウスのボタン 3（I9b）。I-fps-design 4 節の P5。繰り返さない。キーで押した時は選んでいる場所、ボタン（keys.json で付けた別のボタンも）で押した時は、押した時のポインタの下の場所を足す（12 の 12.7）。タブの列の上のボタン 3 は、今どおりタブを閉じ（`stripTakes`）、足さない。ヘルプの行は、ボタンを 2 つ目のキーとして `⇧Y マウスのボタン 3`、文は「選んでいる場所（ボタンではポインタの下の場所）をチャットの入力欄に足す」。
- `session.follow`（I13。15.7）: classic は無し、fps は `⇧O`。繰り返さない。
- `feed.toggle`（I10。15.9）: classic・fps とも既定のキーは無し（`chat.attachImage` と同じ扱い。keys.json で付けられる）。ヘルプの行（「隅の通知を出す・隠す」）は、キーがある時だけ chat.wheel の行の次に出す。
- 表の自己確認（重なり・予定のキーが空いているか・固定のキー・既定が読めるか・ラベルの見本）は配置ごとに行う（`KeyMap.checks(_ p:)`）。K-table が classic、K-fps-table が fps。
- 繰り返す印（`KeyDef.repeats`。I の 3.6 と 8 の 1）: 押し続けた時に OS の繰り返しで効くのは、動く操作と、チャットの入力欄の改行・取り消し・やり直しだけ。動く操作は cursor の 4 つ、screen.next・prev、file.next・prev・tab.next・prev（I3）、find.next・prev、change.next・prev、tag.next・prev、board.zoomIn・zoomOut、overlay.up・down、dialog.next・prev・up・down・pageUp・pageDown、canvas.pageUp・pageDown。チャットの入力欄の 3 つは chat.newline・chat.edit.undo・chat.edit.redo（ふつうの文字の欄と同じ。依頼 G の 6j・6k）。確認の窓のボタンの移動（dialog.next・prev。`→` `←` `Tab` `⇧Tab`）は macOS のふつうの窓に合わせて繰り返す（I1c）。戻る・進む（history.back・forward）と欄の移動（focus.next・prev）は、行き過ぎないように 1 回の押しで 1 回。ほかの操作に OS の繰り返し（`isARepeat`）が来たら、受け口が受け取って何もしない（ほかへも渡さない。今までは `x` を押し続けるとタブが次々に閉じた）。見るのは、I2a までは `KeyResolve.dropped`、I2b からは受け口の純粋な部分（`KeyInput`）の決まり（OS の繰り返しに任せるかどうかは `KeyInput.osRepeats` の 1 か所: classic、⌘ を含むキー、チャットの文脈。15.5）。両方の配置で効く。fps で CodeView が自分で繰り返しを刻む作りは I2（15.5。チャットの入力欄では使わず、OS の繰り返しに任せる。依頼 G の 6k の決め）。
- Caps Lock: イベントに Caps Lock の印がある時だけ、英字の大小を ⇧ の有無で決める（`w` は上へのまま。classic の `j`・`⇧J` も同じく直る）。印が無い時は、今どおり文字の大小で決める（シナリオの `key("T")` は ⇧ を付けずに大文字を送るので、いつも ⇧ で決めると classic の動きが変わる）。
- ラベル: fps では ⇧ 付きの英字を `⇧W` と書く（3.5.3）。
- 文言（3.5.5）:
  - fps では、上・下の組を上・下の順にする: 一覧の窓の案内（`↑↓ / w s`）、`?` の 01 の行（`↑↓ w s`。左・右は `← → a d`（15.2）。fps の行番号は 15.2 の並び。classic では 04 の行）、構成図の案内（`↑↓ w s → 部品を選ぶ`）。最初のキーに戻る時も上・下の順。classic は今のまま（`j k`）。
  - `?` の一覧のいちばん上に、fps の時は「キーの配置: fps（keys.json の preset で classic に戻せます）」、vim・emacs・wordstar の時は「キーの配置: vim（keys.json の preset で fps・classic に替えられます）」のような 1 行（wordstar はもう 1 行。15.12）（`KeyHints.presetLine`、`Pal.comment`）。その下に keys.json の知らせ（3.5.6）、空の行、一覧。classic では出さない。
  - 一覧の並びと、fps の行の作り（押せるキーが「—」に見えないようにする）は 15.2（I1b）。
- README の「既定のキー」は、`### fps` と `### classic` の 2 つの表。どちらも、その配置の `?` の一覧の行（`KeyHints.helpRows()`。AI の印の 2 行を除く）と同じで、T18 の 18 が行ごとに確かめる。
- 試験: classic の期待のファイルは変えない（`K-errors-stderr.txt` に配置の行を足しただけ）。fps は T18 の 17〜19（11.2）。

### 15.2 fps のキーの一覧（I1b）

- 並び（`KeyHints.helpRows()`。fps の時だけ。classic の並びと文は変えない）: I-fps-design の 1 節と 2.1 のまとまりの順。行は classic と同じ 31 行で、並べ替えるだけ。I8 から、キーのある時だけ出る `attention.next` の行と、I9 からキーのある時だけ出る `chat.addPlace` の行と、I13 からキーのある時だけ出る `session.follow` の行（`chat.addPlace` の行の次）と、I12 からキーのある時だけ出る `chat.wheel` の行を、I3 から、キーのある時だけ出るファイル・タブの行（15.3）を足す。I4 から、アプリの行（`app.next`・`app.prev`。どちらかにキーがある時だけ出す）をプロジェクトの行の次に足す。I5 から、セッションの番号の行（`session.*` のどれかにキーがある時だけ）と、その注の行（番号のキーがある時だけ。キーの欄は空）を、アプリの行の次に足す（15.6）。I6 から、キーのある時だけ出る `session.board` の行（`Tab を押し続ける  セッションの一覧`）を、その注の行の次に足す（15.8）。I11 から、キーのある時だけ出る `board.freeLook` の行を足す。fps の既定では 41 行（ファイル・タブの行は 05、アプリの行は 07、セッションの番号の 2 行は 08・09、`session.board` の行は 10、チャットの 2 行は 11・12、`chat.addPlace` の行は 13、`session.follow` の行は 14、`chat.wheel` の行は 15、`board.freeLook` の行は 36）。classic の既定では、アプリ・セッションの番号・`session.board`・`chat.addPlace`・`session.follow`・`chat.wheel`・ファイル・タブ・`board.freeLook` のどれもキーが無いので 31 行のまま（keys.json でアプリのキーを付けた時は、プロジェクトの行の次に出る）。
  1. 移動: `↑↓ w s  e  ← → a d  ⇧Space`（移動・開く・開閉）、`Space`（次に見る所へ。I8）、`←→ a d  ^  $`（横に 8 桁 / 行頭 / 行末。動く操作なので移動に置く）
  2. ファイル: `⇧J  ⇧K`（次・前の画面）、`⇧W ⇧S  ⇧A ⇧D  ⇧⌘T`（前・次のファイル / 左・右のタブ / 閉じたタブを開き直す。15.3）
  3. アプリとプロジェクト: `p  ⇧⌘D  ⇧⌘A`、`⇧⌘S  ⇧⌘W`（次・前のアプリ。I4）
  5. 左の一覧と欄: `z  x  c`、`Tab ⇧Tab`、`r  ⇧R  ⌥R`
  6. 開く・見る（2.1 の行の順）: `m  i`、`⌥E`、`h`、`v`、`o  Ctrl-P`、`b`、`[  ]`、`/  n  ⇧N`、`⇧⌘F`、`:  .  ,`、`y`
  7. 構成図: `g  l`、`e  ⇧B`、`⇧F  >  <  ⇧H  ⇧L`、`Esc`、`右クリック`（依頼 H）、`⌥`（I11。キーがある時だけ。章 11 の 5n）、`⌘ホイール  ⌘+  ⌘-  ⌘0`
  8. レビュー: `⌥A  ⌥D  ⌥S`。その後に AI の印の 2 行（classic と同じく、レビューの後）
  9. アプリ全体: `?  ⌘W  ⌘Q`
- 後から入る行の置き場所（後から main に入る方が、fps の並びに入れる）: 依頼 H の右クリックの行は構成図のまとまりで Esc の行の次、依頼 G のチャットの 2 行（欄の開閉、入力欄の Enter・⇧Enter・Esc）はセッションのまとまりでチェーンの枠の行の前。
- 行の作り（fps の時だけ）: キーの欄で「—」になるまとまり（その種類のキーが無い操作）には、その操作の最初のキーを出し、それと同じキーはかっこから外す。既定では、チェーンの枠は `⌘1–⌘9`（かっこ無し）、プロジェクト内検索は `⇧⌘F`（かっこ無し）、エディタで開くは `⌥E`（かっこに `⌥⌘E` が残る）、最後の行は `?  ⌘W  ⌘Q`（「終了」のかっこ無し）。23（ファイルを開く。classic では 06。I8・G・I4・I9・I3 の前は 13、I5 の前は 19、I12 の前は 21、I6 の前は 22）は、英字と ⌃ のキーがどちらも無い時に最初のキー。チェーンの枠は 1 枠ずつ見て、最初のキーと ⌘ のキーが違う枠の ⌘ のキーだけをかっこに残す（9 つ全部が違う時は `⌘1–⌘9` の形。既定では全部同じなので、かっこは出ない。I1c）。
- 左・右の文字のキー: 上・下（`letterPair`）と同じ決まりで、左・右の両方に英字のキーがある時だけ出す。01 の行（classic では 04）は、名前のキーと英字のキーを、classic では右・左（`→ ←`）、fps では左・右（`← → a d`）の順に。03 の行（classic では 27。I8 の前は 02）は `←→` の後に左・右の順（`a d`）。classic で左・右に英字を付けると、04 と 27 で順が逆になる（どちらもその行の矢印の順。04 は `→ ← l h`、27 は `←→ h l`）。
- 名前のキーの組と英字の組の両方が無い時だけ、最初のキーに戻す（01・04 の左・右と 03・27 の両方。上・下の `cursorUpDown` と同じ形）。名前のキーが無く英字だけの時に、英字が 2 回（`a d a d`）出ないように（I1c）。
- 既定のキーでは、classic の文は変わらない（K-text・K-probe・K-texts-* は 1 バイトも変わらない）。
- fps の行番号はこの並びで数える（`help#01` が移動の行、`help#02` が次に見る所へ）。classic の行番号（03 の文の「04 の行」など）は変えない。
- 試験: T18 の 18 の K-fps-text・K-fps-probe と README の fps の表（行ごと）。付け替えは T18 の 13 の 13e・13f（fps）と 13g（classic の左・右の英字）。

### 15.3 ⇧WASD・タブの使い回し・⌘⇧T（I3）

I-fps-design の 3.1 の作り（`Sources/FileStep.swift`）。新しい操作は file.next・file.prev・tab.next・tab.prev・tab.reopen の 5 つ（表 3.5.2。classic では既定のキーなし、fps は 15.1 の表）。どれも `global`、tab.reopen 以外は繰り返す印つき。

- **⇧W・⇧S（file.prev・file.next）**: 左の一覧の順に、前・次のファイルへ一覧の選択を動かし、見える位置まで送る（`nav.select`。選んだだけでは開かない）。フォーカスは今の欄のまま。
  - 一覧ごとの「ファイル」（`fileStepRows`）: ツリーは見えている行のうちファイルの行（`.file`。閉じたフォルダの中と、未追跡の行は入らない）。画面の一覧は `screenOrder()`（`⇧J`・`⇧K` と同じ並びで、アプリの境も越える。選んでいる画面の行、無ければ `currentScreen()` から数える）。変更の一覧は AI の変更（`.change`）と git の行（`.gitFile`、コミットの中のファイルの `.file`）。変更のレビューの行（`.review`）は、組み立てが重いので飛ばす。
  - 一覧で何も選んでいない時は、⇧S が最初、⇧W が最後のファイル。端では警告音で、何も動かない（反対の端へは回さない）。
  - 開くのは、キーが 0.15 秒止まった時（`MainController.fileStepSettleSec`）。押し続けている間（fps は CodeView が自分で刻む繰り返し、classic は OS の繰り返し。15.5）も、軽く続けて叩いている間も、一覧の選択だけが動く。開く所は 1 つの関数 `fileStepSettle()`。
  - 送りのキー（⇧W・⇧S と、それを付けたボタン）を押している間は、何も開かない（I2i）。止まりの時計がその間に来たら（`fileStepStop()`）、送りに「開く番が来た」（`FileRun.due`）とだけ覚え、時計をもう一度待つ。押しているかは受け口に聞く（`KeyInput.holding`: キーはセッションのキーの状態でまだ下りているか、ボタンは離しがまだ来ていないか）。離しが届かないまま窓を離れた時などは、次の止まりで開く。
  - そのキーを離した時（間に別の押し続け、例えば t を挟んでも）、押し続けた押し（繰り返しが 1 回でも出た押し）か、開く番が来ていたら、すぐ開く（`fileStepReleased()`。受け口が離しで、そのキーかボタンの最後の新しい押しを `KeyStep.released` で返す。15.5）。もう一方の送りのキーをまだ押している時は開かず、開く番を残して、そちらの離しを待つ。
  - そうでない軽い叩きは、離しでは開かず、0.15 秒止まった時に開く（速く続けて叩くと、最後に 1 回）。一覧の行が動くと（`fileStep`）、開く番は消え、その行の止まりを待ち直す。
  - 時計は `StepClock`（シナリオでは手で進める `manual`）で、受け口の時計（`inputClock`）とは別のまま（I2 の後も）。VFILES の押し続けと軽く叩く場面は、両方の時計をシナリオが進める。
  - 開き方は一覧の行と同じ: ファイルは `openFile`、git の行は git の差分、AI の変更はその差分、画面は `openScreen`（画面の既定の表示）。どれも戻るの履歴に積まない。戻るの履歴には、送りで最初に開いた時（`fileStepSettle()`）に 1 回だけ、送る前のページを積む（G の `recordPage()`: そのページのプロジェクトの戻るに積み、今のプロジェクトの進むを消す。12 の 2.1）。何も開かずに終わった送りは、戻るに積まず、進むも消さない。開いたページが一覧の位置を動かした時（変更の一覧の同じパスの行など）は、キーが止まった行を選び直す。変更の一覧で、開いたページに一覧を合わせる時（`revealInNav`）は、今選んでいる行が今のページを出している行（`navRowShown`: git の差分なら同じパスの git の行（`.gitFile`）、AI の差分（まとめ・時系列）なら同じパスの変更の行（`.change`。どのエージェントの行でも））なら動かさずに真ん中に寄せ（ツリー・画面の一覧と同じ）、そうでない時は今のページを出している最初の行を選び、それも無い時だけ同じパスの最初の行を選ぶ（2 つのエージェントが書いたファイルの下の行をクリックしても、上のエージェントの行へ飛ばない。I3f。git の行を選んだまま同じタブに AI の差分が入ると、一覧は AI の変更の行へ動く。I3g。AI の変更の行もあるファイルの git の差分を、ほかの行を選んでいる時に開き直すと、一覧は git の行へ動く。I3h）。
  - 送りの途中で一覧が作り直された時（AI がファイルを書いている間の `refreshStatusAsync` の `rebuildNav` など。行は新しい物になり、変更の一覧では選択も外れる）: `FileRun` は止まった行の種類とパス（画面の行はアプリと画面の名前。AI の変更の行は、上のエージェントの行の rel（`agent:<セッション>:<エージェント>`。`NavItem.agentRel`）も。同じファイルを本体とサブエージェントや 2 つのセッションが書くと、エージェントごとに種類とパスが同じ行ができるため。I3e）を持ち、持っている行が一覧に無ければ（`row(forItem:) < 0`）、それで今の一覧から探し直す（`runRow`。止まりで開いた後の選び直しも同じ）。次の ⇧W・⇧S はその行から、開いた後の選び直しもその行。ただし、止まった行にパスが無い時（見出し・グループの一部・メッセージなど）は探さず（鍵が種類だけになり、2 つのエージェントの「プロジェクト外」の行のように別の行に当たる。エージェントを鍵に入れるのは変更の行だけ）、開かずに送りを終え（そのタブは普通のタブになる）、その押しは一覧の今の選択から新しい送りとして進む（I3c。↑↓ と同じ `rejoinRun`）。
  - 開いたファイルに自分のタブがある時は、そのタブへ替える（使い回しのタブは替えない）。
- **タブの使い回し**（`FileRun`・`CodePane.reuse`）: ⇧W・⇧S が続いている間を 1 回の送りとし、その間に開くページは 1 つのタブに入る（最初に開く時に新しいタブ、後はそのタブを置き換える）。
  - 送りが終わるのは、ほかの操作（`perform` に来る file.next・file.prev と、一覧の送りの cursor.up・cursor.down（下の I3b）以外の全部。`e`・Return・Tab・`r`、一覧の ←→ なども）と、窓の中でマウスのボタンを押した時（`MainWindow.sendEvent`）。そこでそのタブは普通のタブになり、次の ⇧W・⇧S（と一覧の ↑↓）は新しいタブから始まる。マウスのボタンの押しは、キーの受け口が取る押し（fps のボタン 5 の戻るなど）でも、送りを開かずに終え、その後でその操作をする（戻るを押したのなら、通りかかったファイルは開かない。I2 を取り込んだ後の決め。15.5）。ただし、file.next・file.prev が付いたボタン（keys.json で付けた時）の押しは、キーと同じく送りを続ける（`MainController.buttonSteps`: 受け口がそのボタンを取り、押した時の操作が file.next・file.prev の時。I2j。cursor.up・cursor.down の時は、一覧の送りになる時（`listStepping()`）だけ。I3b）。プロジェクトの切り替え（`selectProject`。⇧⌘D・⇧⌘A の止まった後、一覧で選んだ時など、どの道で来ても）でも、送りを開かずに終える（切り替える前の一覧の行のパスを、切り替えた先で開かず、その戻るにも積まない。その後の離しと止まりは、送りが無いので何もしない。I2i）。切り替えをまたいで押している ⇧W・⇧S と ↑↓（そのボタンも。↑↓ はフォーカスがどこにあっても。I3b）は、受け口がその押しを忘れる（`KeyInput.forget` に `MainController.stepActions` の 4 つ: fps の繰り返しを止め、その後の OS の繰り返しと離しは何もしない。音も出さない）。切り替えた先で送りは始まらない（I2j）。ほかの押し続け（chat.talk など。この 4 つの操作は含まない）は今のまま。
  - ほかの操作で終わる時は、止まる前の行を先に開いてから、その操作をする（`e`・Return は、使い回しのタブに開いたページをそのまま使い、普通のタブにする。フォーカスがコードへ移るのは、ふだんの `e`・Return と同じく、ファイル・AI の変更・レビューの行だけで、git の行と画面の行では一覧に残る）。`e`・Return（`item.open`）は、選んだ行のページがもう出ていれば（`navRowShown`。ファイル、git の差分、AI の変更の差分、画面の spec か構成図）、開き直さず、戻るにも積まない（送りの後に、同じページを 2 回積んだり、差分を 2 回組み立てたりしない）。マウスで終わる時は、まだ開いていない行は開かない（押した所の操作を先にする）。理由は、キーの操作は送って選んだ行に効くもの（`e`・Return・path:line のコピーなど）なので先にその行を開いておく必要があり、マウスは押した所が操作の相手で、止まる前の行を開くと押した所のページが替わってしまうため。
  - C の 8 つの上限で自動で閉じるタブは、使い回しのタブを選ばない（`CodePane.show` の LRU から外す）。
- **⇧A・⇧D（tab.prev・tab.next、`⇧←` `⇧→` `⌃⇧Tab` `⌃Tab` も）**: タブの列の左・右のタブへ。端では反対の端へ回る。替えたタブは列の見える所まで送る（C の `reveal`）。ほかのタブが無い時は警告音。
- **⌘⇧T（tab.reopen）**: 閉じたタブを、閉じた順の逆に開き直す（`closedTabs`、10 個まで。11 個目を閉じると、いちばん古いものを忘れる）。
  - 覚えるのは、使う人が閉じたタブだけ（`x`・`⌘W`・`⌥X`・タブの ×・ホイールの押し込み。どれも `closeTab` を通る）。8 つの上限で自動で閉じたタブ、プログラムが閉じるタブ（レビューの片付け、構成図の作り直しなど）は入れない。タブの列に無い文書（`showTransient` の「はじめに」、レビューの「見つかりません」など）は、`⌘W` で閉じても覚えない（覚えるのは `code.docs` にある物だけ。今は、そうした文書はどれも `messageDoc` で `noPath` なので、下の `closedPos` も断る。`code.docs` の確かめは守りとして残す）。
  - 追跡していないファイルの行が開く知らせ（「git ls-files に無いので読みません」。`untrackedTab`: 文書のプロジェクトの `untracked` にあるパス）と、見出しの文書（はじめに・フォルダの行の知らせなど。G の `noPath`）は、ページではない: `closedPos` も `currentPos` も nil を返し、閉じても覚えず、戻る・進むにも積まない（開き直しや戻るで、そのパスを `safeRead` で読まないように）。追跡していないファイルの文書は、チャットがそのファイルの行を付けるので `noPath` が false（G の `openUntracked`）。そのため `noPath` とは別に `untrackedTab` で見る。
  - 持つのはページと位置だけ（`ClosedTab`: `PagePos`（ページのプロジェクトの `projectId` を含む。文書の `projectId`、無ければ今のプロジェクト）、差分の種類と手順、変更の id）で、中身は持たない。開き直す時に作り直す。位置は、ファイルはカーソルの行（spec の表示では選んでいる項目の行）、差分は表示の行、構成図・部品の詳細・レビューは `currentPos` と同じ選び（構成図は選んでいる部品。開き直すと、図ができた後でその部品を選ぶ。V2-39 の `B-reopen-sel`）。
  - 開き直すのは、後ろから見て今開ける一番新しい物で、一覧から外すのはそれだけ（`closedOpens`）。今開けない物は一覧に残し、開けるようになった時（そのプロジェクトへ切り替えた後など）に開き直せる。今開ける物が 1 つも無ければ、警告音を鳴らし、一覧はそのまま。今開けない物: 今のプロジェクトでは、変更のファイル（`.change`）でその変更のレビューが無い物、構成図・部品の詳細でその画面がプロジェクトに無い物、レビューでその変更が一覧に無い物。ほかのプロジェクトでは、ファイルと git の差分以外の全部と、プロジェクトが無くなった物。
  - 開いた後に、開く前のページを 1 回記録する（`recordPage(before)`: そのページのプロジェクトの戻るに積む）。開けると決めた物だけを開くので、構成図・部品の詳細・レビューも、`openPage` の警告音の道へも、別のプロジェクトのページを断る道（G）へも行かない（閉じたタブの位置にプロジェクトが無いと、`openPage` が断る。V2-39 の `B-reopen`）。
  - ほかのプロジェクトのタブ（`CodeDoc.projectId`。G で、文書を作る時にそのプロジェクトの id が入る）は、プロジェクトを切り替えず、そのタブのプロジェクトのファイルから作り直し、そのプロジェクトのタブとして開く（G の otherProjectTab と同じ扱い。今のプロジェクトの同じパスの物は読まない）。作り直せるのはファイルと git の差分だけ。今のプロジェクトに同じパスのタブがある時は、それと置き換わる（タブはページの鍵 `pageKey` で 1 つ。G の `12-chat.md` のタブの決めのとおりで、直さない）。戻る・進むは別のプロジェクトのページを開かない（G の `openPage` の門。履歴はプロジェクトごと）が、⌘⇧T は閉じたタブを、そのプロジェクトのタブとして開き直す（I3 の決め）。
- **左の一覧の ↑↓（I3b）**: 左の一覧にフォーカスがある時（`window.firstResponder` が一覧）の cursor.up・cursor.down（classic は ↑↓ と `k` `j`、fps は `w` `s` と ↑↓ と `k` `j`。keys.json で付け替えたキーとボタンも）は、⇧W・⇧S と同じ送り（`FileRun`）になる（`listStep`）。押している間は開かず、離した時か 0.15 秒止まった時に、止まった行を 1 つのタブを使い回して開く。軽く叩いた時は止まりで開く。戻るには送り始めの 1 回だけ積む。ほかの操作（`e`・Return を含む）かクリックで、そのタブは普通のタブになる。↓ で始めた送りの途中に ⇧S を押した時（その逆も）は、同じ送りが続き、止まりで何をするかは最後に一覧を動かしたキーで決める（⇧W・⇧S なら画面を開く、↑↓ なら下の行ごとの動き）。
  - **⇧W・⇧S との違い**: ↑↓ は今どおり 1 行ずつ動き、ファイルでない行（フォルダ・画面・変更のレビュー・たたみ・跳び先・見出しなど）にも止まる（`Nav.step`: `move` と同じ動きで、`onSelect` を出さない）。端では、今どおり音を鳴らさずに止まり、何も変わらない（止まりの時計も待ち直さない）。⇧W・⇧S の端の警告音は今のまま。
  - **止まった行ごとの動き**（`listTarget`。今の「選んだだけの時」の動き。行の種類は全部名前で書き、種類を足すとコンパイルの時に決める）: ファイル・git の行・AI の変更の行は開く（`openFile`・git の差分・その差分）。追跡していないファイルの行は、その知らせを開く（`FileRun.Target.untracked`。フォルダ `dir/` の行も、今どおり知らせ）。画面の行は右の列のチェーンを替えるだけ（`FileRun.Target.chain`。開かず、`vStepOpens` にも戻るにも数えない。後でファイルを開いた時が、その送りの最初に開いた時。数は `vStepChains`）。通り過ぎた画面の行では替えず、押している間に止まりが来ても替えない。ほかの行（フォルダ・変更のレビュー・たたみ・跳び先・アプリ・見出し・セッション・エージェント・グループ・外・メッセージ）は何もしない。送りのタブは前に開いた物のまま、送りは続く。
  - 押していること（`holding`）と離し（`fileStepReleased`）は、送りを作るキーとして cursor.up・cursor.down も見る（`MainController.stepActions`）。cursor.up・cursor.down を付けたボタン（keys.json）の押しは、一覧の送りになる時だけ送りを続ける（`buttonSteps`）。
  - 送りを作るのは、一覧にフォーカスがある時に `perform` に来る cursor.up・cursor.down だけ。一覧の行のクリックは今どおりすぐ開き（クリックの選択の変化の `onSelect` も、行の動作の `onActivate` も今のまま。どちらもファイルを開く。戻るに積むのは I4h から 1 つ: 15.4 の I4h）、送りの途中なら、その前に窓がその送りを開かずに終える。そのほかの選択の変化（シナリオが直に呼ぶ VCHAIN・C25 の `navScreen` など）も送りにしない。右の列の一覧、一覧の窓、確認の窓、構成図・コードのページの cursor.*（一覧にフォーカスが無い時）は変えない（ほかの操作として送りを終える）。
  - 別のプロジェクトのタブが前にある時の ↑↓ は、送りにしない（`listStepping()` が偽）。今どおり、その場で一覧の行を開く（今のプロジェクトのページ。前のページは、そのページのプロジェクトの戻るに積む）。開いた後は今のプロジェクトのタブが前なので、次の ↑↓ から送りになる。そのため、送りは今のプロジェクトのタブの上でだけ始まる、のまま。
  - 送りの途中で一覧が作り直された時は、↑↓ も ⇧W・⇧S と同じく（上の「送りの途中で一覧が作り直された時」。`rejoinRun`）、止まった行を `runRow`（種類とパス）で探し直し、そこから続く。パスの無い行は探さず、開かずに送りを終え、その押しは一覧の選択から新しい送りとして動く。
  - **classic も変わる**: classic の ↑↓ と `k` `j` も同じ送りになり、選んだ時にすぐ開いていたファイルは、止まった時（0.15 秒）か離した時に開き、タブは 1 つを使い回す。今あるシナリオで一覧を ↑↓ で動かすのは fps の V2-38 の場面 3・4 だけで、classic の期待の行は変わらない（09 の V2-39 の段落）。
- **別のプロジェクトのタブが前にある時**（12 の 2.1、`KeyMap.onOtherProjectTab`・`foreign-actions.txt`）: ⇧A・⇧D と ⇧⌘T は行い、⇧W・⇧S は断る（`refuseForeign`。`J` `K` と同じ側）。一覧の ↑↓ は許し、送りにせずにその場で開く（上の I3b）。押し続けても、断るのは押しごとに 1 回で、繰り返しは音も帯も出さずに何もしない（I2i。15.5）。そのため送りは今のプロジェクトのタブの上でだけ始まり、送りの間に前にあるのは今のプロジェクトのタブ（ほかのタブへ移るのは、操作かマウスで、どちらも送りを終える）。`e`・Return の `navRowShown` は、別のプロジェクトのタブを「出ているページ」と見ない（同じパスでも、左の一覧の行は今のプロジェクトのページを開く。C25 の `c25keys` の 6i）。
- 警告音は `stepBeep()`（数を `vStepBeeps` に数える。VFILES が出す）。⌘⇧T の警告音（開ける物が無い時）も、ここを通る。
- `?` の一覧と README の表: 1 行で `⇧W ⇧S  ⇧A ⇧D  ⇧⌘T`（前・次のファイル / 左・右のタブ / 閉じたタブを開き直す）。キーの欄は付いているキーから作る（file.prev・file.next の最初のキー、tab.prev・tab.next の最初のキー、tab.reopen の最初のキーの 3 つのまとまり。キーの無いまとまりは「—」）。3 つとも無い時は行を出さない。fps では 15.2 の並びで J K の行の次、classic では次・前の画面の行（29）の次（classic の既定ではキーが無いので、行は出ない）。
- 試験: 09 の V2-39（VFILES。押している間に開かないこと・離した時に開くことは `H1`〜`H4`、file.next・file.prev を付けたボタンは `M1`・`M2`・`M4`、送りの途中の戻るのボタンは `K-moved`・`K-back`）、送りの途中のプロジェクトの切り替えは V2-40 の locked の `s1`・`s2`、切り替えをまたぐ押し続けは `s3`（↑↓ は一覧にフォーカスがある時の `s5`（I3b）と、コードのページにフォーカスがある時の `s6`（I3c））、左の一覧の ↑↓ の送り（I3b）は V2-39 の `L` の場面（classic の `L1`・`L2`・`L4`〜`L7` と追跡していないファイル、fps の `L1f`・`LM`・`L3`・`L7f` と別のプロジェクトのタブ・変更の一覧の作り直し（`L-C`）。I3c で、パスの無い行で作り直した後の ⇧S・⇧W（`L-CS`・`L-CW`）、↓ の後の ⇧S の止まりで画面を開くこと（`LS`）、チェーンだけの止まりの後に開いた物がその送りの最初に開いた物なこと（`LT`）を足した。I3e で、チェーンだけの止まりの後も同じ送りが続くこと（`LU`）と、2 つのエージェントが同じファイルを書いた変更の一覧での作り直しの後の探し直し（VFILES-agents の `LA`）を足した）、T18（K-table・K-fps-table・K-fps-grid・K-repeat・K-caps、一覧の行は K-fps-text・K-fps-probe・K-texts-fps-conflict・K-texts-fps-updown の help#05（I8 の行の後なので 05）と README の fps の表）。別のプロジェクトのタブで許す・断るは、12 の C25 の `c25review`（`foreign-actions.txt`）。

### 15.4 プロジェクトごとに覚える・アプリとプロジェクトを替える（I4）

I-fps-design の 3.2。`Sources/Places.swift`。

- **プロジェクトを替える（project.next・project.prev）**: fps は `⇧⌘D`・`⇧⌘A` と `}`・`{`、classic は `}`・`{`（どちらも I1 から）。並びは viz の並び（`projects`）で、端では回る。繰り返さない（`repeats` を付けない）。押すとすぐ、見出しの名前を替える（`pendingProject`）。ページの読み込み（`selectProject`）は、替えるキーを最後に押してから 0.3 秒後に（間にほかのキーを押しても延びない）、最後に選んだプロジェクトだけ（`VSettle`。続けて押した時に通り過ぎたプロジェクトは読み込まない）。プロジェクトの一覧の窓の `}`・`{` も同じ道を通る（窓を閉じてから押したことになる）。一覧の窓で選んだ時は、待っている切り替えを取り消して、すぐ替える。一覧の窓で今のプロジェクトを選び直した時は、入り直さない（最後のページを開き直さないので、カーソルは動かない。I4b）。
- **今のアプリ（`appNow()`）**: アプリは画面の一覧の行と同じ単位（jui.config.json のあるフォルダ。`Project.apps`）。次の順で決める。
  1. `app.next`・`app.prev` で選んで、読み込みを待っているアプリ（`pendingApp`）。
  2. 開いているページのアプリ（構成図・部品の詳細はそのアプリ、ファイルは `p.app(for:)`）。今のプロジェクトのタブの時だけ。
  3. 入った時のアプリ（`appHeld`）: アプリのフォルダで始めたプロジェクト（プロジェクトのフォルダがリポジトリの一番上ではなく、あるアプリのフォルダ）に入った時はそのアプリ。アプリを替えた時は替えた先。
  4. 右の列のチェーンのアプリ。
  5. フォルダ名の順の先頭。
- **見出し**: 「<project>/ ▾  <app>」。アプリの名前を出すのは、アプリが 2 つ以上のプロジェクトだけ（1 つなら替える先が無いので、名前だけ。I4b）。アプリの名前は画面の一覧と同じ。一番上のアプリの名前は、リポジトリの一番上のフォルダの名前（パスの最後の部分。かっこや「ルート」の語は付けない）。ほかのアプリの dir と同じ時は、そのアプリを「<一番上の名前>/<dir>」と出す（例: 「web」と「web/web」）。プロジェクトがリポジトリの一番上そのもの（realpath で比べる。シンボリックリンクで開いた時はリンクの名前）・上にリポジトリが無い・リポジトリがそのフォルダを追跡していない（`untrackedRoot`）時は、プロジェクトのフォルダの名前。名前は出すだけで、places.json・prefs・タブ・AI の変更のまとまりの鍵は今のまま `app.dir`。jsonui の印（`J`）はその後ろ。長い時は末尾を「…」で切る。プロジェクトの切り替えを待っている間は、そのプロジェクトの名前だけ（アプリは入ってから決まる）。
- **アプリを替える（app.next・app.prev）**: fps は `⇧⌘S`・`⇧⌘W`、classic は既定のキー無し。fps の `⌘W`（タブを閉じる）より修飾が多いので、`⇧⌘W` は先に合う。並びはフォルダ名の順（`appsInOrder`。画面の一覧の並びはその日の AI の作業で入れ替わるので使わない）で、端では回る。アプリが 1 つ以下・プロジェクトの読み込み前・プロジェクトの切り替えを待っている間は警告音。見出しはすぐ替え、読み込みはプロジェクトと同じく最後に押してから 0.3 秒後に最後のものだけ。替えた時は、そのアプリで最後に見ていたページ（タブにあればそのタブ）。無ければそのアプリの最初の画面を既定の見方で（`openScreen`）。覚えていたページのファイルが消えていた時は、警告音とそのアプリの最初の画面（その覚えは捨てる）。画面の一覧を出していれば、そのアプリの行を開いて選ぶ。アプリを替えて開いたページは、戻る（`[`）の積みに入る。
- **プロジェクトごとに覚えること**: 最後に見ていたページ（ファイル・構成図・部品の詳細・レビュー）とその位置（行、選んでいた部品・行・項目）、アプリごとの最後のページ（レビューはアプリに入れない）、戻る・進むの積み（2.5）。
  - 覚える時: ページを出すたび（`docChanged` の `placesShown`）に、出したページをプロジェクトの最後のページとそのアプリの最後のページにし、隠れたページをそのアプリの最後のページにする（位置は、隠れた時のカーソル・選択）。プロジェクトを離れる時と終わる時に、出ているページを今の位置で覚え直す。ファイルのページを覚えるのは、パスがプロジェクトのファイル（`git ls-files`。`p.table`）にある時だけ。追跡していないファイルの行のページ（「git ls-files に無いので読みません」）とほかの知らせのページは覚えない（I4b）。
  - タブはプロジェクトの id を持つ（`CodeDoc.projectId`。12 の 2.1 の形で、ページを作った時に入る。見出し・フォルダのタブと「はじめに」は持たないので、覚えない）。`openFile` と spec のページは、今のプロジェクトのタブだけを使い回す（ほかのプロジェクトの同じパスのタブは別のファイル）。タブの列は今までどおりページのキー（`pageKey`。プロジェクトを含まない）で 1 つなので、ほかのプロジェクトの同じパスのページを開くと、前のタブと同じ所で入れ替わる（構成図・部品の詳細は I4 の前からこの形）。タブの列は今のまま、プロジェクトをまたいで 1 組（C のタブの閉じ方と G の「別のプロジェクトのタブ」の注意が、タブが残ることを前提にしているので）。
  - 入る時（`afterProjectLoad` の `placesEnter`）: 最後のページを開く（タブにあればそのタブ。戻るの積みには入れない）。ファイル（構成図・部品の詳細は spec）が消えていた時と、ファイルのページのパスがプロジェクトのファイルに無い時（追跡していないファイル）は、警告音と「はじめに」（その覚えは捨てる）。レビューの変更がまだ一覧に無い時（起動したばかりで、変更の一覧を作る前）は「はじめに」。その後に変更の一覧が届いた時（`p.apply` の後の `placesChangesListed`）、そのプロジェクトがまだ今のプロジェクトで、「はじめに」が出たままで、覚えたページがレビューなら、もう一度開く（1 回だけ。その前にほかのページが出たら、待つのをやめる。I4b）。
  - 入るのは、読み込みの終わったプロジェクトが今のプロジェクトの時だけ（I4b）。読み込みの途中で別のプロジェクトを選んだ時、前のプロジェクトの読み込みが後から終わっても何もしない（選んだプロジェクトは、自分の読み込みの終わりか、読み込み済みならその場で入る）。`placesEnter` は、読み込み前のプロジェクト（`p.table` が無い）では何もしない。覚えが無い時は、出ているページがこのプロジェクトのものならそのまま、違えば「はじめに」。
  - spec のページで何も選んでいない時は、行を 0 にする（開き直した時に、開いた時と同じになる）。
- **places.json**（`<state-dir>/places.json`。`VPlacesStore`）:
  - 形: `{"format": "jui-codeview-places", "version": 1, "projects": {<プロジェクトの id>: {"page": <ページ>, "apps": {<アプリのフォルダ。一番上は "."> : <ページ>}}}}`。ページは `{"view": "file", "path": <リポジトリの中の相対パス>, "line": <行>}`、`{"view": "board", "path": <spec>, "sel": <部品の id>}`、`{"view": "part", "path": <spec>, "part": <部品の id>, "sel": <行のキー>}`、`{"view": "review", "change": <変更の id>, "sel": <項目>}`（`sel` は選んでいる時だけ）。ファイルの中身は書かない。プロジェクトの id は viz の id（viz が無い時はプロジェクトのフォルダの絶対パス。review.json と同じ。このため viz の無い起動では、places.json の鍵に絶対パスが入る。中身の相対パスとは別）。
  - 読む時: 起動して最初に要った時に 1 回。読めない・`format` が違う・`version` が 1 より新しいファイルは、読まずに、その起動の間は書かない（知らせは出さない。prefs.json と同じ。その起動の中で覚えたことは、その起動の間だけ使う）。読めたファイルの中で、形の違う項目（相対パスでない・`..` を含む・知らない `view`・アプリの覚えにレビュー・object でないプロジェクト）は、その項目だけ捨てる。
  - 書く時: プロジェクトを替えた時（`selectProject` で別のプロジェクトへ）と、終わる時（`appWillTerminate`。シナリオでは書かない）。前に書いてから変わった時だけ、一時ファイルに書いて置き換える（`writeStateFile`。prefs.json も同じ関数。フォルダは 0700。一時ファイル `<名前>.tmp.<pid>` は、その名前に残っている物（リンクを含む）を先に消してから `O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY`・0600 で新しく作り、`fchmod` で 0600 にして `fstat` で確かめ、全部書いて `fsync`、`rename`。どこかで失敗したら一時ファイルを消し、元のファイルはそのまま。I4b）。
  - シナリオでは、`--state-dir` がある時だけ読み書きする（prefs.json と同じ）。`tools/run-verify.py` の ui の起動と `tools/measure.py` は、prefs.json と同じく、起動の前に places.json を消す（プロジェクトを替えたシナリオの後の起動で、最後のページが開かないように）。
- **続けて押した時（`VSettle`）**: 押すたびに待ちを 0.3 秒に戻し、最後に押した仕事だけを残す。待っている間にプロジェクトを一覧の窓で選んだ時は、その仕事を捨てる。シナリオでは時計を差し替える（`fakeNow`。タイマーを使わず、`advance(_:)` で進めた時に期限の来た仕事を行う）。
- **待っている切り替えを取り消す時（`cancelSwitch`。I4b）**: 待ちを捨て、`pendingProject`・`pendingApp` を消して、見出しを今のプロジェクトとアプリに戻す。
  - 押した時と違うページが出た時（`docChanged`。押した時に出ていたページ `switchFromDoc` と比べる。切り替えそのものが開くページは、待ちが終わってから開くので取り消さない。使う人が開いたのでないページ（`navQuiet`。一つ前に替えたプロジェクトの読み込みが終わって出た最後のページ、作り終わったレビューなど）も取り消さない。`]p ]p` の 2 つ目の `p` の後に、1 つ目のプロジェクトのページが出る時がある）。
  - 窓（`present`。プロジェクトの一覧・ファイルを開く・キーの一覧など）か、送信・マージの確認の窓（`presentConfirm`）が出た時。
  - ウィンドウを閉じる時（`windowWillClose`）。
  - そのうえ、待ちが終わった時に窓・確認の窓・その準備（`actions.busy`）のどれかがあれば、何もしない（見出しを戻すだけ）。
- **チェーンの覚えのキーにプロジェクトを入れる**のは宿題 6（I-fps-design 12 節。2.8 の `chainCache`）。I4 では触らない（プロジェクトを替えた時に `chain` と binding の手がかりを外すのは宿題 6 の形のまま）。
- 戻る・進むのプロジェクトの分け方と `CodeDoc.projectId` は G の形（2.5、12 の 2.1: `PagePos` のプロジェクト、`recordPage`・`pushBack`）。I4 の側には持たない。
- I4h（戻る・進むの 2 つの直し）: (1) 左の一覧のファイルの行のクリックは、一覧の選択の変化（`onSelect`）と行の動作（`onActivate`）で 2 回 `openFile` を通るが、戻るに積むのは 1 回。行の動作の時に、今のプロジェクトのそのファイルのページ（差分でない）がもう出ていれば積まない（`filePageShown`。`navSelected`）。画面の行とレビューの行も同じ守りで、そのページ（画面の spec のファイルか構成図、その変更のレビューのページ）が出ている行のクリック・ダブルクリックは積まない（`screenPageShown`・`reviewPageShown`。later-a A4）。画面の行で「出ている」と見るのは、`openMaybeScreen` がこれから出すページと同じ時だけ（画面の見方が構成図なら構成図、ほかは spec のファイル。T で出した spec のファイルから行で構成図へ移ると、ファイルのページは戻るに積む。later-a-b）。AI の変更の行・git の行は、その差分（今のプロジェクトの、同じ種類の差分）がもう出ていれば作り直さない（前はクリックで 2 回、ダブルクリックで 3 回作っていた。`diffPageShown`。later-a A5）。まとめを組み立てられず時系列に切り替えた文書（`netFallback`。worktree・コピーでの編集、大きいファイル、前の形を組み立てられない時）も、AI の変更の行の「出ている」ページに入れる。使う人が自分で切り替えた時系列は入れない（行を押せばまとめに戻す。later-a-b）。(2) 戻る・進むでファイルの項目を開く時は、積んだ時のページの形（ファイルのページ）をそのまま出す（`openPage` の `.file` は `openFile`。2.5）。前は spec のファイルの項目で、画面の見方に覚えた構成図（`screenView`）が出ていた。
- 試験: 09 の V2-40（`VPLACES`）と、T18 の K-table・K-fps-table・K-fps-grid・K-fps-text・K-fps-probe・K-texts-fps-conflict・K-texts-fps-updown（アプリの 2 行と、一覧のアプリの行）。classic の K-text・K-probe・K-grid・K-match・K-texts-*（fps のもの以外）は変わらない。

### 15.5 押す・離す・マウスのボタン・⌥ だけ・fps の繰り返し（I2）

I-fps-design の 3.5・3.6。I2a は表・キーの書き方・問題・受け口の純粋な部分（`KeyInput`）と試験、I2b は窓の受け口とつなぐ部分。

- **押している間の操作**（`KeyDef.hold`）: chat.talk（I7）・session.board（I6）・board.freeLook（I11）・chat.wheel（I12）の 4 つ。I11・I12 の前は、どれも予約の行（`reserved`）で、`perform` では何もしない。予定のキー（`KeyDef.plannedKeys(_:)`。一覧）は fps だけ: chat.talk は `t`・`T`・`mouse4`、session.board は `tab`。classic は無し（K-table の `planned=''`）。scope は global。表の行は `KEYTABLE <id> scope=global keys='' hold reserved planned='…'`、本物の行は `keys='…' hold`。
  - board.freeLook は I11 で本物になった: scope は board（構成図で、フォーカスが図にある時だけ探す）、既定は classic が無し、fps が `opt`（K-table は `KEYTABLE board.freeLook scope=board keys='' hold`、K-fps-table は `keys='opt' hold`）。窓の受け口は `HOLD down`（組のキーに付けた時は `LONG`。I11b）で始め、`HOLD up`・`HOLD cancel` で終える（章 11 の 5n）。
  - chat.talk は I7 で本物の行になった（fps の既定 `t`・`T`・`mouse4`、classic は無し。scope は global。`HOLD down`（組のキーに付けた時は `LONG`）で聞き取りを始め、`HOLD up` で送り、`HOLD cancel` で送らずに終える。15.10）。
  - chat.wheel は I12 で本物の行になった（fps の既定 `V`、classic は無し。scope は global。`HOLD down` で札を出し、`HOLD up` で選んだ札を送り、`HOLD cancel` で送らずに閉じる。押している間のほかの押しは、受け口に渡す前に札を閉じ、Esc は渡さない。マウスの押し（クリックとほかのボタン）は、その押しで開いた欄を残し、描いた札の上ならその押しと離しを食べる（ボタン 3 で札の下の場所を足さない。I12k）（`KeyMap.freshPress(_:)`・`KeyMap.givesUp(_:)`（15.12）。章 12 の 14））。
  - session.board は I6 で本物の行になった（fps の既定 `tab`、classic は無し。scope は global。focus.next の `tab` と組で、`LONG`（0.25 秒）か `HOLD down` で一覧を開き、`HOLD up`・`HOLD cancel` で閉じる。15.8）。
- 押している間の操作と押した時の操作は、同じキーを持ってよい（組）。表の自己確認・keys.json の重なり・予定のキーの確かめは、押している間の操作どうしと、ほかの操作どうしで別に見る（3.5.2・3.5.6）。
- **押した時の決まり**（`KeyMap.press(_:_:)`。純粋）: 押した時の操作（tap）は今までの探し方（3.5.4）。押している間の操作（hold）はページ（`page.*`）でだけ、同じ探す道の scope の順に lead の決まりで探す。両方に合った時、2 つのキーの正規形が同じなら組（短く押せば tap、0.25 秒押し続ければ hold）。違えば修飾の多い方だけ（同じ数なら tap）。例: fps で予定を本物にした表では、`tab` は focus.next と session.board の組、`⇧Tab` は focus.prev だけ。予約の行は合わせの対象にしないので、session.board が予約の間（I6 の前）は、Tab は押した時に focus.next だった（渡し書きの 1.3）。I6 で session.board が本物になってから、fps の短い Tab の欄の移動は、押した時でなく離した時（か、ほかのキーで待ちが終わった時）になる。0.25 秒押し続けるとセッションの一覧が開く（15.8）。classic は session.board のキーが無いので、Tab は今どおり押した時に focus.next。
- **⌥ だけ**（`KeyMap.modifiersHold(_:_:)`）: 押している修飾がちょうど ⌥ で、その形（`opt`）を持つ押している間の操作。ページでだけ。0.2 秒押し続けたら始まる。それまでにほかのキー・ボタン・修飾が来たら取り消し（otherKey）で、来たキーはそのキーとして効く（`⌥E` は editor.open）。0.2 秒より前に離せば何もしない。
  - ポインタの動きで始める形（I11）: `KeyInput.pointerMoved(at:_:only:busy:)`。文脈がページで busy でない時、待っている ⌥ だけの押しのうち、操作が `only` の物（押した時刻が t 以前）をその場で始める（`HOLD down`）。それ以外は何も変えない（ほかの操作の ⌥ だけの待ち（時間で決まる。I11b）・組の待ち・繰り返し・始まった物はそのまま）。窓の側は、構成図の `SpecCanvas.mouseMoved`（ボタンを押している間は `otherMouseDragged`。窓の受け口が回す。I11c）から `freeLookPointerMoved()` → `inputPointerMoved()` で、`only: .boardFreeLook` で呼ぶ（board.freeLook の待ちがあり、押した時の点から 4 pt 以上動いた時だけ。押した時の点が無い時は、待ちの間の最初の動きの点から。I11c。章 11 の 5n.1）。動きで決まった物は `lastOuts` と `lastCtxs` に入る（I11c）。
- **マウスのボタン**: `mouse3`〜`mouse8`（3.5.3）。番号は `KeyMap.button(_ e:)`（`buttonNumber`＋1。C のタブの列の判定も、この関数で `== 3`。依頼 H で入った）。fps の既定は history.back の `mouse5` と chat.addPlace の `mouse3`（I9b。押した時のポインタの下の場所を足す。12 の 12.7）、chat.talk の `mouse4`（I7。チャットの入力欄でも効く。15.10）。classic は無し。窓（dialog・overlay）と canvas の操作に書けば `bad-chord`。窓が出ている間のボタンは何もしない（受け口が受け取る）。
- **fps の繰り返しの速さ**（`KeyTiming`、`keymap.timing`）: keys.json の `"repeat": {"delay": 0.2, "rate": 20, "fastRate": 40, "fastAfter": 1.0}`。どれも省ける。範囲は delay 0.05〜2 秒、rate 1〜100、fastRate 1〜200（回/秒）、fastAfter 0〜10 秒（両端を含む）。数でない値（文字・true・false）と範囲の外は、項目ごとに `bad-repeat` で既定のまま（文は 3.5.6 の表。秒の項目は「0.05〜2 秒の数で書いてください」、回数の項目は「1 秒あたりの回数（1〜100）で書いてください」。I2b でそろえた）。知らない項目は名前の順に 1 つずつ `bad-repeat`。object でない repeat は `bad-repeat` を 1 つ。classic では何も使わず、`repeat-classic` を 1 つ（OS の繰り返しのまま）。読めた keys.json（`read=ok`）の時だけ見る。問題は preset の問題の後、bindings の問題の前（3.5.6）。
- **受け口の純粋な部分**（`KeyInput`。`Keys.swift`）: 窓の 1 つの受け口が、キーの押し・離し、ボタン 3〜8 の押し・離し、修飾の変化、窓を離れたことを、文脈と時刻と一緒に渡す。時刻は呼ぶ側のもの（起動からの時間か、シナリオの時計）で、待たない。
  - `handle(e, ctx, busy:, at:) -> KeyStep`（決めたことの並び `outs` と、受け口が事象を受け取ったか `taken`。離しでは、離したキーかボタンの最後の新しい押しが押した時の操作（tap）なら、その操作と、その押しの繰り返しが 1 回でも出たか（fps の自分の繰り返しの `REPEAT` か、効いた OS の繰り返し）を `released`（`KeyInput.Tap`）で返す。押した時の操作の押しは、キーかボタンごとに離しまで覚える（`taps`。ほかのキーの新しい押しでは消えない。窓を離れた時は全部忘れる）。543af7b の取り込みの後に I3 の「離した時に開く」のために足し、I2i でキーかボタンごとにした。`holding(_:)` は、その操作の押しがまだ押されているか（キーはセッションのキーの状態、ボタンは離しがまだ来ていない）。`forget(_:)` は、その操作の押しを忘れる（プロジェクトが替わった時の ⇧W・⇧S、I3b からは ↑↓ も。fps の繰り返しを止め、離すまで、その押しの OS の繰り返しは受け取って何もせず、離しも何も返さない。I2j）。組の押し（押した時の操作と押している間の操作を 1 つのキーかボタンに付けた物。`Held` に tap を持つ）も、その tap の操作の押しとして `holding`・`forget`・`released` に入る（I11b。I2i・I2j の決めがそのまま効くように）: 押している間は、待っている間も `LONG` の後も、その tap の操作を押している（`holding`）。離しは、短い押し（離しで `TAP`）でも `LONG` の後でも、`released` にその tap の操作を返す（繰り返しは無いので `repeated` は false）。`LONG` の後の離しは、押している間に止まりが来ていれば、すぐ開く。短い押しの離しは、1 つ進む叩き（`TAP`）になり、その止まりで開く（叩いた分だけ進む。軽く叩いた時と同じ。I11e）。`forget` では、まだ待っている組は押しを丸ごと落とす（離しは何も返さず、`LONG` も始まらない。前のプロジェクトで始まった押しは、切り替えた先では何も起こさない）。もう `LONG` で始まった組は、押している間の操作のまま続き、離しは `HOLD up` だけで `released` は返さない（`Held.tapForgotten`）。組の待ちがほかの押しで短い押し（`TAP`）として終わった後も、まだ下りている押しは `taps` に移り、押した時の操作の押しとして扱う。`holdsButton` は、受け口がマウスのボタンの押しを離しまで持っているか（押している間の操作・組、押した時の操作（`taps`）、忘れた押し（`dropped`）。I11b。窓の受け口のドラッグの回し先に使う）。受け口が取ったボタンの押しは、離しが来るまで必ずどこかに覚える: busy の時の押し、窓（ダイアログ・オーバーレイ）が出ている時の押し、`advance` がページの外か busy で捨てた組の待ちも、`dropped` に入れる（離しで消える。`forget` で落とす組と同じ扱い。I11e）。ボタンだけ。キーは OS の繰り返しの動きを変えないため入れない。OS の繰り返しが効いた事象では `repeated`（I2i）、`away(reason)`、`advance(to:, ctx, rep:, busy:)`（待ちは ctx、繰り返しは rep（無ければ ctx）で見る。I2c）、`pointerMoved(at:_:only:busy:)`（I11）、`deadline`（次に `advance` することがある時刻。無ければ nil）。
  - 決めたこと（`KeyOut`）の行: `TAP <id>`・`HOLD down <id>`・`HOLD up <id>`・`HOLD cancel <id> reason=<resign|deactivate|sleep|menu|otherKey>`・`LONG <id>`（組のキーを 0.25 秒押し続けた。離せば `HOLD up`）・`REPEAT <id> n=<回数> at=<押してからの秒>`・`BUSY`（送信やマージの準備中に押した。警告音）。純粋な部分は予約の id でも行を出す。
  - 押している間の操作は、押した時に始まり（`HOLD down`）、同じキーかボタンの離しで終わる（`HOLD up`）。離しはキーの場所（keyCode）で合わせる（`t` を押したまま ⇧ を足すと `T` で離れるが、同じキー）。ほかのキーを押しても続く。始まったキーの OS の繰り返しは受け取って何もしない。窓が出ている間に押しても始まらないが、始まった後に窓が出ても、離しで終わる。
  - 組を待っている間（0.25 秒まで）にほかのキーかボタンを押したら、先に短い方（tap）を出す。待っている間の OS の繰り返しは受け取る。
    - I6b: 押されたキーは、短い方を行った後の文脈で引く（Tab なら focus.next で移った先の欄。組が無かった I6 の前に、Tab の押しですぐ欄が移っていた時と同じ）。`handle` は短い方の `TAP` だけを返し（`KeyStep.again`）、受け口はそれを行ってから、同じ事象を `inputContext()` の新しい文脈でもう一度 `handle` に渡す。シナリオの行は、2 つを続けて 1 つの事象の行に出す（`TAP focus.next` の次に押されたキーの操作）。送信やマージの準備中も同じ順（短い方、次に `BUSY`）。
  - 窓やアプリを離れた・Mac が眠る・メニューが開いた（離しが届かないことがある。メニューは開いている間の離しを取り、窓はキーのままなので、I2c で足した）: 始まった操作は離した時と同じに終える（`HOLD up`）が、離した時に送る 2 つ（chat.talk・chat.wheel）は取り消す（`HOLD cancel … reason=<理由>`）。待っている ⌥ は取り消し、待っている組は黙って捨てる。繰り返しは止まる。
  - 押している間に ⌘ を押すと、キーの離しが届かない（AppKit は ⌘ を押している間の keyUp を窓に渡さない）ので、その時点で取り消す（送る操作は送らない）。キーから始まった押している間の操作は、送る 2 つは `HOLD cancel … reason=otherKey`、ほかは `HOLD up`。待っている組は黙って捨て、繰り返しは止まる。ボタンと ⌥ から始まった物は、離しが届くのでそのまま（I2b）。
  - 送信やマージの準備中（`busy`。窓が出ていない時）: 押しは `BUSY`（受け取る）。その前に、繰り返しを止め、待ちを終える（ほかのキーを押した時と同じ: 組は短い方の `TAP`、⌥ は `HOLD cancel … reason=otherKey`。OS の繰り返しの押しでは終えない）。離しはそのまま見る。⌥ だけは始めない（I2b）。
  - 待ちが時間になった時（`advance`）に、文脈がページでないか busy なら、始めずに黙って捨てる（一覧や確認の窓が出た後、準備中に始めない）。busy の間は繰り返しも止まる（I2b）。`advance` は、待ちの文脈と繰り返しの文脈を別に受け取る（`advance(to:, ctx, rep:, busy:)`。canvas が繰り返している間も、⌥ の待ちはページの文脈で見る。I2c）。
  - 繰り返しの回ごとに、そのキーがまだ押されているかを見て、押されていなければその回は何もせず止める（`KeyInput.keyState`。`Keys.swift` の外からは読めない（fileprivate）。本物は `CGEventSource.keyState(.combinedSessionState, key:)`。シナリオは `Scenario.run()` の始めに `KeyFake.takeKeyState()` を呼び、`KeyFake` の押し下げの集まり `KeyFake.down` に替える。本物のキーの状態を読まない。I2c・I2d）。
  - 割り当てが 1 つも無いボタン（その配置の、どの文脈の操作のキーにも無い `mouseN`）は、受け口が見ない（取らない・警告音を鳴らさない・繰り返しや待ちも止めない。classic の既定はボタンが無いので、ボタンは I2 の前と同じに下へ渡る。予約の操作の予定のキーは数えない。fps の既定の mouse4 は、I7 から chat.talk のボタン（それまでは下へ渡っていた）。I2c）。
  - fps の繰り返し（動く操作。`KeyDef.repeats`）: 押した時に 1 回（`TAP`）、押してから delay 秒で 1 回目の `REPEAT`、その後は 1/rate 秒ごと、押してから fastAfter 秒の回からは 1/fastRate 秒ごと。タイマーが 1 回来るたびに 1 回だけ（遅れても追いつかない）。離し・ほかのキー（ボタンも）・窓を離れた・文脈が押した時と違う、で止まる。文脈は、確認ダイアログ・一覧・canvas と、ページのフォーカス（nav・code・rail）で比べ、ページの種類（file・board など）は比べない（`KeyContext.sameRoom`。I2b）。ページの種類を比べないのは、一覧で押し続けると、動いた先のファイルが開いてページの種類が変わるため。フォーカスが動けば（item.open で code へ移るなど）止まる。⌘ を含むキーは、fps でも OS の繰り返しに任せる（⌘ を押している間は離しが届かず、自分で刻むと止められないため。find.next の cmd+g、board.zoomIn の cmd+= など。速さは OS の設定のまま）。⌘ を押した後に押し始めたキーは、⌘ を足した時の取り消しとは別に、この決まりで止まる（I2b）。チャットの入力欄（chat の文脈）でも、fps は自分で刻まず OS の繰り返しに任せる（改行・取り消し・やり直しを、ふつうの文字の欄と同じ速さにする。依頼 G の 6k の決め。I2e。どこで OS に任せるかは `KeyInput.osRepeats` の 1 か所: classic、⌘ を含む、chat の文脈）。fps では、その文脈で操作があるキーの OS の繰り返しは受け取って何もしない（⌘ を含むキーの動く操作と、チャットの入力欄の繰り返す操作（chat.newline・chat.edit.undo・chat.edit.redo）は、OS の繰り返しで 1 回ずつ効く）。操作の無いキーの繰り返しは、前と同じく下へ渡す（入力欄・テキスト）。classic では今どおり、動く操作だけ OS の繰り返しで効き、ほかは受け取って何もしない（`KeyResolve.dropped` と同じ）。
- シナリオの事象（`KeyFake`。`Keys.swift`）: キーの押し・離し、修飾の変化、ボタンの押し・離しの `NSEvent` を作るだけで、送らない（ボタンは `CGEvent` を作ってボタンの番号を入れ、`NSEvent(cgEvent:)` にする）。シナリオはキーを読まない（3.5.8）。作ったキーの押し・離しで、押されているキーの集まり（`KeyFake.down`）を覚える（繰り返しでない押しで足し、離しで消す。離しを作らずに上げるのは `KeyFake.lift`。I2c）。
- **窓の受け口**（I2b。`MainWindow.sendEvent`）: キーの押し・離しと、マウスのボタンの押し・離しは、まず `MainController.handleInput(_:)` に渡す。受け取った（`true`）ら、そこで終わる。修飾の変化（flagsChanged）は受け口に見せてから、そのまま下にも渡す（構成図の ⌘ の形もこれを読む）。ホイールの押し込み（`mouse3`）がタブの列の上なら、受け口に見せずにタブの列へ渡す（タブを閉じる。11 の 5j）。窓の中のマウスの押し（左・右・ほかのボタン）は、受け口より前に ⇧W・⇧S の送りと、左の一覧の ↑↓ の送り（I3b）を終える（I3 の `fileStepInterrupt(keep: false)`。15.3）。受け口が取るボタンの押し（fps のボタン 5 の戻るなど）でも、送りを開かずに終えてから、その操作をする（通りかかったファイルは開かない）。file.next・file.prev が付いたボタンの押しと、一覧の送りになる時（`listStepping()`）の cursor.up・cursor.down が付いたボタンの押しだけは終えない（`MainController.buttonSteps`。受け口と同じ読み方の `KeyInput.buttonTap` で、押した時の操作を先に見る。I2j、I3b）。受け口がマウスのボタンの押しを持っている間（`KeyInput.holdsButton`: 押している間の操作や組の押しのほか、file.next などの押した時の操作のボタンを押したまま（`taps`）と、プロジェクトの切り替えで忘れた押しや、busy の時・窓が出ている時に何もせずに取った押し（`dropped`）も。I11b、I11e）の `otherMouseDragged` は、構成図のページで、点が canvas の見えている範囲（`visibleRect`）の中にある時だけ、構成図の canvas の `otherMouseDragged` に回す（`MainController.dragsToBoard`。範囲は I11d。押しは AppKit に渡らないので、ドラッグがどの view にも届かないため。I11c、11 の 5n.1）。ただし chat.wheel の札が出ている間の `otherMouseDragged` は札の選び（`chatWheelMoved(to:)`）へ行き、構成図へは渡さない（chat.wheel をボタンに付けた時、そのボタンを押したままの動きで札を選ぶ。12 の 14.5。I12i）。I2c から:
  - 入力欄で変換中の文字がある間（first responder が `NSTextView` で `hasMarkedText()` が true。`composing(_:)`。I2e から、チャットの入力欄の `handleInput` の行とシナリオも同じ関数を呼び、`hasMarkedText` を書くのはこの 1 か所）は、キーの押しだけを受け口に通さず、そのまま渡す（↑↓・Return・Esc・fps の ctrl+w・ctrl+s が変換に届く）。離しはいつも受け口へ（受け口は自分が持っている押しの離しだけを取り、ほかは下へ渡すので、変換も離しを受け取る。変換の前に `t` で始まった押している間の操作も、離しで終わる。I2d）。修飾の変化は今のまま。マウスのボタンの押しも、変換中は受け口に通さずにそのまま渡す（何もしない、警告音も無い。入力欄のボタンの `chat.addPlace` が変換中の文の中に足さないため。I9c。`buttonSteps` も同じ決まりで、⇧W ⇧S の送りを続けない）。ただし chat.talk に付いたボタンだけは、窓（一覧・確認）が出ていない時、変換中でも窓の口で取り、受け口にも下にも渡さず、警告音と帯の「変換中の文を確定してから話してください。」を 2 秒出し、その押しの離しも取る（ボタンが chat.talk に付いているかは `KeyMap.talks(_:)` に聞く。I7、15.10）。窓が出ている時は I9c のまま（音も文も出さない）。生のキーは読まない。
  - ボタンの押しは、CodeView が前にある時（`window.isKeyWindow && NSApp.isActive`。`MainController.inFront()`。シナリオは `front` で決める）だけ受け口に通し、ほかはそのまま渡す（I 3.5）。離しはいつも通す（始まった押しを終えるため）。
  - ボタンの離しは、先に受け口に見せ、取られなければタブの列に渡す（列の外で押して列の上で離しても、押している間の操作が終わる。列の `wheelUp` は自分の押しでない離しを見ない）。
- **つなぐ部分**（`handleInput`・`inputTick`・`inputAway`）:
  - 文脈は、確認ダイアログが出ていれば `dialog(executing:)`、無ければ `keyContext()`。busy は、確認ダイアログも一覧も出ていない時の送信・マージの準備中（今までの警告音の条件）。
  - `TAP` と `REPEAT` は操作をする（`act`。この順）: canvas なら `SpecCanvas.page`、確認ダイアログが出ていれば `VConfirm.perform`、一覧なら `performOverlay`、チャットの欄（文脈 `.chat`）なら `performChat`、別のプロジェクトのタブ（`otherProjectTab`）で許す操作の一覧に無い操作（`KeyMap.allowedOnOtherProjectTab`）なら `refuseForeign()`、ほかは `perform`（12 の 2.1・5.2）。`BUSY` は警告音。別のプロジェクトのタブで断るのは押しごとに 1 回（新しい押しの `TAP` だけ）。`REPEAT` と、OS の繰り返しの `TAP`（`KeyStep.repeated`）は、断る時に音も帯も出さずに何もしない（I2i。押している間の操作の断りを押しごとにした I2g と同じ考え）。
  - 離しの `released` は `fileStepReleased()` へ（15.3: 送りを作る操作（`MainController.stepActions`: file.next・file.prev と、I3b からは cursor.up・cursor.down）の押しで、押し続けた（繰り返しが出た）か、押している間に止まりが来ていれば、送りが止まった行をすぐ開く。ほかの送りのキーをまだ押していれば開かない。送りが無いか、もう開いていれば何もしない。軽く叩いた押しの離しでは開かず、0.15 秒止まった時に開く）。
  - 押している間の操作の行（`HOLD …`・`LONG`）: 別のプロジェクトのタブでは、始まり（`HOLD down`・`LONG`）を `TAP` と同じ判定に通す。断った押しは `refuseForeign()` を 1 回だけ出し、その押しの終わり（`HOLD up`・`HOLD cancel`）は何もしない（`refusedHolds`。I2f）。断ったかどうかは、操作ごとでなく押しの源（キー・ボタン・修飾。`KeyInput.Source`）ごとに覚え、終わりで忘れる（I2g。同じ操作を 2 つの源で押さえられるため: A で通ったボタン 4 の chat.talk と、B で断った t の chat.talk）。そのため `HOLD …`・`LONG` の行は源を持つ（行の文には出さない）。通った行は `performHold` に渡す（予約の操作は何もしない。数だけ数え、シナリオの `CHAT hold … passed=` で読む。I7・I6 が、ここに自分の操作を足す。I11 の `board.freeLook` はここで始まり・終わる。I12 の `chat.wheel` は、ここで札を出し・送り・閉じる。自分では断らず、この判定に任せる。章 12 の 14）。`board.freeLook` は別のプロジェクトのタブでも許す側（I11。2.6）。
  - 戻り値: 受け口が受け取った（`taken`）か、確認ダイアログが出ている間の押しなら `true`。押した時の操作（`KeyStep.own`）があればその結果（`perform`・`performOverlay`・`performChat` の戻り値。`refuseForeign()` で断った時は `true`）。何も決まらなかった押しは今までどおり（入力欄の無い一覧なら受け取り、ほかは下へ渡す）。ただしチャットの欄では、入力欄なら入力欄へ渡し（`false`）、読むだけの箱なら食べる（`true`。3.2 の文脈の表の下の行と同じ。12 の 5.2 の 4-4・4-5）。
  - 時計は起動からの時間（`ProcessInfo.systemUptime`。`inputClock`。シナリオは自分の時計に差し替える）。事象のたびに、受け口の `deadline` があれば 1 つのタイマーをその時刻に掛け直す（無ければ外す）。タイマーが来たら `advance` してまた掛ける。canvas の繰り返しの文脈は、canvas が前にある間は `canvas`（待ちの文脈は `inputContext()` のまま）。busy は canvas の繰り返しでも同じ条件（確認ダイアログも一覧も無い時の準備中。I2c）。
  - 離しが届かない時: 窓がキーでなくなった（`windowDidResignKey`）→ `resign`、アプリが前でなくなった（`NSApplication.didResignActiveNotification`）→ `deactivate`、Mac が眠る（`NSWorkspace.willSleepNotification`）→ `sleep`、メニューが開いた（`NSMenu.didBeginTrackingNotification`。コードの上の右クリック・⌃クリックのメニュー、メニューバー）→ `menu`（I2c）。
- **canvas**: 構成図（`SpecCanvas`）の keyDown（窓が下に渡したキー）は、文脈 `canvas` で同じ受け口に入る（fps では PageUp・PageDown の繰り返しも受け口が刻む）。窓のコントローラーの無い所では、今までどおり表だけで決める。
- **最後に受けた入力の 1 行**（I2 の 9。文は `VText.lastInput`）: `?` の一覧の行の下に、空行を 1 つはさんで「最後に受けた入力: <キーかボタン> → <操作の id か「なし」>」。まだ何も無ければ「最後に受けた入力: まだありません」。
  - 覚えるのは、ページで（一覧が出ている間はその下のページで）押したキーかボタン（3〜8）と、ページならどの操作になるか（`KeyInput.noted`。押している間の操作は本物の時だけ）。確認ダイアログとほかの一覧の中の押しは覚えない。書き方は一覧の書き方（`Chord.label`）で、文字の ⇧ は書かない（`?` は `?`）。I2c から: 文字の無いキーは名前で書く（F1〜F12・⌦・英数・かな。`KeyInput.unnamed`）。どれでもなく、文字が書けない（空・制御文字・AppKit が機能キーに使う U+F700〜U+F8FF）キーは「キー番号 <n>」（Help は「キー番号 114」）。canvas が PageUp・PageDown をした時は、操作を canvas の操作に替える（`canvas.pageDown` など）。
  - 一覧を開いた押しは数えない（開く前の入力を出す）。一覧が出ている間の押しで、その場で書き換える。一覧の窓はボタンでは何もしない。
  - T18 の texts は、一覧の行をこの 1 行の前までで読む（classic の K-text は変わらない）。
- **タブの列**: ボタンの番号を `KeyMap.button(_:)` で読み、ホイールの押し込みを `== 3` で見る（依頼 H で入った。I2 は H の関数を使い、自分では持たない）。ソースの決まりの `.buttonNumber`・`pressedMouseButtons` も H で入った（3.5.8）。
- 試験: T18 の 20〜22（K-hold・K-mouse・K-repeat-fps）と、09 の V2-38（`VHOLD`。純粋な部分の `VHOLD-pure` と、窓の受け口とつなぐ部分の `VHOLD-window`）。別のプロジェクトのタブの押している間の操作は、12 の C25 の `c25hold`（I2f。別のプロジェクトのタブは run-chat の C25 が作るため）と `c25look`（I11。許す側の `board.freeLook` がボタン 4・7 で始まり、断りが増えない）。I3 の ⇧S の押し続け（fps の繰り返し）と、離した時に開くことは、09 の V2-39（VFILES の `T-held*`・`X-held-end`・`X-end-open`）。軽く叩いた押しの離しでは開かないことは、V2-39 の `T-tap*`（I2i）。押している間は開かないこと（既定の速さで 1 秒、keys.json で繰り返しを遅くした時、間に t の押し続けを挟んだ時）と ⇧W の離しは、V2-39 の `H1`〜`H4`（I2i）。file.next・file.prev を付けたボタンが送りを続けることは V2-39 の `M1`・`M2`・`M4`（file.prev は I2k）、送りの途中の戻るのボタンは `K-moved`・`K-back`、切り替えをまたいで押し続けた ⇧S を忘れることは V2-40 の locked の `s3`（I2j）、一覧で押し続けた `s`（cursor.down）を忘れることは `s5`（I3b）、コードのページにフォーカスを置いて押し続けた `s` を忘れることは `s6`（I3c）。左の一覧の ↑↓ の押し続け（I3b）は V2-39 の `L2`（classic の OS の繰り返し）・`L4-held`。V2-38 の窓の場面 3・4 は一覧で `s` を押すので（I3b から一覧の送り）、止まりの時計（`StepClock`）を手で進める（場面の時刻と一緒に 0.01 秒ずつ。行は変わらない）。組の押し（I11b）: ボタン 6 に file.next と board.freeLook の組を付け、叩いた後にもう一度押し続けた間は開かず、離すと開くことは V2-42 の 22、組の待ちがほかの押しで終わった後の押しは 22b、切り替えの 0.3 秒の間に押した組を忘れることは V2-40 の locked の `s4`。file.next を付けたボタン（tap）を押したまま ⌥ を押した時のドラッグが構成図へ届くことは V2-42 の 21。組の短い押しの離しが 1 つ進む叩きになり、その止まりで開くことは V2-42 の 22c、? のヘルプを出したまま押したボタンを離しまで覚え、閉じてから ⌥ のドラッグが構成図へ届くことは 23（I11e）。別のプロジェクトのタブで押し続けた時の断りが押しごとに 1 回なことは、C25 の `c25hold` の `b-S-*`（fps の繰り返し）と `b-J-*`（classic の OS の繰り返し）（I2i）。K-table・K-fps-table は、4 つの行と history.back の `mouse5`、`KEYCHECK hold-cmd ok`・`KEYCHECK forms ok` が増えた（I2b で `KEYCHECK pairs` の行も。K-repeat-fps は I2b で bad-repeat・repeat-classic の文をそろえた）。classic の文の期待（K-text・K-probe・K-texts-*）とシナリオの期待は変わらない。押し続けている間の CPU は試験では測らない（受け取りの時に依頼者の Mac で測る。設計 5.3）。

### 15.6 セッションの番号・q・⇧Q・ページから送る・入力中の表示（I5）

I-fps-design の 3.3。`Sources/Slots.swift`。渡し書きの「新しい章 13」は、この文書の 13 章が「文言の一覧」なので、FPS の配置の章に置く（I2 の 15.5 の次の 15.6）。

- **キー**（3.5 の表）: `session.slot1`〜`session.slot10`（fps は `1`〜`9`・`0`。`0` が 10 番）、`session.assign1`〜`session.assign10`（fps は `opt+1`〜`opt+0`）、`session.previous`（fps は `q`）、`session.nextWaiting`（fps は `⇧Q`）、`chat.sendLeave`（入力欄。fps は `return`）、`chat.sendFromPage`（global。fps は `cmd+return`）。fps の `chat.send` は `cmd+return` に移す。classic はどれも既定のキーが無く、`chat.send` は `return` のまま。どれも別のプロジェクトのタブで使える（`onOtherProjectTab`。タブに関係なく今のプロジェクトとチャットを相手にする操作）。
- **番号に割り当てる（⌥ 数字）**: チャットの今の送り先を、その番号に。1 つのセッションは 1 つの番号だけ（別の番号にいれば、そちらを空ける）。
  - 文（状態の帯の右、次のキーで消える）: 空いた番号へは「n 番に <名前> を割り当てました。」、別のセッションのいた番号へは「n 番を <名前> に替えました（前は <前の名前>）。」、別の番号にいたセッションは「<名前> を m 番から n 番に移しました。」、別の番号にいたセッションを別のセッションのいた番号へは 1 文で「<名前> を m 番から n 番に移しました（前の n 番は <前の名前>）。」（I5b）。
  - 覚えるプロジェクト: 下の決め方の 1（viz のプロジェクト）か 3（フォルダが下にあるプロジェクト）で決まった時だけ。どのプロジェクトにも無いセッションは、プロジェクトを空で覚える（今のプロジェクトを覚えない。I5b）。viz につながらない間に移す時は、元の番号が覚えていたプロジェクト（空なら空）をそのまま持たせる（I5c）。セッションのプロジェクトと名前は、viz の最後に読めた一覧から取る（viz につながらない間も、一覧は最後に読めた形のまま）。チャットの送り先の行からは取らない（viz につながらない時の灰色の行は今のプロジェクトで作るため）。一覧に無ければ、プロジェクトは空、名前は下の終わったセッションの名前と同じ順（I5d）。文の中の 10 番は「10 番」（四角・行の頭は `0`）。同じ番号にもう一度は何もしない。
  - 断る時: 送り先が無い（警告音と「先にチャットの送り先を選んでください。」）、工場のセッション（警告音だけ）、I7 の話す印が付いている間（警告音だけ）。
- **番号を押す**: その番号のセッションのプロジェクトへ（I4 の切り替え。続けて押せば最後の 1 つだけ読む）、送り先をそのセッションに、欄を開く（フォーカスはページのまま）。同じ番号を 0.4 秒以内（0.4 ちょうども入る）にもう一度押すと、入力欄へ（カーソルは文の終わり）。時計は I2 の受け口の時計（`inputClock`）。番号・⌥ 数字・q・⇧Q はどれも繰り返さない操作で、押し続けた時の繰り返しは受け口が落とす（I2。15.5）。間に別の番号（空の番号も。I5c）を押した時は「もう一度」にしない。
  - セッションのプロジェクトの決め方: viz のセッションの `projectId` のプロジェクト（CodeView に無ければ viz のプロジェクトから足す）、無ければ覚えていたプロジェクト、無ければ `cwd` が下にあるプロジェクト。その答え P のうえで、`cwd` を含むいちばん長い checkout（P の `p.checkouts`。P をまだ読んでいなければ今のプロジェクトの物を借り、O は P から見た物にする: 借りた一覧のうち P の root の実のパスを含むいちばん長い物。それが無ければ P のまま。I13w-b）が P の開いている作業ツリー（O。リポジトリごと）でなく、root の実のパスがその checkout の実のパスと同じプロジェクトがあれば、そのプロジェクト（`sessionProject`。⌥ 数字で覚えるプロジェクトも同じ。追う側と 1 つの関数。15.7。I13w）。
  - うまく行かない時: 空の番号（警告音と「n 番は空いています。⌥n で今の送り先をこの番号に割り当てられます。」。⌥ のキーが無ければ後ろの文は出ない）、プロジェクトが無い（ページはそのまま、送り先だけ替える。「このセッションのフォルダは CodeView のプロジェクトにありません。送り先だけ替えました。」）、終わった・見つからないセッション（警告音と「n 番のセッション（<名前>）は終わっています。」。この確かめはプロジェクトの確かめより先。セッションのプロジェクトが今のプロジェクトか、どのプロジェクトにも無い時は、ページはそのままで、今の一覧の、今のプロジェクトの所にその灰色の行（「終了している」）をすぐ出す。別のプロジェクトのセッションなら、送り先とプロジェクトは替える。名前は viz の名前、無ければやりとりの最後の名前、無ければ slots.json の名前。帯の文の名前も同じ順。I5b・I5c・I5d）。今のプロジェクトの所に置くのは、番号で選んだ時だけ（番号を押した所で、終わったことを見せるため）。印（`chat.endedHere`）は、その送り先が終わっている・見つからない間だけ効き、欄を閉じて開く・viz の読みなど、どの一覧の作り直しでも同じ名前と置き場所になる。印は、一覧から選んだ時・送れた時・そのプロジェクトで覚えた送り先が別のセッションに替わった時（番号で別のセッションを選んだ時も）に消える。セッションが viz に生きて戻ったら、印があっても普通の置き方（I5d）、話す印の間（警告音だけ）。プロジェクトが無い時も、待っている切り替えは落とす（0.3 秒の後に前の番号のプロジェクトへ動かない。I5b）。今のプロジェクトの番号の時も、待っているプロジェクト・アプリの切り替えは落とす（`cancelSwitch`）。
  - viz につながらない時（I5b）: 覚えていたプロジェクトへ動き（プロジェクトの決め方の 2）、帯に「viz につながりません。」（警告の文）、送り先の一覧にそのセッションを灰色の行で（状態の語は「viz とつながっていない」。12 の 15.1）。覚えていたプロジェクトが一覧に無い時は、ページはそのまま、送り先をそのセッションにして灰色の行を出し、帯にはその文だけ（プロジェクトが無い時の文は出さない）。灰色の行は、ほかの一覧の作り直しで消える（送れるのは、その行が「viz とつながっていない」の間だけで、送ると viz-unreachable で止まる。I5c）。別のプロジェクトへ動く時の灰色の行は、入った時に出す。待っている切り替えが落ちた時（プロジェクトが無い番号・`cancelSwitch`・ほかのプロジェクトを選んだ・一覧やダイアログの下で時が来た）は一緒に消え、入った時に viz につながっていれば出さない（I5c）。
  - 最後に書いたファイル: 行き先のプロジェクトの AI の変更（`ai.edits`）が読めた時に、そのセッションの今日の変更で一番新しいもの（`rel` のあるもの）を 1 行目で開く。選ぶのは、行き先のプロジェクトの作業ツリーでの書き換え（`place` が `.project`）だけ（worktree での書き換えの rel と同じパスの、本体のファイルを開かないため。I13w）（追っているセッションの時は開かず、追う用のタブを前に出す。15.7。I13d）。押してからユーザーが動いた時（`navGen` が変わった）は開かない。動いたと数えるのは、ページを動かすキー（`navActions`。左の一覧の見せ方の z・x・c は入れない）、左と右の列の項目を開いた時、ユーザーの道でページが出た時（タブの列のクリック・⌘クリックの飛び先・ページの中のリンクなど。`docChanged` が数える）。数えないのは、使う人の動きでない出し直し（`navQuiet` で包む。I5c）: 最後に書いたファイルを開くこと自身（`slotOpenLast`）、プロジェクトを替えた時にそのプロジェクトのページを出し直すこと（`afterProjectLoad` の `placesEnter`・`showWelcome`、`placesChangesListed` の `openPlace`）、レビューのページの時計の回（`reviewTick` の全部。その中の git の答え・記録の古さの答えから開き直すものも）、レビューの組み立てが終わって出し直すこと（`openReview` の組み立ての答え。開き直しの続き `reviewRestale` も）、裏のタブが前に出た時の組み直し（`reviewShownStale`）、送る・取り込むが終わった後の組み直し（`reviewActionChanged`）、変更の一覧の読み直しの後の組み直し（`refreshChangesAsync` の答え）、構成図・部品のページの読み込みが終わった時（`loadVerify` の答え。下の spec へ移る時の `show`・`replace` と、待っていた続き `vThen`）。見出しの四角のクリックは番号のキーと同じで、それだけでは数えない（ダブルクリックでも開く。I5b）。プロジェクトのファイルに無い（追跡していない）時は、シナリオの行だけ（帯・文・音は無し）。
- **q（直前）**: 番号を押した時と見出しの四角をクリックした時、⇧Q で番号のあるセッションへ行った時に、前の番号を覚える。⇧Q で番号の無いセッションへ行った時は、今の番号を直前にして、今の番号を無しにする。送り先の一覧で選んだ時は数えない。q はもう一度で戻る。直前が無ければ警告音。
- **⇧Q（次の回答待ち）**: 並びは、ユーザーを待っているセッション（質問・許可）、その後に返事あり。どちらの中も、番号のあるものを番号の順、その後に番号の無いものを viz の並びの順。工場と終わったセッションは入れない。今のセッションの次へ、端では回る。帯に「回答待ち n / m」か「返事あり n / m」。どれも無ければ警告音。
- **返事あり**: viz を読んだ時に、前の読みで busy だったセッションが idle になっていれば付ける。番号・四角・⇧Q（番号の無いものも）で選んだ時と、欄が開いていて送り先がそのセッションで、窓が前にある時に消す。送り先の一覧で選んだだけでは消さない（選んだ後に上の条件を満たせば消える）。
- **見出しの四角**: 割り当てた番号ごとに 18 pt の角の丸い四角、中に番号の数字（10 番は `0`）。色は状態で、作業中（追加の色）、回答待ち（待ちの色）、返事あり（`新` の印の色）、待機中（コメントの色）、終わった・見つからない（枠はコメントの色を薄く、数字は読めるようにコメントの色のまま。I5b）。今の番号は塗りつぶし（終わった・見つからない今の番号は、塗らずに枠をコメントの色の 2 pt にし、数字はコメントの色。薄い塗りの上の背景の色の数字は読めないため。I5c）。ポインタを置くと「<名前> · <プロジェクト>」（プロジェクトは番号で移る先と同じ決め方の名前。viz のプロジェクトを一覧に足すことはしない。I13w-b）。クリックは番号のキーと同じ（もう一度ですぐ押すと入力欄へ、も同じ）。起動して最初の viz の読みで描く。
- **送り先の一覧**: 番号のあるセッションの行の頭に「n · 」（12 の 15 節）。
- **ページから送る（⌘Enter）**: 欄が開いていて入力欄に文がある時、chat.send と同じに送る（フォーカスはページのまま）。欄が閉じている・文が空の時は警告音。
- **送ってページへ（入力欄の Enter）**: chat.send と同じに送り、送れた（やりとりに入った）時だけページへ戻る。断られた時（送り先が無い・空など）は入力欄のまま。
- **入力中の表示**: 入力欄にフォーカスがある間、状態の帯の左の端に「入力中 · Esc で戻る」（chat.leave のキー。無ければ「入力中」だけ）を `新` の印の色の太字で出し、入力欄の枠をその色の 1.5 pt にする。classic でも出る。
- **slots.json**（`<state-dir>/slots.json`。`VSlotsStore`）: 形は `{"version": 1, "slots": {"<n>": {"session", "project", "name", "at"}}}`（`at` は UTC の ISO 8601）。割り当てのたびに全体を書く（`writeStateFile`。0600、一時ファイルから rename）。読めない・`version` が 1 より新しいファイルは、読まずに、その起動の間は書かない（知らせは出さない。prefs.json・places.json と同じ）。読めたファイルの中で、session が UUID でない・同じ session が 2 度目・object でない・1〜10 でない番号の項目は捨てる。シナリオでは `--state-dir` がある時だけ読み書きする。
- **ヘルプ**（15.2）: アプリの行の次に、番号の行（`1〜9・0  番号のセッションへ（もう一度ですぐ押すと入力欄へ）· ⌥1〜⌥0 で今の送り先をその番号に · q 直前 · ⇧Q 次の回答待ち`）と注の行（`⇧WASD で走っている途中は、⇧ を離してから数字を押す。よく話すセッションは、左手の届く 1〜4 に割り当てる`。キーの欄は空）。チャットの入力欄の行に「· Enter で送ってページへ」「· ⌘Enter でページから送る」（そのキーがある時だけ）。
- 試験: 09 の V2-41（`VSLOTS`。viz の要らない所。`--no-viz` なので、番号を押すと viz につながらない時の形になる）と run-chat の T-SL・T-SL2・T-SL3（viz の要る所）、T18 の K-table・K-fps-table・K-fps-grid・K-fps-text・K-fps-probe・K-caps・K-texts-fps-conflict・K-texts-fps-updown、README の fps の表。

### 15.7 セッションを追う（I13）

依頼 I の I13（仕様は `build/reports/req/I13-spec.md`）。操作 `session.follow`（global。fps は `⇧O`、classic は無し）。チャットの送り先のセッションが書き換えるファイルを、1 つのタブで追って開く。コードは `Sources/Follow.swift`（ほかに `Code.swift` の見ている所を保つ部分、`App.swift` の窓の入り口）。

- **始める**（仕様 1）: 押すたびに、追う・止めるを替える。追う相手は押した時の送り先（チャットの欄が開いていて、その欄が今のプロジェクトのものなら `chat.target`、閉じていれば `chat.remembered[p.id]`）で、その id に固定する。後で送り先の選びが替わっても、追う相手は替えない。
  - 断る時は警告音と帯の文で、この順に調べる: 送り先が無い「先にチャットで送り先を選んでください。」、viz に無い・終わっている「このセッションは終わっています。」、factory の部屋のセッションか Codex のセッション「このセッションは追えません。」、送り先の一覧に無い「このセッションは追えません。」、別のプロジェクトのセッション（一覧の B の組）「別のプロジェクトのセッションは追えません。」、別の worktree の印（`worktree:<フォルダ>`）で、その worktree のプロジェクトが無い「このセッションは worktree「<フォルダ>」で書き換えています。CodeView にそのフォルダのプロジェクトが無いので、追えません。」（ある時は断らずに移る。下の「worktree のセッション」。I13w）、トランスクリプトの場所が分からない（`transcriptPath` が nil）「このセッションは追えません。」。別のプロジェクトのタブの前では、キーの門で断る（2.6 の一覧に無い操作）。
- **worktree のセッション**（I13w）: 送り先のセッションの `cwd` を含むいちばん長い checkout（今のプロジェクトの `p.checkouts`。最初に合う物ではない）が開いている作業ツリー（O）でなければ、worktree のセッション（`<M>/.claude/worktrees/<n>` のように O の中にある worktree も。送り先の一覧の印も同じ決まり。12 の 3.1）。その時は、移る先を `sessionProject`（15.6 の決め方。番号と同じ関数）で求め、それが今のプロジェクトでなく、root の実のパスがその checkout の実のパスと同じなら移る。そうでなければ上の文で断る。
  - 移る時: `chat.remembered[<移る先>.id] = <sid>`、帯に「worktree「<フォルダ>」のプロジェクトへ移って追います。」、追う待ち（`followWant = (sid, 移る先の id, navGen)`）を置いて、I5 と同じ切り替え（`settleProject`）。番号の最後のファイル（`slotOpenWant`）は立てない（追う方が開くので、二重に開かない）。
  - 移った先のプロジェクトの読み込み（table と AI の変更の読み。`slotOpenLast` を呼ぶ 2 か所）が済んだ所で、追う待ちのプロジェクトが今のプロジェクトで、`navGen` が変わっていなければ、待っているセッション（`followWant.sid`。今の送り先ではない）について、上の確かめをもう一度通して追い始める（`followWantGo`。そこで断られたら、その文。2 度目の移りはしない）。確かめ直しは今の読み（欄の候補がそのプロジェクトの物なら欄の読み、そうでなければ viz の最後の読み）で行い、待っているセッションがそこに無く、押した時の読みにある時だけ、押した時の読みで行う（viz の最後の読みの後に始まったセッション。I13w-b）。追い始めの最後のファイルは、移った先で今までどおり。
  - 待ちを消す（文は出さない）: 番号やページを出す操作（`navGen` が変わる）、別の切り替え（`cycleProject`・別のプロジェクトの `selectProject`・切り替えの取り消し `cancelSwitch`・切り替えを止めた時 `switchBlocked`）、チャットの一覧で別のセッションを選ぶ（`chatPickTarget`）、⇧O（⇧O を押した時は、待っている追う待ちと番号の最後のファイルを先に消し、待っていた時はそれだけで終わる。文なし）。待っていたと見るのは、まだ始まり得る待ち（`navGen` が同じで、移る先が今のプロジェクトか切り替えを待っているプロジェクト）だけ。古い待ち（初めて読むプロジェクトの読み込みの間にファイルを開いた後など）は消してから、ふつうの ⇧O として進める（I13w-b）。
  - 話している間（I7。15.10）は、移る形になる時は I7 の切り替えの断りと同じに断る（警告音。`talkRefuses`。覚える送り先・帯の文・追う待ちは置かない）。移らずに今のプロジェクトで追い始める時は断らない（改め 1-4）。worktree の中で書いた物は、追っている間も今までどおり開かない（帯に 1 度だけ）。追っている相手が worktree から本体へ戻って書いた時も今のまま（このプロジェクトの外）。
  - 始めた時: 見出しに「追っている: <name>」（作業の語「● n 作業中」の右、キーの案内の左。見出しの並びは「番号の四角 → 通知（I10）→ 作業の語 → 追っている → キー」。`Pal.mAdd` で、「● n 作業中」と同じ太さ）。番号のあるセッション（I5。15.6）は「追っている: 3 · <name>」で、数字だけをそのセッションの見出しの四角と同じ色（`SlotStrip.color(slotState(id))`）にする。四角の色は状態で替わるので、viz の読み（`followVizRead`）のたびに見出しを作り直す（I13c）。帯には何も出さない。本体のトランスクリプトの最後の 256 KB（最初の半端な行は捨てる）から、このプロジェクトで最後に書き換えた、秘密らしくないファイルを探し、あればすぐ開く。無ければ次の書き換えを待つ。subagent のファイルは、その時の大きさから先を読む。
- **気づく**（仕様 2）: 追っている間だけ 2 秒の時計（`followTimer`。run loop の `.default` の型に置くので、ドラッグとメニューの間は回らない）。窓が前にある時（アプリがアクティブで窓が key）だけ回し、裏に行ったら止める。アプリがアクティブになった時と窓が key になった時に、すぐ 1 回読む。1 回の読み（`followReadNew`、メインスレッドの外）で見る物:
  - 本体のトランスクリプトの、前に読んだ所から先（`vReadNew`）。
  - `<セッション>/subagents/agent-*.jsonl` と `subagents/workflows/*/agent-*.jsonl`。毎回フォルダを並べ、始めた後にできたファイルは頭から、前からある物は前に読んだ所から先を読む。
  - 追う用のタブのファイルの stat（mtime と大きさ）。記録に数えない書き換え（Bash での書き換えなど）は、これの変化でだけ気づく。stat はどのファイルの物かを持ち、読みが返った時に追う用のタブのファイルと同じ時だけ比べる（読みの間に別のファイルへ替わった時は比べない。I13b）。
  - 書き換えに数える記録は scanTranscripts と同じ関数（`aiEditRecord`。Model.swift で scanTranscripts から切り出した）。場所の分け方も同じ関数（`aiEditPlace`）で、追う側はパスを realpath にしてから渡す（無いファイルは、親のフォルダを realpath にして名前を付ける）。scanTranscripts は今どおり書いてあるパスで比べる。
  - 1 回の読みで書き換えが続いていれば、最後のもの（時刻の順。同じ時刻なら本体、subagent の順、その中は行の順）だけを見る。
  - 今のプロジェクトの中で追跡しているファイル（`p.table`）は追う（開く物は下の「開く」）。追跡していないファイルは、追っている間に初めて出た時に 1 度だけ `git check-ignore -q -- <rel>` で調べ（終わりのコードが 0 の時だけ「無視している」。ほかのコードは無視していないとみなし、safeRead に任せる）、答えを追っている間だけ覚える。無視していない物はファイルそのものを開く。無視している物と、safeRead が断る物（ルートの外を指す・バイナリ）は開かず、ファイルごとに 1 度だけ「<name> が <ファイル名> を書き換えました（git で無視しているファイルなので開きません）」（safeRead が断った時は、その理由の文: 「バイナリなので開きません」「ルートの外を指しているので開きません」。文は safeRead の返す理由の種類（`ReadWhy`。秘密らしい名前は秘密の知らせ）で選び、safeRead の文の言葉では見分けない。I13b）。safeRead は大きいファイルを断らず、8 MB で切って開く。
  - それ以外の場所（worktree・コピー・プロジェクトの外）は開かず、追っている間に 1 度だけ「<name> が <パス> を書き換えました（このプロジェクトの外）」（パスはトランスクリプトに書いてある形）。プロジェクトの中でも秘密らしい名前（`isSecretPath`）は開かず、ファイルごとに 1 度だけ「<name> が <ファイル名> を書き換えました（秘密の値がありそうなファイルなので開きません）」。
  - 追っている間の読みは、`p.ai`・左の一覧・「AI 編集 n」を変えない。
- **止める**（仕様 3）: `perform` に来る操作のうち、止めない物の一覧に無い物は全部止める（`followPerform`。帯は「追うのを止めました · «session.follow» でまた追う」）。止めない物は操作の名前で決める: `chat.*`、`board.freeLook`、`session.board`、`app.help`、`session.follow` 自身（これは止める方の押しになる）、`feed.toggle`（隅の通知の列を出し入れするだけでページは替わらない。見出しの「通知」の押しも `followHit` の `feedButton` で止めない。列の × と行のクリックは今のまま。later-a A1）。使う人がチャットの送り先を、追っている相手と違うセッションに選び直した時（`chatPickTarget`）も同じ文で止める。viz の読み直しで既定の送り先が替わる・無くなる時と、チャットの欄を閉じる時は止めない。
  - 番号・`q`・`⇧Q`（I5。I13c）: `followPerform` では止めず、`perform` の後（`followPerformed`）で、チャットの送り先が押しの前（`followPerform` で `followPickFrom` に覚える。I13d）から替わり、しかも追っている相手と違うセッションなら上の文で止める。別のプロジェクトのセッションを選んだ時も同じで、後で `settleProject` がプロジェクトを替えても、もう止まっているので文は残す（文無しにしない。同じ押しで文が出たり出なかったりしないため）。追っている相手自身の番号（q・⇧Q で当たった時も）では止めず、最後に書いたファイルは開かずに、追う用のタブ（使う人のタブへ替えていた時はそのタブ）を、見ている所はそのままで前に出す（`slotChoose` で `slotOpenWant` を立てず、`followShowTab`。I13d: 開くと、次の書き換えで追う用のタブが前に戻され、読んでいた所が取り上げられるため）。空の番号、話している間の断り、前の番号の無い q、待っているセッションの無い ⇧Q、2 度押しで入力欄へ行った時は、送り先が替わらないので止めない。送り先が前から追っている相手と違う時（viz の読み直しで既定の送り先が無くなった、欄を閉じたまま別のプロジェクトから戻った）も同じ（I13d）。⌥ 数字（割り当て）は、ほかの操作と同じく止める。見出しの四角のクリックは、見出しの押し（下の表）として止める。
  - Tab の一覧（番号・`e`・`Return`・クリック）と隅の通知の行（`feedPressed`。帯の通知の印 `status.onFeed` も）で選んだ時も、番号と同じ: 選ぶ前の送り先を覚えて、選んだ後に `followPicked(from:)` で同じ判定をする（`perform` を通らないので、前は別のプロジェクトのセッションでは文なしに止まり、終わったセッション・viz につながらない時は送り先が替わっても追い続けていた。later-a A6）。
  - 文の無い止め方: 追う用のタブを閉じた（`CodePane.close`・`drop` から `followTabGone`。キーの `tab.close` が追う用のタブにかかる時は、`followPerform` では止めずに閉じる側に任せる）、プロジェクトを替えた（`selectProject`。追っている時だけ止めて文を消す。I13c: 番号で先に止めた時の文は消さない）。`project.next`・`project.prev` は `followPerform` では止めず、替わった時だけ文無し（`selectProject`）で、替わらなかった時（プロジェクトが 1 つだけ・切り替えが止められた。`cycleProject` の待ちの後）は上の文で止める（I13b）。切り替えの待ちの間（`pendingProject` か `switchSettle` の待ちがある間）は、追う側は開きも作り直しもしない（`followSettle` で早めに抜け、シナリオの行は `FOLLOW settle held=switch`。ページを出すと `placesShown` が切り替えを取り消し、追うのも止まらなくなるため。待ちが終われば、替わっても替わらなくても止まるので、後で回さない。I13d）。
  - viz の読み（15 秒と 60 秒の読みと同じ道。`followVizRead`）で、セッションが見つからない・終わっている: 「セッションが終わったので、追うのを止めました」。viz に届かない間は続ける。
  - 受け皿: `docChanged` の頭（`followPageChanged`）で、前のページ（`pageKey`）が、追う側が最後に開いたページから替わっていて、それが追う側の開き・作り直し（`followShowing` が立っている間）でも、使う人の動きでない出し方（`navQuiet` が立っている間。番号が開く最後に書いたファイル `slotOpenLast` など。I13c）でもなければ、上の文で止める。一覧の窓・チャットの吹き出しのリンク・右の列の行・戻るのボタンなど、`perform` を通らない道もここで止まる。同じページの出し直しは止めない。
- **窓の押しとキーの仕分け**（仕様 3.5。`followClass`、副作用の無い関数）: 窓の `sendEvent` の頭（`followDoor`）で、左・右の押しとホイールを、当たったビュー（`followHit`）で仕分ける。キーの表が取らずに AppKit へ渡したキーと、表が取らなかったボタンは、受け口の後で仕分ける（表が取ったキーとボタンは `perform` の `followPerform` で決まり、この関数には来ない）。窓を前に出す左の押し（`followFrontPress`。I13b）は何もしない: 窓が前に無い時に来た押しか、窓が前に来た時刻（`frontSince`。アプリがアクティブになった時・窓が key になった時に、両方そろっていれば `systemUptime` を覚える）より前に作られた押し（事象の timestamp。アプリをアクティブにした押しは、アクティブになった知らせの後に届くことも前に届くこともあるので、どちらの順でも見分けられる形にした）。当たった所は問わない（`acceptsFirstMouse` は押しが何かをするかを言わない。見出しの文（ラベル）は true を返すが、押しても何もしない）。押しが何かをした時（ページが替わる・`perform` に来る）は、その道で止まる。右の押しは左と同じ場所の決まり（コードの欄では見ている）。`canvas.pageUp`・`canvas.pageDown` は spec の図の「見ている」に数える（`act` の canvas の道）。

| 事象 | 当たった所 | 仕分け |
|---|---|---|
| ホイール | コードの欄・そのスクロールバー・spec の図 | 見ている |
| ホイール | ほか | 何もしない |
| 左の押し | コードの欄（行番号の欄も） | `pointer.jump`（既定は ⌘クリック）なら止める、ほかは見ている |
| 左の押し | spec の図 | `pointer.jump` かダブルクリックなら止める、ほかは見ている |
| 押し | コードの欄のスクロールバー | 見ている |
| 押し | 左の一覧・右の列（spec のページの横の欄も）・タブの列・見出し | 止める |
| 押し | 追う用のタブの ×（ホイールの押し込みは、そのタブの上） | 何もしない（閉じる側で、文無しに止まる） |
| 押し | 帯・欄の境・タイトルバー・チャットの欄・一覧の窓 | 何もしない |
| 左の押し | 窓を前に出すだけの押し（当たった所によらない。I13b） | 何もしない |
| 左・右の押し | chat.wheel の札（I12。札のビューは当たりを下のビューへ通すので、`followHit` が札の枠を先に見る） | 何もしない（札の上のクリックは chat.wheel が離しと一緒に取る。12 の 14.5。札が出ている間の操作は 3.4 の止めない側） |
| 表が取ったボタン | | 仕分けない（その操作の決まり。`followPerform`） |
| 表が取らなかったキー | | コードの欄が first responder なら見ている、ほかは何もしない |

- **時刻と押している間**（仕様 3.6）: 「見ている」の時刻は `inputClock()`（事象の timestamp は使わない。timestamp は窓を前に出すだけの押しの見分けにだけ使う）。「見ている」の左の押しは、`super.sendEvent` が返った時（AppKit の追跡のループが終わった時）を離した時刻にする。替える・作り直すを決める時に左のボタンが押されていれば（`pressedMouse`。既定は `KeyMap.buttonsHeld()`。`pressedMouseButtons` を読むのは 3.5.8 のとおり `Keys.swift` だけ）、その時を見ている時刻と離した時刻にして待つ。
- **開く**（仕様 5）: 左の一覧の git の行と同じ物（`buildGitDiffDoc`。追跡していないファイルは `buildFileDoc`）。`openDiff` は使わない。タブは 1 つを使い回す（`CodePane.follow` と、追う側が出す間だけ立てる `followArmed`。I3 の `reuse` と同じ形の別の印）。同じページのタブ（使う人のタブ）が既にあれば、そのタブへ替えるだけで、印は移さない（追う用のタブはそのまま。I3 の `reuse` と同じ。I13b）。使う人のタブを閉じるのは使う人の操作なので、3.1 の文で止まる（3.2 の文無しは追う用のタブを閉じた時だけ）。始めた時に開くページのタブが既にある時も同じで、追う用のタブは、次にタブの無いページを開く時にできる。始めて最初に開く時に戻るへ 1 回だけ積み、ファイルが替わるたびには積まない。止めた時、そのタブは普通のタブになる。
  - 別のファイル: 最後の「見ている」から 3 秒たち、離してからも 3 秒たっていれば、すぐ替える（新しいページの頭。差分は最初の塊が見える所）。そうでなければ待つ（最後のファイルだけを覚える）。待っている間の見出しは「追っている: <name> · 次: <ファイル名>」。待ちの時計は `followClock`（`StepClock`。シナリオが手で進める）。
  - 同じファイル（記録か stat で気づく）: 離してから 3 秒たっていれば、その場で作り直し、見ている所を保つ（`followView`・`followRestore`。TextKit 2 の断片だけで測り、`layoutManager` は使わない）。作るページは、その読みの判定（追跡しているか）で決める（開いた後に git add された新しいファイルは、git の行の差分で作り直す。I13b）。stat で気づいた時も、読みの中で stat のファイルが追跡されているかを調べて（`statTracked`。読みの一覧で）、記録で気づいた時と同じ道で作る（I13d）。見ている所を保つのは、前のページ（`pageKey`）が追う側の開いたページの時（使う人のタブに替えている時も。I13b）。頭（スクロールが 0）にいた時は頭のまま。そうでなければ、一番上に見えている行から下へ見て、最初にファイルの行の番号がある行（見出し・塊の見出し・消した行には番号が無い）を目印にし、見えている所の上からの高さを覚える。作り直した後、同じ番号の行（無ければそれより大きい最初の番号の行、それも無ければ最後の行）を同じ高さに置く。`goTo(displayLine:)` は使わない。キャレットと選択は、両端をファイルの行の番号で戻せれば戻し、戻せなければ選択を外して、目印の行の頭にキャレットを置く。キャレットを先に置き、スクロールは後で置く（キャレットを置いても画面は動かない）。TextKit 2 は遠い所の viewport を並べる時にスクロールを動かすことがあるので、置いて viewport を並べた後に測り直し、ずれていればもう 1 回置く。測る時に文書の頭から並べない（I13b。長いファイルではその上の全部を並べることになる）: 置く時の目印の行は `goTo(displayLine:)` と同じく `scrollRangeToVisible` してから断片の枠を読み（`lineTopAt`）、覚える時に番号のある行が見えていなければ、見えている一番上の行からその行まで並べて、2 つの行の高さを同じ並びで測る（`linesDown`）。
  - 作り直すのは 1 回の読みで 1 度まで（続く書き換えはまとめる）。
- **チャット**（仕様 4）: 追っている間は、自動の添える場所を付けない（`chatContext()` は場所を作らず、送る塊はリポジトリの行だけ。12 の 2.1 の 6 と同じ形）。添える場所の行（chip）には「追っている間は場所を添えません（«chat.addPlace» で足せます）」（キーが無ければ「追っている間は場所を添えません」）。`chat.addPlace`（⇧Y）で足す場所は今どおり（`chatContext(forPlace: true)`）。止めると戻る。
- **帯の知らせ**: 追う用の文は 1 つだけ持つ（`vFollowNote`）。次のキーの押し・ボタンの押しの時（扱う前。窓の入り口）と、プロジェクトを替えて追うのを止めた時に消える（I13c: 番号で別のプロジェクトのセッションを選んで先に止めた時は、後の切り替えで消さない）。ほかの知らせ（別のプロジェクトのタブの知らせ、場所を足せない知らせなど）と違い、`docChanged`・`caretChanged` では消さない。追うこと自体がページを替えるので、ページの切り替えで消すと、追う側が開いた直後に知らせが消えてしまうため。
- 文は `VText`（`followNoTarget` など）と `KeyHints`（`followStopped`・`followChip`。D10 の «id» の型で、キーが無い時はその部分を落とす）。
- 試験: 12 の 8 の T-FO（run-chat。偽の viz と写しのリポジトリ）。仕分けの表は T-FO の `foClass` の段で直に確かめる。

### 15.8 Tab を押し続ける間のセッションの一覧（I6）

I-fps-design の P2・3.3。`Sources/SessionBoard.swift`（一覧）と `Sources/Slots.swift`（I5 の番号）。番号は前もって決めた 15.8（15.7 は空けておく）。

- **キー**（3.5 の表）: `session.board`（押している間。I6 で予約から外れた。fps は `tab`、classic は無し。scope は global）。focus.next の `tab` と組（15.5）: 0.25 秒より前に離すと focus.next、0.25 秒押し続けると（`LONG`）一覧が開く。fps の短い Tab の欄の移動は、押した時でなく離した時（か、ほかのキーで待ちが終わった時）になる。一覧の中の 2 組は overlay の文脈: `overlay.slot1`〜`overlay.slot10`（fps は `1`〜`9`・`0`）と `overlay.assign1`〜`overlay.assign10`（fps は `opt+1`〜`opt+0`）。classic はどれも無し。
  - ほかの一覧（ファイルを開く・切り替え・vsession など）では、2 組は何もしない。入力欄のある一覧では今どおり数字を打て、入力欄の無い一覧では今どおり数字を食べる（`performOverlay` は、セッションの一覧でない時に `overlay.input == nil` を返す。キーに合わない時の道と同じ答え）。
  - 一覧の中の ⌥ 数字は、`overlay.assign` のキーが外されていても `overlay.slot` に落ちない（`KeyMap.hit` の overlay の道で、⌥ を押している時は修飾を外して探し直す候補から `overlay.slot*` を除く）。番号を付けるつもりの押しが、セッションを選ぶ押しにならないように。
  - 別のプロジェクトのタブの上でも開く（`KeyMap.onOtherProjectTab` に `session.board` と 2 組の 20 個。I5 の番号と同じく、今のプロジェクトとチャットに働き、タブには働かない。12 の 2.1 の `foreign-actions.txt`）。
- **開く**: ページの文脈で `session.board` の `HOLD down` か `LONG` の時（`sessionBoardBegin`）。一覧・確認の窓が出ている時は開かない。開く前に:
  1. ⇧W・⇧S の送りを終える（`fileStepInterrupt(keep: true)`。I12 の札と同じ。送りが止まったファイルを開く）。
  2. 待っているプロジェクトの切り替えを、今すぐ済ませる（`VSettle.flush()`）。`present` の `cancelSwitch` で落ちないように。
  3. 話している間（`chatTalkActive`）は開かず、警告音だけ（シナリオの行 `BOARD open refused=talking`）。
  - 開いた時の first responder を覚える（`sessionBoardFirst`）。
- **閉じる**:
  - その押しの離し（`HOLD up`・`HOLD cancel`）。離しは、開いたこの一覧に結び付ける（`sessionBoardOpened`。弱い参照で、`overlay === 開いた一覧` の時だけ閉じる）。数字・選ぶ・Esc・幕のクリックで先に閉じた後の離しと、その後に開いたほかの一覧には、何もしない（`BOARD release none`）。
  - Esc（overlay.close）、幕のクリック、窓を離れた時（resign・deactivate。受け口の away で `HOLD up`）、⌘ を足した時（flags の決まりで `HOLD up`）。⌘ を押すと閉じるので、⌘⇧D・⌘⇧A（overlay.nextProject・prevProject の fps のキー）は一覧に届かない。このままでよい（押している間だけの一覧で、プロジェクトを替えるのは数字と選ぶで足りる）。`}`・`{` も、この一覧では何もしない（vsession の一覧と同じ）。
  - 閉じた後のフォーカス: 開いた時の first responder に戻す（チャットの欄にフォーカスがある時と、その view が窓から外れたか隠れた時は戻さない）。focus の値は、クリックで右の欄や左の一覧に入った時に変わらないので、focus の値では決めない。`closeOverlay` の今の戻し方（focus の値で戻す）は、ほかの一覧のために変えない。一覧が出ている間の first responder は、`present` の中の `closeOverlay` が focus の値で戻した所のまま（左の一覧か、コードの欄）。
- **行**（`sessionBoardRowsNow`）:
  1. 番号のあるセッションを、番号の順に。終わった・viz から消えたものも、番号の位置に「終了」で置く。
  2. 番号の無いセッションを、回答待ち・許可待ち → 返事あり → 作業中 → 待機 の順に。同じ状態の中は viz の並びのまま。
  - 出さないもの: factory の部屋のセッション（番号があっても）、番号の無い終わったセッション、UUID でない id（チャットの送り先の一覧と同じ）。
  - 列: 番号の四角（I5 の `SlotSquare` と同じ色。番号の無い行は空ける）、名前（`slotName`。終わったものは `slotEndedName`）、状態の語、プロジェクトのフォルダの名前（末尾に `/`）、最後に書き換えたファイル。
    - プロジェクトは、その行のセッションへ番号で移る先（`sessionProject`。15.6 の決め方。viz のプロジェクトを一覧に足すことはしない）のフォルダ。viz が本体の部屋に入れた worktree のセッションは、その worktree のプロジェクトになる（見出しの四角のツールチップと同じ。I13w-b）。
  - 状態の語（`sessionBoardState`）: slotState と同じ決まりで、viz.ok を見ない（前の読みの `viz.sessions`・`agents`・`slotReplied` から作る。つながっている時は slotState と同じ答え）。語は「作業中」「回答待ち」「許可待ち」「返事あり」「待機」「終了」。回答待ちと許可待ちは見出しと同じ分け方（セッションの `waitingFor`、無ければ待っているエージェントの `waitingOn`）。エージェントだけが待っているセッションも待ちに入れる。四角の色も、その語に合わせる。stateWord は使わない。
  - 最後に書き換えたファイル: 今のプロジェクトのセッションは、CodeView が読んだ AI の変更（`p.ai.edits`）のうち、そのセッションの最後の物（edits を 1 回なめて全部の行を作る）。ほかのプロジェクトのセッションは、viz のメインのエージェント（id がセッションの id と同じ物）の `target` を、そのセッションのプロジェクトのルートからの相対パスにする（`sessionBoardFile`）。どちらも無ければ空。
  - `target` の形（jsonui-cli の viz のソースから）: viz は、エージェントの書いたファイルを、そのセッションの部屋のルートの下なら部屋のルートからの相対パス、外ならホームを `~` にした絶対パスで書く。CodeView は、絶対パスと `~` で始まるパスを広げ、ルートの下なら（文字で、無ければ実のパスで比べて）ルートからの相対パス、外ならファイルの名前だけにする。相対パスは、`..` を含むか空ならファイルの名前だけ、ほかはそのまま。
  - 形: この一覧の行の view（`SessionBoardCell`）。四角・名前（後ろを切る）・状態の語（作業中・待ち・返事ありは見出しの四角と同じ色、ほかはコメントの色）・プロジェクト・ファイル（真ん中を切る）。今の `LineCell` の右寄せの 70 pt の列にはパスが入らないため。幅は、窓の幅から 80 を引いた幅と 900 の小さい方。高さは行の数に合わせる（窓の高さから 120 を引いた高さまで）。
  - viz とつながらない時: 前に読んだ状態のまま出し、一番上に「viz につながりません（前に読んだ状態です）」の 1 行（警告の色）。一度も読めていない時（viz の `fetchedAt` が nil。`--no-viz` を含む）は、番号のある行だけを番号と名前で出し、状態は「—」、四角は終わった・見つからない時の色（見出しの四角がその時に出す色）。プロジェクトとファイルは空。
- **中の操作**:
  - 行を選ぶ: `w` `s`・↑↓・⌃W ⌃S（overlay.up・down）。ポインタを置いた行も選ぶ（一覧の表に tracking area を付ける。窓の `acceptsMouseMovedEvents` には触らない。I12 の札が覚えて戻すため）。
  - 数字（overlay.slotN）: `slotPress(n)` を呼ぶ。true（`slotChoose` を呼んだ。終わった・プロジェクトの無い・viz につながらない道も含む）なら、すぐ一覧を閉じる（プロジェクトの切り替えは 0.3 秒後に効き、その時に一覧が出ているかを見るので、ここで閉じれば落ちない）。0.4 秒の 2 度押しで入力欄へ行った時（false）も閉じる。空の番号の時（false）は開いたまま、一覧の下の知らせの行に、slotPress が帯に出す文と同じ文を出す。話している間は一覧が開かないので、その false はここには来ない。
  - ⌥ 数字（overlay.assignN）: 選んでいる行のセッションを、その番号に割り当てる（`slotAssign(n, session:)`）。開いたままにし、行を作り直す（選んでいる行は、セッションの id で保つ）。文（割り当てました・替えました・移しました。15.6）は一覧の下の知らせの行に出し、次のキーで消さない。一覧を閉じた後も帯に出す（`vSlotNote`）。ただし帯に出すのは、割り当ての後に何も選ばずに閉じた時だけ。数字・2 度押し・e・Return・クリックで選んで閉じた時は、選んだ時の文（終わっています・viz につながりません・プロジェクトにありません）を帯に残す（I6b。`sessionBoardChosen`）。断り（factory・話している間）は警告音だけで、知らせの行は前の文のまま。行が無い時は警告音（`BOARD assign n none`）。
  - クリック（1 回）・`e`・Return（overlay.pick）: 選んでいる行のセッションを選び、一覧を閉じる。番号のある行は数字と同じ。番号の無い行は ⇧Q と同じく、今の番号を直前にして、今の番号を無しにし、`slotChoose(sid, number: nil)`。ほかの一覧はダブルクリックだが、押している間だけの一覧なので 1 回にする。
  - Tab を離す: 何も選んでいなければ、何も変えずに閉じる。
- **中身を新しくする・重さ**: 開いた時に行を作る。開いている間は、viz を読み直すたび（`slotsVizRead` の後）と、⌥ 数字の後に作り直す。閉じている間は何もしない（タイマーも、新しい問い合わせも足さない）。
- **動かせない理由**: 依頼者の決まり（重ねて出す物は動かせて閉じられる形）について、この一覧は押している間だけ出て、離す・Esc・幕のクリックで閉じる。測る窓でもない。I12 の札と同じ扱いで、動かせなくてよい。
- **文**: 題は「セッション」。一覧の下の案内（D10 の作り。キーは表から読む。`KeyHints.sessionBoard`、T18 の `KEYTEXT overlay.sessions`）は「<上下> で選ぶ · <数字> で跳ぶ · <⌥数字> で番号を付ける · <選ぶ> で選ぶ · 離すと閉じる」（fps の既定では `↑↓ / w s で選ぶ · 1〜9・0 で跳ぶ · ⌥1〜⌥0 で番号を付ける · Enter で選ぶ · 離すと閉じる`）。キーの無い部分は出さない。session.board のキーが無い時（classic の既定）は空。ヘルプの行（15.2）は、キーがある時だけ「<キー> を押し続ける　セッションの一覧」を、I5 のセッションの番号の注の行の次に（fps と classic の行の並びの両方）。
- **シナリオの行**（`boardSay`。シナリオの間だけ）: `BOARD open <一覧の行>`、`BOARD made <一覧の行>`（作り直し）、`BOARD close why=<release|number|pick|close> focus=<rail|nav|code|chat|other>`、`BOARD release none`、`BOARD assign <n> none`、`BOARD open refused=talking`。一覧の行（`sessionBoardLine`）は `up=1 sel=<選んでいる行> w=<幅> lead=<一番上の行の JSON> note=<知らせの行の JSON> rows=<[番号|名前|状態|プロジェクト|ファイル] の JSON>`（10 番は `0`、番号の無い行は `-`）か `up=0`。
- **I5 への小さな足し**（I10 と同じ行）: `@discardableResult func slotPress(_ n: Int) -> Bool`（true は slotChoose を呼んだ時。false は空の番号・話している間・2 度押しで入力欄へ、の 3 つだけ）と `slotAssign(_ n: Int, session: String? = nil)`（nil は今どおり chat.target）。
- 試験: 12 の 16 節（run-chat の T-SB。viz の要る所）、09 の V2-43（`VSBOARD`。`--no-viz` で、一度も読めていない時の形、開く・閉じる・フォーカス、静止画 `VSBOARD-open` の暗い・明るい）、V2-38 の窓の場面（`LONG session.board` で本物の一覧が開き、離しで閉じる）、12 の C25 の `c25hold`（B の側の Tab の `LONG` は通る）、T18 の K-table・K-fps-table・K-fps-grid・K-fps-text・K-fps-probe・K-text・K-probe・K-texts-*・K-mouse、README の fps の表と classic の注。赤は 09 の V6-28。

### 15.9 隅の通知の列（I10）

I-fps-design の P7。仕様は build/reports/req/I10-spec.md（設計書と違う所は仕様が正しい）。`Feed.swift`（状態は `Feed`、見た目は `FeedView`）。

- **出来事（番号のあるセッションだけ）:** `slotsVizRead` の中、返事ありの印を足した後・`slotSeen` の前で見る（`feedRead`）。viz に届いた読みの時だけ。
  - 「作業が終わった」: そのセッションが busy から idle になって、返事ありの印が付いた時。チャットの欄でそのセッションを開いて前で見ている時（`inFront()`）は出さない。
  - 「回答待ち」「許可待ち」: 四角の状態（`slotState`）が待ちに入った時。エージェントだけが待っている時も。分け方はセッションの `waitingFor`、無ければ待っているエージェントの `waitingOn`。
  - 「セッションが終了」: 状態が ended になった時か、viz に届いた読みで一覧から消えた時。「受け取れない」: `takesPrompt` が true から false になった時（終わっていない時。no-relay・old-plugin・launch・daemon-offline）。
  - 「届かなかった」: チャットで送った文が、そのセッションの理由（session-ended・no-relay・old-plugin・launch・daemon-offline・そのほかの undelivered）で failed か undelivered になった時（`chatEntryChanged`。1 つの文で 1 回）。viz につながらない・401・503・413・満杯・門・パスの形・古い viz の添付は数えない（チャットの欄に出ている）。I7・I12 の送りも同じ道を通る。
  - 土台: 起動の後の最初の届いた読みは土台にするだけ。届かない読みの後の最初の届いた読みは、待ち・終了・受け取れないを土台にし直すだけ（作業が終わったは返事ありの印に従う）。番号を割り当てた時（`slotAssign`）は、そのセッションの今の状態を土台にする。作業が終わったは土台が無くても出す（最初の読みだけは出さない。viz につながらない間に番号を付けたセッションは土台が無いが、つながり直した読みで返事ありの印が付けば出す。I10b）。
- **行:** 「<n> · <名前> <語>」（10 番は 0。名前は `slotName`、終わったものは `slotEndedName`）。頭の四角は見出しの四角の色（`SlotStrip.color`。作業が終わったは返事ありの色）、エラーの 3 つは `Pal.mDel`。新しい 4 つまで、新しいものを上に。列の幅に入らなければ後ろを切る。
- **出す所:** 左の一覧・右の列の上端・下端の 4 か所。既定は右上。選んだ列が隠れている時は反対の列の同じ端（覚える隅は選んだまま）。両方の列が隠れている時は、ステータスバーの列の印の左に一番新しい 1 行（`■` と行の文。クリックで跳ぶ。中身が変わった時だけ書き換える）。下の隅は分割の下端（開いているチャットの欄の上）。行が 0 の時は列ごと隠す（頭も出さない）。「通知」か feed.toggle で出し直した時は、頭と「まだ通知はありません」の 1 行を出す（普通の行と同じく 6 秒で薄れて消え、0 になれば列ごと隠れる。本物の行が来ればそれに替わる。クリックしても何もしない）。
  - 重なり: 分割とチャットの欄の上、幕・一覧・I12 の札の下。`build()` で 1 回だけ root に足し、後は `isHidden` だけ。
  - 置き直す時: `layoutRoot`、分割の幅が変わった時（`splitViewDidResizeSubviews`）、`setNav`・`setRail`。チャットの欄の開閉と高さの変更は `layoutRoot` を通る。
- **動かす・閉じる:** 列の頭のドラッグで動かし（頭の「通知」の文字はクリックを受けず、下の掴み手が受ける。I10b）、離した時に出ている列の 4 か所のうち一番近い隅へ寄せて `prefs.json` の `feedCorner` に書く（11 の 3.1）。寄せて書くのは、ドラッグで位置が実際に変わった時だけ（押して離すだけでは何もしない。片方の列が隠れている時に覚えた隅が書き換わらないため。later-a A2）。頭の右の × で閉じ、`feedHidden` を書く。閉じている間は見出しの番号の四角の右に「通知」（クリックで出し直す。一覧や確認の窓が出ている間は効かない）。閉じている間の出来事はためない（出し直すと「まだ通知はありません」だけ）。四角の点滅だけはする。`feed.toggle`（キーは無し。3.5 の表）も同じ。Esc では閉じない。
  - 列の上のクリックは列のもの（下に素通りしない）。I9b のボタン 3 の場所を足すは、列の上ではポインタの下に足せる物が無い時と同じに断る（`chatPointed` が nil）。
- **薄れて消える:** 1 行ずつ、出てから 6 秒で、1 秒かけて薄れて消える。ポインタを列に置いている間は全部の行が止まり、離れるとそれぞれ残りの時間から続く。ポインタを動かさずに列が縮む・動く・隠れた時は mouseExited が来ないので、置き直した後（`feedPlace`）と追跡の枠を作り直した時に、ポインタの位置（`mouseLocationOutsideOfEventStream`。シナリオでは `feed.pointer`）を列の枠と比べ、外なら止まりを解く（列が隠れた時はいつも解く。I10b）。中なら止める（動かないポインタの下に列が出る・伸びる・寄って来た時。ドラッグの間は見ない。later-a A3）。止めるのは窓が前にある時だけ（裏の間はポインタの位置がホバーではない: 別のアプリの窓が上にあることがあり、追跡の枠の mouseExited も来ない）。前に戻った時（`windowDidBecomeKey`・`appBecameActive` の `feedBecameFront`）に、その時のポインタの位置で決め直す（later-a-b）。タイマーは一番早く来る行の 1 回きりの 1 つだけ（行が無い間・止まっている間は無し）。薄れは Core Animation（`NSAnimationContext`）。シナリオでは列だけの時計（`feed.clock`。`feedTick` で期限の来た行をまとめて動かす）から濃さと外すかを計算する。
- **跳ぶ:** 行のクリックは `slotPress(n)`。選んだ時（true）だけ、その番号の行を全部外す（話している間の断り・2 度押しで入力欄へ、では残す）。番号のキー・見出しの四角・q・⇧Q は `slotChoose` で、チャットの送り先の一覧は `chatPickTarget` で、選ばれた番号の行を外す。`slotAssign` の後は、割り当てた番号と空いた番号（移した時）の両方の行を外す。`slotPress` は `@discardableResult func slotPress(_ n: Int) -> Bool`（I6 と同じ行）: true は slotChoose を呼んだ時（終わった・プロジェクトの無い・viz につながらない道も含む）、false は空の番号・話している間・0.4 秒の 2 度押しで入力欄へ、の 3 つだけ。
- **裏にある間:** `inFront()` が偽の間の出来事はため（新しい 4 つまで）、アプリが前になった時（`didBecomeActiveNotification`）か窓が key になった時（`windowDidBecomeKey`）にまとめて出し、そこから 6 秒を数える。四角の点滅もその時。アプリが前になった時の受け口は I13 と 1 つ（`appBecameActive`。追う側の `followFront` の後に `feedBecameFront`）で、`windowDidBecomeKey` も両方を呼ぶ。
- **見出しの四角の点滅:** 出来事ごとに、その番号の四角を 1 回だけ点滅させる（薄い地と、濃さの 1 回の脈。0.6 秒）。音は鳴らさない。点滅の印は `SlotStrip.flashing` に持ち（`Item` の外）、同じ読みの作り直しでも消えない。作り直した四角には、始めた時からの残りの時間で脈を付け直す（脈は点滅を終えるまで層に残す。選んでいる四角も脈で見える。I10b）。
- 試験: 09 の V2-44（`VFEED`。viz の要らない所）と run-chat の T-FD（12 の 17）、T18 の K-table・K-fps-table、foreign-actions.txt。赤は 09 の V6-29。

### 15.10 押している間話す（I7。chat.talk）

依頼 I の I7（`build/reports/req/I7-spec.md`、改め 4 まで）。チャットのセッションへ声で送る。中身は `ChatTalk.swift`、本物の聞き取りと許可は `ChatTalkReal.swift`。試験は 12 の 18 節（run-chat の T-TK）と 09 の V2-45・V6-30。

- **キー**: chat.talk（global、押している間）。fps は `t`・`T`・`mouse4`、classic は無し（keys.json で付けられる。`t` を付けると mode.tree と組になり、0.25 秒で `LONG` として始まる。0.3 秒の決まりは押した時から数える）。キーはページでだけ効く（チャットの入力欄・一覧の入力欄では `t` は文字）。マウスのボタンは、チャットの入力欄（`page.chat.input`）にいても効く（`KeyMap.press` が `.chat(box: false)` で、ボタンの押しに限って global の押している間の操作を引く。読むだけの箱では効かない。`hit` は今のまま）。
- **取り消しの Esc**: 話している間と文字にしている間だけ、受け口の前の口（`talkCancelPress`。`KeyMap.givesUp`・`KeyMap.freshPress`）で取る。キーは input.cancel のもの（15.12。Esc は外せない。emacs は Ctrl-G、wordstar は Ctrl-U も）で、帯と一覧の文も表から作る。窓（一覧・確認）が出ている間は取らず、窓に任せる（話はそのまま続き、終われば送るか入力欄に入れる。改め 3-2）。README の変えられないキーの Esc に「途中でやめる」。
- **始まらない押し**（その源を `refusedHolds` に入れ、その離し・取り消しは何もしない）: 確認・一覧の窓が出ている（音なし。I2 のまま）、busy（警告音）、別のプロジェクトのタブ（警告音）、文字にしている間のもう一度の押し、話している間の別の源の押し（警告音）、macOS 26 より前・許可が無い・許可を聞く押し（下の許可）。話す 1 回は始めた押しの源（`KeyInput.Source`）を覚え、その源の `HOLD up`・`HOLD cancel` でだけ終わる。⇧V の札が出ている時の押しは、`chatWheelPress` が札を送らずに閉じてその押しを食べる（話し始めない。12 の 14）。
- **変換中のボタン**: 15.5 の I9c の例外（窓が出ていない時だけ）。
- **始める時**: ⇧W・⇧S の送りを終え（`fileStepInterrupt(keep: true)`）、待っているプロジェクトの切り替えを済ませる（`switchSettle.flush()`）。送り先は欄が見せる物（I12m から、欄が閉じていても viz を読むたびと切り替えのたびに作り直されているので、押した時に作り直さない）。一覧に無い送り先（覚えているが一覧に無い工場のセッションなど）は、G の `chatSendBlock` と同じく送り先が無い扱い（改め 3-5）。帯に「→ <番号の頭><name>」。viz を 1 回読み（`talkFetch`）、決めた送り先が受け取れるかだけを直す（送り先は替えない）。
- **話している間に断る物**（警告音。送り先とプロジェクトは押した時のまま）: 番号のキー・⌥ 数字・q・⇧Q（`slotPress` などの頭。`slotChoose` の頭にも守り）、送り先の一覧の選び（`chatPickTarget` の頭。一覧を開けば先にメニューの取り消しが効く）、プロジェクトの切り替え（`settleProject`・`selectProject` の頭）、⇧V の始まり。`chatTalkActive`（I5）は押した時に立て、話す 1 回が終わった時に下ろす（文字にしている間も立てたまま）。
- **離した時**: 押してから 0.3 秒より短い時は何もしない（警告音と「押している間だけ聞き取ります。」）。聞き取った文を、押した時の送り先とプロジェクトへ、離した時の場所を添えて送る（`talkPost`。G の送信の道で、`chatTrySend` は使わない。やりとりの行の頭に「話した文: 」）。送れない時（送り先が無い・受け取れない・アクションの準備中・帯だけの形・文の断り）は、入力欄の末尾に足し（文があれば改行を挟む。⌘Z 1 回で声の分だけ消える。欄が閉じていればフォーカスを取らずに開く）、帯にその理由（G の 6.1 の言葉）。前の送信の結果を待っている間は 1 つだけ待ち（ChatEntry は作らない）、結果の後に、押した時のプロジェクトと送り先で確かめ直して送る（今のプロジェクトとは比べない。欄の送り先と remembered は替えず、結果に渡す before は待ちに入れた時の物。改め 3-3・3-4）。2 つ目からは送らずに入力欄へ。送った結果が failed・undelivered の時は入力欄に戻す（unknown は戻さない。同じ文の 2 度目も送る）。
- **取り消し・届かない離し・長さ**: Esc・アプリや窓を離れた・Mac が眠る・メニューが開いた・⌘ が押された・一覧や確認の窓が開いた・離しが届かない時は送らない。Esc 以外は聞き取れた分を入力欄へ。取り消しは警告音を鳴らさない。離しが届かないかは `KeyInput.stillDown` を 0.5 秒ごとに読み、0.25 秒あけて 2 回続けて押していない時だけ `HOLD cancel chat.talk reason=lost`（RunLoop が eventTracking の間は読まない。改め 3-6）。60 秒で離した時と同じに止める（50 秒から「あと n 秒」）。文字にするのが 5 秒で終わらない・マイクが抜けた・既定の入力が替わった・聞き取りの失敗は、送らずに聞き取れた分を入力欄へ（改め 3-7）。
- **設定**: アプリのメニュー（CodeView）のチェックの付く項目「話した文をすぐ送らずに入力欄に入れる」（キーは無く、動作の表に載せない。prefs.json の `chatTalkToInput`。11 の 3.1）。入っている時は送らずに入力欄の末尾に足し、フォーカスはページに残し、帯に「入力欄に入れました · <chat.sendFromPage のキー> で送る」（KEYTEXT `status.talkToInput`。キーが無ければ「入力欄に入れました」）。話している間の帯は「→ <name> · 離すと入力欄に入れる」（改め 3-9）。
- **聞き取り**: 口（`TalkListener`）は本物（macOS 26 から。`SpeechAnalyzer` と `SpeechTranscriber`、使えなければ `DictationTranscriber`。ja_JP。`SFSpeechRecognizer` では聞き取らない）と台本（シナリオ）。日本語のデータの有無はマイクを開く前に確かめ、見つかればアプリが動いている間覚える（無ければマイクを開かずに警告音と「日本語の聞き取りのデータがこの Mac にありません。」、次の押しでデータだけ確かめ直す。ダウンロードは頼まない。改め 3-10）。マイクの音は口の用意ができるまでためて、頭から流し込む（`TalkPending`。台本の口も同じ物を使う）。マイクが開くのに 0.2 秒より長くかかった時だけ「マイクを開いています…」。音声はファイルにも記録にも残さない。エンジン・タイマーは押した時に作り、話す 1 回が終われば捨てる（時計は `inputClock`）。シナリオでは本物の口・本物の許可を一度も作らない（作ろうとすれば `TALK real-device-in-scenario`、台本が無いまま話し始めれば `TALK no-script`）。macOS 26 より前は警告音と「この macOS では話して送ることができません（macOS 26 から）。」。
- **許可**（`TalkPermissions`。シナリオは偽）: 起動の時には聞かない。初めて 0.3 秒押し続けた時にマイクの許可を OS に聞き（その回は聞き取らず、帯に「許可したら、もう一度押してください。」。許可の窓でフォーカスが移っても取り消しにしない）、マイクを許可した後の次の押しで音声認識の許可を同じく聞く。0.3 秒より前に離せば聞かない（⌥ だけの源でも。改め 3-8）。断られていれば警告音と、システム設定の「プライバシーとセキュリティ」を案内する文（設定を開くボタンは置かない）。Info.plist に NSMicrophoneUsageDescription・NSSpeechRecognitionUsageDescription。build.sh は `-framework AVFoundation -framework Speech` をつなぐ（配置先 14.0 のまま。macOS 26 の物は weak で引く）。
- **帯**（`TalkBandView`）: ページ（コードの面）の下の中央に重ねる（レイアウトは動かさない。幅は文の長さに合わせて 320〜720。spec のページで右の欄が開いている時は、ページの幅から右の欄の幅を引いた所の中央に置き、その幅 −80 を上限にする（右の欄の下のボタンにかからない。later-b））。左から、マイクの記号、「聞き取り中 0:04」→「文字にしています…」、音の大きさの 5 本の棒、「→ <name> · 離すと送る」、聞き取り途中の文（長ければ頭を省く）、「Esc で取り消す」。終わった後 2 秒だけ結果の文。音は警告音だけ。目のような形は使わない。クリックは下へ通す（`hitTest` は nil）。動かす・閉じるは無い。
- **ヘルプ**: chat.talk の行（キーの欄「t マウスのボタン 4 を押している間」、説明「話して、離すと送る（Esc で取り消す）」）と、ボタンがある時の注（KEYTEXT `help.talkWhileMoving`: 動きながら話す時はボタンを使う）。README の fps の表、classic の注、許可と設定の段落。

### 15.11 vim の配置と、続けて押すキー

配置を足す計画（手元だけの `docs/plans/`。git には入れない）の段階 1。キーを順に押す形（`gg`・`]c`・`Space p`）の受け口を作り、3 つ目の配置 **vim** を足した。classic と fps の既定は変えない。既定の配置は fps のまま。emacs・wordstar は 15.12。

- **配置**: `KeyPreset.vim`。表の行は classic の既定を持ち、vim で違う時だけ `KeyDef.vim` を持つ。もとは classic で、vim の動きのキーと、それに押し出される操作だけを動かす。一覧は `docs/keys.md` と README。
  - `g`・`z`・`[`・`]`・Space・Ctrl-W は続けて押すキーの始まりなので、単独ではどの操作にも付けない。
  - 数字だけのキーは空けておく（`10j` のような回数を後で入れるため。0 は行頭）。セッションの番号は Space と数字、チェーンの枠は ⌘ と数字。
  - レビューの判断は Space a・Space d・Space u。1 つのキー（classic の a・d・u）のままだと、`za` の z や Ctrl-D・Ctrl-U の Ctrl を打ちそこねた時に、承認・差し戻し・保留になるため。
  - 終了は ⌘Q だけ（`q` は窓を閉じる）。Ctrl-I と Tab は別のキーとして読む（`KeyEv` が Tab を keyCode で先に見る）。
  - 押し続けた時の繰り返しは、classic と同じく OS のもの（`repeat` は fps だけ）。
- **形**（`KeySeq`・`KeyBind`）: 操作のキーの一覧の 1 つの項目が、キー 1 つか、続けて押すキー。一覧は今と同じ「どれでもよいキー」。書けるのは review・board・global の、押している間でない操作だけ（一覧・確認の窓・入力欄では使えない）。使えるのはキーボードのキーだけで、Esc は入れられない。⌘Q を含むものと、`?` で始まるものは `fixed`。
- **待つ間**（`KeyInput.waiting`）:
  - 最後まで合った時だけ、その操作を 1 回行う。途中では何もしない。
  - 時間切れは無い。時間で切ると、遅れて押した 2 つ目のキーが単独のキーとして効く（z の後の a など）。
  - 続きに無いキーは警告音で、待ちをやめる。そのキーを別の操作として読み直さない。メニューが先に受けるキーはメニューのもので、通常の起動の ⌘Q は待つ間でも 1 回で終了する（D8）。メニューの無いシナリオでは ⌘Q も続きに無いキーで、もう一度押せば終了する。
  - Esc はやめるだけ。マウスを押す・チャットの入力欄にフォーカスが移る・一覧や確認の窓が出る・アプリや窓を離れる・送信の準備中、でもやめる。マウスの押しは、やめた後にいつもどおり効く。
  - 待つ間に、効くキーの違うページになった時（フォーカスがコードにあり、レビューか構成図が前に出た・前から消えた時。`KeyMap.sameKeys`）と、レビューや構成図が別のレビュー・構成図に替わった時（`KeyMap.ownKeys`・`KeyInput.pageChanged`）は、次のキーを取って警告音でやめる（見ていなかったページの承認などに効かないように。先にやめると、次のキーが単独で効いてしまう）。ファイルと差分のように同じキーが効くページの間や、フォーカスが一覧にある時は、フォーカスやプロジェクトが替わってもそのまま続ける。`]p ]p` を速く押すと、1 つ目の切り替え（0.3 秒。15.4）が 2 つ目の `]` と `p` の間に来るが、`p` は替わった先から次へ進む。
  - 一覧で止まった行を開くこと（0.15 秒、`fileStepStop`・`fileStepReleased`）は、待つ間は延ばす。延ばさないと、`]f ]f` を速く押した時に、途中のファイルを開いてしまう。待ちが終われば、次の期限で開く（マウスの押しで終わった時は、15.3 のとおり開かない）。プロジェクト・アプリの切り替えは延ばさない（見出しは替わっているのに前のプロジェクトのままの時間が、いくらでも長くなるため）。
  - 待つ間に来た知らせの文（セッションを追う（15.7）の文と、番号（15.6）の文）は、帯が続きのキーを出していて見えないので、待ちが終わった時に出し、その次のキーで消す。待つ前から出ていた文は、最初のキーで消す。
  - OS の繰り返しは、途中のキーでも最後のキーでも数えない（`gg` は g を 2 回押した時だけ）。修飾だけの押しは待ちをやめない（⌥ だけの board.freeLook は始まらない）。
  - 入力欄にフォーカスがある間は始まらないので、日本語の変換中のキーは取らない。
- **表示**: 待つ間、ステータスバーの左は「g …  Esc でやめる   g 先頭へ   d バインディングへ   t 次のタブ   T 前のタブ」（`KeyHints.waiting`。操作の短い名前は `KeyHints.actionWords`。セッションの番号 10 個は「1〜9・0」にまとめる）。ラベルは、修飾の無い文字だけなら並べ（gg、]c）、ほかは空白で区切る（Space p、Ctrl-W w）。`?` の一覧・画面のヒントにも同じラベルで出る。一覧のいちばん下は、開く前に押した物なら「gg → page.top」、合わなかった時「gx → なし」。一覧を出している間は続けて押すキーは始まらないので、1 つずつ、ページで押した時の物を出す（始まりになるキーは「g … → 続くキーを待つ」、その次のキーは単独の操作）。
- **重なり**（`KeyMap.seqConflicts`）: 続けて押すキーの始まりが、同じページで探す別のキー（単独のキー・押している間のキー・短い並び）と同じなら、両方は使えない。keys.json に書いた方が勝ち、両方書いたなら表で先の方が勝つ。両方が keys.json のものを先に解く（負けて外れるキーのために、配置の既定が外れないように）。文は 3.5.6。配置の既定どうしは `KEYCHECK sequences ok`、表示の名前の抜けは `KEYCHECK sequence-words ok` で見る。
- **新しい操作**（classic・fps の既定は無し。どの配置でも keys.json で付けられる）:
  - page.halfDown・page.halfUp: コードは見えている高さの半分だけ送り、カーソルは、画面の中の同じ高さに来た行へ移る（行数では数えない。折り返した行は何段にもなるため）。カーソルが見えていない時（ホイールで送った後）は、近い側の端にあるものとして数える（上の端にかかる長い行にカーソルがある時も、上の端）。段が 1 つも残らず隠れかけた行には付けず、その下の行にする。それ以上送れない端では、残りの分だけカーソルが動き、最後は最初・最後の行に着く。spec の表示と構成図は面だけ送り、選択は動かない。左の一覧・右の列は、見えている行の半分だけ選択が動く（行の高さは行ごとに違うので、見えている行を数える。左の一覧で開くのは ↑↓ と同じく止まった時）。
  - fold.open・fold.close: 開いている・閉じている時は何もしない。一覧の fold.close は、閉じる物が無い行では、その行が入っているフォルダを選んで閉じる。
  - session.list: 15.8 の一覧を、離しても閉じない形で開く。
- **試験**: T18 の 23（`K-vim-*.txt`。グリッド・表・文言に加えて、`KEYSEQ` はキーの受け口だけ、`KEYLIVE` は窓を通した動き）と 24（`K-seqs.txt`。keys.json に書いた続けて押すキーの問題）、V2-46 の `VHELP-vim`。

### 15.12 emacs と wordstar の配置

計画の段階 2 と 3。4 つ目の **emacs** と 5 つ目の **wordstar** を足した。classic・fps・vim のキーと文は変えない。どちらも classic から違う所だけを `KeyLayouts`（`Sources/KeyLayouts.swift`）に持ち、続けて押すキーの受け口は 15.11 のもの。一覧は `docs/keys.md` と README。

- **表の決まり**:
  - そのエディタのキーで、CodeView に同じ働きの操作が無いものは、空けておく（押すと警告音）。別の操作を付けると、手が覚えているキーで場所を失ったり、何かが黙って変わったりするため。例外: Ctrl-C（emacs）と Ctrl-O（wordstar）の後は CodeView の物。Ctrl-X・Ctrl-K・Ctrl-Q の後でも、一覧を出す・履歴を進むだけの物（Ctrl-X f、Ctrl-K e・o・l・t、Ctrl-Q g・n）は、そのエディタでの意味が違っても付ける。ページでは、操作の無い Ctrl・⌥ の文字は窓が取って警告音にする（`KeyMap.keepsCtrl`。keys.json で canvas の操作に付けたキーは、フォーカスが図にある時は図へ渡す）。渡すと、本文の view が macOS の Ctrl のキー（Ctrl-V で 1 ページ下など）で本文を動かすため。
  - よく押す Ctrl・⌥ のキーの文字を、単独で、離れる・決める・閉じる・印を付ける操作に付けない。Ctrl を押しそこねると、その文字だけが入るため（emacs の `x`・`c`・`n`・`p`・`.`・`,`、確認の窓の `c`）。レビューの判断と終了は必ず 2 つのキー。
  - 番号はどちらも、セッションが前置きのキーと数字、チェーンの枠が ⌘ と数字。
- **emacs**: Ctrl-X はファイル・タブ・欄、Ctrl-C は CodeView の物（画面・構成図・レビュー・セッション・チャット）、⌥G は行と次に見る所、⌥ が M-。Space と Delete は 1 画面送り（Emacs の読むだけの画面と同じ）なので、開閉は ⇧Space。board.freeLook は ⌥ だけの形にせず `I`（⌥ はここでは半分のキーの前に押す物のため）。
  - 入力欄のある一覧では、Ctrl-N・Ctrl-P・Ctrl-S・Ctrl-R（行。ファイル内検索の窓では Ctrl-S・Ctrl-R は打った語を探す）と Ctrl-G（閉じる）が一覧のもので、ほかの Ctrl のキー（Ctrl-A・E・F・B など）は入力欄の編集。チャットの入力欄では Ctrl-G だけ。確認の窓では、どの操作にも無い Ctrl のキーは何もしない。
- **wordstar**: Ctrl-Q は端への移動と検索、Ctrl-K はファイルとタブ、Ctrl-O は CodeView の物。隣のタブとファイルは `.` と `,`（Ctrl-→・Ctrl-← は macOS が先に取る）。2 つ目のキーに `u` は使わない（Ctrl-U がやめるキーのため）。
  - 2 つ目のキーは、Ctrl を押したままでもよい（`KeyPreset.ctrlMayStay`・`KeyMap.goesOn`）。書いてある形を先に見て、無ければ Ctrl を外した形。ただし review.approve・review.sendBack・review.hold・app.quit・chat.sendFromPage・editor.open は、書いてある形だけ（`KeyMap.noCtrl`。Ctrl-K を押したのを忘れて Ctrl-X で下へ行こうとした時に、終了しない）。tab.close は受ける（`^K^D` は WordStar の手の形で、⇧⌘T で戻せる）。
  - 入力欄のある一覧では、Ctrl のキーのうち、閉じる物と次・前の一致の物だけが効く（`KeyMap.actsInField`）。残りは入力欄の編集のキー（Ctrl-E は行末）。
- **Ctrl・⌥・⌘ の付いた文字**（`KeyMap.ownCtrl`。emacs・wordstar だけ）: 確認の窓と一覧で、どの操作にも付いていない時に、文字だけのキーとして読み直さない。読み直すと、リンクの確認の窓で文を選ぼうとした ⌘A が `a`（「次回から確かめずに開く」の印。ずっと残る）になる。
- **input.cancel**（scope は新しい waiting）: 続きのキーを待っている間・話している間・よく使う文の札が出ている間にやめるキー。その間だけ引く。Esc は外せない。⇧ を押したままでも同じ（`M`・`V` を押している間は ⇧ が下がっているため。`KeyMap.gives`。打ったままで合わなければ、小文字にして ⇧ を外してもう一度見る）。keys.json の続けて押すキーが、2 つ目からのキーにそのキーを持つ時は、続きが先。keys.json で input.cancel に付けたキーを、2 つ目からのキーに持つ配置の既定の続けて押すキーは外し、`?` の一覧に知らせる（conflict-default。emacs で `ctrl+c` を付けたら `Ctrl-X Ctrl-C` は終了にならない）。フォーカスがチャットの入力欄にある間は、話すのをやめるのは Esc と ⌘・Ctrl の付いたキーだけで（文字と Enter は入力欄のもの。`givesUp(_:typing:)`）、帯の文もその中の最初のキーを出す。
- **page.down・page.up**: 15.11 の半画面送りと同じ決まりで、コードと一覧は見えている高さから 2 行を引いた分だけ（`CodePane.turnPage(_:whole:)`・`NavOutline.pageRows`）、spec の表示と構成図は高さの 9 割だけ送る（`SpecCanvas.turnPage`。PageUp・PageDown と同じ）。
- **find.forward・find.backward と窓の中の overlay.findNext・overlay.findPrev**:
  - 1 回目は窓を出す（上への時は題が「ファイル内を探す（上へ）」で、Enter も上へ）。窓の中でもう一度押すと、打った語を探して窓を閉じる。何も打っていなければ警告音で、窓は出たまま。一致が選ばれている所から始めた時は、その次の一致へ。
  - 続きになるのは、この 4 つで動いた検索のすぐ次の押しで、同じページの時だけ（`searched` に、押した回数 `pressNo`・ページ・始めた場所・この 4 つのものか）。`pressNo` はキーの押し（押し続けは数えない）・ボタン・クリックで 1 つ進む。続けて押すキーは全部で 1 つ。変換中のキーは数えない。
  - page.cancel は、動いた検索（窓の Enter・find.next・find.prev も）の直後だけ、始めた場所へ戻す（カーソルとスクロール。スクロールは、いちばん上に見えていた行とその高さで合わせる（`CodePane.putLine`。折り返す本文の高さは、描くまで見積もりで、スクロールの数だけで戻すと、一致の所に残ることがあったため。12-12 に測った）。図では選択（無しへ戻る時は、矢印で選び直す部品も）・縦横のスクロール・折りたたみ。間に縮尺が変わっていたら、選択が見える所まで）。検索を続けた時は、最初に始めた場所。その間に図や本文が作り直されていたら、始めた場所は分からないので、戻さない（構成図では選択を外し、ほかは警告音）。1 つも見つからなかった検索の後は続きにしない。
- **tab.list**: 開いているタブの一覧。`CodeDoc.visitedAt` の新しい順で、今のタブは最後（開いてすぐ Enter で直前のタブへ）。絞り込みは、名前に含む・パスに含む・名前の文字が順に並ぶ、の順。選んだ時は、そのタブ（`CodeDoc.tab`。中の document が入れ替わっても引き継ぐ）か、同じページとプロジェクトのタブを開く（一覧を出している間に作り直されることがある）。無くなっていれば警告音。
- **続けて押せるキーの帯**（`SeqBand`。全部の配置）: 続きのキーがステータスバーの行に入りきらない時は、0.4 秒後に、行の上に重ねて全部を並べる（キーと言葉は切らず、入らない物は次の段へ）。その間、行はやめ方だけ。待つのは、続けて速く押す手に見せないため。待ちが終われば消える。クリックは下へ通す。終わりでないキーは「p … プロジェクト ほか 4 つ」と 1 回だけ出す。
- **`?` の一覧**: emacs・wordstar では幅 1080（ほかは 820）で、文は配置の最初のキーを出す。説明の中の続けて押すキーは途中で折り返さない。高さは、開いた時・窓の大きさが変わった時・いちばん下の行が変わった時に測り直す（`fitHelp`）。窓の高さに入りきらない時は、窓に入る高さにして、↑↓（overlay.up・overlay.down）とホイールで送り、下の行に「↑↓ / j k で送る」が付く（全部の配置）。wordstar は、配置の 1 行の下に「2 つ目のキーは、Ctrl を押したままでも効きます（レビューの判断・終了・エディタで開く を除く）」。
- **別のプロジェクトのタブ**（2.6）: 足した操作はどれも許す側（overlay.findNext・findPrev、input.cancel、page.down・up・cancel、find.forward・backward、tab.list。タブの中だけで済むか、どのタブにも同じに効く）。
- **試験**: T18 の 25、V2-46 の `VHELP-emacs`・`VHELP-wordstar`、run-chat の T-TK-LK（話している間・よく使う文の札を Ctrl-G・Ctrl-U でやめる）。
