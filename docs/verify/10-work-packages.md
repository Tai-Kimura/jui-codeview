# 10 作業単位（実装の単位と順番）

この章は、9 つの作業単位（R・V1〜V4・L1〜L4。00 の 5 節の表）それぞれについて、範囲、仕様が書いてある章と節、依存、並行して進められるもの、前提とする決定、先に確かめる「要試作」と担当、完了の条件、レビューする人に引き渡す物をまとめる。あわせて、ビューアの側（V1〜V3）が共有サンプルと雛形だけで、ツールチェーンの側（L1・L2）の完成を待たずに進められる順番と、リリースの決まりを示し、設計者が出した答え（5 節）と、どの章にも書かれていなかったが実装に要る物（6 節）を記録する。実装の取りまとめ役はこの章で割り当てを決め、設計者はこの章の「完了の条件」と 09 の一覧で受け取る。

## 1. 全体の依存

```
R --+--> V1 --+--> V2 --+
    |         |         v
    |         +-------> V3 --> V4 <-- L3
    +--> L1 --> L2
    +---------> L2

L1, L2 --> L4（本体）
L3, V4 --> L4（レビューの指示の節）
```

矢印の元が先に要る。図の矢印の一覧:

| 先に要る | 後 | 要るもの |
|---|---|---|
| R | V1 | Swift の記録の読み方、共有アプリ、記録の雛形 |
| R | L1 | `verify/record.py`、`verify/proc.py` の `run_native`・`capture`、スキーマ、サンプル |
| R | L2 | `verify/record.py`、スキーマ、サンプル |
| V1 | V2 | `VStore.load`・`isStale` とモデルの型 |
| V1・V2 | V3 | V1: ツリーを引数に取る `VStore.build`、`VChangeRef`。V2: `DocView.review` の載せ方、マークの描画、`openBoard` |
| V3 | V4 | `VReview`・`VReviewItem`・`VChange`・判断、`review.json` の `actions`、05 の 1.3 の型と規則の関数 |
| L3 | V4 | 通信の形式（08 の A2・A3 のリクエストとレスポンスの形）と共有の事例のファイルだけ。L3 の完成は待たない |
| L1 | L2 | `proc.py`・`runners.py`・`source_scan.py`・`inputs.py`・ロック・設定の読み込み |
| L1・L2 | L4 の本体 | L1・L2 を含むツールチェーンのリリース（`<VERIFY_RELEASE>`） |
| L3・V4 | L4 のレビューの指示の節 | L3 を含むツールチェーンのリリースと、V4 がビューアの `main` に入っていること |

- V1〜V3 は R のサンプルと雛形だけで進み、L1・L2 を待たない。V4 は 08 の A16 の取り決めと共有の事例のファイルがあれば、L3 の完成を待たない。
- リポジトリは 4 種類: ビューア（R の一部・V1〜V4）、ツールチェーン（R の一部・L1・L2・L3。viz とプラグインを含む）、スキーマの正本のリポジトリ（R のスキーマとサンプルの正本）、エージェントの手順書のリポジトリ（L4。ツールチェーンのリリース手順が同期させているものすべて。どれかは取りまとめ役が決める。5 節の Q29）。

## 2. 作業単位ごと

「節」は、その作業を決めている章と節。「完了の条件」は、09 の 5 節のその作業単位の番号がすべて合格であることに加えて満たすこと。「前提とする決定」は 00 の 8.1 の I の番号、00 の 8.2（記録の形式の変更）と、この章の 5 節の Q の番号で、どれも答えが出ている（未決のものは無い）。

ビューアの作業単位（R・V1〜V4）は、どれも 00 の 7.2 の「既存のシナリオの行が変わらない」確認（共有の fixture のリポジトリで `SPEC`・`ATTR`・`API`・`KEYS` を、その作業単位を入れる前と後のビルドで流して比べる。前のビルドには新しいオプションを渡さない。続けて `SPEC1`（`SPEC1_FILE=mid`）を同じ設定で前後に流し、`footprint_mb` の差が ±1 MB 以内（00 の 7.2、09 の V2-16））を完了の条件に含む。ほかの 8 個のシナリオ（`S1`〜`S5`・`S5x`・`WAIT`・`ALL`）は実在のプロジェクトを指す手元の設定で流すもので、実装の担当は流さず、設計者が受け取りのときに流す。

### 2.1 R — 記録の形式

| 項目 | 中身 |
|---|---|
| 範囲 | スキーマ `verify-record.schema.json`、01 の 11 節の共有サンプルの全部、Python の `verify/record.py`（置き場所・書き込み・検査・ハッシュ・名前の対応）、`verify/__init__.py`、`verify/proc.py` の `run_native` と `capture`（下の「`proc.py` の取り決め」）、`NOT_A_TOOL` への 06 の 6.7 の 1 行、Swift の `Sources/VerifyRecord.swift` のうち記録 1 つの読み方（型、`VStore.base`・`key`・`locate`・`read`・`freshness`・`selfTest`）、`--verify-dir`、`VERIFYTEST`、写しを比べる仕組み（`tools/check-verify-fixtures.py` の、スキーマの正本と比べる形と `--app`）。Swift の `VStore.locateCheck` と環境変数 `VERIFYLOCATE`（`Sources/main.swift`）、`tools/check-verify-locate.py`（01 の 14.3）、strict な読み手 `VJSON`（01 の 13.2）。加えて、共有アプリ `tools/fixtures/verify-app` とツールチェーンの写し、`tools/verify-fixture.py`、記録の雛形（V1・V2 が最初の日から要るので R に入れる）、共有アプリの「生成」のファイルを最新に保つ試験 `test_tools/tests/test_verify_app_fixture.py`（09 の 2.2） |
| 節 | 01 の全部。02 の 11.1・11.2。09 の 1〜4 節 |
| リポジトリ | スキーマの正本のリポジトリ、ツールチェーン、ビューア |
| 依存 | なし（最初に始める）。共有アプリの「生成」のファイルは、開始のコミット（7 節）のツールチェーンの生成器で作る |
| 並行 | Python の側と Swift の側は別の人が同時に進められる（突き合わせは `vectors.json` と `expect.json`） |
| 前提とする決定 | I1・I2・I3・I4・I5・I6・I7・I24・I28、00 の 8.2 の 5 項目（入力の役割 `unit-test`、`responses.openapi`、`default` のレスポンスを入れない、`killedBy` の 2 つの形、`../` で始まる `inputs.files[].path`）。Q1・Q2・Q3・Q8・Q22・Q23。スキーマ・サンプル・01 の 14.2 の期待する出力は、これらで改訂した 01 に従う |
| 先に確かめること | 01 の 15 節の試作（R-P1）。09 の 9 節の T2（生成器が共有アプリを束縛できるか） |
| 入れる順 | 01 の 10 節の 1 → 2 → 3（正本にサンプル → ツールチェーンに写しとコード → 正本にスキーマ）。ビューアの写しは 2 と同時でよい |
| 完了の条件 | 09 の R-1〜R-11。ただし R-6 のうち 01 の 1.3 の例 5 と 1.4 の文の修正は設計者が行い（6 節の G14）、R の担当は、試作の結果に合わせて 01 の 14.1 の T17 の `pytest.skip` を外し期待を結果に合わせること（09 の R-6）と、結果の報告まで。`VERIFYTEST` の出力が 01 の 14.2 の期待する出力の全行と 1 文字ずつ同じ。`python3 tools/check-verify-fixtures.py --app <ツールチェーンのチェックアウト>` が `OK: <n> file(s) byte-identical`（`<n>` は `find tools/fixtures/verify-app -type f \| wc -l` の値）を出して終了コード 0（09 の R-8）。`python3 tools/verify-fixture.py build/fixtures/verify --case all` が `hash7.*` の行を 6 つ（`register`・`_app` × 3 プラットフォーム）出す（09 の R-9）。`python3 -m pytest test_tools/tests/test_verify_app_fixture.py -q` が緑（09 の R-10）。09 の R-11（`tools/check-verify-locate.py` が `OK: 5 case(s) agree`）。ツールチェーンの既存の試験の全件が緑（`jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py` を含む） |
| 引き渡す物 | 3 つのリポジトリの変更。R-1〜R-5 の出力の写し。試作 2 つの結果（問い・実行したコマンド・出力・採った分岐）。01 の 14.2 の期待する出力と、実際の出力の比較 |

**`proc.py` の取り決め。** 06 の 6.2 は、`verify/` の中でプロセスを起動する文を `run_native` の中の `subprocess.Popen` 1 つだけにし、`capture` は `run_native` を呼ぶ形と決めている。`record.py` の git の呼び出しは `capture` を通す（01 の 1.2）ので、R が次を置く。

1. `verify/__init__.py`（空）と `verify/proc.py` の `NativeResult`・`run_native`・`_kill_group`・`_LIVE`（06 の 6.2 の手順のまま）。
2. `capture(argv, *, cwd=None, timeout_sec=120)`。R の時点では実行ごとの一時ディレクトリ（06 の 6.1）が無いので、`tempfile.mkdtemp(prefix="jsonui-verify-capture-")` で作ったフォルダに `0.out`・`0.err` を書かせて読み戻し、`finally` でフォルダを消す。L1 は、実行ごとの一時ディレクトリを作るコマンド（`verify run`・`verify status`。06 の 6.1）が `set_run_dir` を呼んだ後だけ、書き先を `<run>/capture/<n>.out|err`（`n` は 1 から）に替える（`set_run_dir` は 01 の 13.1 の `CAPTURE_DIR` を入れるだけ）。それ以外（`locate_store` を単独で呼ぶ試験など）は R の形のまま残す。
3. `jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py` の `NOT_A_TOOL` に、06 の 6.7 の 1 行をそのまま足す。この試験は起動の文と一覧を両方向で比べるので、`run_native` を置くのと同じコミットで足す。L1・L2 は `NOT_A_TOOL` に足さない（起動の文を増やさない）。

### 2.2 V1 — ビューア: モデル

| 項目 | 中身 |
|---|---|
| 範囲 | `Sources/VerifyRecord.swift` の残り（`VStore.configure`、アプリごとの置き場所、記録とハッシュのキャッシュ、入力の照合、`responses.openapi` による API のレスポンスの鮮度の判定（合わなければ API の四角だけが未計測）、画面テストの結果）、`Sources/VerifyModel.swift` の全部（`VFiles`、型、spec からの構造、テストのファイルの走査、判定、鮮度、デバッグ出力、シナリオ `VMODEL`）、`--results-dir`、`JApp` の 4 項目、`specHasPath` の切り出し（02 の 1.3）。試験の駆動 `tools/run-verify.py`（09 の 5.2。標準ライブラリだけ）、`tools/run-verify.sh`（引数を `run-verify.py` に渡すだけ。`model` の部分）、V1 の期待のファイル `tools/fixtures/verify-app-expected/V1-*.txt` |
| 節 | 02 の全部。型の名前は 02 の 3 節を正とする（00 の I11・I12） |
| 依存 | R（Swift の読み方と共有アプリ・雛形） |
| 並行 | V2 の描画の語彙（03 の 4 節）と試作 V2-P1、V3 の git の読み取り・列挙・セッション（04 の 3〜5 節）、L1・L3 とは独立 |
| 前提とする決定 | I5・I11・I12・I13・I23・I25・I26・I27・I28、00 の 8.2。Q2・Q16・Q17・Q18・Q19・Q22・Q23・Q33・Q34。`excluded` の数は Q17 の規則（`by: "unit"` は数えない）で、09 の V1 の期待値はこの規則で改訂した 09 の値を使う |
| 先に確かめること | 02 の 12 節の試作 1（V1-P1。型を決めた直後）と試作 2（V1-P2。鮮度の見直しを入れた直後） |
| 完了の条件 | 09 の V1-1〜V1-24。メインスレッドで sha256・ファイルの走査・git を呼んでいない: 02 の 8.1 の表の `VStore.queue` の行の仕事をする関数（spec の読み込みと合成、`locate`、記録の読み込み、sha256、テストのファイルの走査、結果のフォルダの読み込み、判定、`isStale` の stat）を名前で挙げ、それぞれの呼び出し元をコードで辿って、`VStore.queue` に渡した閉包の中か、`VStore.build`（02 の 8.3。それ自身が `VStore.queue.sync` で呼ぶ）の中だけであることを確かめる。報告に、関数ごとの呼び出し元の一覧（`ファイル:行`）を入れる。ビューアが何も書いていない（V1-18） |
| 引き渡す物 | 変更、標準出力を出す V1 の試験すべて（V1-1〜V1-17・V1-20〜V1-24）の出力（場合ごとに 1 ファイル）、試作 2 つの計測の行、`VWORK` の値、上の呼び出し元の一覧 |

### 2.3 V2 — ビューア: 構成図・部品の詳細・凡例

