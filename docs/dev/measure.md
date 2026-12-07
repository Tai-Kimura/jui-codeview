# 計測（開発向け）

README から移した、計測と試験のシナリオの流し方です。

シナリオ（S1–S5、S5x、KEYS、ALL、WAIT、SPEC、ATTR、API、VBOARD など検証のページ）はウィンドウを画面外に置いたまま流れます（Dock に出ず、前面も奪いません）。各場面が整うと、計測スクリプトが 10 秒（WAIT は 3 秒）待って外から `footprint` を測り、その値を静止画のステータスバーに入れてから撮ります。

1. `scenarios.example.json` を `scenarios.local.json` にコピーし、自分のプロジェクトの id・ファイル・行に書き換える（`*.local.json` は git に入りません）。`day` で「変更」の日を固定すると、別の日に流しても同じ場面になります（空なら今日、今日の AI の編集が無ければ最後にあった日）
2. `./build.sh`
3. 1 つだけ: `python3 tools/measure.py S4`（`--appearance light --suffix=-light` なども可）
4. 全部: `tools/run-all.sh`
5. spec の表示: `tools/run-spec.sh`（`scenarios.local.json` の `SPEC` に 3 つの spec と行。静止画 SPEC、1 ファイルを表示と生の JSON で 1 つずつ計測する SPEC1、明るい見た目を 1 枚、`ATTR` の部品の属性の静止画と境目を引いた形、属性を開いたままの計測。結果は `build/spec-results.jsonl`）。API の飛び先は `python3 tools/measure.py API`（`API` に spec と、その API の箱の JSON の行。箱を選んで下の帯と `b` の行き先を記録し、1 つずつ撮る。`follow` で着いた先からさらに `b`、`cmdPane` / `cmdPage` で下の欄 / ページの中のスキーマの名前を ⌘クリック）
6. 検証のモデル: `--scenario VMODEL`（`VMODEL` に `app`・`screens`・`rounds`。画面ごとにモデルの行（`VSCREEN`・`VPART`・`VROW` など）と照合の確かめ `VFRESHCHECK` を標準出力に出す。2 回目からは `VSTALE` で見直しの答えを出してから作り直す。静止画は撮らない）
7. 検証のページ: `VBOARD`（構成図）・`VPART`（部品の詳細）・`VLEGEND`（凡例）・`VKEYS`（キーとクリック）・`VSTALE`（記録が古くなったときの作り直し。`--frontmost` で流す）・`VRACE`（開いてすぐ閉じる）・`V1`（`V1_PAGE=board|part|large` の 1 ページを開いて計測）。設定は `VERIFY` の塊で、`tools/verify-fixture.py` が作る `scenarios.json` に入っている（`--verify-dir`・`--results-dir` も付けて流す）。`V_SHORT=1` で最初の場面だけ。試験は `tools/run-verify.sh ui`（合否あり）、計測と静止画は `tools/run-verify.sh perf`（合否なし。結果は `build/verify-results.jsonl`）
8. 変更のレビュー: `tools/run-review.sh`（`./build.sh` の後、使い捨てのリポジトリを `tools/review-fixture.py --variant <名前>` で `build/fixtures/review/` に作り、シナリオ `REVIEW` を変種ごとに流して `tools/review-fixture.py --check <名前>` で比べる。全部合えば計測（`REVIEW` と基準の `REVIEW0`）と、明るい・暗い見た目の静止画を撮り、`REVIEW ALL OK`）。1 つだけ流すときは、`docs/verify/04-viewer-review.md` の 13.1 の「ビューアの呼び出し」の環境（`HOME` と `CFFIXED_USER_HOME` を空のフォルダ `build/fixtures/review-home/<名前>` に、git の 6 つ、`env -u …`）で、`MEASURE_STATE=<状態のフォルダ>` を付けて `measure.py` を呼ぶ（`measure.py` がそのフォルダを `--state-dir` に渡す）。`review-fixture.py` の `--variant` と `--check` には、同じフォルダを指す `REVIEW_HOME` を付ける。`REVIEW_REPEAT=5` は、同じ変更のページを 5 回開き直して組み立ての時間だけを出す（`--inputs 450` と組み合わせ、コミットのツリーのハッシュの速さを測る。`docs/verify/04-viewer-review.md` の 14.1）。`tools/check-excerpt-rule.py <記録のフォルダ> <アプリのフォルダ>` は、「検証対象外の処理」を抜き書きから見分ける規則を確かめる、読み取りだけのスクリプト（同じ章の 14.2）
9. 送信とマージ: `VSEND`（指示の送信）・`VMERGE`（マージ）・`VPRIMARY`（下のボタンの種類の規則）。設定は `tools/run-actions.py` が場合ごとに作る

送信とマージの試験: `python3 tools/run-actions.py`（偽の受け口 `tools/fake_viz.py` と、`build/actions/` に作る使い捨てのリポジトリだけを使います。本物の viz・本物のリポジトリには触れません）