| 項目 | 中身 |
|---|---|
| 範囲 | `Sources/VerifyBoard.swift`・`VerifyPart.swift`・`VerifyLegend.swift`。ページの種類 `DocView` と `pageKey`、履歴 `PagePos`（03 の 2.5）、`openBoard(app:screen:selectPart:row:change:changedOnly:record:)`（00 の I16 のシグネチャ）、キー（下）、`Pal.v*`、`SPrim` の追加、右の欄 `VerifyPanel`、文言 `VText`、シナリオ `VBOARD`・`VPART`・`VLEGEND`・`VKEYS`・`VSTALE`・`VRACE` と計測用のシナリオ `V1`（03 の 10.1）、`tools/run-verify.sh` の `ui`・`perf` の部分（03 の 10.4）、V2 の期待のファイル `tools/fixtures/verify-app-expected/V2-*.txt`。変更のレビューのための入口（`DocView.review`、`reviewKey`・`reviewRail`・`revealReviewInNav` の空の関数）もここで置く。試験用の `VScenarioChange`（09 の 3.4） |
| キー | 足すキーは 03 の 3.3 の一覧のとおりで、`g`（構成図を開く・閉じる）、`l`（凡例）、`T`（テストへ）、`f`（変更箇所のみ表示）、`>`・`<`（次・前の、タグのある部品・行）、`H`・`L`（構成図の横のスクロールの左端・右端）。ほかに、`a`・`d`・`u` の枝（レビューのページでだけ `reviewKey` を呼ぶ。中身は V3。03 の 3.2）を足す。これらのキーは K（2.10）で 03 の 3.5.2 の表の既定になった。新しいキーは 03 の 3.5.2 に足し、既定はその探す道で使われていないこと（T18 の `KEYCHECK duplicates`・`planned-free`）。既存のキーの意味は変えない: `v`（`toggleDiffView`、`:1267`）、`.`・`,`（`nextChange`、`:1262-1263`）、`0`・`$`（行頭・行末、`:1276-1277`）は今の割り当てのままで、V2 は `toggleDiffView`・`nextChange` と `0`・`$` の枝に検証ページのための動きを足さない。構成図の `g` はタブを閉じる。構成図と部品の詳細の `m` は何もしない（警告音。`toggleSpecView` の `guard` に `d.view == .file` を足す）。`openHelp` の一覧と README のキーの表に、この形で入れる |
| 節 | 03 の全部。09 の 3.3〜3.5 |
| 依存 | V1（`VStore.load`・`isStale` と型）。ただし 03 の 4 節（色・マーク・箱の描き方）と 7 節（凡例）は、V1 の型が決まる前に始められる |
| 並行 | V3 の列挙・差分・項目の規則（画面を描かない部分）、V4 の `httpSend`・`runProc`・偽の受け口 |
| 前提とする決定 | I11・I12・I13・I14・I15・I16・I17・I25。Q5・Q6・Q7・Q16・Q17・Q19・Q20・Q21・Q33・Q35。Q6 のうち V2 が持つのは、タグなしで開く形と `VScenarioChange` まで。spec から開いた構成図に、そのチェックアウトの「未コミットの変更」を渡すのは V3（2.4） |
| 先に確かめること | 03 の 12 節の P1（V2-P1。最初に）、P2（V2-P2。5.4・5.5 を作った時点）、P3（V2-P3。横のスクロールを入れた時点で、ウィンドウを出して手で） |
| 完了の条件 | 09 の V2-1〜V2-35（V2-24・V2-25 は後の宿題で、V2-26 は 11 の 5g で、V2-27 は 03 の 6.2 の見出しの直しで、V2-28 は 03 の 4.2 の人が書いた文の記号で、V2-29 は 03 の 6.8 で、V2-30 は 11 の 5h で、V2-31 は 11 の 5i で、V2-32 は 11 の 5j で、V2-33 は 11 の 5j.10〜5j.16 で、V2-34 は 11 の 5k で、V2-35 は 03 の 2.8 のチェーンの覚え（宿題 6）で足した）。日本語の文字列が `enum VText` の外に無い: `VText` はファイルの最上位に `enum VText {` で始まる行として置き、閉じかっこ `}` を行頭に置く。ソースのコメントは英語で書き、この 3 ファイルではコメントにも日本語を書かない（画面の語は `VText` の識別子で指す）。次のコマンドの出力が 0 行であること |
| 引き渡す物 | 変更、`build/verify-results.jsonl`、静止画（暗い・明るい）、`vState`・`vDump` の出力、V2-P1〜V2-P3 の結果、03 の 14 節の「モックと違う所」を静止画のどれで確かめられるかの対応表 |

日本語の確認のコマンド（ビューアのリポジトリの一番上で）:

```sh
perl -CSD -ne '$in = 1 if /^enum VText\b/; print "$ARGV:$.: $_" if !$in && /[\p{Han}\p{Hiragana}\p{Katakana}\x{3000}-\x{30FF}\x{FF00}-\x{FFEF}]/; $in = 0 if $in && /^\}/; if (eof) { $in = 0; close ARGV }' Sources/VerifyBoard.swift Sources/VerifyPart.swift Sources/VerifyLegend.swift
```

`close ARGV` でファイルごとに行番号を 1 から数え直す。文字の範囲は、漢字・ひらがな・カタカナに加えて全角の記号（`・`、`（`、`「` など）を含む。

### 2.4 V3 — ビューア: 変更のレビュー

| 項目 | 中身 |
|---|---|
| 範囲 | `Sources/VerifyReview.swift`。`gitRead`、変更の列挙（ブランチの変更・未コミットの変更・未プッシュのコミット（T）の 3 種類。取り込み済みのブランチは出さない。00 の 3.4）、作成セッションと依頼内容（依頼内容 = その変更の最初のコミットより前に、作ったセッションが受け取った最後の指示。種類と時刻を添え、見つからなければ「依頼内容は見つからない」。トランスクリプトの走査の変更）、左の一覧の節、`VTree`（`VFiles` を満たす。`sha256` は秘密らしい名前のファイルもハッシュを取る。00 の I22）、spec の差分、項目の規則と文、ページ、`review.json`（`VReviewStore` の `actions(project:changeKey:)`・`setAction(project:changeKey:_:) -> Bool` と、変更ごとの値の下の `"actions"` を含む。00 の I19）、`VChange.target`（00 の I20）、spec から開く構成図の入口（`toggleBoard`・`openBoard`）に、そのチェックアウトの「未コミットの変更」を `change:` として渡すこと（Q6）、シナリオ `REVIEW`・`REVIEW0`、`tools/review-fixture.py`・`tools/run-review.sh`、`--transcripts-dir`、`Options.stateDirGiven`、`Options.noActions` と `case "--no-actions"`、新設の `transcriptsRoot`（`Sources/Model.swift`）。既存の画面の「ワークツリー」3 か所（`Sources/Nav.swift:554`・`:665` の札、`Sources/Code.swift:595` の注記）とコメントの中の語（`Sources/Base.swift:102`・`:246`）を `worktree` に直す（00 の I21）。`Sources/VerifyActions.swift` を新設し、05 の 1.3 の型（`VVerb`・`VPrimary`・`VMergeFlow`）と規則の関数 `vPrimary(kind:blockers:undecided:fix:flow:merged:)`・`VPrimary.label`・`verb`、05 の 10.1 の `vMergeFlow`・`vCachedFlow`・`detectFlow`・キャッシュの表 `flowCache`（git は `gitRead`）、グローバルの閉包 `vFlowStored`・`vFlowNote` の宣言、仮の中身 `MainController.reviewAction`・`reviewPrimary` を置く（下の「V3 だけの版のボタン」）。`tools/check-excerpt-rule.py`（04 の 14.2 の試作のための読み取りだけのスクリプト）。`tools/measure.py:21` の `STATE` を `os.environ.get("MEASURE_STATE") or os.path.join(BUILD, "state")` にする 1 行（04 の 12） |
| 節 | 04 の全部。05 の 1.3・10.1。型と入口の名前は 00 の I12・I16・I17・I19・I20 |
| 依存 | V1（ツリーを引数に取る `VStore.build`、`VChangeRef`）、V2（`DocView.review` の載せ方、マークの描画、`openBoard`） |
| 並行 | 04 の 3〜5 節（git・列挙・セッション）は V1 と並行。7 節（レビューの組み立て）は V1 の後で、V2 と並行。6 節（左の一覧）と 8 節（ページ）は V2 の後。V4 とは、V3 が置く 05 の 1.3 の型と規則の関数を先に合わせれば並行できる |
| 前提とする決定 | I12・I15・I16・I17・I18・I19・I20・I21・I22・I28。Q5・Q6・Q7・Q9・Q10・Q11・Q12・Q14・Q15・Q33・Q36 |
| 先に確かめること | 04 の 14.1（V3-P1。`VTree` を作った直後）。04 の 14.2（V3-P2）は L1 の後に設計者が行う（4 節）。それまでは 04 の 8.5.1 のまま進める |
| 完了の条件 | 09 の V3-1〜V3-14。ただし V3-9 のうち 04 の 14.2 は除き、段 5 で別に確かめる（3 節）。V3 だけの版では、押せるボタンを押すと警告音だけが鳴り、送信もマージも起きない（`--no-actions` の有無によらない）。`seen.json` の読み書きが変わっていない: 開始のコミットとの `git diff -U0 <開始のコミット> -- Sources/App.swift` に、`loadSeen`・`seenDate`・`markSeen`（今の `Sources/App.swift:858-871`）の中の差分が無い。その直前の `// MARK: seen.json …`（`:857`）のコメントの 1 行だけは、`review.json` も書くようになったことに合わせて直してよい |
| 引き渡す物 | 変更、変種ごとの標準出力と `REVIEW CHECK OK` の行、`build/results.jsonl`、静止画、14.1 の計測、`broken` の変種の期待値を規則と照らした記録、V3-P2 の手順と照合のスクリプト（4 節） |

**V3 だけの版のボタン（00 の I18）。**

1. ボタンの種類・文言・押せる／押せないは、05 の 1.3 の規則だけで決める。V3 が `Sources/VerifyActions.swift` に型と規則の関数 `vPrimary(kind:blockers:undecided:fix:flow:merged:)` を置き、V3 のページは `reviewPrimary(r)` を通して使う（V3 の中身は `merged: nil`。V4 が記録から `merged` を入れる形に置き換える）。
2. `flow` は V3 が置く `vMergeFlow`（05 の 10.1）で決める。V3 だけの版でも、ブランチの変更が `確かめている…` のまま止まらない。判定のキャッシュの表も V3 の側に置き、V4 は `vCachedFlow(repoDir:)` を読む。
3. V3 だけの版で押せるボタンを押すと警告音だけ（`reviewAction` の中身は `NSSound.beep()` と、シナリオでの `say("REVIEW action <fix|merge-request|merge> (not in this build)")`。ダイアログは無い）。`--no-actions` でも文言は変えず、「（--no-actions）」を付けない。
4. 04 の 13.4 の `button=`・`enabled=` の期待値は、最初からこの形で書く。V4 が変えるのは押した後の動きだけで、期待値の文言は変わらない。

### 2.5 V4 — ビューア: 送信とマージ

| 項目 | 中身 |
|---|---|
| 範囲 | `Sources/VerifyActions.swift` の残り（V3 が置いた型・規則の関数・`vMergeFlow` の後ろに足す）。viz の置き場所と `server.json` の読み方、`httpSend`、`runProc`、`VGit`、指示文、送信先、確認ダイアログ `VConfirm`、送信と到着の確認、マージの前提・実行・確かめ・失敗、`--no-actions` の意味（送信とマージをしない。オプションの項目と `case` は V3 が置いてある）、シナリオの安全装置、README（05 の 12 節）、`tools/fake_viz.py`・`tools/run-actions.py`、指示文の期待値 `tools/fixtures/actions/*.txt`、共有の事例の写し `tools/fixtures/actions/review_send_cases.json`（正本は L3 が段 1 で置く）、`tools/check-verify-fixtures.py` の `--cases`、シナリオ `VSEND`・`VMERGE`。シナリオ `VPRIMARY`（05 の 14.3）。`run-actions.py` の `--repo` と場合 `e2e-send`・`e2e-merge`（05 の 14.1・14.9。流すのは段 7 の E-10）。V3 のファイル `Sources/VerifyReview.swift` への追加（05 の 2.2: ボタンの下の状況の 1 行と `buildReviewVisual` の引数 `status`、`actions.onChange` の受け口 `reviewActionChanged`、シナリオ `REVIEW` の `act` の後を `keys`・`pick` で進めること）と、V3 の仮の中身 2 つ（`reviewAction`・`reviewPrimary` の本体）の置き換え |
| 節 | 05 の全部。08 の 0.2・A2・A3・A16 |
| 依存 | V3（`VReview`・`VReviewItem`・`VChange`・判断、`review.json` の `actions`、05 の 1.3 の型と規則の関数）。L3 は通信の形式（08 の A2・A3 と共有の事例のファイル）だけが要る。本物の口は 09 の L4-2 の筋書きまで要らない |
| 並行 | `httpSend`・`runProc`・`VGit`・`VConfirm`・偽の受け口は、V3 と並行して作れる（入力は 05 の 4 節の型で、試験は設定から与える） |
| 前提とする決定 | I15（`Pal.actFill`・`Pal.actFillText` は作らない。黒いボタンは `Pal.fg` と `Pal.bg`）・I18・I19・I20・I21。Q9・Q10・Q11・Q13・Q15（未プッシュのコミット（T）の単位にはマージのボタンを出さない）・Q31・Q32・Q33 |
| 先に確かめること | 05 の 15.1（V4-P1）はマージの前提を書く前に、15.2（V4-P2）はマージの実行を書く前に |
| 完了の条件 | 09 の V4-1〜V4-14 と V4-16（V4-15 は 09 の E-10 なので段 7 で設計者が通す）。ただし V4-9（`python3 tools/measure.py S5`）は実在のプロジェクトの手元の設定で流すもので、設計者が受け取りのときに流す。本物の viz と本物のリポジトリに、試験からの書き込みが 1 つも無い（`run-actions.py` の sandbox の確認と `trace.jsonl`） |
| 引き渡す物 | 変更、`build/actions/results.jsonl`、静止画 4 枚、15.1・15.2 の結果、V4-3・V4-4 の `grep` の出力 |

### 2.6 L1 — `verify run`・`verify status`

| 項目 | 中身 |
|---|---|
| 範囲 | `verify/` の `config.py`・`expected.py`・`proc.py` の残り（実行ごとの一時ディレクトリ、ロック、後始末、`capture` の書き先の切り替え。2.1）・`runners.py`・`coverage.py`・`source_scan.py`・`unexecuted.py`・`inputs.py`・`run.py`・`status.py`、`cli.py` への組み込み（`run`・`status`）、設定 `test.verify`（`mutate` は予約のキーとして通す。00 の I9）。06 の 1.2 の既存の関数の変更の全部: `--out-dir`・`--harness-dir` の既定を `None` にして `test.verify.<platform>` から取ること（`_branch_dirs`・`_generate_one_branch_test`）、`bind_screen` の切り出し、`kotlin_test_name`・`swift_test_name` の切り出し、`pair_sites`、`status_items`、`dev-guide/release/run-suites.sh` の 3 つの区間。ネイティブの実行に要る部品（Q8: 06 の 19.4 の Android・iOS の小さなプロジェクトの骨組み、ハーネスの約束（6 節の G11）、実行の補助）を、ツールチェーンの `test_tools/tests/_android_runtime.py`・`_ios_simulators.py` と同じ流儀（`test_tools/tests/` の補助モジュール、`JSONUI_REQUIRE_*` の環境変数が無ければ理由つきで skip、あれば fail）で置く。L2 の 07 の 17.4 と、共有アプリの Android・iOS の通しの確認（段 7）は同じ部品を使う。試作 L1-P1 が不合格のときだけ `clean.py` と `verify clean`（06 の 1.1） |
| 節 | 06 の全部。`record.py` の関数の名前は 01（00 の I1〜I3・I7） |
| 依存 | R（`record.py`、`proc.py` の `run_native`・`capture`、スキーマ、サンプル） |
| 並行 | V1〜V4・L3 と独立。web・Android・iOS の読み取り（06 の 8 節）は 3 人で分けられる |
| 前提とする決定 | I1・I2・I3・I4・I5・I7・I8・I9・I10・I27、00 の 8.2。Q1・Q2・Q4・Q8・Q17・Q22・Q23・Q24・Q25・Q26。`verify status` の終了コードは Q24（テストなし・失敗／テストが効いていない／抑制されていない仕様にない分岐があれば 1、未計測だけなら 3）、`excluded` の数え方は Q17 |
| 先に確かめること | 06 の 20 節の 9 つ（L1-W1・L1-A1・L1-A2・L1-A3・L1-A4・L1-I1・L1-I2・L1-P1・L1-X1）を、それぞれの実行系の実装の最初に |
| 完了の条件 | 09 の L1-1〜L1-11（L1-7 の試作は上の 9 つ。L1-9 は L1-P1 が不合格で `verify clean` を足したときだけ）。既存の試験の全件が緑。生成器の出力が 1 バイトも変わらない。本物の状態ディレクトリに書いていない。Gradle のデーモン: `verify run` は既定のデーモンを使い、実行の後に残ってよい（Q26）。ただし試験（06 の 19.4 の Android）は、一時の設定の `test.verify.android.gradleArgs` に `["--no-daemon", "-Pkotlin.compiler.execution.strategy=in-process"]` を入れて実行し、試験の後にデーモンを残さない（09 の L1-6 はこの形で確かめる）。利用者向けの文書に、`jsonui-test verify run`・`verify status`（入れたときは `verify clean`）の説明、`test.verify` のキーの表（06 の 3.1）、終了コードの表（06 の 2.3）が入っている。リリースノートに項目があり、既存のコマンドの利用者に見える変更（`generate branch-tests` の `--out-dir`・`--harness-dir` を省いたときに `test.verify.<platform>` を読むこと）も項目に挙げてある |
| 引き渡す物 | 変更、試験の出力（実行した数・skip した数）、9 つの試作の結果、`verify run`・`verify status` の出力の見本（テキストと `--json`）、利用者向けの文書とリリースノートの場所 |