紹介動画のコマ: `python3 tools/video-rec.py tools/video-scenes/<場面>.json [--scale 1|2] [--appearance dark|light] [--draw layer|cache] [--clock step|real] [--keep-png] [--measure] [--fresh-stage]`。REC は紹介動画の撮影専用です。`tools/video-rec.py` の舞台（`build/video/stage`、HOME は `build/video`）でだけ流します（試験 T-RC は `build/chat` の中で流します）。送信は舞台の偽の受け口へだけ、マージは `REC.merge` の時だけ舞台の中で行います。利用者の状態のフォルダ・トランスクリプト・中継には触れません（状態のフォルダ・`--transcripts-dir`・`JUI_VIZ_HOME` のどれかを指さない起動は `REC refused not-isolated` で断ります）。シナリオ `REC` を、`build/video/stage` に作る舞台（リポジトリの見本 sample-app・sample-actions・sample-review と偽の受け口 `tools/fake_viz.py` だけ。HOME は `build/video`）で画面の外のまま流し、コマを `build/video/out/<場面>[-1x][-cache][-real][-measure]/` の `<場面>.mp4`（30 fps、crf 14）にまとめます（既定は 2 倍・層から描く・REC の時計。PNG はまとめた後に消す。`--keep-png` で残す）。同じフォルダに、押した物の記録 `events.jsonl`（編集でキーとポインタを描くため。`dur` の付いた動きはコマごとの位置。出しているプロジェクトかタブが替わったコマには `place` の行）、`frames.jsonl`・`outs.jsonl`（fps の繰り返しの出た時刻）・`beeps.jsonl`、1 秒に 1 枚の一覧の絵 `sheet.png`、数 `stats.json`（コマの抜け・断った数・待った回数と一番長い待ち）が出ます。REC の時計は 1 コマずつ進み（手順の `t` はその秒）、キーの受け口・隅の通知・聞き取りの帯・CA の層・ほかのタイマーをその時計で動かします。git や偽の受け口との話など本当にかかる仕事は、時計を止めたまま本物の時間で待ちます（`realWait`・`settle`、コマを描く前の待ちは 3 秒まで）。場面の JSON は `launch`（起動 A・B・R・R2・D）・`prep`（撮らない頭の手順）・`steps`・`end` と、`pause` の手順で snapshot を書き換える `pauses`、偽の受け口の `reply`・`replyAfter`・`deliverAfter`、撮りの間だけ worktree の未コミットの変更を外す `cleanWorktree`（書式は `tools/video-rec.py` の頭）。舞台の見本は 1 回だけ作ります（`--fresh-stage` で作り直す）。撮った後の不合格（アプリが撮りを断った `REC refused`・送信の門が閉じた・`REC.merge` の場面でマージの門が閉じた・`TALK unsent`・`REC FAIL`（できなかった手順）・コマが無い・抜けた・3 秒を超えた待ち・警告音）は終わりの値 1。試験は `python3 tools/run-chat.py T-RC`

結果はすべて `build/`（git に入りません）に出ます: 静止画 `build/shots/*.png`、数値 `build/results.jsonl` と `build/run-all.txt`、ログ `build/logs/`、起こした PID `build/pids.txt`。スクリプトは自分で起こした PID だけを SIGTERM で止め、消えたことを確かめます。

静止画には見ているプロジェクトの中身が写ります。外へ出さないでください。

## WAIT（回答待ち）

viz は、エージェントが質問ツール（AskUserQuestion）で人に質問している間、そのエージェントを `state: "waiting"`・`waitingOn: "question"` にし、セッションを `status: "waiting"`・`waitingFor: "question"` にします（許可のプロンプトでは `waitingOn` が無く、viz の言葉では「許可待ち」）。文章で質問してターンを終えただけのセッションは「待機」です。ヘッダーは「⚠ N 回答待ち」（質問）と「⚠ N 許可待ち」（許可）を分けて出します。

わざと作れない状態なので、WAIT は viz の snapshot（GET のみ）を 2 秒ごとに最大 `--wait-timeout` 秒読み、待っているエージェントがいるプロジェクトを開いてヘッダーとプロジェクト一覧を撮ります。

```sh
python3 tools/measure.py WAIT                  # 先に起動し、その後 60 秒以内に質問ツールで質問する
python3 tools/measure.py WAIT --wait-timeout 120
```

見つかれば `build/shots/WAIT-header.png` と `build/shots/WAIT-switcher.png`、見つからなければ `build/shots/WAIT-none-switcher.png`。標準出力の `WAIT found …` / `WAIT none …` の行が結果です（`build/results.jsonl` にも残ります）。

## インストーラーの確かめ

`python3 tools/check-installer.py` で、インストーラーを偽のホームで確かめます（手元のリポジトリから入れ、ネットワークは使いません）。

- 本物のビルドを 2 回含みます: (a) は Command Line Tools で（その SDK が macOS 26 以上の時。無ければ選ばれている方で）、(b) は `xcode-select -p` で選ばれている方で。
- `--quick` は、本物のビルドを除いた場合だけを流します。
- `--red <名前>` は、確かめを外した写しで、その場合が手で書いた落ち方で落ちることを見ます。名前は `d`（bundle id）・`e`（動いているかの 1 回目）・`lsof`（lsof が失敗した時）・`putback`（前の app を戻す 2 つの道）・`f`（Command Line Tools）・`j2`（途中で止められた時に戻す）。
- `/Applications` に入れようとする場合（`.`・`..` を含む形、`--src-dir /Applications` の形、PATH の先に GNU のような stat がある形も）は、clone できないリポジトリと、呼ばれたら印を残す偽の lsof で流します（確かめが崩れても clone で止まり、試験は赤になります）。`--app-dir /applications` は、大文字と小文字を分けるボリュームでは `(i3) skipped` と出して数えません。
- `--quick` と `--red <名前>` のほかの引数は、使い方を出して 2 で終わります。

`python3 tools/keys-doc.py --check` は、`docs/keys.md` が `KeyMap.table` から作った物と同じかを見ます（`tools/run-verify.sh` を引数なしで流すと、最初に流れます）。