### 2.7 L2 — `verify mutate`

| 項目 | 中身 |
|---|---|
| 範囲 | `verify/` の `mutate.py`・`mutator.py`・`mutant_switch.py`・`workdir.py`・`engine_web.py`・`engine_android.py`・`engine_ios.py`、`source_scan.py` への `FunctionExtent`・`masked_flags`・`function_extents`・`class_extent`・`same_file_callees` の追加（00 の I10）、`config.py` への `load_mutate`、`runners.py` の `RawResult.titles`（06 の記録に書く値は変えない）、`cli.py` への `mutate` の追加、設定 `test.verify.mutate`、`dev-guide/release/run-suites.sh` への 07 の 17.4 の通しの試験の区間（L1 の区間と同じ書き方） |
| 節 | 07 の全部。使う関数の名前は 06（00 の I10）、記録の値は 00 の I5・I6 |
| 依存 | L1（`proc.py`・`runners.py`・`source_scan.py`・`inputs.py`・ロック・設定の読み込み・ネイティブの実行の部品）。ミュータター（07 の 5 節）とスイッチ（6 節）と戦略（10 節）は純粋な関数なので、L1 の `source_scan.py` の `mask` ができた時点で始められる |
| 並行 | 3 つのエンジンは 3 人で分けられる |
| 前提とする決定 | I1・I5・I6・I8・I9・I10。Q2・Q3・Q4・Q8・Q25・Q26（一時コピーの中のビルドは `--no-daemon`）・Q27 |
| 先に確かめること | 07 の 7.3.4（L2-W）、7.4.4（L2-A）、7.5.4（L2-I）を、それぞれのエンジンを書く前に。不合格なら 07 の代替（web は一時コピー、Android・iOS は 1 ミュータント 1 ビルド） |
| 完了の条件 | 09 の L2-1〜L2-8。L2-7 は試作の fixture の分（4 節）。不変条件 S1〜S8 が試験で確かめてある。利用者の作業ツリーに 1 バイトも書いていない。利用者向けの文書に `jsonui-test verify mutate` の説明、`test.verify.mutate` のキーの表、終了コードの表（07 の 2.4）が入り、リリースノートに項目がある |
| 引き渡す物 | 変更、試験の出力、3 つの試作の結果と測った時間、`expected.<platform>.mutation.json` を規則と照らした記録、実在のプロジェクトで行う試作の半分の手順（4 節）、利用者向けの文書とリリースノートの場所 |

### 2.8 L3 — viz の送信の口

| 項目 | 中身 |
|---|---|
| 範囲 | `POST /api/review/send`、`review_send.py`、`talk.db` の表 `review_sends`、`World.submit_prompt` の `sender`、`channel.py`（`VERSION` 3）とプラグインの写し（1.5.0）、`INSTRUCTIONS`、履歴の見出しとイベントログ、文書と台帳の更新、共有の事例のファイル（正本） |
| 節 | 08 の Part A |
| 依存 | なし（R にも依らない） |
| 並行 | すべてと独立。共有の事例のファイル（08 の A14.5）を最初に置けば、V4 の偽の受け口がそれに合わせられる |
| 前提とする決定 | Q28（viz のコードのコメントは「2026-12-02、依頼者の決定: CodeView のレビュー画面からの指示は、確認ダイアログの後に viz 経由で送ってよい」）・Q31・Q32 |
| 先に確かめること | 08 の A15 の試作 1（L3-P1）を、`channel.py` を変えた直後に。試作 2（L3-P2）は同じ 1 回で記録だけ。08 の A15 の条件のとおり、一時の HOME で起こした viz と、そのために起こした 1 つのセッションだけを使い、終わったら両方止める |
| 完了の条件 | 09 の L3-1〜L3-6。`POST /api/prompt` の動きが変わっていない。依頼者の作業中のセッションに何も送っていない: 試作の前と後で、既定の viz home で動いている viz のイベントログの `ev.review.sent` の行を数え、増えていない |
| 引き渡す物 | 変更、試験の出力、試作 1・2 の結果（トランスクリプトの該当の 1 行の形。中身は書かない） |

### 2.9 L4 — エージェントの手順書

| 項目 | 中身 |
|---|---|
| 範囲 | 対象のリポジトリ（ツールチェーンのリリース手順が同期させている、エージェントの手順書のリポジトリすべて。どれかは取りまとめ役が決める）ごとに、08 の B2 の表の 19 行の差し替えと、08 の B7.1 の確認 |
| 節 | 08 の Part B |
| 依存 | L1・L2 を含むツールチェーンのリリース（`<VERIFY_RELEASE>`）。08 の B3.6 の見出し `Review instructions from CodeView` の節と、取りまとめ役の文書の 1 項目（08 の B3.9）は、L3 を含むリリースと、V4 がビューアの `main` に入った後（3 節のリリースの決まり） |
| 並行 | 文面は L1・L2 と並行して用意できる。入れるのはリリースの後 |
| 前提とする決定 | Q24（手順書の方針は「記録を引用して報告し、自分の変更で増やした分は直す。前からある分は報告する（黙って消さない）」）・Q29・Q30 |
| 完了の条件 | 対象のリポジトリごとに 09 の L4-1・L4-3。写しの側で、確認のスクリプトの名前や場所が B7.1 と違う場合は、取りまとめ役が読み替えを報告に書く。B7.2（09 の L4-2）は設計者が段 7 で手で行う（08 の B7.2） |
| 引き渡す物 | リポジトリごとの変更、B7.1 の 12 個の出力 |

### 2.10 K — キーの割り当て

依頼者の言葉（2026-12-04）: 「ショートカットやキーバインディングは自由にコンフィグできるようにしたいので、その前提でコード組んで」。

| 項目 | 中身 |
|---|---|
| 範囲 | 操作の表を 1 つにする（新しい `Sources/Keys.swift`。操作の id → scope → 既定のキー → 固定のキー）。キー入力の処理、ヘルプ、ヒント、ボタンの文字は全部この表を読む。`keyCode`・`characters`・`modifierFlags` を読むのは `Keys.swift` だけ。表は `keys.json` で変えられる（起動時に 1 回だけ読む。書かない・見張らない）。既定のキーは今と完全に同じで、既定のときの文言は 1 バイトも変えない。設定の画面は作らない |
| 節 | 03 の 3.2・3.5・11.2 の T18 |
| 依存 | V2〜V4（main に入っている） |
| 入れる順 | K0（`handleKey` と `VConfirm.key` を `resolve` と `perform` に分ける。動きは今と同じ）→ K1（表を 1 つにし、`resolve` は表を読む）→ K2a（ヘルプ・オーバーレイ・ダイアログ・ヘッダー・ナビ・コードの文字を表から取る）→ K2b（構成図・部品の詳細・レビュー・spec の画面の文字）→ K3（`keys.json`）→ K4（マウスの ⌘ も表の項目にする）。どのコミットでも、既定の動きと文言は変わらない。例外は、K4c・K6・K7 で変えた ⌘ のホイールとトラックパッドの行き先（03 の 3.5.7・5.3。横だけの回しは送る、動きの向きと拡大か送りかは動きの始まりで決める、拡大の慣性は使わない、ホイールの 1 目盛りは 1 段） |
| 完了の条件 | 09 の 5.10。試験は 03 の 11.2 の T18 だけで、期待のファイルは新しい `K-*.txt` だけを足す |

### 2.11 L5 — チャットの送信（viz の側）

| 項目 | 中身 |
|---|---|
| 範囲 | `review_send.py` の source `codeview-chat`（`CHAT_HEAD`・`CHAT_SENDER`・`head_source`・digest の source）、`talk.py`・`server.py`・`ingest.py`・`history.py`・`55-history.js`（`REVIEW_HEAD` の 1 行）・i18n（`hist.who.chat`・`ev.chat.sent`）・`permissions.py` の注、`channel.py`（`VERSION` 4）とプラグインの写し（1.6.0）、`INSTRUCTIONS` の 1 文、開発者の手引き、共有の事例のファイル `chat_send_cases.json`（正本） |
| 節 | 12 の 6 節 |
| 依存 | L3 |
| 並行 | V6 と並べて進める（12 の 0.5）。V6 の写しの事例は、統合のときに正本と 1 バイトずつ合わせる |
| 前提とする決定 | 依頼者の裁定（2026-12-04）:「送る前の確認ダイアログはいらない」。12 の 10 節 |
| 完了の条件 | 09 の L5-1〜L5-5。レビューの送信の動きが変わっていない |
| 引き渡す物 | 変更、試験の出力 |

### 2.12 V6 — チャットの欄（ビューアの側）

| 項目 | 中身 |
|---|---|
| 範囲 | ウィンドウの下の欄（3 つの列、高さ、prefs の `chatHeight`）、送る文と添える場所、よく使う文、送り先、送る道（`VRoute`・`vizPost`・`VPostWords`）、`ChatWatch`、新しいセッションのコマンドとコピー、`tools/fake_viz.py` の新しい形、`tools/run-chat.py`、`check-verify-fixtures.py --cases` |
| 節 | 12 の 1〜5・8 節（5 節のキーは依頼 F の後。12 の 0.5） |
| 依存 | L5 の共有の事例のファイル（写しを先に作り、統合のときに合わせる）。キーは依頼 F（キーの割り当て）が `main` に入った後 |
| 並行 | L5 と並べて進める |
| 前提とする決定 | 12 の 0.5 と 10 節 |
| 完了の条件 | 09 の V6-1〜V6-13（V6-12 は設計者が行う） |
| 引き渡す物 | 変更、`run-chat.py` の出力、静止画（暗い・明るい） |

### 2.12b J1 — チャットの返事の Markdown とリンク（依頼 J。ビューアの側）

| 項目 | 中身 |
|---|---|
| 範囲 | 返事の本文の Markdown の整え（`ChatMarkdown`、TextKit 1 の吹き出し `ChatBubbleText`、組み立ての覚え）、http・https のリンクを確かめの窓の後で開く（prefs の `chatLinksOpenWithoutAsking`、`VConfirm` のチェックボックス、`dialog.toggleCheck`）、吹き出しの右クリックのメニュー、run-chat の T-MD・T-LK・T-MN |
| 節 | 12 の 1.3・4.6・4.8〜4.10・8 節、00 の :33、03・05 のキーの表 |
| 依存 | V6（G）が main に入っていること。J2（画像を添える）とは別の作業単位 |
| 仕様 | `build/reports/req/J-spec.md` の 0・1・4〜6 節（main のチェックアウト） |
| 完了の条件 | 09 の V6-1〜V6-19（V6-15 は I9） |
| 引き渡す物 | 変更、`run-chat.py` の出力、静止画（12 の 8.7 の 9・10。暗い・明るい）、1 回の組み立ての時間 |

### 2.13 I — FPS の配置

依頼者の言葉（2026-12-05）: 「FPSみたいな操作感でAI駆動開発できるIDE作ったってコンセプトにしたい。キーコンフィグの初期配置をfpsの操作みたいにしたい」。設計は `build/reports/req/I-fps-design.md`（main のチェックアウト）。

| 項目 | 中身 |
|---|---|
| 範囲 | キーの配置を 2 つにする（classic と fps）。fps を新しい既定にし、keys.json の `preset` で classic に戻せる。セッションの番号、押している間話す、4 節の提案は、後のコミットで入る。I4 で、プロジェクトごとの覚え（places.json の最後のページとアプリごとの最後のページ、戻る・進むの積み）と、プロジェクト・アプリの切り替え（fps の `⇧⌘A`・`⇧⌘D`・`⇧⌘W`・`⇧⌘S`。続けて押すと最後のものだけを 0.3 秒後に読み込む）、見出しのアプリの名前が入る（03 の 15.4、09 の V2-40）。チェーンの覚えのキーにプロジェクトを入れるのは宿題 6（03 の 2.8） |
| 節 | 03 の 3.5・15・11.2 の T18（17〜19） |
| 依存 | K（main に入っている）。H・E・G のキーは I1 と並べてよい（表の同じ所を触るので、後から main に入る方が合わせる） |
| 入れる順 | I1（2 つの配置と KEYMAP の行、今ある操作の fps の既定、繰り返す印、Caps Lock、⇧W のラベル、キーの一覧の 1 行、README の 2 つの表、fps の期待のファイル）→ I1b（fps の時の一覧の並びを 1 節の順にし、fps の行の作りを直す）→ I2〜I14（I-fps-design の 5.2。I14 は全体図 `board.map`、章 11 の 5l、09 の V2-36）→ I-default（`KeyPreset.launchDefault` を fps にし、期待の行を替える）。既定の fps は I-default で有効にする。それまでは、keys.json の無い起動も classic |
| 完了の条件 | 09 の 5.13。classic の期待のファイルは変えない（I1 は `K-errors-stderr.txt` に配置の行を足しただけ。I3b だけはその場面の期待を直す。I14 と I11 は、classic の K の期待に帯の文の行を足し（I14 は `KEYTEXT status.boardMap`、I11 は `KEYTEXT status.freeLook`。classic には board.freeLook のキーが無いので文は空）、K-table の操作の行を直す（I14 は board.map の行を足し、I11 は board.freeLook の予約の印を外して scope を board にした）） |
| I9（場所を会話に添える） | 操作 `chat.addPlace`（fps の既定 `⇧Y`、classic は無し）。今のページで選んでいる場所（`chatContext()` のまま）を、チャットの入力欄に言葉で足す。G の上に積み、G の後に main へ。仕様は `build/reports/req/I9-spec.md`、節は 12 の 12 節と 03 の 3.5.2・3.5.5・15.1・15.2。完了の条件は 09 の V6-15 と T18（K-table と fps の K の期待に足す。classic の K-text・K-probe・K-texts-* は変わらない）。マウスのボタン 3 の分（I9b）は I2 の後 |
| I10（隅の通知の列） | 番号のあるセッションの出来事（作業が終わった・回答待ち・許可待ち・セッションが終了・受け取れない・届かなかった）を、左の一覧か右の列の隅に新しい 4 つまで出し、6 秒で薄れて消える。行のクリックでその番号へ。操作 `feed.toggle`（既定のキーは無し）、prefs.json の `feedCorner`・`feedHidden`。I5 の上に積む（verify/i5 から）。仕様は `build/reports/req/I10-spec.md`、節は 03 の 15.9・3.5、11 の 3.1、12 の 17 節。完了の条件は 09 の V2-44 と V6-29（T18 の K-table・K-fps-table と foreign-actions.txt は手で直す。classic のほかの期待は変わらない） |
| I5（セッションの番号） | 操作 `session.slot1`〜`session.slot10`（fps `1`〜`9`・`0`）、`session.assign1`〜`session.assign10`（fps `⌥1`〜`⌥0`）、`session.previous`（fps `q`）、`session.nextWaiting`（fps `⇧Q`）、`chat.sendLeave`（入力欄の fps `Enter`）、`chat.sendFromPage`（fps `⌘Enter`）。fps の `chat.send` は `⌘Enter` に。classic はどれも既定のキー無し。番号の割り当ては `<state-dir>/slots.json`、見出しに番号の四角、送り先の行の頭に番号、入力欄にフォーカスがある間は帯に「入力中」。I4 の切り替えを通る。渡し書きは `build/reports/req/I5-handoff.md`（I-fps-design の 3.3、G-spec の 3 節）、節は 03 の 3.5・15.2・15.6 と 12 の 15 節。完了の条件は 09 の V2-41・V6-26・V6-27 と T18（K-table・K-caps と fps の K の期待。classic の K-text・K-probe・K-texts-* は変わらない） |
| I9b（ボタンでポインタの下の場所を添える） | fps の `chat.addPlace` の既定に `mouse3` を足す（`["shift+y", "mouse3"]`、classic は無しのまま）。ボタンで押した時は、押した時のポインタの下の場所（構成図の部品・部品のページの項目・spec の項目・コードの行・左の一覧のファイルの行）を、⇧Y と同じ確かめ（`chatContext` を集める所と確かめる所に分けた）で足し、ほかは「ポインタの下に足せる場所がありません」で断る。タブの列の上は今どおりタブを閉じる。I9c（I9b のレビューの直し）: レビューのページでは断る、入力欄の変換中はボタンの押しで何もしない、左の一覧の変更の行・git の行・画面の行の試験（T-AP-10）。基準は main 0422e4c、仕様は `build/reports/req/I9-spec.md` の 7 節、節は 12 の 12.5・12.7 と 03 の 3.5.2・15.1・15.5。完了の条件は 09 の V6-23 と T18・V2-38（K-fps-table・K-fps-text・K-fps-probe・K-texts-fps-*・K-hold・V2-38 の期待を手で直した。classic の K-table・K-text は変わらない） |
| I8（次に見る所へ跳ぶ） | 操作 `attention.next`（fps の既定 `Space`、classic は無し）。構成図では赤の部品へ、左の一覧が「変更」でフォーカスがそこにある時は新しい変更へ、図・一覧の順に跳び、最後の次は最初に戻る。帯に何番目か。仕様は `build/reports/req/I8-spec.md`、節は 11 の 5m と 03 の 3.3・3.5.2・15.1・15.2。完了の条件は 09 の V2-37 と T18（fps の K の期待に 1 行ずつ。classic の K-text・K-probe・K-texts-* は変わらない） |
| I11（⌥ を押している間だけ右の欄に出す） | 操作 `board.freeLook`（押している間の操作、scope board、fps の既定 `opt`、classic は無し。I2 の予約の行を本物にした）。構成図で ⌥ を押して 0.2 秒たつか、押したままポインタを押した時の点から 4 pt 以上動かすと始まり、ポインタの下の部品を H の右の欄の形で出す（選択は変えない）。離す・取り消し・選択の変化・ページやタブの変化で終わり、押す前の物（H の部品か選択）に戻る。送り位置は部品を出した時に戻す。I2 の後に main に入れる。仕様は `build/reports/req/I11-spec.md`、節は 11 の 5n と 03 の 2.7・3.5.1・3.5.2・3.5.5・5.9・11.2・13・15.1・15.2・15.5。レビューの直し I11b（仕様の 8 節）・I11c（9 節）・I11d も同じ節。別のプロジェクトのタブでも行う（I2 の後。12 の 2.1、試験は 12 の C25 の `c25look`）。main に入った後の I11b の 2 回目（I2 と出会う所: file.next のボタンを押したままのドラッグ、file.next と board.freeLook の組の押しを ⇧W・⇧S の押しとして扱う。03 の 15.5、試験は 09 の V2-42 の 21・22・22b と V2-40 の locked の `s4`）。そのレビューの直し I11e（受け口が何もせずに取ったボタンの押しも離しまで `dropped` に覚える。組の短い押しの離しは 1 つ進む叩きになり、その止まりで開く。試験は V2-42 の 22c・23）。完了の条件は 09 の V2-42・V2-40 と T18（fps のヘルプの行、K-table・K-fps-table・K-hold・K-mouse の行、帯の文 `status.freeLook` を K の text・probe の全部に 1 行。classic のヘルプの行は変わらない）と、`python3 tools/run-chat.py C25`（別のプロジェクトのタブの `c25look`。09 の I-6） |
| I12（よく使う文を向きで選んで送る） | 操作 `chat.wheel`（押している間。fps の既定 `V`＝⇧V、classic は無し）。押している間、ポインタのまわりに G のよく使う文を四角い札で並べ、動かした向きの札を選び、離すと G のよく使う文のボタンと同じ道（`chatTrySend`）で送る。動かさずに離す・取り消し・Esc・ほかの押し・選択やページが替わる、では送らない。仕様は `build/reports/req/I12-spec.md`、節は 12 の 14 と 03 の 3.5.2・3.5.5・15.1・15.2・15.5。完了の条件は 09 の V6-22（run-chat の T-WH、静止画 CHAT-13-wheel）と T18（fps の K の期待にヘルプの 1 行、全部の K に帯の KEYTEXT の 1 行。classic のヘルプの行は変わらない） |
| I3b（左の一覧の ↑↓ でも 1 つのタブを使い回す） | 左の一覧にフォーカスがある時の cursor.up・cursor.down（classic の ↑↓ `k` `j`、fps の `w` `s` ↑↓ `k` `j`、keys.json で付けたキーとボタン）を、I3 の ⇧W・⇧S と同じ送り（`FileRun`）にする。押している間は開かず、離した時か 0.15 秒止まった時に、止まった行を 1 つのタブで開く。止まった行で何をするかは今の「選んだだけの時」のまま（画面の行はチェーンだけ、フォルダなどは何もしない）。classic も変わる。main 0422e4c（I2・I3 入り）から。仕様は `build/reports/req/I3b-spec.md`（5 節は見直しの後の決め）、節は 03 の 15.3（I3b の段落）と 15.5。完了の条件は 09 の V2-39 の `L` の場面、V2-40 の locked の `s5`、V2-38 が変わらないこと（場面 3・4 は止まりの時計を手で進める）。classic の期待のファイルは変わらない（classic で一覧を ↑↓ で動かす場面が無い。09 の V2-39 の段落） |
| I3c（I3b のレビューの直し） | ⇧W・⇧S も、送りがパスの無い行に止まっている時に一覧が作り直されたら、↑↓ と同じく探し直さずに送りを終え、一覧の今の選択から新しく進む（`rejoinRun`。03 の 15.3）。15.5 のボタンと離しの文に cursor.up・cursor.down を足す。試験は V2-39 の `L-CS`・`L-CW`（作り直しの後の ⇧S・⇧W）、`LS`（↓ の後の ⇧S の止まり。仕様の 5.2）、`LT`（チェーンだけの止まりの後の最初に開いた物。5.3）、V2-40 の locked の `s6`（コードのページにフォーカスがある時の切り替えの忘れ。5.6）。I3b の上に積む。その後に main 0389bd1（I11・J2 入り）を取り込んだ。重なったのは `buttonSteps` の注（I11 の `menuBegan`・`dragsToBoard` の隣）と 03 の 15.5・09・10 の文だけで、合わせの直しは無い（`MainWindow.sendEvent` の I11 の `otherMouseDragged` は、送りを終えるマウスの押しに入らない。VPLACES の `s4` は main にまだ無いので番号はそのまま） |
| I3e（I3c のレビューの直し） | 変更の行（`.change`）の鍵に、上のエージェントの行の rel（`agent:<セッション>:<エージェント>`。`NavItem.agentRel`、`changeRows` が入れる）も入れ、作り直しの後の探し直し（`rejoinRun`）と止まりの後の選び直しで、同じファイルの別のエージェントの行に当たらないようにする（I3 からある形。03 の 15.3）。試験は V2-39 の `LU`（チェーンだけの止まりの後も同じ送りが続く）と、トランスクリプト付きのもう 1 回の起動 `VFILES-agents` の `LA`（`V2-39-agents.txt`）。I3c の上に積み、その後に main f3cec94（I11b の 2 回目・J2i 入り）を取り込んだ。VPLACES の I3b・I3c の `s4`・`s5` は `s5`・`s6` へ送り、`enters=` を数え直した（09 の I-3・I-4 の I3b・I3c の記録の名前も送った。I-4 の行の番号は取り込みの前の物）。取り込みとは別のコミットの合わせ: I11b の `s4` は worktree が前で、一覧は画面の一覧、リポジトリのページは構成図のまま終わるので、`s5` の前にリポジトリへ戻り（構成図が開く）、そのファイルの 3 行目（そのタブ）とツリーの一覧にする（`s3` の終わりと同じ所。`enters=` はもう 1 つ増え、タブは `s4` で開いた spec と構成図の分で 3 つ）。`s5`・`s6` の時刻は、場面の時計を戻さないように `s4` の 4.15 秒の後へ 1 秒ずつ送った。名前の I3d は 45f09bc（構成図のタブを開き直した時に部品を選ぶ）で使っていたので、I3f で I3e に替えた。コミット 12c3e38 の題は I3d のまま |
| I3f（I3e のレビューの直し） | 名前: 前の I3d の直し（エージェントの鍵・`LU`・`LA`）を、文書・注・期待のファイルの頭で I3e と呼ぶ（I3d は 45f09bc で使っていた）。変更の一覧で、開いたページに一覧を合わせる時（`revealInNav`）、今選んでいる行が今のページを出している行（git の差分なら同じパスの `.gitFile`、AI の差分なら同じパスの `.change`）なら動かさない（b8769bd はパスだけを見ていた。種類と真ん中に寄せることは I3g）。そうでなければ今までどおり同じパスの最初の行（60aea3b からある形で、2 つのエージェントが書いたファイルの下の行をクリックすると、上のエージェントの行へ選択が飛んでいた。I3e と同じ問題。03 の 15.3）。試験は V2-39 の `VFILES-agents` の `LA-click`（クリックの onSelect と onActivate の後も main の行、↓ で `.gitignore`）。09 の I-4 の I3b・I3c の赤の記録を、b422b96 の後に撃ち直した値（`PLACES line 35`・`PLACES line 41`）に直した。b422b96 の上に積む |
| I3g（I3f のレビューの直し） | `revealInNav` の変更の一覧で選んでいる行を残す時に、行の種類も見る（`navRowShown` で見る: `.gitFile` は git の差分の時だけ、`.change` はまとめ・時系列の AI の差分の時だけ）。I3f はパスだけを見ていて、git の行を選んで git の差分を開いた後に同じタブへ AI の差分が入っても（右の欄の AI の編集の行など）、一覧は git の行のままだった。残す時も真ん中に寄せる（`nav.center`。I3f の `break` は寄せず、一覧を動かして見えない所にある行は、ファイルのタブへ替えて戻っても見えないままだった。ツリー・画面の一覧は毎回寄せる）。03 の 15.3。試験は V2-39 の `VFILES-agents` に、起動の前に `web/vitest.config.mjs` の末尾へ 1 行足し（同じパスの git の行）、`LK` の場面（`V2-39-agents.txt`）: git の行の選択で git の差分、ファイルのタブ、窓を低くして一覧を一番上へ送ると `seen=0`、⇧D で git の差分のタブへ戻ると `seen=1`、同じタブに AI の差分で a39 の行へ。2d6a757 の上に積む |
| I3h（I3g のレビューの直し） | `revealInNav` の変更の一覧で、選んでいる行を残せない時は、まず今のページを出している行（`navRowShown`）のうち最初の物を選び、それが無い時だけ今までどおり同じパスの最初の行を選ぶ。I3g までは種類を見ずに同じパスの最初の行を選んでいて、AI の変更の行もあるファイルの git の差分を、ほかの行を選んでいる時に開き直すと（⌘⇧T など）、上の AI の変更の行が選ばれていた。03 の 15.3。試験は V2-39 の `VFILES-agents` の `LR` の場面（`V2-39-agents.txt`）: git の行を選び直してそのタブを閉じ、main の .gitignore を選んでおいて ⌘⇧T の `reopenTab` で開き直すと git の行へ（`LR-reopen`）。a4edd8d の上に積む |
| I4h（戻る・進むの小さい直し 2 つ） | (1) 左の一覧のファイルの行のクリックで戻るに 2 つ積まれていた（一覧の選択の変化と行の動作で 2 回 `openFile`。I3b の時に気づいた、前から）。行の動作の時に、そのファイルのページがもう出ていれば積まない（`filePageShown`）。(2) 戻るで spec のファイルの項目に戻ると、画面の見方に覚えた構成図が出ていた（I4e の時に気づいた）。`openPage` の `.file` は `openFile` で、積んだ時のファイルのページを出す。節は 03 の 2.5 と 15.4。完了の条件は 09 の V6-31（C25 の `c25click`・`c25specback`、V2-39 の L6 のクリックの戻るの数）と一式 |
| I12k（札の上のボタンの押し） | chat.wheel の札が出ている間のマウスのほかのボタンの押し（タブの列の外）を、左・右のクリックと同じに扱う（`chatWheelPress` と `chatWheelStripPress` が同じ `chatWheelClick` を通る）: 札を送らずに閉じ、この押しで開いた欄は残し（`keepPanel: true`）、描いた札の上ならその押しと離しを食べる（`chatWheelEatUp`）。札の外なら押しは今どおり自分の操作に進む。今までは、キーの押しと同じ道（`freshPress`）で札を閉じた後に押しが自分の操作に進み、札の上のボタン 3 で札の下にあった場所が chat.addPlace で入力欄に足され、押しで開いた欄も閉じていた。12 の 14.5、03 の 15.5。試験は run-chat の T-WH の `wh-btn` に場面 34・35（`wheelButton` の `card`、`CHAT wheel button` の行に `places`）。main 981bfd9 から |
| I12m（欄が閉じている間の送り先） | 送り先の一覧と送り先（`chat.targets`・`chat.target`・`chat.targetsProject`・`chat.snapshot`）を、欄が閉じている間も、viz を読めた時（`vizRead`。見張りとシナリオの `poll` が通る 1 つの関数）とプロジェクトを替えた時（`selectProject`）に、開いている時と同じ決め方（`chatTargetsRebuild`）で作り直す。閉じている間は描かない（一覧・送り先の行・やりとりの列は開いた時に作る）。読みは増やさない（`chatFetchTargets` は開いている時だけ、替わりの時は最後の読みから）。今までは開いている時だけ作り直していて、閉じたまま替えたプロジェクトや終わったセッションの送り先が残り、⌥ の番号の割り当てと ⇧Q の始まりがそれを使っていた（番号・q・見出しの四角・G の押しは、先に欄を開いて作り直すので替わらない）。12 の 3.2・14.6。試験は run-chat の T-SL6。main b016134 から |
| I13（セッションを追う） | 操作 `session.follow`（global、fps の既定 `⇧O`、classic は無し）。押した時のチャットの送り先のセッション（id に固定）のトランスクリプトと subagent のファイルを、前にある間だけ 2 秒ごとに読み、このプロジェクトで書き換えたファイルを 1 つのタブで開く（追跡しているファイルは git の差分、追跡していないファイルはファイルそのもの）。同じファイルはその場で作り直して見ている所を保ち、別のファイルは使う人が見ていれば 3 秒待つ。使う人の操作で止める。追っている間はチャットに自動の場所を添えない。仕様は `build/reports/req/I13-spec.md`（測りは I13a の `I13a-measure.md`）、節は 03 の 15.7・2.6・3.5.2・3.5.5・15.1・15.2 と 12 の 2.1・12.4・8.6c。I5 が main に入った後の I13c で、番号のあるセッションの見出し（「追っている: 3 · <name>」、数字は四角の色）と、番号・q・⇧Q で送り先が替わった時に止める形（T-FO-6n）を足した。I13d で、切り替えの待ちの間は開かない（T-FO-14b）、stat の作り直しも追跡しているかを読みで調べる（T-FO-13b）、番号は押しの前の送り先と比べる、追っている相手の番号では最後のファイルを開かず追う用のタブを前に出す（T-FO-6n）を直した。完了の条件は 09 の I-7（`python3 tools/run-chat.py T-FO-1 T-FO-7 T-FO-1r T-FO-11 T-FO-16 T-FO-6n T-FO-13b`、赤、T18 の fps のヘルプの行と K-table・K-fps-table・K-fps-grid・foreign-actions の行）と I-8（追っている形の CPU と footprint） |
| I13w（別の worktree のセッションを追う） | ⇧O の送り先が worktree のセッション（cwd を含むいちばん長い checkout が O でない。O の中の `.claude/worktrees/<n>` も）の時、その worktree のプロジェクト（`sessionProject`: I5 の番号と追う側で 1 つの関数。viz の部屋 → 覚えた物 → フォルダの答えの上で、root がその checkout のプロジェクトがあればそれ）へ I5 の切り替えで移り、読み込みが済んだ所で追い始める（`followWant`。番号・ページ・別の切り替え・一覧での選び直し・⇧O で消す）。無ければ新しい文で断る。いっしょに: 送り先の一覧の worktree の印を同じ決まりで、`slotOpenLast` は作業ツリーの書き換えだけ、初めて読むプロジェクトの checkouts が入った時に送り先を 1 回作り直す。仕様は `build/reports/req/I13w-spec.md`（頭の改め 1 が下の節より正しい）、節は 03 の 15.7・15.6、12 の 3.1・3.2。完了の条件は 09 の V6-35（T-FO-wt・T-FO-1r・T-SL2）と、最後の木で一式 1 回 |
| I6（Tab を押し続ける間のセッションの一覧） | 操作 `session.board`（押している間。I2 の予約の行を本物にした。fps の既定 `tab`＝focus.next と組、classic は無し）と、一覧の中の `overlay.slot1`〜`overlay.slot10`（fps `1`〜`9`・`0`）・`overlay.assign1`〜`overlay.assign10`（fps `⌥1`〜`⌥0`）。Tab を 0.25 秒押し続けると、セッションの一覧（番号のある物を番号の順、その後に番号の無い物を状態の順。番号の四角・名前・状態・プロジェクト・最後に書き換えたファイル）が出て、離すと閉じる。数字で選ぶ・⌥ 数字で選んでいる行に番号を付ける・クリックや `e`・Return で選ぶ。fps の短い Tab の欄の移動は離した時になる。I5 の上に積む（`slotPress` は I10 と同じ形で Bool を返す。`slotAssign` にセッションを渡せる形を足す）。仕様は `build/reports/req/I6-spec.md`、節は 03 の 3.5・15.2・15.5・15.8 と 12 の 16 節。完了の条件は 09 の V2-43・V6-28 と T18（K-table・K-fps-table・K-fps-grid・K-fps-text・K-fps-probe・K-mouse、一覧の下の案内の行で classic の K-text・K-probe・K-texts-* にも空の `KEYTEXT overlay.sessions` が 1 行ずつ増える）、V2-38 の窓の場面、C25 の `c25hold`、run-chat の T-SB |
| I6b（I6 の動きのレビューの直し） | 2 点。(1) 一覧で ⌥ 数字で割り当てた後に、数字・2 度押し・e・Return・クリックで選んで閉じると、選んだ時の文（終わっています・viz につながりません・プロジェクトにありません）が割り当ての文で上書きされていた。選んで閉じる道（`sessionBoardChosen`）では割り当ての文を帯に回さない。(2) Tab を押している間（0.25 秒より前）にほかのキーを押すと、Tab の短い方（focus.next）の後に、押したキーを押した時の古い文脈で引いていた。`KeyInput` は短い方だけを返し（`KeyStep.again`）、受け口はそれを行ってから同じ事象を新しい文脈で引き直す（03 の 15.5、keys.json の組すべて）。節は 03 の 15.5・15.8、12 の 16.1 の 13・14。完了の条件は 09 の V6-28（T-SB の `sb3`・`sb4`）と一式 |
| small-a（小さい直し 2 つ） | (1) 記録が古い時も、実装のファイル自身が変わっていなければ `impl[q]` を使う（02 の 6.9 の 2。仕様に無い分岐・ミュータント・記録だけが知っている部品は fresh だけのまま）。(2) プロジェクトの一番上にあるアプリの名前を `(root)` から、プロジェクトのフォルダの名前にする（出すだけ。鍵は `app.dir` のまま。03 の 15.4）。完了の条件は 09 の V6-33・V6-34 |
| I7（押している間話す） | 操作 `chat.talk`（押している間。fps の既定 `t`・`T`・`mouse4`、classic は無し。I2 の予約の行を本物にした）。押している間マイクの音を聞き取り（macOS 26 の SpeechAnalyzer。日本語。macOS 26 より前は断る）、離すと押した時の送り先とプロジェクトへ、離した時の場所を添えて G の送信の道で送る。送れない時は入力欄の末尾に足す。前の送信の結果を待つ間は 1 つだけ待つ。Esc・離れた・メニュー・⌘・窓・届かない離しでは送らない。アプリのメニューの設定「話した文をすぐ送らずに入力欄に入れる」（prefs.json の `chatTalkToInput`）。許可は初めて 0.3 秒押した時に聞く。帯はページの下の中央。仕様は `build/reports/req/I7-spec.md`（改め 4 まで）、節は 03 の 15.10・15.5、11 の 3.1、12 の 18 節。完了の条件は 09 の V2-45・V6-30 と T18（K の期待に chat.talk の行・KEYTEXT 2 行・fps のヘルプ 2 行）。試験は本物のマイク・聞き取り・許可の窓を使わない（台本の口と偽の許可。本物の道はビルドだけ）。静止画は CHAT-30〜32 |
| later-a（小さい直しと、試験と文書の抜け） | `build/reports/req/later-small.md` の A。A1: 追っている間の `feed.toggle` と見出しの「通知」の押しでは止めない（`followKeeps`、`FollowHit.feedButton`）。A2: 通知の列の頭を押して離すだけでは隅を書かない（`feed.dragMoved`）。A3: `feedHoverCheck` を両向きに（中なら止める、ドラッグの間は見ない）。A4: 画面の行・レビューの行は、そのページが出ていれば戻るに積まない（`screenPageShown`・`reviewPageShown`）。A5: AI の変更の行・git の行は、その差分が出ていれば作り直さない（`diffPageShown`）。A6: Tab の一覧と通知の行で選んだ時も、番号と同じく追うのを止める（`followPicked(from:)`）。試験と文書の抜け: T-FO-16 の数え方（ページ全体）、c5 の場面、I6b の busy の道と keys.json の組、I4h のダブルクリック・⌘・Return、I6 の静止画 17。09 の V6-36 |
| I-default（既定の配置を fps に） | `KeyPreset.launchDefault` を `.fps` にした（keys.json に preset が無く、シナリオでもない起動の配置。keys.json の preset はこれまでどおり先）。期待は K-preset の 2 行、README は 3 か所（冒頭・`preset` の行・見出し。fps の見出しに「preset を書かない時」を移した）。シナリオの既定は classic のまま。あわせて I7 の帯の文を等幅の数字にし、CHAT-30〜32 を作り直した。完了の条件は 09 の V6-37 |
| later-b（後でまとめる小さい直しの B） | (1) I13w の待ちを消す 3 つ（切り替えを断った時・cancelSwitch・navGen の違い）の試験を T-FO-wt に足した（w10〜w13。試験だけ）。(2) 話している帯の幅と中央を、spec のページで右の欄が開いている時はその幅を引いた所で決める（T-TK-band、シナリオの手順 `talkBand`）。CHAT-30〜32 を作り直した。完了の条件は 09 の V6-38 |
| video（紹介動画のコマ） | REC は紹介動画の撮影専用です。`tools/video-rec.py` の舞台（`build/video/stage`、HOME は `build/video`）でだけ流します（試験 T-RC は `build/chat` の中で流します）。送信は舞台の偽の受け口へだけ、マージは `REC.merge` の時だけ舞台の中で行います。利用者の状態のフォルダ・トランスクリプト・中継には触れません（状態のフォルダ・`--transcripts-dir`・`JUI_VIZ_HOME` のどれかを指さない起動は `REC refused not-isolated` で断ります）。シナリオ `REC`（`Sources/RecScenario.swift`）: 窓の大きさ・倍率・コマの速さ・準備（`prep`、撮らない）・手順（`{"t": 秒, "do": …}`）を `REC` の塊から読み、画面の外でコマを描いて `--shots` に PNG と `frames.jsonl`・`events.jsonl`（押した物・画面に出す字・ポインタの位置・出しているプロジェクトかタブが替わったコマの `place`）・`outs.jsonl`・`beeps.jsonl` を書く。時計は既定で REC の時計（1 コマごとに 1/fps 進め、その時刻より前の手順を出し、時計の出来事を出し、仕事が終わるまで本物の時間で待ってから描く。最初のコマは準備の後の姿）。キーの受け口・隅の通知・聞き取りの帯・ほかのタイマー・CA の層（speed 0 と timeOffset）をこの時計で動かす。`--clock real` で本物の時計。キーとマウスは窓の口から（KeyFake と同じ。本物のポインタ・システムの出来事は使わない）。ポインタの動きは点の下の view と窓の受け口（⇧V の札）へ、`dur` でコマごとに、修飾キーだけの押し続けは flagsChanged。`aiReread`（AI の変更を読み直す）・`realWait`・`settle`・`mergeConfirm`・`pointer`・`mark` は REC の手順、ほか（中継を読む `poll`・追う時の読み `foTick`・チャットの手順）はチャットのシナリオの手順（`chatStep`）に渡す。05 の 11.3 (a) の門は REC も通す（送るだけ。`REC.merge: true` の時だけ sandbox の中でマージできる）。`tools/video-rec.py`: `build/video/stage` に舞台（verify-fixture・actions・review-fixture の見本を sample-app・sample-actions・sample-review の名前で、keys.json fps・偽の viz の snapshot、セッションの名前は中立）、HOME は `build/video`、作業木の `build/CodeView.app` を全部の置き場所を明示して起こし、コマを ffmpeg で 30 fps・crf 14 の mp4 にまとめて PNG を消し、一覧の絵と `stats.json` を作る。場面は `tools/video-scenes/<id>.json`。main へ入れる前の直し（video-merge-fixes）: 手順 `writeFile` を外す、`cleanWorktree` は舞台の sample-review の下の 1 段の名前だけ、review-fixture の `--out` は `build/video/stage` の下だけ消す、隔離されていない起動を断る（video-rec.py は `REC refused` を不合格にする。`XDG_STATE_HOME` は偽のホームの下で舞台の外、`build/video/.local/state`。舞台の下では 05 の 11.3 (c) で送信の門が閉じる）、舞台の git は `GIT_CEILING_DIRECTORIES` で上のリポジトリへ向かない、偽の viz は起動の途中で止められても残さず、片付けの間は SIGTERM・SIGHUP を止める。T-RC に、断った警告音が REC の数に届くこと・シナリオの中で ⌥E がエディタを起こさないこと・video-rec.py と同じ env で送信の門が開くこと・d の確認の窓・e の断り（状態のフォルダ・`--transcripts-dir`・`JUI_VIZ_HOME` のそれぞれが無い形）を足した |
| later-c（紹介動画の撮影で写った小さな直し） | (C1) 変更の一覧のセッションの名前に、中継で届いた最初の頼み（`origin.kind` が channel、または `<channel` で始まる文）を使わない。次の中継でない文、無ければ中継の名前。末尾から読む道は custom-title だけなので、そのまま。(C2) 「はじめに」のページを出す時にパンくずを作り直す（空）。(C3) キーの一覧（?）の説明を、1 つのタブ位置と同じ字下げでそろえ、説明の欄の中で折り返す（欄の位置は、キーの一番広い描いた幅＋16 pt）。(C4) 追う時に開く git の差分の 1 行目に、追っているセッション（番号 · 名前）を書く。ほかの git の差分は今の文。レビューの直し: C1 は中継の後に人が打った文だけ、C2 は showTransient の側、C3 はキーの欄に本文の幅の 45% の上限、T18 のヘルプの行の期待をタブの形に（11 ファイル）、AI の差分の 1 行目の名前は viz の名前も使う。完了の条件は 09 の V6-40（試験は V1-87・V2-40・V2-46・T18・T-FO） |
| later-d（撮影で見つかった小さい直し 3 つ） | `build/reports/req/later-d-spec.md`。D1: 活動の日の文言を「この日のトランスクリプトに、ファイルを書き換えた記録はありません」にした（Nav.swift の 1 か所だけ。文書と試験には無かった）。D2: OpenAPI の型のリンクにスキーマの名前を持たせ（`specLinkNameKey`、b の跳び先 `.local` も同じ名前）、跳んだ時はその名前のスキーマの部品を選んで、畳まれた節を開く（`SpecVisual.schemaItem`・`reveal(item:)`・`SpecCanvas.select(item:)`）。跳ぶ前の場所は部品で覚える（[ で同じ行の別の部品に戻らない）。b で開いた spec のページでは、その行の部品のうち、跳び先の文字（`POST /members`）と同じ題の部品を選ぶ（`specSelectHit`）。1 行に 1 キーの JSON では、どれも今までと同じ部品になる。D3: 画面の開き方が構成図の時、⇧J・⇧K は sub spec を飛ばす（sub spec の構成図は親の画面の物なので、止まると同じ構成図に戻り続ける）。sub spec の id で開いた構成図は、タブの名前を親の画面にそろえる（一覧の強調は、もう親の行へ移っていた）。完了の条件は 09 の V6-41 |

### 2.14 J2 — チャットに画像を添える

| 項目 | 中身 |
|---|---|
| 範囲 | 入力の列の「画像」のボタンと絵の列、操作 `chat.attachImage`（scope chat、既定のキーなし）、入力欄の貼り付け（`ChatInput` の `paste(_:)` の上書きだけが `NSPasteboard.general` を読む）、上限（10 枚・20 MB）と断りの文（送っている間は足さない。J2b）、種類は先頭のバイトで決め、送る名前の拡張子を中身の物にする（J2b）、普通のファイルだけを読む（J2b）、絵の列（`OverlayScroll`。知らせと帯の高さに入れる。J2b）、送る内容の窓の行、`vPost` の中の `/api/attach`・`attachments`・`/api/attach-remove`（`vizPost` の Content-Type とヘッダーの引数、`vizPostPaths` の 4 つ）、自分の吹き出しの「画像 n 枚」の行と絵、`tools/fake_viz.py` の attach・attach-remove・attachments・`old-attach`・`--attach-fail`、`tools/run-chat.py` の T-IM と静止画 2 枚 |
| 節 | 12 の 13 節（8.2・8.3・8.6b・8.7・9.2・9.3 も）。仕様は `build/reports/req/J-spec.md` の 2 節と 2.4b |
| 依存 | L6（jsonui-cli 2.6.6。viz が `attachments` を受ける）。偽の viz は、L6 の共有の事例 `chat_send_cases.json` が main に入るまでは J-spec の 2.6 の答えで作り、入ったらその写しに合わせる（J2c で、jsonui-cli main 7c11df642・blob 1a298ea3 に合わせた）。J1（返事の Markdown）と吹き出しの作りが重なるので、後から main に入る方が合わせる |
| 前提とする決定 | 依頼者の依頼 J（2026-12-05）。J-spec の 2.4b（担当の問いへの答え、12-05） |
| 完了の条件 | 09 の V6-3（T-IM を含む）・V6-7・V6-20・V6-21。J2 は、L6 の入った viz が配られてから main に入れる。J2b（レビューの 7 つの直し）は J2 の枝の上の 1 コミット |
| 引き渡す物 | 変更、`run-chat.py` の出力、静止画 2 枚（暗い・明るい） |

## 3. 進める順（ビューアがサンプルで先に進む）

| 段 | すること | 完了の条件 |
|---|---|---|
| 0 | 設計者が、00〜09 の各章を 5 節の決定に合わせて直す（6 節の G14） | 改訂済みの 00〜09 |
| 1 | **R**。並行して **L3**（独立）。R の中で作る順は、スキーマ・サンプル・Python と Swift の読み書き・共有アプリ・雛形。リポジトリに入れる順は 2.1 の「入れる順」（01 の 10 節）。01 の試作（R-P1）と T2 はここで | R-1〜R-11（R-6 の文の修正は設計者）、L3-1〜L3-6 |
| 2 | **V1** と **L1** を同時に始める。V2 は 03 の 4 節（描画の語彙）と V2-P1 を先に始める。V3 は 04 の 3〜5 節（git・列挙・セッション）を先に始める。V4 は `httpSend`・`runProc`・`fake_viz.py` を先に始める | V1-1〜V1-24 |
| 3 | **V2** の本体（V1 の型で）。V3 は 04 の 7 節（レビューの組み立て）。L1 の実行系ごとの試作と実装が続く。**L2** はミュータター・スイッチ・戦略を始める | V2-1〜V2-35 |
| 4 | **V3** の本体（04 の 6 節・8 節、`review.json`、spec から開く構成図への「未コミットの変更」の受け渡し）。**V4** の送信・ダイアログ・マージ。L1 が終わり次第、**L2** のエンジンと試作 L2-W・L2-A・L2-I（fixture の分） | V3-1〜V3-14（V3-9 の 04 の 14.2 を除く）、V4-1〜V4-14・V4-16（V4-9 は設計者）、L1-1〜L1-11 |
| 5 | L2 の完了。09 の T1（共有アプリの本物の実行）。設計者が、04 の 14.2（V3-P2）と、L2-W・L2-A・L2-I の実在のプロジェクトの分を行う | L2-1〜L2-8、T1、V3-9 の 04 の 14.2 |
| 6 | ツールチェーンの `<VERIFY_RELEASE>` をリリースする → **L4** の本体。L3 を含むリリースの後で、かつ V4 がビューアの `main` に入った後に、L4 の残り（レビューの指示の節） | L4-1・L4-3 |
| 7 | 通しの確認（09 の 6 節。web の E-1〜E-11 と、共有アプリの `register` を Android・iOS でも、L1 が置いたネイティブの実行の部品に載せて `verify run`・`verify mutate`・`verify status` に通す行）と、性能の表（09 の 7 節）を設計者が 1 回通す。あわせて設計者が、V4-15（= 09 の E-10）と、L4-2（08 の B7.2。設計者が手で）を行う | E-1〜E-11 と Android・iOS の行、P-1〜P-23、V4-15、L4-2 |

ビューアの側が L1・L2 を待たない仕組み:

- V1・V2 は、`tools/verify-fixture.py` が雛形から作る記録（実ファイルの sha256 で「最新」になる）だけを読む。記録を書くコマンドは要らない。
- V3 は、`tools/review-fixture.py` が先端のコミットの sha256 で作る記録を読む。
- V4 は、設定で与えた項目と偽の受け口と使い捨てのリポジトリで動く。
- 記録の形の約束は R のスキーマとサンプルで固定されているので、L1・L2 が後から書く記録は、同じ読むコードでそのまま読める（L1-8・L2-6 が、書いた記録を 01 の厳しい検査に通す）。

**リリースの決まり。** 番号そのものは取りまとめ役が決める（Q30）。

1. `<VERIFY_RELEASE>` は、L1 と L2（`verify run`・`verify mutate`・`verify status`）を両方含む、最初のツールチェーンのリリースの番号。L1 だけのリリースはしない（L1 をツールチェーンの `main` に先に入れるのはよい）。R の `verify/record.py` と `verify/proc.py` は、このリリースかそれより前のリリースに入る。
2. L3（viz とプラグイン 1.5.0）は、`<VERIFY_RELEASE>` に入れても、それより前のリリースに入れてもよい。後になる場合は 08 の B8 の 2 のとおり、L4 のレビューの指示の節だけを L3 のリリースの後に入れる。
3. 段 6 の「入った」は、ツールチェーンの作業単位についてはリリースに含まれたこと、ビューアの作業単位については設計者が `main` に入れたこと。
4. 6 節の G15 は、mutation の記録がまだ無いプロジェクトでの `verify status` の見え方で、リリースの単位ではない。

同じ既存の行を 2 つ以上の作業単位が変える所は、次の順で入れる（後の方が、前の形の上に足す）。この表に無い既存の関数で 2 つ以上の作業単位が触るものは、V2 が先に形を作り、V3・V4 はその入口の中に枝を足す。同じ行を別の形で書き換えない。

| 所 | 変えるもの | 順 |
|---|---|---|
| `Sources/App.swift` の `Options` と `parse()` | `--verify-dir`（R）、`--results-dir`（V1）、`--transcripts-dir`・`stateDirGiven`・`noActions` の項目と `case "--no-actions"`（V3）。V4 は足さず、`noActions` の意味（送信とマージをしない）を実装する | R → V1 → V3 → V4 |
| `Sources/App.swift` の `applicationDidFinishLaunching` と `MainController` の初期化 | `VStore.configure(opts)`（V1）、`reviews` などのプロパティと `reviewStore`、`--transcripts-dir` の値を `transcriptsRoot` に入れる文（V3。`applicationDidFinishLaunching` の中の、`c = MainController(opts)` の前）、`confirm`・`actions` のプロパティと `applicationShouldTerminate`（V4）。05 の 2.2 の `MainController.init` の `transcriptsRoot` の文は V4 では足さない。R の `VERIFYTEST` の入口は `Sources/main.swift`（01 の 13.2）で、ここには入らない | V1 → V3 → V4 |
| `Sources/App.swift` の `handleKey` | V2 がキー（2.3）と `case "a", "d", "u"` の枝（`.review` のときだけ `reviewKey` を呼び、ほかは false を返す。03 の 3.2）を足し、`reviewKey` の空の入口を置く。V3 は `reviewKey` の中身を入れ、Enter に `.review` を足す。V4 が確認ダイアログのキー入力の枝（`if let cf = confirm`）を先頭に足す。K0 が `resolve` と `perform` に分ける（中身は同じ。2.10）。K1 以後、枝は 03 の 3.5.2 の表 | V2 → V3 → V4 → K |
| `Sources/App.swift` の `updateRail`・`revealInNav` | V2 が `reviewRail`・`revealReviewInNav` の空の関数を呼ぶ枝を置く。V3 が中身を入れる | V2 → V3 |
| 履歴: `Sources/App.swift` の `back`・`fwd`・`openFile`・`goBack`・`goFwd`、`Sources/SpecApp.swift` の `specEnter`・`specGoLocal` | 形は V2 の `PagePos`（03 の 2.5）だけ。V2 が `currentPos`・`openPage` を置く。V3 は、レビューのページを `PagePos(rel: "", view: .review(id), line: 0, anchor: 項目のキー)` で積み、`openPage` の `.review` の枝に `openReview` を入れる。04 の `historyEntry` と `review:` で始まる要素は作らない | V2 → V3 |
| `Sources/Code.swift` の `CodePane.show` | タブを探す条件は V2 の `$0.pageKey == doc.pageKey` だけ（`pageKey` は rel・ページの種類・部品 ID を含むので、ページの種類の違いもここで区別される）。V3 は条件を変えず、`.review(id)` の `pageKey` が他と重ならないことだけを確かめる | V2 → V3 |
| `Sources/Code.swift` の `CodePane.updateCrumb`（`:1668`） | 検証ページの枝（V2。レビューのページもこの枝が扱う）、`.change` の差分の枝（V3）。V3 は guard を書き換えない | V2 → V3 |
| `Sources/App.swift` の `updateStatus`・`caretChanged`・`copyLocation`・`openHelp` | 検証ページの枝とフック `reviewStatus`・`reviewLocation` の呼び出し（V2）、`.change` の差分と `openHelp` の `a d u` の 1 行（V3。03 の 3 行の後）。レビューのページの文と場所は V3 がフックの中身として書く | V2 → V3 |
| `Sources/VerifyHooks.swift` | V2 が 9 つのフックを空の中身で置く。V3 がファイルの中身を差し替える（V2 の定義を残さない） | V2 → V3 |
| `Sources/App.swift` の `toggleDiffView` | V2 は変えない（変更箇所のみ表示は `f`）。V3 が `guard` に `d.diffKind != .change` を足す | V3 だけ |
| `Sources/App.swift` の `startTimers`・`windowDidBecomeKey` | `verifyTick()`（V2）、変更の一覧の更新とレビューの stamp の確認（V3） | V2 → V3 |
| `Sources/App.swift` の `Overlay` | 中身のビュー（V2）、`onDismiss`（V4） | V2 → V4 |
| `Sources/Base.swift` の `Pal` | 03 の 4.1 の色の全部（`vOKSoft`・`vBtnLine` を含む。V2 が置く）。V3・V4 は足さない（`vDash`・`vTrack`・`vOff` は作らず、`Pal.vFadeLine`・`Pal.chromeLine`・`Pal.chip` を使う） | V2 だけ |
| `Sources/Base.swift` の git の関数 | `gitRead`（V3）、`runProc`（V4）。`runTool`・`git`・`gitString` は変えない | V3 → V4 |
| `Sources/SpecModel.swift` の `DB`・`SPrim`・`SpecVisual`・`SItem` | `.board`・`.partHead`・`.mark`・`.pbox`（V2）、`.custom`、`SItem` の `key`・`press`・`parent`・`mouseOnly`、`SpecVisual.pane`（V3） | V2 → V3 |
| `Sources/SpecCanvas.swift` の `layoutDoc`・`SpecCanvas.mouseDown`・`SpecHost.inspectorH`・`SpecHost.activate` | 検証ページの枝（V2）。`.custom`・押せる項目（`press`）・下の欄 `pane` の枝（V3）。`mouseDown` の `press` の確かめは `hit` の直後（押せる項目はレビューのページにしか無いので、V2 の枝と重ならない） | V2 → V3 |
| `Sources/Model.swift` の `JApp` | 4 項目（V1）、`parents`（V3） | V1 → V3 |
| `Sources/Model.swift` の `VizSession`・`scanTranscripts` と新設の `transcriptsRoot` | `cwd`、`transcriptsRoot`（新設。`scanTranscripts` の前に置き、`Sources/Model.swift:565` の、トランスクリプトの置き場所を固定で書いた式をこれに替える）と走査の変更（V3）。残りの項目と `Viz.readServer()`（V4） | V3 → V4 |
| `Sources/VerifyActions.swift` | 05 の 1.3 の型と規則の関数、05 の 10.1 の `vMergeFlow`・`vCachedFlow`・`detectFlow`・`flowCache`、仮の中身 2 つ（V3）。仮の中身 2 つの本体の置き換えと残り（V4） | V3 → V4 |
| `Sources/Scenario.swift` の `steps()`、`scenarios.example.json` | 作業単位ごとに自分の `case`・ブロックを足す | 入れた順 |
| `README.md` | 作業単位ごとに自分の節と行を足す。「書くファイル（1 つだけ）」は V3 が「書くファイル」にして `review.json` を足し、V4 が 05 の 12 節の送信とマージの節を足す | 入れた順（V3 → V4） |
| `tools/check-verify-fixtures.py` | スキーマの正本と比べる形と `--app`（R）、`--cases`（V4） | R → V4 |
| `tools/measure.py` | `MEASURE_STATE` を読む 1 行（V3）。ほかは変えない | V3 だけ |
| ツールチェーンの `verify/proc.py` | `run_native`・`capture`（R）、一時ディレクトリ・ロック・後始末・`capture` の書き先の切り替え（L1）。L2 はここに足さない（00 の I10） | R → L1 |
| ツールチェーンの `NOT_A_TOOL`（`jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py`） | 06 の 6.7 の 1 行（R）。L1・L2 は足さない | R だけ |
| ツールチェーンの `verify/source_scan.py` | `mask`・`blocks`・`member_functions`・`find_method`（L1）、`FunctionExtent`・`masked_flags`・`function_extents`・`class_extent`・`same_file_callees`（L2） | L1 → L2 |
| ツールチェーンの `verify/runners.py` | 06 の結果の読み取り（L1）、web の読み取りで `RawResult` に `titles` を入れる（L2。06 の記録に書く値は変えない） | L1 → L2 |
| ツールチェーンの `verify/config.py` | `test.verify` の読み込みと検査（L1）、`load_mutate`（L2） | L1 → L2 |
| ツールチェーンの `cli.py` の `verify` のパーサー | `run`・`status`（L1。L1-P1 が不合格なら `clean` も）、`mutate`（L2） | L1 → L2 |
| ツールチェーンの `jui.config.json` の検査（06 の 3.2） | `test.verify.mutate` を予約のキーとして通す（L1 が置き、L2 が中身を検査する） | L1 → L2 |
| ツールチェーンの `dev-guide/release/run-suites.sh` | `verify run` の 3 つの区間（L1）、`verify mutate` の通しの試験の区間（L2） | L1 → L2 |

## 4. 先に確かめる「要試作」の一覧

どれも、問い・試し方・合否・合格と不合格のときにすることは、右の節に書いてある。結果は、その作業単位の報告に「問い・実行したコマンド・出力・採った分岐」の形で書く。不合格のときにすることが「設計者に戻す」のものは、戻して待つ（勝手に形を変えない）。

試作を行う場所は「場所」の列のとおり。実在のプロジェクトが要るものは、設計者が自分の選んだプロジェクトで、`JSONUI_TEST_VERIFY_DIR`（と `verify mutate` では `JSONUI_TEST_VERIFY_WORK_DIR`）を一時の場所に向けて行う。実装の担当はその手順を報告に書いて渡し、その分は作業単位の完了の条件に入れない。

| 記号 | 問い（短く） | 節 | 担当 | 場所 | いつ | 決まらないと止まる所 |
|---|---|---|---|---|---|---|
| R-P1 | 上位リポジトリの linked worktree の中のサブモジュールの共通ディレクトリ | 01 の 15 | R（Python の側） | pytest の `tmp_path` に作る使い捨てのリポジトリ | `locate_store` を書いた直後 | 01 の例 5 と 1.4 の文、01 の 14.1 の T17 の期待（コードは変わらない。文は設計者が直す） |
| T2 | 生成器が共有アプリの `register` を 3 プラットフォームで束縛できるか | 09 の 9 | R | 共有アプリの写しを `tmp_path` に置いたもの | 共有アプリを置く前 | 共有アプリの「生成」のファイル、V1-1 |
| V1-P1 | 最も大きい spec でメモリが +5 MB 以内か | 02 の 12 | V1 | 02 の 12 の生成した spec と記録 | 型を決めた直後 | `specText` を持つか、キャッシュの上限 |
| V1-P2 | 入力ファイル 1,500 個の見直しで待機の CPU が収まるか | 02 の 12 | V1 | 同上 | `isStale` を入れた直後 | 見直しを分けて回すか |
| V2-P1 | 10 pt のマークが 1 倍の画面で見分けられるか | 03 の 12 | V2 | 共有の fixture | 最初（`drawVMark` だけ作って） | 斜線と半分のマークの形。不合格が続けば凡例の文言を設計者に確認 |
| V2-P2 | 密の配置で部品の名前が読めるか | 03 の 12 | V2（共有の fixture の `home`）。実在のプロジェクトでいちばんメソッドの多い画面を見る半分（03 の 12 の P2）は設計者が受け取りのときに行い、V2 の完了の条件に入れない | 共有の fixture（`home`） | 配置を作った時点 | 密の上段の行数、右の欄の幅 |
| V2-P3 | 横のスクロールと縦のスクロールが混ざらないか | 03 の 12 | V2（ウィンドウを出して手で） | 共有の fixture | 横のスクロールを入れた時点 | スクロールの向きの決め方 |
| V3-P1 | コミットのツリーのハッシュの速さ | 04 の 14.1 | V3 | `tools/review-fixture.py --variant fresh --inputs 450` | `VTree` を作った直後 | worktree から読む近道を足すか |
| V3-P2 | 「検証対象外の処理」を抜粋から見分ける規則が当たる割合 | 04 の 14.2 | 設計者（30 件を人が判定）。V3 は手順と照合のスクリプトを渡す | 設計者の選んだ、`excludedOutcomes` を持つ画面が 10 以上あるプロジェクト | L1 の後（段 5） | 「確認が必要なコード」の 2 番目の種類を残すか |
| V4-P1 | `git merge-tree --write-tree --name-only -z` の出力の形 | 05 の 15.1 | V4 | `build/actions/` の下の使い捨てのリポジトリ | マージの前提を書く前 | 衝突の確認の読み方 |
| V4-P2 | フックの失敗・タイムアウトの後の状態 | 05 の 15.2 | V4 | 同上（フックは使い捨てのリポジトリの中に自分で置く） | マージの実行を書く前 | タイムアウトの止め方 |
| L1-W1 | vitest のカバレッジの引数と出力（06 の 20 の W1） | 06 の 20 | L1 | 06 の 19.4 の web の一時のプロジェクト | web の実行を書く前 | web の argv、位置の数え方 |
| L1-A1 | 空白を含むメソッド名の絞り込み（Gradle。06 の 20 の A1） | 06 の 20 | L1 | L1 が置く Android の小さなプロジェクト（06 の 19.4。生成済みの分岐テストがある） | Android の実行を書く前 | L2 の行ごとの絞り込み |
| L1-A2 | 必ず再実行させる（06 の 20 の A2） | 06 の 20 | L1 | 同上 | 同上 | 古い XML を読まない保証 |
| L1-A3 | init script で JaCoCo の XML を作る（06 の 20 の A3） | 06 の 20 | L1 | 同上（JaCoCo のプラグインを有効にしてある） | 同上 | `jacoco.reportTask` の代替を使うか |
| L1-A4 | `verify run` が利用者の Gradle のデーモンを止めないか（06 の 20 の A4） | 06 の 20 | L1 | 共有アプリの写しに `_verify_native.android_project` でビルドのファイルを書き足したもの | Android の実行を書く前 | Android の argv（`--stop`・`--no-daemon` を付けないこと） |
| L1-I1 | `llvm-cov export` の引数（06 の 20 の I1） | 06 の 20 | L1 | L1 が置く iOS の小さなプロジェクト（06 の 19.4）の一時コピー。(d) の 2 つ目の実行は `_app`（app contracts spec の単体テストだけ。06 の 20 の I1） | iOS の読み取りを書く前 | 対象のバイナリの選び方 |
| L1-I2 | region の形（06 の 20 の I2） | 06 の 20 | L1 | 同上 | 同上 | 06 の 12.4 の表 |
| L1-P1 | 新しい DerivedData でのパッケージの解決（06 の 20 の P1） | 06 の 20 | L1 | 取りまとめ役が指定した、リモートの Swift パッケージを持つプロジェクトを APFS のクローン（`cp -cR <プロジェクト> <一時ディレクトリ>`）で写した先（元のチェックアウトでビルドしない。06 の 20） | iOS の実行を書く前 | 不合格のとき: 設計者に戻さず、DerivedData を `~/Library/Caches/jsonui-test/verify/<store key>/DerivedData` に保持し、`verify clean` を入れる（Q26） |
| L1-X1 | 失敗したテストの結果バンドルの形（06 の 20 の X1） | 06 の 20 | L1 | iOS の小さなプロジェクト | iOS の読み取りを書く前 | `failure.message` の出どころ |
| L2-W | プロジェクトの外の設定で、変異させたソースを読み込み時に差し替えられるか | 07 の 7.3.4 | L2（fixture）、設計者（実在のプロジェクトの 1 画面） | 07 の 17.4 の fixture（web） | web のエンジンを書く前 | web の方式（不合格なら一時コピー） |
| L2-A | 一時コピーの中で、スイッチの後ろに全ミュータントを入れて 1 回ビルドできるか | 07 の 7.4.4 | L2（fixture）、設計者（実在のプロジェクト） | 07 の 17.4 の fixture（Android。L1 のネイティブの部品の上） | Android のエンジンを書く前 | Android の方式（不合格なら 1 ミュータント 1 ビルド） |
| L2-I | 同じく iOS | 07 の 7.5.4 | L2（fixture）、設計者（実在のプロジェクト） | 07 の 17.4 の fixture（iOS。同上） | iOS のエンジンを書く前 | iOS の方式 |
| L3-P1 | `sender` の値がタグの属性に出るか | 08 の A15 | L3 | 一時の HOME の viz と、そのために起こした 1 つのセッション | `channel.py` を変えた直後 | `INSTRUCTIONS` の 1 句と試験の期待 |
| L3-P2 | 届いた文をユーザーの指示として扱うか（合否なし） | 08 の A15 | L3 | L3-P1 と同じ 1 回 | L3-P1 と同じ | 扱わなければ設計者に戻す |
| T1 | 共有アプリの `register`（web）が本物の実行で設計どおりの状態になるか | 09 の 9 | L2（web 向けの実装ができた時点）と R の担当 | 共有アプリの写しの使い捨てのリポジトリ | 段 5 | 通しの確認の期待値 |
| T3 | Android・iOS の写しが、本物の実行で web と同じ状態になるか | 09 の 9 | L1（実行）と設計者（数の決定） | 共有アプリの写しに `_verify_native` でビルドのファイルを書き足したもの | L1 の Android・iOS の実行ができた時点（段 4〜5） | 09 の 6 節の Android・iOS の通しの期待（段 7） |

- L1 の試作は 9 つ。A4 は利用者のデーモンを止めないことを確かめる（Q26）。一時コピーの中で自分のデーモンだけを止められるかは、L2-A の (A3) が確かめる。
- V3-P2 の照合のスクリプト: V3 は、04 の 8.5.1 の手順 2〜4 を Python の標準ライブラリだけで写した、読み取りだけのスクリプト `tools/check-excerpt-rule.py <記録のフォルダ> <アプリのフォルダ>` を置く。出力は、除外のあるメソッドの中の実行されなかった分岐 1 件ごとに `<path>:<line> <method> rule=<当たったステータス> excerpt=<抜粋の 1 行目>` の 1 行（当たらなければ `rule=-`）。設計者は各行に人の判定を付けて、04 の 14.2 の合否を出す。

## 5. 決まったこと（設計者・依頼者の答え）

各章が「未決」として挙げた問いの答え。どれも確定で、各章の本文はこの答えに合わせて改訂されている。「効く所」は、その答えに従って作る作業単位と、答えを詳しく書いている章と節。

| # | 決定 | 効く所 |
|---|---|---|
| Q1 | `suppressed.rule` は 06 の 5 つ（`generated`・`compiler`・`logging`・`unreachable`・`marker`）。`tags` は 06 が実際に書くタグ（`early-exit`・`defensive`・`logging`・`marker-without-reason`）。再スローの分岐先は抑制しない。01 のスキーマの列挙・サンプル・期待する出力をこれに合わせる（00 の I4） | R・L1・V1。01 の 5.2、06 の 12.6 |
| Q2 | `not_applicable` は「この行に適用できるミューテーションがない」。このプラットフォームに無い行は `rows` に書かない（`rows` は `expected` と同じ集合）。ビューアも `verify status` も、`not_applicable` と `unknown` を未計測に数え、検証済みにしない。理由は「適用できるミューテーションがない」／「未実行」（`verify status` は `no applicable mutation`／`mutation not run`）（00 の I5） | R・V1・L1・L2。01 の 7、02 の 6.2、07 の 11 |
| Q3 | mutation の記録の `run.command` は `verify mutate` のコマンド、`run.exit` はその終了コード（00 の I6） | R・L2。01 の 7、07 の 14 |
| Q4 | シグナルで終わったときの終了コードは 128 + シグナル番号（SIGINT 130、SIGTERM 143、SIGHUP 129）（00 の I8） | L1・L2。06 の 2.3、07 の 2.4 |
| Q5 | パレットは 1 つ。名前と値は 03 の `Pal.v*`。04・05 の別名と別の値はやめる（00 の I15） | V2・V3・V4。03 の 4.1 |
| Q6 | spec から開いた構成図のタグは、そのチェックアウトの「未コミットの変更」から付ける。無ければタグなし。V2 はタグなしで開く形と試験用の `VScenarioChange` まで、V3 が入口に「未コミットの変更」を渡す（00 の I14） | V2・V3。02 の 7、03 の 2.4、09 の 3.4 |
| Q7 | `when`・`then` の表示は 03 の `vKVLine` の形（`data.email = ""`、区切りは `, `）。04 の `vPairs` はやめ、04 の期待行と項目のキーをこの形で作り直す（00 の I17） | V2・V3。03 の 6.3、04 の 7.4 |
| Q8 | 共有の試験用アプリは `verify-app` の 1 つで、web は実行できる形。ネイティブの実行に要る部品（骨組みのプロジェクト、ハーネスの約束、実行の補助）は、ツールチェーンの既存の実行つきの試験の置き方（`test_tools/tests/_android_runtime.py`・`_ios_simulators.py` の流儀）に従ってツールチェーンの側に置く。用意するのは L1（2.6）で、L2 の通しの試験と段 7 の Android・iOS の通しの確認は同じ部品を使う（00 の I24） | R・L1・L2。09 の 1・2 |
| Q9 | ボタンの規則は 05 の 1.3（「確かめている…」「マージ済み」を含む）。`--no-actions` のときもボタンは押せて、送信もマージもしないダイアログ（全文の表示とクリップボードへのコピーだけ）を開く。クリップボードへのコピーは `--no-actions` でも使える。V3 だけの版は 2.4 の「V3 だけの版のボタン」（00 の I18） | V3・V4。05 の 1.3・11.1 |
| Q10 | 操作の記録（送信・マージの結果）は `review.json` の変更ごとの値の下の `"actions"` に入れてよい。別のファイルは増やさない（00 の I19） | V3・V4。04 の 9.2、05 の 4.4 |
| Q11 | 画面の語は `worktree`（カタカナにしない）。既存の画面の「ワークツリー」3 か所も V3 が直す（00 の I21） | V3・V4。04 の 12 |
| Q12 | ベースに取り込み済みのブランチ（`git cherry` の出力に `+` が 1 つも無い）は一覧に出さない。出さなかった数だけを知らせの行に出す（00 の M17） | V3。04 の 4.5 |
| Q13 | マージは、レビューした先端のコミット ID を指して行う。前提を 3 つ足す（先端がレビューの時から動いていない、メインのチェックアウトにステージ済みの変更が無い、選んだベースより遅れていない）。マージ先は、メインのチェックアウトの現在のブランチ（00 の M18） | V4。05 の 10 |
| Q14 | 依頼内容 = その変更の最初のコミットより前に、作ったセッションが受け取った最後の指示（人が打ったプロンプト、viz のページからのプロンプト、他のエージェントからのメッセージのどれか）。種類と時刻を添える。見つからなければ「依頼内容は見つからない」と出す（00 の 3.4） | V3。04 の 5.4 |
| Q15 | メインのチェックアウトのブランチ T が上流より進んでいるとき、「未プッシュのコミット（T）」をレビューだけの単位として一覧に出す。マージのボタンは出さない（00 の M20） | V3・V4。04 の 4、05 の 1.3 |
| Q16 | 仕様にない分岐はプラットフォームごとに数える。各件にプラットフォームを表示し、部品の表示は「iOS 2・Android 2・Web 2」の形（00 の M21） | V1・V2。02 の 6.9・6.11、03 の 5 |
| Q17 | `excludedOutcomes` のうち `by: "unit"` は四角にしない。部品の詳細に「別のテストで検証（by: unit）n 件」の畳んだ一覧で出す。`unreachable`・`unexpressible` と `unreachedOps`、`note` だけの行は検証対象外の四角。`verify status` の `excluded` もこの規則で数える（00 の M22・I27） | V1・V2・L1。02 の 4.7・6.4、03 の 6、06 の 17.2 |
| Q18 | 行の `platforms` がそのアプリのどのプラットフォームにも当たらない行は検証対象外。理由は「このアプリにないプラットフォーム向け」（00 の M23） | V1。02 の 6.4 |
| Q19 | 構成図の線の規則は 02 のとおり | V1・V2。02 の 4.8 |
| Q20 | キーは 2.3 のとおり（`g`・`l`・`T`・`f`・`>`・`<`・`H`・`L`。変更のレビューの `a`・`d`・`u` は V3）（K 以後は 03 の 3.5.2 の既定）。変更箇所のみ表示は `f`（`v` は使わない）。既存の `v`・`.`・`,`・`0`・`$` の意味は変えない。構成図の `g` は閉じる、構成図の `m` は何もしない（警告音）（00 の M19） | V2・V3。03 の 3.2・3.3 |
| Q21 | 凡例の文の変更（00 の M11・M12）と、箱の題の決め方（M8）は、03 のとおりに作り、依頼者には伝えるだけ | V2。03 の 14 |
| Q22 | OpenAPI の文書は画面全体の `inputs` に入れない。代わりに `responses.openapi: [{path, sha256}]`（設定 `mock.swagger` のファイル）を持たせ、ビューアはこの一覧だけで API のレスポンスの鮮度を判定する（合わなければ API の四角だけが未計測）。`default` のレスポンスは `responses` に入れない（00 の 8.2） | R・L1・V1。01 の 6.7、02 の 6.7、06 の 13 |
| Q23 | 入力の役割に `unit-test`（単体テストのファイル）を足し、`harness` とは分ける。あわせて、`killedBy` は `{method, branch, also}` と `{target, case}` の両方を受け、`inputs.files[].path` は `../` で始まってよい（00 の 8.2） | R・L1・L2・V1。01 の 4.1・4.2・7 |
| Q24 | `verify status` は、テストなし・失敗／テストが効いていない／抑制されていない仕様にない分岐 があれば終了コード 1、未計測だけなら 3。エージェントの手順書は「記録を引用して報告し、自分の変更で増やした分は直す。前からある分は報告する（黙って消さない）」 | L1・L4。06 の 17、08 の B3・B5 |
| Q25 | viz が `jsonui-test verify …` をテストの実行として数えるかどうかは変えない（今の判定のまま） | L1・L2 |
| Q26 | `verify run` は Gradle の既定のデーモンを使う（`--no-daemon` を付けない。`gradleArgs` の既定は空）。`verify mutate` の一時コピーの中のビルドは `--no-daemon`。実行の前に、その実行が読む古いテスト結果と exec を消すのはよい。DerivedData は実行ごとの消せる場所。L1-P1（オフラインのパッケージ解決）が成立しなければ、`~/Library/Caches/jsonui-test/verify/<store key>/DerivedData` に保持し、`jsonui-test verify clean` で消せるようにする（00 の 7.1） | L1・L2。06 の 6.4・6.5・20 の A4、07 の 7.4 |
| Q27 | `rel_swap` は `>`↔`>=` も含む。タイムアウトは検出に数えない。既定のプラットフォームは設定にある全部。ベースラインは最初と最後の 2 回走らせ、どちらかが失敗したらその画面の結果は `unknown`。一時コピーの中のテストにマークの 1 行を入れるのはよい | L2。07 の 5.3.3・8・9・6.5 |
| Q28 | viz のコードのコメントに書く決定は「2026-12-02、依頼者の決定: CodeView のレビュー画面からの指示は、確認ダイアログの後に viz 経由で送ってよい」 | L3。08 の 0.2・A10 |
| Q29 | 手順書の変更は、ツールチェーンのリリース手順が同期させているすべてのエージェントのリポジトリに入れる（どれかは取りまとめ役が決める） | L4。08 の B8 |
| Q30 | `<VERIFY_RELEASE>` の番号は取りまとめ役が決める。**2.6.0 に決まった（2026-12-02）。** 設計書の本文は `<VERIFY_RELEASE>` のままにし、2.6.0 と読む。番号が変わったときは、この行だけを直す | L4。3 節のリリースの決まり |
| Q31 | 許可待ち・質問待ちのセッションへは警告を出すだけ（送信は止めない） | V4・L3。05 の 6.4 |
| Q32 | 指示文が 20,000 文字を超えたら短い形に詰める。それでも超えたら送信せず、コピーだけ（分けて送らない） | V4・L3。05 の 5.5、08 の A16 |
| Q33 | 日時はローカルの時刻で表示する。試験は `TZ=Asia/Tokyo` で実行する | V1〜V4。00 の 7.1、09 の 3.2 |
| Q34 | iOS の画面テストの結果は、同じテストの結果を持つフォルダがちょうど 1 つのときだけ使う（02 のとおり） | V1。02 の 2.5 |
| Q35 | 部品の詳細に、画面テストの範囲とモック、行ごとの実行を出さない（03 のとおり） | V2。03 の 6 |
| Q36 | 6 つの種類に収まらない変化の入れ先は 04 の 7.8 のとおり | V3。04 の 7.8 |
| Q37 | キーとショートカットは設定で変えられる前提で組む（依頼者、2026-12-04: 「ショートカットやキーバインディングは自由にコンフィグできるようにしたいので、その前提でコード組んで」）。表は 03 の 3.5 | K（2.10）。03 の 3.5 |

## 6. どの章にも書かれていなかったが、実装に要る物

| # | 足りなかった物 | 埋めた所・扱い |
|---|---|---|
| G1 | 共有アプリのファイルの一覧と中身 | 09 の 2 節 |
| G2 | メソッドの多い画面と、記録のない画面の fixture（03 の `large`・`noRecord`） | 09 の 2.3.3・2.3.4（`home`・`login`） |
| G3 | 画面テストの「失敗」「未実行」が現れる結果 | 09 の 3.2 の `uifail` と V1-16 |
| G4 | レビュー項目の種類「テストなし・失敗」が現れる変種 | 09 の V3-4（`broken`） |
| G5 | V2 だけでタグを試す手段 | 09 の 3.4（Q6） |
| G6 | V1 の試験を流す入口 | 09 の 5.2 の前文（`tools/run-verify.sh model` が 09 の 5.2 の `run-verify.py` を流す） |
| G7 | 共有アプリと共有の事例の、2 つのリポジトリの写しを比べる手段 | 09 の 1 節（`tools/check-verify-fixtures.py --app`・`--cases`）。`--app` は R、`--cases` は V4 が足す |
| G8 | 日時の時間帯 | 09 の 3.2（Q33） |
| G9 | `VChange` のマージ先のブランチ、`review.json` の `actions` | 00 の I20・I19（Q10）。V3 が置く |
| G10 | 同じ既存の行を複数の作業単位が変えるときの順 | この章の 3 節の表と、表の前の一般の規則 |
| G11 | 実行できるハーネスの中身（生成器が決めるハーネスの約束） | Q8 のとおり、L1 がツールチェーンの側にネイティブの実行の部品と一緒に用意する。web は 09 の 2.4.4。T1 と段 7 で確かめる |
| G12 | 共有アプリの Android・iOS のビルドのファイル | 共有アプリには置かない。Q8 のとおり、L1 がツールチェーンの側に置く骨組みのプロジェクトに、共有アプリの Android・iOS のソースを載せて実行する（段 7） |
| G13 | ツールチェーンの利用者向けの文書（`jsonui-test verify` のヘルプのほか）とリリースノート | L1・L2 の完了の条件（2.6・2.7）。`test.verify` のキーの表（06 の 3.1）と終了コードの表を文書に入れる |
| G14 | 設計書（この 11 章）を、決定と試作の結果で直す人 | 設計者。実装の担当は章を直さず、報告に書く |
| G15 | mutation の記録がまだ無いとき（`verify mutate` を実行していないプロジェクト）の `verify status` の見え方 | 06 の 17 のとおり、全部の行が `unmeasured`（`no mutation record`）で終了コード 3。リリースの単位ではない（3 節のリリースの決まりの 4） |
| G16 | ビューアが、記録を書いたツールチェーンの版と自分の読める版の違いをどう知らせるか | 01 の 9 節・12 節の 8（`version` が違えば「記録を読めない」と出て未計測）。それ以外の知らせは作らない |

## 7. 引き渡しの形（共通）

**始める所と渡し方。**

- 開始のコミット（各章の行番号の基準と同じ）: ビューアは `main` の 99ac8fd、ツールチェーンは `origin/main` の 49841b752、エージェントの手順書のリポジトリは `main` の 5f064de。作業を始める時に基準が進んでいたら、各章の行番号ではなく関数・型の名前で場所を取り、行番号がずれていた所を報告に書く。
- ビューアのリポジトリ: 作業単位ごとに、`main` から切ったブランチ `verify/<記号の小文字>`（`verify/r`、`verify/v1`〜`verify/v4`）にコミットする。1 節の依存で前の作業単位が要るときは、そのブランチの先端から切る。`main` へのマージと push はしない。設計者が 3 節の順で 1 つずつ受け取り、レビューの後で `main` に入れる。V2・V3・V4 の先に始められる部分（3 節の段 2・3）を別の worktree で進めるのはよい（ブランチは同じ規則）。コミットの書き方は 00 の 7.5。
- ツールチェーンとエージェントの手順書のリポジトリ: そのリポジトリの決まりに従う。ブランチの名前の決まりが無ければ、ビューアと同じ `verify/<記号の小文字>` にする。
- 報告: 作業単位ごとに 1 つ、ビューアのリポジトリのチェックアウトの `build/reports/<記号の小文字>.md` に置く（`build/` は追跡しない。ツールチェーンと手順書の作業単位の報告も、取りまとめ役がここに置く）。報告を追跡ファイルやコミットメッセージに入れない。

作業単位 1 つの報告に、次を入れる。設計者はこれと 09 の一覧で受け取る。

1. 変えたファイルの一覧（新設・変更）と、各章の「既存のコードの変更」の表との対応。表に無い所を変えた場合は、その理由。
2. 09 の 5 節の、その作業単位の番号ごとの結果（実行したコマンド、期待と同じだった行、違った行）。
3. 「要試作」の結果（4 節の記号ごとに、問い・実行したコマンド・出力・採った分岐）。設計者が行う試作は、その手順。
4. 設計と違う形にした所（00 の 8 節の番号か、新しく見つけた食い違い）と、その理由。章の本文と 00 の 8 節や 5 節の決定が違って見えた所は、決定に従って作り、ここに書く。
5. 性能の表（09 の 7 節）の、その作業単位の行の実測値。対応は、P-4・P-7 = V1、P-1〜P-3・P-5・P-6・P-8〜P-11・P-18・P-23 = V2、P-12〜P-16 = V3、P-17・P-22 = V4（P-17 は設計者が受け取りのときに測る）、P-19 = R、P-20 = L1、P-21 = L2。
6. 文言の確認（09 の 8 節）と、追跡ファイルの確認（09 の 8.3）の W-1・W-3・W-4・W-5 の結果。W-2 は、「書かない名前」の一覧を設計者だけが持つので、設計者が受け取りのときに実行する。
7. 試験が触った場所の確認: 既定の state の場所・本物の viz・利用者のリポジトリに書いていないこと（09 の V1-18、V3-1、V4-1、L1-6、L2-5、E-11 の該当するもの）。
8. 残っている物が無いこと: 起こしたプロセス、シミュレーター、一時コピー、`build/` の外の一時ファイル。例外は、利用者の環境で `verify run` が使った Gradle の既定のデーモン（Q26。止めない。`gradlew --stop` を使わない）。試験は 2.6 のとおりデーモンを残さない。
