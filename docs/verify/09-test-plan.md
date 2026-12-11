# 09 試験の計画（全部の作業単位）

この章は、検証ビューの実装を受け取った設計者（レビューする人）が実行する確認を 1 か所にまとめる。扱うのは、(1) 章ごとにばらばらに書かれた fixture の役割分けと、共有の試験用アプリ `tools/fixtures/verify-app`（架空の 3 プラットフォームのアプリ。ツールチェーンの試験に同じものを写す）のファイルの一覧と中身、(2) 記録の雛形と共有サンプル、(3) 作業単位（R・V1〜V4・L1〜L4）ごとの受け入れ試験の番号つきの一覧、(4) 生成からマージまでの通しの確認、(5) 性能とメモリの目標と測り方、(6) 文言の確認、である。各章の受け入れ試験の中身（期待する出力の全文）は各章にあり、この章は「どの順で、どのコマンドを実行し、何が出れば合格か」を書く。章の間で食い違っていた所は、00 の 8 節の決着の形で書いてある。

## 1. fixture の全体

会員登録の画面の fixture は、章ごとに目的が違うものが 7 種類ある。1 つにまとめず、役割を分ける。**リポジトリをまたいで共有するのは 1・2・7 だけ**で、ほかは持ち主の章の試験だけが使う。

| # | fixture | 置き場所（ビューア） | 置き場所（ツールチェーン） | 持ち主 | 使う試験 |
|---|---|---|---|---|---|
| 1 | 共有サンプルの記録 | `tools/fixtures/verify-record/` | `test_tools/tests/fixtures/verify-record/` | 01 の 11（正本はスキーマの正本のリポジトリの `specs/vectors/verify-record/`） | R（読み書き・検査）。記録の形だけを確かめる。ソースは架空で、ツリーと照合すると必ず「古い」になる |
| 2 | 共有の試験用アプリ `verify-app` | `tools/fixtures/verify-app/`（正本） | `test_tools/tests/fixtures/verify-app/`（写し）と、ネイティブの部品を書き足す補助モジュール `test_tools/tests/_verify_native.py`（ツールチェーンだけ。2.4.6） | この章の 2 節 | V1・V2（構造と状態）、L1・L2 の実行つきの試験（3 プラットフォーム）、通しの確認（生成 → `verify run` → `verify mutate`） |
| 3 | 記録の雛形と画面テストの結果 | `tools/fixtures/verify-app-records/all/`、`tools/fixtures/verify-app-results/all/` | 置かない | この章の 3 節（02 の 11.2 の `all` と同じ中身） | V1・V2（「最新」まで再現する。`tools/verify-fixture.py` が実ファイルから `inputs` を計算する） |
| 4 | レビュー用の使い捨てリポジトリ | `tools/review-fixture.py` が `build/fixtures/review/` に作る（ファイルは置かない） | — | 04 の 13 | V3。前（main）と後（ブランチ）の 2 つのツリーが要るので、スクリプトがコミットを積んで作る |
| 5 | 送信とマージの使い捨てリポジトリと偽の受け口 | `tools/run-actions.py` が `build/actions/<場合>/` に作る。`tools/fixtures/actions/` に指示文の期待値 | — | 05 の 14 | V4。項目は設定で与えるので、spec は最小 |
| 6 | 読み取り・ミュータターの単体の入力 | — | `test_tools/tests/fixtures/verify/`（06 の 19.3 の、行番号まで固定したソースと実行系の出力）、`test_tools/tests/fixtures/verify-mutate/`（07 の 17.1 の 3 言語のソース） | 06・07 | L1・L2 の単体試験。行番号まで固定した入力で、読み取りと書き換えの規則を 1 つずつ確かめる。実行はしない |
| 7 | 送信の口の共有の事例（23 件） | `tools/fixtures/actions/review_send_cases.json`（写し） | `jui_tools/tests/fixtures/viz/review_send_cases.json`（正本） | 08 の A14.5 | L3（本物のサーバー）と V4（偽の受け口が同じに答えること） |
| 8 | チャットの送信の事例 | `tools/fixtures/actions/chat_send_cases.json`（写し） | `jui_tools/tests/fixtures/viz/chat_send_cases.json`（正本） | 12 の 6.10 | L5（本物のサーバー）と V6（偽の受け口） |

- 4・5・6 を 2 に寄せない理由: 4 は履歴が要る。5 は spec の中身を使わない。6 は期待値（分岐先の行番号、ミュータントの表）が入力の 1 行ごとに決まっていて、ソースを変えると期待値を全部作り直すことになる。
- **実行できる試験用アプリは `verify-app` の 1 つだけ**（00 の I24）。06 の 19.4 の Android・iOS の実行つきの試験と、07 の 17.4 の通しの試験（3 プラットフォーム）は、`verify-app` の `register` を使う。06 の `verify-android/`・`verify-ios/` と 07 の `verify-mutate/app/` は作らない。web は `verify-app` の写しだけで実行できる。Android・iOS は、写しに 2.4.6 の補助モジュールでビルドのファイルを書き足して実行する。
- 写しを同じに保つ仕組み: 1 は 01 の 10 節（`check-canonical-sync.py` と `tools/check-verify-fixtures.py <スキーマの正本のチェックアウト>`）。2 は `tools/check-verify-fixtures.py --app <ツールチェーンのチェックアウト>`（この章が足す引数）で、`tools/fixtures/verify-app` と `<チェックアウト>/test_tools/tests/fixtures/verify-app` を 1 と同じ規則（両方向、1 バイトずつ）で比べ、同じなら `OK: <n> file(s) byte-identical`（`<n>` は 2.2 の一覧のファイルの数。比べる時にスクリプトが数える）。7 と 8 は同じスクリプトの `--cases <ツールチェーンのチェックアウト>`（2 つのファイルを名前で並べて比べる）。どれも、違えば違いを 1 行ずつ出して終了コード 1、チェックアウトが無ければ `CANNOT ATTEMPT: …` で 2。
- 「生成」のファイル（2.2）を作り直す順番: ツールチェーンの生成器の出力が変わると、まずツールチェーンの `test_verify_app_fixture.py`（2.2）が赤になる。生成器を変えた人が、その変更と同じコミットで、写しの「生成」のファイルを 2.2 のコマンドで作り直す（ツールチェーンが先）。設計者は受け取りのときに、写しの同じバイト列をビューアの正本に入れ、`check-verify-fixtures.py --app` を通す（ビューアが後）。間の期間は、ビューアの `--app` の比較だけが赤になる（どのファイルが違うかを 1 行ずつ出す）。ビューアの正本を先に変えることはしない（ツールチェーンの試験が赤のままになり、生成器の変更と切り離されるため）。

## 2. 共有の試験用アプリ `verify-app`

架空の会員登録アプリ。`jui.config.json` は fixture の一番上（使い捨てのリポジトリの一番上）に置く。試験は fixture を使い捨ての git リポジトリに写して使い、fixture のフォルダそのものをビューアで開かない。

### 2.1 この fixture が満たすこと

| 要ること | 出どころ | 満たし方 |
|---|---|---|
| モックと同じ数の `register`（部品 10、分岐・ケース・レスポンス 33 件） | 02 の F2〜F8・F11、03 の 11.1 | 2.3 の spec |
| 状態 6 つすべて | 00 の 3.3 | 2.6 の表 |
| 形の端（プラットフォームの絞り込み、`note` の行、`alsoStatuses`、`unreachedOps`、`by: "unit"` の除外、辞書の `unitContracts`、`eventHandlers`、レイアウトが無い、この画面の対象外のプラットフォームだけを指す行、アプリに無いプラットフォームだけを指す行） | 02 の F9 | `settings`（2.3.5） |
| 親と sub に分かれた画面 | 02 の F10 | `profile` |
| メソッドが 8 を超える画面（密の配置、契約のないメソッドの畳み、「分岐なし」と「検証なし」） | 03 の 10.1 の `large` | `home`（2.3.3、記録は 3.2 の `home`） |
| 記録のない画面 | 03 の 10.1 の `noRecord` | `login`（雛形を置かない） |
| アプリ全体の帯 | 02 の F7 | `app_contracts.spec.json` と `ApiClient` |
| 本物の生成器・`verify run`・`verify mutate` に通せる | 通しの確認（6 節）、L1・L2 | `register`（2.4）。web は写しだけで、Android・iOS は 2.4.6 の `_verify_native.py` がビルドのファイルを書き足して |

### 2.2 ファイルの一覧（これで全部）

「生成」= ツールチェーンの生成器の出力をそのまま置く（手で書かない・編集しない）。「形だけ」= 2.5 の形の行を持ち、コンパイルは通るが中身の無いテスト。パスは fixture の一番上から。

| パス | 種類 | 中身 |
|---|---|---|
| `jui.config.json` | 手書き | 2.3.1 |
| `.gitignore` | 手書き | 2 行: `web/node_modules`、`web/.vite-cache/` |
| `docs/screens/json/register.spec.json` | 手書き | 2.3.2 |
| `docs/screens/json/settings.spec.json` | 手書き | 2.3.5 |
| `docs/screens/json/profile.spec.json`、`profile/profile_header.spec.json`、`profile/profile_form.spec.json` | 手書き | 2.3.10 のとおり（02 の F10 を満たす）。親の `metadata` は `name: "Profile"`、`displayName: "プロフィール"`、`layoutFile: "profile"` |
| `docs/screens/json/home.spec.json` | 手書き | 2.3.3 |
| `docs/screens/json/login.spec.json` | 手書き | 2.3.4 |
| `docs/screens/json/app_contracts.spec.json` | 手書き | 2.3.6 |
| `docs/screens/layouts/register.json` | 手書き | 2.3.7 |
| `docs/screens/layouts/profile.json`、`home.json`、`login.json` | 手書き | 2.3.7 の形で、その画面の契約のあるメソッドを 1 つ以上束縛する。`settings.json` は**置かない**（F9） |
| `docs/api/openapi.json` | 手書き | 2.3.8 |
| `tests/mocks/generated/members/createUser.mock.json`、`tests/mocks/generated/members/.mock.schema.json`、`tests/mocks/generated/sessions/postLogout.mock.json`、`tests/mocks/generated/sessions/.mock.schema.json` | 生成 | fixture の一番上で `jsonui-test mock generate`（`jui.config.json` の `mock.swagger` と `mock.mockDir` を読む）。出力先は `<mockDir>/generated/<最初のタグ>/<operationId>.mock.json`（`jsonui-cli: test_tools/jsonui_test_cli/mock/generate.py:68`）で、モックのある各フォルダに `.mock.schema.json` も書かれる（同 `:105`）。`createUser` のシナリオは `default`（201）・`error_409`・`error_422`・`error_500`・`error_503` |
| `tests/screens/register/register.test.json` | 手書き | 2.3.9 |
| `web/package.json` | 手書き | `{"name": "verify-app-web", "private": true, "type": "module", "devDependencies": {"vitest": "4.1.11", "@vitest/coverage-v8": "4.1.11"}}`。lock と `node_modules` は置かない（実行するときは、ツールチェーンの固定した vitest のフォルダへのリンクを張る。6 節の E-1） |
| `web/vitest.config.mjs` | 手書き | 1 行: `export default { cacheDir: ".vite-cache", test: { environment: "node", include: ["tests/unit/**/*.test.ts"] } };`（vitest のキャッシュを、リンク先のツールチェーンのチェックアウトではなく、このフォルダの git が無視する所に書かせる。`jsonui-cli: test_tools/tests/test_branch_notices_reach_agent_runs.py:98` の `_runner_files` と同じ理由） |
| `web/src/viewmodels/RegisterViewModel.ts` | 手書き | 2.4.1 |
| `web/src/usecases/RegisterUseCase.ts`、`web/src/repositories/UserRepository.ts`、`web/src/api/ApiClient.ts` | 手書き | 2.4.2 |
| `web/src/helpers/EmailNormalizer.ts`、`web/src/helpers/PasswordStrength.ts` | 手書き | 2.4.3 |
| `web/tests/unit/generated/register.branches.test.ts`、`web/tests/unit/generated/jsonui-branch-runtime.ts` | 生成 | 2.5 の web のコマンドの出力（14 本: `onSubmit` 1〜7、`onEmailChanged` 1〜4、`onPasswordChanged` 1〜3） |
| `web/tests/unit/generated/settings.branches.test.ts` | 形だけ | `onSave` の 1・2・2 の写し 2 つ（502・503）・4、`onClose` の 1 の 6 本（F9）。`/settings` を文書に載せないので生成器には通さない |
| `web/tests/unit/generated/home.branches.test.ts`、`login.branches.test.ts` | 形だけ | 2.3.3・2.3.4 の行の全部 |
| `web/tests/unit/branch-harness/register.ts` | 手書き | 2.4.4（生成器が探す名前 `<harnessDir>/<screen>.ts`。`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:6861` の `_harness_file_path`） |
| `web/tests/unit/contracts/PasswordStrength.contract.test.ts` | 手書き | `describe("PasswordStrength", …)` に `it` 4 つ（名前は 2.3.2 のケース名）。2.4.3 の入力と期待で実際に確かめる |
| `web/tests/unit/contracts/ApiClient.contract.test.ts` | 手書き | `describe("ApiClient", …)` に `it("unauthorized_logs_out")`・`it("upgrade_required_shows_notice")`。`globalThis.fetch` を 401・426 を返す関数に差し替え（`afterEach` で戻す）、`post` が `ApiError` を投げ、`Session` の `logout`・`showUpgradeNotice` が 1 回呼ばれたことを確かめる |
| `web/tests/unit/contracts/SettingsFormatter.contract.test.ts` | 形だけ | `describe("SettingsFormatter", …)` に `it("formats_on", () => {})` だけ（F9） |
| `android/app/src/main/java/com/example/verifyapp/` の `RegisterViewModel.kt`・`RegisterUseCase.kt`・`UserRepository.kt`・`EmailNormalizer.kt`・`PasswordStrength.kt`・`ApiClient.kt` | 手書き | 2.4.5 |
| `android/app/src/test/java/com/example/branchtests/RegisterBranchesTest.kt`、`JsonuiBranchRuntime.kt` | 生成 | 2.5 の Android のコマンドの出力 |
| `android/app/src/test/java/com/example/branchtests/RegisterBranchHarness.kt` | 手書き | 2.4.4。関数 `createRegisterBranchHarness(baseUrl: String, dispatcher: TestDispatcher): BranchHarness`（`branch_tests.py:6865`・`:4009`） |
| `android/app/src/test/java/com/example/branchtests/HomeBranchesTest.kt`、`LoginBranchesTest.kt` | 形だけ | 2.3.3・2.3.4 の行の全部 |
| `android/app/src/test/java/com/example/unittests/PasswordStrengthContractTest.kt`、`ApiClientContractTest.kt` | 手書き | `class <target>ContractTest` に `@Test fun <case>()`。web の同じ名前のテストと同じ入力・同じ期待を確かめる（`ApiClient` は MockWebServer で 401・426 を返す） |
| `ios/Sources/VerifyApp/` の `RegisterViewModel.swift`・`RegisterUseCase.swift`・`UserRepository.swift`・`EmailNormalizer.swift`・`PasswordStrength.swift`・`ApiClient.swift` | 手書き | 2.4.5 |
| `ios/Tests/Generated/RegisterBranchesTest.swift`、`JsonuiBranchRuntime.swift` | 生成 | 2.5 の iOS のコマンドの出力 |
| `ios/Tests/Generated/RegisterBranchHarness.swift` | 手書き | 2.4.4。関数 `createRegisterBranchHarness() -> BranchHarness`（`branch_tests.py:6867`・`:5235`） |
| `ios/Tests/Generated/HomeBranchesTest.swift`、`LoginBranchesTest.swift` | 形だけ | 2.3.3・2.3.4 の行の全部 |
| `ios/Tests/Unit/PasswordStrengthContractTests.swift`、`ApiClientContractTests.swift` | 手書き | `nonisolated final class <target>ContractTests: XCTestCase` に `@MainActor func test_<case>()`（生成器が出す分岐テストと同じ形。2.4.6 の `defaultIsolation(MainActor)` では、クラスを `nonisolated` にしないと `init`・`setUp`・`tearDown` の isolation が合わずコンパイルできない）。web と同じ入力・同じ期待（`ApiClient` は `URLProtocol` の差し替えで 401・426 を返す） |

置かないもの（置かないことが試験の一部）: `settings` のレイアウト、`settings` の iOS・Android の生成済みテスト、`profile` の生成済みテスト、`SettingsFormatter` の実装と iOS の単体テスト、`home`・`login`・`settings`・`profile` の実装。Gradle・SwiftPM のビルドのファイルは、この fixture には置かず、ツールチェーンの `_verify_native.py` が書く（2.4.6）。

- 「生成」のファイルを最新に保つ試験（ツールチェーン、`test_tools/tests/test_verify_app_fixture.py`、R が新設）: 写しを `tmp_path` に写し、`register` を 3 プラットフォームで、2.5 のコマンドに `--check` を付けて通し、終了コード 0。`mock generate --check` も終了コード 0。`--check` はステータスとシナリオの変化しか止めない（`detail` の文や整形、`.mock.schema.json` の違いは通る）ので、加えて、写しの中で `jsonui-test mock generate` を実行し、`tests/mocks/generated/` の下の全ファイルのバイト列が実行の前と同じであることを確かめる。コマンドはフラグを全部書いた形のまま使い、L1 で `test.verify` が読まれるようになった後も変えない（フラグが設定に勝つ。06 の 3.4）。
- 生成器が `register` を束縛できない（`bindings.errors`）ときは、spec・モック・文書の側を直す（生成ファイルを手で書かない）。

### 2.3 spec と設定

#### 2.3.1 `jui.config.json`

```json
{
  "spec_directory": "docs/screens/json",
  "layouts_directory": "docs/screens/layouts",
  "api_directory": "docs/api",
  "platforms": {
    "ios":     { "root": "ios",     "unitTestsDir": "Tests/Unit", "testModule": "VerifyApp" },
    "android": { "root": "android", "unitTestsDir": "app/src/test/java/com/example/unittests",
                 "testPackage": "com.example.unittests" },
    "web":     { "root": "web",     "unitTestsDir": "tests/unit/contracts" }
  },
  "mock": { "mockDir": "tests/mocks", "swagger": ["docs/api/openapi.json"] },
  "test": {
    "testDir": "tests",
    "artifacts": { "android": { "appId": "com.example.verifyapp" } },
    "verify": {
      "web": { "cwd": "web", "generatedDir": "web/tests/unit/generated",
               "harnessDir": "web/tests/unit/branch-harness", "sourceRoots": ["src"] },
      "android": { "cwd": "android", "task": ":app:testDebugUnitTest",
                   "generatedDir": "android/app/src/test/java", "harnessDir": "android/app/src/test/java",
                   "package": "com.example.branchtests", "sourceRoots": ["app/src/main/java"] },
      "ios": { "cwd": "ios", "scheme": "VerifyApp", "testTarget": "VerifyAppTests", "module": "VerifyApp",
               "destination": { "name": "verify-app fixture" },
               "generatedDir": "ios/Tests/Generated", "harnessDir": "ios/Tests/Generated", "sourceRoots": ["Sources"] }
    }
  }
}
```

`test.verify` のキーは 06 の 3.1 のとおり。iOS は `project`・`workspace` を書かない（2.4.6 の Swift パッケージを `-scheme` だけで実行する）。`destination.name` のシミュレーターは置かない: 試験は必ず環境変数 `JSONUI_TEST_VERIFY_IOS_UDID` で、その試験が作った機器を指す（06 の 3.1 の優先順）。Android の `gradleArgs` は書かない（既定のまま。00 の 7.1 の Gradle の行）。ビューアは `test.verify` を読まない（02 の 1.3 が読むのは `platforms`・`test.testDir`・`test.artifacts.android.appId`）。

#### 2.3.2 `register.spec.json`

全文（`unitContracts` の後ろまで。インデントは 2 つの空白、ファイルの最後は改行 1 つ）:

```json
{
  "type": "screen_spec",
  "version": "1.0",
  "metadata": {
    "name": "Register",
    "displayName": "会員登録",
    "description": "メールアドレスとパスワードで会員を登録する画面",
    "layoutFile": "register"
  },
  "structure": {
    "components": [
      { "type": "TextField", "id": "email_field", "description": "メールアドレスの入力欄" },
      { "type": "TextField", "id": "password_field", "description": "パスワードの入力欄" },
      { "type": "Button", "id": "submit_button", "description": "登録ボタン" }
    ],
    "layout": { "root": "register_root", "children": ["email_field", "password_field", "submit_button"] }
  },
  "dataFlow": {
    "viewModel": {
      "methods": [
        { "name": "onSubmit", "description": "登録の送信。RegisterUseCase を呼ぶ。" },
        { "name": "onEmailChanged", "description": "メール入力。EmailNormalizer で全角を半角に変換してから形式を確認する。",
          "params": [{ "name": "value", "type": "String" }] },
        { "name": "onPasswordChanged", "description": "パスワード入力。PasswordStrength で強度を判定する。",
          "params": [{ "name": "value", "type": "String" }] }
      ]
    },
    "useCases": [
      { "name": "RegisterUseCase", "description": "登録処理", "repositories": ["UserRepository"],
        "methods": [{ "name": "register" }] }
    ],
    "repositories": [
      { "name": "UserRepository", "description": "会員の作成",
        "methods": [{ "name": "createUser", "endpoint": "POST /members" }] }
    ],
    "apiEndpoints": [{ "method": "POST", "path": "/members", "notes": "会員作成 API" }]
  },
  "branchContracts": {
    "methods": {
      "onSubmit": {
        "branches": [ …下の表の 7 行… ],
        "excludedOutcomes": { "api.createUser": { "500": { "by": "unreachable", "reason": "サーバーは 500 を返さない" } } }
      },
      "onEmailChanged": { "branches": [ …4 行… ] },
      "onPasswordChanged": { "branches": [ …3 行… ] }
    }
  },
  "unitContracts": [
    { "target": "PasswordStrength", "cases": [ …下の表の 4 件… ] }
  ]
}
```

`branches` の各要素は `{"when": <表の when>, "then": <表の then>}`（このキーの順）。

`onSubmit.branches`（7 行。02 の F2 と同じ）:

| n | `when` | `then` |
|---|---|---|
| 1 | `{"data.email": ""}` | `{"api.createUser": "not-called", "data.emailError": "@register_email_required"}` |
| 2 | `{"data.passwordStrength": "weak"}` | `{"api.createUser": "not-called", "data.strengthTone": "danger"}` |
| 3 | `{"data.isSubmitting": true}` | `{"data.isSubmitting": true}` |
| 4 | `{"api.createUser": "default"}` | `{"api.createUser": "called", "transition": "complete"}` |
| 5 | `{"api.createUser": "error_409"}` | `{"api.createUser": "called", "transition": "login", "data.loginEmail": "@data.email"}` |
| 6 | `{"api.createUser": "error_422"}` | `{"api.createUser": "called", "data.fieldErrorsVisibility": "visible"}` |
| 7 | `{"api.createUser": "error_503"}` | `{"api.createUser": "called", "data.errorMessage": "@register_error_busy", "data.retryVisibility": "visible"}` |

`onEmailChanged.branches`（4 行。`when` は `arg.value`。00 の I26）:

| n | `when` | `then` |
|---|---|---|
| 1 | `{"arg.value": ""}` | `{"data.email": "", "data.emailError": "@register_email_required"}` |
| 2 | `{"arg.value": "abc"}` | `{"data.email": "abc", "data.emailError": "@register_email_invalid"}` |
| 3 | `{"arg.value": "abc@example.com"}` | `{"data.email": "abc@example.com", "data.emailError": ""}` |
| 4 | `{"arg.value": "ａｂｃ@example.com"}`（先頭の 3 文字は全角） | `{"data.email": "abc@example.com", "data.emailError": ""}` |

`onPasswordChanged.branches`（3 行）:

| n | `when` | `then` |
|---|---|---|
| 1 | `{"arg.value": "abcdefgh"}` | `{"data.passwordStrength": "weak", "data.strengthTone": "danger"}` |
| 2 | `{"arg.value": "abc12345"}` | `{"data.passwordStrength": "medium", "data.strengthTone": "caution"}` |
| 3 | `{"arg.value": "abc123!?wxyz"}` | `{"data.passwordStrength": "strong", "data.strengthTone": "ok"}` |

`unitContracts[0].cases`（各要素は `{"name", "intent"}`）:

| `name` | `intent` | 入力 | 期待 |
|---|---|---|---|
| `empty_is_none` | `空なら強度なし` | `""` | `"none"` |
| `letters_only_is_weak` | `英字だけなら弱い` | `"abcdefgh"` | `"weak"` |
| `alnum_is_medium` | `英字と数字なら中くらい` | `"abc12345"` | `"medium"` |
| `alnum_symbol_is_strong` | `英字と数字と記号なら強い` | `"abc123!?wxyz"` | `"strong"` |

`@register_email_required` のような `@<キー>` の値は、ハーネスの `resolveString` が `"@" + キー` を返すことで、ViewModel が書く文字列と一致する（2.4.4）。fixture に文字列の表は置かない。

#### 2.3.3 `home.spec.json`（メソッドの多い画面）

`type: "screen_spec"`、`version: "1.0"`。`metadata`: `name: "Home"`、`displayName: "ホーム"`、`description: "一覧の画面"`、`layoutFile: "home"`。`structure`: `{"components": [], "layout": {"root": "home_root", "children": []}}`。`dataFlow.viewModel.methods` は次の 14 個をこの順で（`{"name": …}` だけ。`description` は書かない）。`useCases`・`repositories`・`unitContracts` は無い。

- 契約のあるメソッド 10 個: `onRefresh`・`onSearchChanged`・`onFilterTap`・`onSortTap`・`onItemTap`・`onFavoriteTap`・`onLoadMore`・`onRetry`・`onBannerTap`・`onTabChanged`。それぞれ `branches` は 2 行で、`i` 番目のメソッド（1 始まり）の行は、1 = `{"data.mode": "m<i>a"}` → `{"data.lastAction": "<メソッド名>:a"}`、2 = `{"data.mode": "m<i>b"}` → `{"data.lastAction": "<メソッド名>:b"}`。
- 契約のないメソッド 4 個: `onAppear`・`onScroll`・`onPullDistanceChanged`・`onDisappear`。

生成済みテスト（形だけ）は 3 プラットフォームに 20 本ずつ。記録は case `home`（3.2）だけにある。期待（記録なし、`none`）: 部品は 15（画面 1 + メソッド 14。アプリ全体の `ApiClient` を入れて 16）、契約のある行 20 はすべて未計測、契約のない 4 つは `verify=unmeasured` で 1 行に畳まれる（`VDUMP group count=4 open=0`）。メソッドが 8 を超えるので密の配置（`dense=1`）。case `home` での期待は 5.2 の V1-23。

#### 2.3.4 `login.spec.json`（記録のない画面）

`type: "screen_spec"`、`version: "1.0"`。`metadata`: `name: "Login"`、`displayName: "ログイン"`、`description: "ログインの画面"`、`layoutFile: "login"`。`structure` は `home` と同じ形（`root` は `login_root`）。`dataFlow.viewModel.methods`: `onLogin`・`onForgotTap`。`onLogin.branches`: 1 = `{"data.email": ""}` → `{"data.emailError": "@login_email_required"}`、2 = `{"data.password": ""}` → `{"data.passwordError": "@login_password_required"}`、3 = `{"data.email": "a@example.com", "data.password": "x"}` → `{"transition": "home"}`。`onForgotTap.branches`: 1 = `{}` → `{"transition": "reset"}`。生成済みテスト（形だけ）は 3 プラットフォームに 4 本ずつ。記録の雛形は**どの case にも置かない**。期待: 4 行とも `oo??`・未計測、青い四角は 0。

#### 2.3.5 `settings.spec.json`（形の端）

02 の F9 のとおりに、次の 3 つを決めて書く（全文はこの形）。`onSave.branches` の 5 は 4 と同じ `when`・`then` で `platforms: ["android"]`、6 は 4 と同じ `when`・`then` で `platforms: ["desktop"]`:

```json
{
  "type": "screen_spec",
  "version": "1.0",
  "metadata": { "name": "Settings", "description": "通知などの設定を変える画面", "platforms": ["ios", "web"], "layoutFile": "settings" },
  "structure": { "components": [], "layout": { "root": "settings_root", "children": [] } },
  "dataFlow": {
    "viewModel": { "methods": [ { "name": "onSave", "description": "設定を保存する。" }, { "name": "onAppear" }, { "name": "onToggleNotifications" } ] },
    "repositories": [ { "name": "SettingsRepository", "methods": [
      { "name": "saveSettings", "endpoint": "PUT /settings" }, { "name": "fetchSettings", "endpoint": "GET /settings" } ] } ]
  },
  "stateManagement": { "eventHandlers": [ { "name": "onClose", "description": "閉じる" } ] },
  "branchContracts": {
    "unreachedOps": { "api.fetchSettings": { "reason": "起動時に取得済みのため、この画面からは呼ばない" } },
    "methods": {
      "onSave": {
        "branches": [ …02 の F9 の 1〜6… ],
        "excludedOutcomes": { "api.saveSettings": { "401": { "by": "unit", "reason": "共通処理テストで確かめる" } } }
      },
      "onClose": { "branches": [ { "when": {}, "then": { "transition": "back" } } ] }
    }
  },
  "unitContracts": { "target": "SettingsFormatter", "cases": [
    { "name": "formats_on", "intent": "オンを表示する" },
    { "name": "formats_off", "intent": "オフを表示する", "platforms": ["ios"] } ] }
}
```

- `displayName` は書かない（無いときの表示を確かめる。F9）。
- `excludedOutcomes` の `by: "unit"` の 401 は、四角にも状態の数にも入らず、部品の詳細に「別のテストで検証（by: unit）1 件」の畳んだ一覧で出る（00 の 3.3、M22）。`onSave` の数（`rows=6`、`x=3`）は 02 の場合 9 のとおり。
- 5 行目（`["android"]`）は、アプリには android がある（`jui.config.json` の `platforms`）が、この画面の `metadata.platforms`（`ios`・`web`）から外れているので、検証対象外で理由は「この画面の対象外のプラットフォーム向け」。6 行目（`["desktop"]`）はこのアプリにないプラットフォームだけを指すので、理由は「このアプリにないプラットフォーム向け」（00 の 3.3・M23、02 の 6.4 の 3）。

#### 2.3.6 `app_contracts.spec.json`

```json
{
  "type": "app_contracts_spec",
  "version": "1.0",
  "metadata": { "name": "verify-app", "description": "アプリ全体の約束" },
  "unitContracts": [
    { "target": "ApiClient", "cases": [
      { "name": "unauthorized_logs_out", "intent": "401 ならログアウトする" },
      { "name": "upgrade_required_shows_notice", "intent": "426 なら更新の案内を出す" } ] }
  ],
  "apiOutcomeRules": [
    { "id": "session", "statuses": ["401", "426"], "sideCalls": ["postLogout"],
      "verifiedBy": ["unauthorized_logs_out", "upgrade_required_shows_notice"],
      "reason": "認証切れと更新の要求は ApiClient がどの画面でも同じに扱う" }
  ]
}
```

`sideCalls` は空にできず、`mock.swagger` の operationId に解決できなければ `contracts coverage` の誤りになる（`jsonui-cli: test_tools/jsonui_test_cli/contract_declarations.py:553`）。そのため OpenAPI の文書に `postLogout` を載せる（2.3.8）。

#### 2.3.7 レイアウト `register.json`

```json
{
  "type": "View",
  "id": "register_root",
  "orientation": "vertical",
  "child": [
    { "type": "TextField", "id": "email_field", "onTextChange": "@{onEmailChanged}" },
    { "type": "TextField", "id": "password_field", "secure": true, "onTextChange": "@{onPasswordChanged}" },
    { "type": "Button", "id": "submit_button", "text": "登録する", "onClick": "@{onSubmit}" }
  ]
}
```

`profile.json`・`home.json`・`login.json` は同じ形で、その画面の契約のあるメソッドを `Button` の `onClick` に 1 つずつ束縛する（`id` は `<メソッド名>_button`）。

#### 2.3.8 `docs/api/openapi.json`

```json
{
  "openapi": "3.0.3",
  "info": { "title": "verify-app", "version": "1.0.0" },
  "paths": {
    "/members": { "post": {
      "operationId": "createUser", "tags": ["members"],
      "requestBody": { "required": true, "content": { "application/json": { "schema": { "$ref": "#/components/schemas/CreateUserRequest" } } } },
      "responses": { "201": { "description": "作成した" }, "409": { "description": "登録済み" },
                     "422": { "description": "入力が正しくない" }, "500": { "description": "サーバーの誤り" },
                     "503": { "description": "混み合っている" } } } },
    "/sessions/logout": { "post": {
      "operationId": "postLogout", "tags": ["sessions"],
      "responses": { "204": { "description": "ログアウトした" } } } }
  },
  "components": { "schemas": { "CreateUserRequest": { "type": "object", "required": ["email", "password"],
    "properties": { "email": { "type": "string" }, "password": { "type": "string" } } } } }
}
```

`/settings` は**載せない**（F11）。`postLogout` を呼ぶ画面は無いので、どの画面の API の部品にもならない。

#### 2.3.9 `tests/screens/register/register.test.json`

```json
{
  "type": "screen",
  "metadata": { "name": "register" },
  "source": { "layout": "register.json" },
  "cases": [
    { "name": "initial", "steps": [{ "assert": "visible", "id": "email_field" }] },
    { "name": "valid_input", "steps": [{ "assert": "visible", "id": "password_field" }] },
    { "name": "submitting", "steps": [{ "assert": "visible", "id": "submit_button" }] },
    { "name": "created", "steps": [{ "assert": "visible", "id": "email_field" }] },
    { "name": "busy", "steps": [{ "assert": "visible", "id": "submit_button" }] }
  ]
}
```

画面テストは実行しない（結果のファイルは 3.2 の雛形が持つ）。中身はスキーマ（テストランナーのリポジトリの `schemas/screen-test.schema.json`）に通る最小の形。

#### 2.3.10 `profile`（親と sub に分かれた画面）

02 の F10 を満たす 3 つの spec とレイアウト。3 つの spec は、下の全文のバイト列のまま置く（末尾に改行 1 つ。`login.spec.json` の整形とは違ってよい）。`strings` のキー（`@profile_…`）は文字列の表に足さない（この画面は生成にも検証にも通さない。2.5）。

`docs/screens/json/profile.spec.json`（全文）:

```json
{
  "type": "screen_parent_spec",
  "version": "1.0",
  "metadata": { "name": "Profile", "displayName": "プロフィール", "description": "プロフィールを見て直す画面", "layoutFile": "profile" },
  "subSpecs": [
    { "file": "profile/profile_header.spec.json", "name": "header", "description": "アバターの部分" },
    { "file": "profile/profile_form.spec.json", "name": "form", "description": "入力の部分" }
  ]
}
```

`docs/screens/json/profile/profile_header.spec.json`（全文）:

```json
{
  "type": "screen_sub_spec",
  "version": "1.0",
  "metadata": { "name": "ProfileHeader", "displayName": "プロフィール（ヘッダー）", "description": "アバターの部分", "parentSpec": "profile.spec.json" },
  "structure": { "components": [], "layout": { "root": "profile_header_root", "children": [] } },
  "dataFlow": { "viewModel": { "methods": [ { "name": "onAvatarTap" } ] } },
  "branchContracts": {
    "methods": {
      "onAvatarTap": {
        "branches": [
          { "when": { "data.avatarEditable": false }, "then": { "data.avatarSheetVisibility": "gone" } },
          { "when": { "data.avatarEditable": true }, "then": { "data.avatarSheetVisibility": "visible" } }
        ]
      }
    }
  }
}
```

`docs/screens/json/profile/profile_form.spec.json`（全文）:

```json
{
  "type": "screen_sub_spec",
  "version": "1.0",
  "metadata": { "name": "ProfileForm", "displayName": "プロフィール（入力）", "description": "入力の部分", "parentSpec": "profile.spec.json" },
  "structure": { "components": [], "layout": { "root": "profile_form_root", "children": [] } },
  "dataFlow": { "viewModel": { "methods": [ { "name": "onSaveProfile" }, { "name": "onAvatarTap" } ] } },
  "branchContracts": {
    "methods": {
      "onSaveProfile": {
        "branches": [
          { "when": { "data.displayName": "" }, "then": { "data.displayNameError": "@profile_name_required" } },
          { "when": { "data.displayName": "a" }, "then": { "data.displayNameError": "@profile_name_too_short" } },
          { "when": { "data.displayName": "Taro" }, "then": { "transition": "home" } }
        ]
      },
      "onAvatarTap": {
        "branches": [
          { "when": {}, "then": { "data.avatarSheetVisibility": "visible" } }
        ]
      }
    }
  }
}
```

`onAvatarTap` は 2 つの sub にある。合成では先に出た `profile_header` の 2 行が残り、`profile_form` の 1 行は使われない（02 の F10 が確かめる点）。

`docs/screens/layouts/profile.json`: 2.3.7 の規則のとおり、合成した画面の契約のあるメソッドを、この順で `Button` に 1 つずつ束縛する。`id` は `profile_root`、子は `onAvatarTap_button`（`onClick: "@{onAvatarTap}"`）と `onSaveProfile_button`（`onClick: "@{onSaveProfile}"`）の 2 つ。`text` と整形は `home.json`・`login.json` と同じ規則にする。

この fixture で `jsonui-test generate unit-stubs --check` を流すと終了コード 1 になる（`SettingsFormatter` の iOS・Android の単体テストを置いていないため。置かないことが試験の一部。2.2）。Android を MISSING と数えるのは、`unit-stubs --check` が画面の `metadata.platforms` を見ないためで、検証ビューと `verify run` は、画面の spec の単体テストのケースを、その画面の対象のプラットフォームの中だけで見る（02 の 13 節の表、01 の 6.4）。fixture の試験（2.2）では `unit-stubs --check` を流さない。

### 2.4 実装とテスト側のファイル

通しの確認で、`register` の状態が設計どおり（分岐 3 だけ「テストが効いていない」、`EmailNormalizer` に「仕様にない分岐」が 2 件、ほかは検証済み）になるように書く。**行番号に頼る期待値は作らない**（頼るのは 6 の fixture の役目）。

**範囲と分岐先の決定（06 の 11.5・12.1 に入れる。15 節の crossChapter）**: 画面の記録の `extents` には、(a) ViewModel のメソッド、(b) その画面の `unitContracts[].target` のクラス（`contracted: true`）に加えて、(c) その実行の実装ファイル（06 の 9.2）で宣言されたクラスのうち (a)(b) でないもの（`owner.kind: "helper"`、`contracted: false`）を入れる。ただし (d) app contracts spec の `unitContracts[].target` のクラスを宣言するファイルは、画面の記録の `extents`・`unexecuted` に入れない（そのクラスの分岐先は `_app` の記録が持つ）。`inputs.files` の実装ファイルと `scope.real` には (d) のファイルも入れる（実行したファイルなので鮮度に効く）。この決定で、`register` の web の記録は `EmailNormalizer`（分岐先 2 件が実行されない）、`RegisterUseCase`・`UserRepository`（分岐先 0）を範囲に持ち、`ApiClient.ts` の 401・426 の分岐先は入らない。

#### 2.4.1 `web/src/viewmodels/RegisterViewModel.ts`

```ts
import { ApiError } from "../api/ApiClient";
import { EmailNormalizer } from "../helpers/EmailNormalizer";
import { PasswordStrength, Strength } from "../helpers/PasswordStrength";
import { RegisterUseCase } from "../usecases/RegisterUseCase";

export interface RegisterData {
  email: string;
  password: string;
  passwordStrength: Strength;
  isSubmitting: boolean;
  emailError: string;
  strengthTone: string;
  fieldErrorsVisibility: string;
  errorMessage: string;
  retryVisibility: string;
  loginEmail: string;
}

export class RegisterViewModel {
  constructor(
    public data: RegisterData,
    private readonly useCase: RegisterUseCase,
    private readonly navigate: (destination: string) => void,
  ) {}

  async onSubmit(): Promise<void> {
    if (this.data.email === "") {
      this.data.emailError = "@register_email_required";
      return;
    }
    if (this.data.passwordStrength === "weak") {
      this.data.strengthTone = "danger";
      return;
    }
    if (this.data.isSubmitting) return;
    this.data.isSubmitting = true;
    try {
      await this.useCase.register(this.data.email, this.data.password);
      this.navigate("complete");
    } catch (error) {
      this.data.isSubmitting = false;
      const status = (error as ApiError).status;
      if (status === 409) {
        this.data.loginEmail = this.data.email;
        this.navigate("login");
      } else if (status === 422) {
        this.data.fieldErrorsVisibility = "visible";
      } else {
        this.data.errorMessage = "@register_error_busy";
        this.data.retryVisibility = "visible";
      }
    }
  }

  onEmailChanged(value: string): void {
    const email = EmailNormalizer.normalize(value);
    this.data.email = email;
    if (email === "") {
      this.data.emailError = "@register_email_required";
    } else if (!email.includes("@")) {
      this.data.emailError = "@register_email_invalid";
    } else {
      this.data.emailError = "";
    }
  }

  onPasswordChanged(value: string): void {
    this.data.password = value;
    const strength = PasswordStrength.of(value);
    this.data.passwordStrength = strength;
    if (strength === "weak") {
      this.data.strengthTone = "danger";
    } else if (strength === "medium") {
      this.data.strengthTone = "caution";
    } else {
      this.data.strengthTone = "ok";
    }
  }
}
```

設計の要点（変えるときはここを保つ）:

- 分岐 3（送信中にもう一度押す）は、`then` が `data.isSubmitting = true` だけを見る。成功の道は `isSubmitting` を戻さないので、`if (this.data.isSubmitting) return;` を効かなくしても、条件を反転しても、テストは成功のままになる（「テストが効いていない」）。
- ほかの 13 行は、その行の `then` が見る書き込み・遷移のうち、少なくとも 1 つを落とすと失敗する（全部ではない。`onEmailChanged` の 3・4 の `emailError = ""` は、ハーネスの初期値が `""` なので、落としても失敗しない。この 2 行は `data.email` への書き込みを落とすと失敗する）。
- `onSubmit` に、どの行も通らない分岐先を作らない（500 だけの分岐先、既定値つきの引数、`??`・`&&`・`||` を書かない）。「仕様にない分岐」は `EmailNormalizer` の 2 件だけにする。

#### 2.4.2 `RegisterUseCase.ts`・`UserRepository.ts`・`ApiClient.ts`

```ts
// web/src/usecases/RegisterUseCase.ts
import { UserRepository } from "../repositories/UserRepository";

export class RegisterUseCase {
  constructor(private readonly repository: UserRepository) {}
  async register(email: string, password: string): Promise<void> {
    await this.repository.createUser(email, password);
  }
}
```

```ts
// web/src/repositories/UserRepository.ts
import { ApiClient } from "../api/ApiClient";

export class UserRepository {
  constructor(private readonly client: ApiClient) {}
  async createUser(email: string, password: string): Promise<void> {
    await this.client.post("/members", { email, password });
  }
}
```

```ts
// web/src/api/ApiClient.ts
export class ApiError extends Error {
  constructor(readonly status: number) {
    super("HTTP " + status);
  }
}

export interface Session {
  logout(): void;
  showUpgradeNotice(): void;
}

export class ApiClient {
  constructor(private readonly baseUrl: string, private readonly session: Session) {}
  async post(path: string, body: unknown): Promise<void> {
    const response = await fetch(this.baseUrl + path, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
    if (response.status === 401) {
      this.session.logout();
    }
    if (response.status === 426) {
      this.session.showUpgradeNotice();
    }
    if (!response.ok) {
      throw new ApiError(response.status);
    }
  }
}
```

UseCase と Repository には分岐を書かない（「呼び出し元のテストで検証」になる条件: 分岐先が 0 で、範囲内で実行される）。`ApiClient.ts` の分岐先は 2.4 の冒頭の (d) により画面の記録に入らない。

#### 2.4.3 `EmailNormalizer.ts`・`PasswordStrength.ts`

```ts
// web/src/helpers/EmailNormalizer.ts
const FULL = "０１２３４５６７８９ａｂｃｄｅｆｇｈｉｊｋｌｍｎｏｐｑｒｓｔｕｖｗｘｙｚＡＢＣＤＥＦＧＨＩＪＫＬＭＮＯＰＱＲＳＴＵＶＷＸＹＺ";
const HALF = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";

export class EmailNormalizer {
  static normalize(value: string): string {
    let out = "";
    for (const ch of value) {
      const index = FULL.indexOf(ch);
      if (index >= 0) {
        out += HALF[index];
      } else if (ch === "＠") {
        out += "@";
      } else {
        out += ch;
      }
    }
    if (out !== out.trim()) {
      out = out.trim();
    }
    return out;
  }
}
```

`unitContracts` に `EmailNormalizer` は無い（専用のテストがない）。`onEmailChanged` の 4 行は、全角の `＠` と前後の空白を渡さないので、`else if (ch === "＠")` の分岐先と `if (out !== out.trim())` の分岐先はどのテストでも実行されない（仕様にない分岐 2 件。どちらも `kind: "if-then"`）。

```ts
// web/src/helpers/PasswordStrength.ts
export type Strength = "none" | "weak" | "medium" | "strong";

export class PasswordStrength {
  static of(value: string): Strength {
    if (value === "") return "none";
    const hasDigit = /[0-9]/.test(value);
    const hasSymbol = /[^A-Za-z0-9]/.test(value);
    if (hasDigit && hasSymbol) return "strong";
    if (hasDigit) return "medium";
    return "weak";
  }
}
```

`verify run` は分岐テストと単体テストを 1 つのプロセスで実行し、カバレッジを合わせて読む（06 の 6.3）。`PasswordStrength` の分岐先は単体テストで全部実行される。

#### 2.4.4 ハーネス

プラットフォームごとに 1 ファイル。生成器が決めるハーネスの約束（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:3742` の `BranchHarness`、Android `:4309`、iOS `:5620`）に従う。見本は、ツールチェーンの実行つきの試験が書く動くハーネス `_FEED_HARNESS`（`jsonui-cli: test_tools/tests/test_branch_notices_reach_agent_runs.py:128`）。実行に要るほかのファイル（`node_modules` のリンク、`vitest.config.mjs`）の見本は同じファイルの `_runner_files`（`:98`）。

3 つに共通の決定:

1. ViewModel を、`data` が次の値の状態で作る（行の `when` の `data.*` が `setState` でこれを上書きする）: `email: "taro@example.com"`、`password: "abc123!?wxyz"`、`passwordStrength: "strong"`、`isSubmitting: false`、残りの文字列は `""`。
2. `RegisterUseCase`・`UserRepository`・`ApiClient` は**実物**を組み立てる（モックにしない）。HTTP だけを、生成テストのランタイムが差し替える（web: `fetch`、Android: MockWebServer、iOS: `URLProtocol`）。`Session` は何もしない実装を渡す。
3. 遷移: `navigate` に渡された文字列を順に記録する。`expectTransition(d)` は、最後に記録された文字列が `d` でなければ例外（Kotlin は `AssertionError`、Swift は `XCTFail` の後に戻る）を投げる。
4. `resolveString(key)` は `"@" + key` を返す（ランタイムが拒むのは、空・キーそのもの・`_<キー>` で終わる識別子の 3 つ。`branch_tests.py:3626-3637`。`@` を含む値は識別子でないので通る）。
5. 行の期待（`then`）の比較は書かない。ハーネスが持つ検査は、約束が求める `expectTransition` と `resolveString` の 2 つだけ。

web（`web/tests/unit/branch-harness/register.ts`）の全文:

```ts
import { applyDeclaredKeys, settle } from "../generated/jsonui-branch-runtime";
import { ApiClient, Session } from "../../../src/api/ApiClient";
import { UserRepository } from "../../../src/repositories/UserRepository";
import { RegisterUseCase } from "../../../src/usecases/RegisterUseCase";
import { RegisterData, RegisterViewModel } from "../../../src/viewmodels/RegisterViewModel";

export const apiOrigins = ["https://api.verify-app.test"];

export function createHarness() {
  const navigations: string[] = [];
  const session: Session = { logout() {}, showUpgradeNotice() {} };
  const data: RegisterData = {
    email: "taro@example.com", password: "abc123!?wxyz", passwordStrength: "strong", isSubmitting: false,
    emailError: "", strengthTone: "", fieldErrorsVisibility: "", errorMessage: "", retryVisibility: "", loginEmail: "",
  };
  const client = new ApiClient(apiOrigins[0], session);
  const vm = new RegisterViewModel(data, new RegisterUseCase(new UserRepository(client)),
    (destination) => { navigations.push(destination); });
  return {
    vm,
    readField(name: string): unknown { return (vm.data as unknown as Record<string, unknown>)[name]; },
    invoke(name: string): unknown { throw new Error(`branch-harness: '${name}' is not bound in the data store`); },
    setState(state: Record<string, unknown>): void { applyDeclaredKeys(vm.data, state); },
    expectTransition(destination: string): void {
      const last = navigations[navigations.length - 1];
      if (last !== destination) throw new Error(`expected transition to '${destination}', got '${last ?? "none"}'`);
    },
    resolveString(key: string): string { return "@" + key; },
    settle(): Promise<void> { return settle(); },
    tearDown(): void {},
  };
}
```

- 生成テストはメソッドを `h.vm.<メソッド>(<引数>)` で直接呼ぶ（`branch_tests.py:2464`）。`invoke` は呼ばれない（この fixture にはデータストアが無いので、約束どおり名前で投げる）。
- `apiOrigins` の値は、`ApiClient` の `baseUrl` と同じ。

Android（`RegisterBranchHarness.kt`、package `com.example.branchtests`）:

- `fun createRegisterBranchHarness(baseUrl: String, dispatcher: TestDispatcher): BranchHarness` が、`ApiClient(baseUrl, session)` から ViewModel までを組み立て、ViewModel の `scope` に `CoroutineScope(dispatcher)` を渡し、`BaseBranchHarness(vm, dispatcher)`（`branch_tests.py:4723`）を継ぐ `object` を返す。
- 上書きするもの: `readField(name)` と `setState(state)` は `vm.data` の 10 個のプロパティを `when (name)` で読み書きする（基底の実装は `vm` 自身のフィールドを読むので、`data` の中に届かない）。`expectTransition`・`resolveString` は共通の決定の 3・4。`invoke` は基底のまま（メソッドを名前と引数の数で呼ぶ。`:4930`）。

iOS（`RegisterBranchHarness.swift`）:

- `func createRegisterBranchHarness() -> BranchHarness` が、`ApiClient(baseURL: URL(string: "https://api.verify-app.test")!, session:)` から ViewModel までを組み立て、`BaseBranchHarness`（`branch_tests.py:6077`）を継ぐクラスのインスタンスを返す。
- 上書きするもの: `apiOrigin` は上の URL。`setState` は `vm.data` の 10 個のプロパティを `switch` で書く（Swift には反射の書き込みが無い）。`invoke(name, args:)` は `switch name` で `onSubmit()`・`onEmailChanged(args[0] as! String)`・`onPasswordChanged(args[0] as! String)` を呼ぶ。`expectTransition`・`resolveString` は共通の決定の 3・4。`readField` は基底のまま（`vm.data` の中を読む。`:6089-6097`）。

#### 2.4.5 Android・iOS の実装

2.4.1〜2.4.3 の 6 つのクラスを、次の規則で写す。

- クラス・メソッド・プロパティの名前は同じ。Kotlin の package は `com.example.verifyapp`、Swift のモジュールは `VerifyApp`。`Strength` は文字列（`"none"`・`"weak"`・`"medium"`・`"strong"`）にする。`RegisterData` は全部 `var` のプロパティを持つクラス。
- `if`・`else if`・`else`・早期 return・`try`/`catch`（Swift は `do`/`catch`）の形と順を変えない。三項・`?:`・`??`・`&&`・`||`・`guard let`・`when`・`switch` を足さない（分岐先の数とミュータントの候補をプラットフォームでそろえるため）。`PasswordStrength.of` の `hasDigit && hasSymbol` だけはそのまま写す。
- 非同期: ネイティブの生成テストはメソッドを同期で呼び（Android は名前と引数の数で反射で呼ぶ、iOS はハーネスの `invoke`）、その後でランタイムの `settle` を待つ。そのため `onSubmit` は同期の関数にし、送信中の確認までを同期で行い、`useCase.register` からを非同期の仕事の中で行う（Kotlin は `scope.launch { … }`、Swift は `Task { … }`）。UseCase・Repository・ApiClient の送信は Kotlin が `suspend fun`、Swift が `async throws`。
- エラーは `ApiError`（`status: Int` を持つ）。Kotlin は `class ApiError(val status: Int) : Exception("HTTP $status")`、Swift は `struct ApiError: Error { let status: Int }`。`catch` は `ApiError` だけを捕まえる（Kotlin `catch (error: ApiError)`、Swift `catch let error as ApiError`）。
- HTTP: Kotlin の `ApiClient` は OkHttp（`OkHttpClient().newCall(…).execute()` を `withContext(Dispatchers.IO)` の中で）で `baseUrl + path` に POST する。Swift の `ApiClient` は `URLSession.shared.data(for:)` で `baseURL.appendingPathComponent(path)` に POST する（ランタイムの `URLProtocol` が差し替える）。状態の確認は web と同じ 3 つの `if`（401・426・成功でない）。
- `onEmailChanged`・`onPasswordChanged` は同期のまま（web と同じ）。

Kotlin の `RegisterViewModel.kt` の全文（Swift は同じ構造を `Task { do { … } catch let error as ApiError { … } }` で書く）:

```kotlin
package com.example.verifyapp

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

class RegisterData(
    var email: String, var password: String, var passwordStrength: String, var isSubmitting: Boolean,
    var emailError: String, var strengthTone: String, var fieldErrorsVisibility: String,
    var errorMessage: String, var retryVisibility: String, var loginEmail: String,
)

class RegisterViewModel(
    val data: RegisterData,
    private val useCase: RegisterUseCase,
    private val scope: CoroutineScope,
    private val navigate: (String) -> Unit,
) {
    fun onSubmit() {
        if (data.email == "") {
            data.emailError = "@register_email_required"
            return
        }
        if (data.passwordStrength == "weak") {
            data.strengthTone = "danger"
            return
        }
        if (data.isSubmitting) return
        data.isSubmitting = true
        scope.launch {
            try {
                useCase.register(data.email, data.password)
                navigate("complete")
            } catch (error: ApiError) {
                data.isSubmitting = false
                val status = error.status
                if (status == 409) {
                    data.loginEmail = data.email
                    navigate("login")
                } else if (status == 422) {
                    data.fieldErrorsVisibility = "visible"
                } else {
                    data.errorMessage = "@register_error_busy"
                    data.retryVisibility = "visible"
                }
            }
        }
    }

    fun onEmailChanged(value: String) {
        val email = EmailNormalizer.normalize(value)
        data.email = email
        if (email == "") {
            data.emailError = "@register_email_required"
        } else if (!email.contains("@")) {
            data.emailError = "@register_email_invalid"
        } else {
            data.emailError = ""
        }
    }

    fun onPasswordChanged(value: String) {
        data.password = value
        val strength = PasswordStrength.of(value)
        data.passwordStrength = strength
        if (strength == "weak") {
            data.strengthTone = "danger"
        } else if (strength == "medium") {
            data.strengthTone = "caution"
        } else {
            data.strengthTone = "ok"
        }
    }
}
```

`EmailNormalizer`・`PasswordStrength` は Kotlin が `object`、Swift が `enum`（`static func`）。ほかの 4 クラスは web の文をそのまま写す。この写しがネイティブで動くこと（生成テストが通り、分岐 3 だけが検出されないこと）は、9 節の T3 で確かめる。

#### 2.4.6 ネイティブで実行するための部品（ツールチェーンの側）

ネイティブの実行の部品は、ツールチェーンの補助モジュール `test_tools/tests/_verify_native.py`（06 の 19.3。L1 が新設し、L2 も使う）が作る。`copy_app(dst)` が写し `test_tools/tests/fixtures/verify-app/` を一時の git リポジトリにし、`android_project(app)` が Gradle のファイル（`settings.gradle.kts`・`build.gradle.kts`・オフラインの `gradlew` など。版は 06 の 19.3 の `GRADLE`・`AGP`・`KOTLIN`）を、`ios_package(app)` が `ios/Package.swift`（Swift tools 6.2、2 つのターゲットとも `swiftSettings: [.defaultIsolation(MainActor.self)]`）を書き足す。見つからない道具は `JSONUI_REQUIRE_ANDROID_GRADLE`・`JSONUI_REQUIRE_IOS_SIMULATORS` の規則で skip か fail。静的なフォルダと、それを重ねる別の補助モジュールは作らない（既存の `_android_runtime.py`・`_ios_simulators.py` と同じ「コードがファイルを書く」流儀。決定 Q8）。

- iOS の実行先は、`_ios_simulators.py` の流儀でその試験が作った機器で、UDID を `JSONUI_TEST_VERIFY_IOS_UDID` で渡す（試験の機器は試験が消す）。
- 「形だけ」のネイティブのファイルはコンパイルが通る形（2.5）なので、ビルドの対象から外さない。`verify run`・`verify mutate` は画面を名指しして実行する（`--tests` と `-only-testing:` で `register` だけが走る）。

### 2.5 生成のコマンド、生成のマークと「形だけ」のファイルの書き方

生成のコマンド（fixture の一番上で実行する。いまの生成器は実行したディレクトリをプロジェクトの一番上にし、出力先の既定はそこからの `tests/unit/generated` などなので、フラグを全部書く。`jsonui-cli: test_tools/jsonui_test_cli/cli.py:2230` の `_branch_dirs`）:

```sh
jsonui-test mock generate
jsonui-test generate branch-tests register --platform web \
  --out-dir web/tests/unit/generated --harness-dir web/tests/unit/branch-harness
jsonui-test generate branch-tests register --platform android --package com.example.branchtests \
  --out-dir android/app/src/test/java --harness-dir android/app/src/test/java
jsonui-test generate branch-tests register --platform ios --module VerifyApp \
  --out-dir ios/Tests/Generated --harness-dir ios/Tests/Generated
```

`mock generate` が先（モックが無いと、`generate branch-tests` は `no mock file found for POST /members` で終了コード 1 になる）。

生成器はハーネスが無いときだけ雛形を書く（あれば触らない）。ハーネスは先に置いておく。Android のハーネスは、ランタイムが渡す `baseUrl`（`server.url("/")`。末尾が `/`）の末尾の `/` を外してから `ApiClient` に渡す（`baseUrl + path` が `//members` になって経路に当たらなくなるのを防ぐ。理由をコメントに書く）。`--check` を付けると何も書かず、違いがあれば終了コード 1。

「形だけ」のファイルの書き方（生成器の出力と同じマークと名前の形。ビューアはこの形で行を読む。01 の 3.4）:

- 1 行目は生成のマークで、プラットフォームごとに次の文字列（`branch_tests.py:2326`・`:3921`・`:5141` と同じ）:
  - web: `` // @generated by `jsonui-test generate branch-tests <screen>` — DO NOT EDIT. ``（`--platform` は付かない）
  - Android: `` // @generated by `jsonui-test generate branch-tests <screen> --platform android` — DO NOT EDIT. ``
  - iOS: `` // @generated by `jsonui-test generate branch-tests <screen> --platform ios` — DO NOT EDIT. ``
- web: 2 行目に `import { describe, it } from "vitest";`。メソッドごとに `describe("<screen>.<M>", () => {` と、その中に `  it("branch <n>: <when の並び>", async () => {` の行と、次の行の `  });`（生成器と同じく、開きかっこで行を終え、閉じは次の行。01 の 3.4 の正規表現は行末が `{` の行だけに当たるので、`{});` と 1 行に書くと「テストなし」と読まれる）。`<when の並び>` は `when` の各キーを `<キー>=<JSON の値>` にして ` & ` でつないだもの（`branch_tests.py:2100` の `_branch_title`。例 `branch 1: data.mode="m1a"`）。`when` が空なら `branch 1: (empty when)`。写しは題の末尾に ` [+<s> via error_<s>]`。
- Android: `package com.example.branchtests`、`import org.junit.Test`、`class <Screen>BranchesTest {` の中に ``   @Test fun `<M> branch <n>`() { ``（行頭は空白 2 つ）の行と、次の行の `  }`、写しは名前の末尾に ` also <s>`。
- iOS: `import XCTest`、`nonisolated final class <Screen>BranchesTest: XCTestCase {`（生成器の出力と同じ。`branch_tests.py:5152`）の中に `  @MainActor func test_<M>_branch_<n>() {`（行頭は空白 2 つ）の行と、次の行の `  }`、写しは `_also_<s>`。
- 本体は空。control の写しは入れない。どれもコンパイルが通り、実行すれば成功する（2.4.6 で、同じソースのフォルダにあってもビルドが壊れない）。
- 「形だけ」のファイルは生成器の出力ではないので、`verify run`・`verify mutate`・`generate branch-tests --check` に通さない。この fixture でコマンドを実行するときは、必ず画面を名指しする（`register`）。画面を省くと、`settings`・`home`・`login` は生成ファイルが生成器の出力と違うので、`generate branch-tests --check` は終了コード 1、`verify run` はその画面を始められず（`cannot_start`）終了コード 2 になる。`profile` は生成済みテストが無いので同じく始められない。どれも正しい動きである。

### 2.6 状態と種類が現れる所

00 の 3.3 の状態:

| 状態 | 現れる所（画面 › 部品 › 行） | 記録の case（3 節） |
|---|---|---|
| 検証済み | `register` › `onSubmit` › 分岐 1・2・4〜7、ほか 22 件 | `all` |
| テストが効いていない | `register` › `onSubmit` › 分岐 3 | `all` |
| 検証対象外 | `register` › `onSubmit` › `500`（`excludedOutcomes`、`by: unreachable`）、`POST /members` › `500`。`settings` › `onSave` › 3（`note`）・5（「この画面の対象外のプラットフォーム向け」）・6（「このアプリにないプラットフォーム向け」）、`GET /settings`（`unreachedOps`） | `all`・`none` |
| 仕様にない分岐 | `register` › `EmailNormalizer` の 2 件（Web の記録）。プラットフォームごとに数える形は `unspec3` の 6 件（iOS 2・Android 2・Web 2） | `all`・`unspec3` |
| 未計測 | `register` の全行（記録なし）。`onPasswordChanged` の 3 行（`partial`、理由「未実行」）。`onPasswordChanged` の 1（`napp`、理由「適用できるミューテーションがない」）。`POST /members` の 201・409・422・503（OpenAPI の文書だけが変わった）。web だけ古い | `none`・`partial`・`napp`・`all` の後で書き換え |
| テストなし・失敗 | `register` › `onSubmit` › 分岐 5（最新の実行で失敗）。`settings` › `onSave` › 1・2、`onClose` › 1（iOS の生成済みテストがない） | `failed`・`none` |
| 画面テスト: 成功／失敗／未実行 | `register` › `register.json` › 5 ケース | `all`／`uifail`／`none` |
| 検証（下段）: 分岐テスト・単体テスト・画面テスト・レスポンスのカバレッジ・共通処理テスト・呼び出し元のテストで検証・検証なし・分岐なし・未計測 | `register` の 10 部品（`all`）。分岐なしは `settings` › 画面（画面テストのケースが無い。02 の 6.8）と、`home` › `onAppear`・`onScroll`・`onDisappear`（`home`。範囲の分岐先が 3 プラットフォームとも 0）。検証なしは `register` › `EmailNormalizer` と `home` › `onPullDistanceChanged`（`home`）。未計測は `settings` › `onAppear`（`none`） | — |
| 別のテストで検証（by: unit） | `settings` › `onSave` › 401（四角にしない。部品の詳細の畳んだ一覧に 1 件） | `none` |

レビュー項目の 6 つの種類（4 の fixture。04 の 13 節の変種）:

| 種類 | 規則 | 変種 |
|---|---|---|
| テストなし・失敗 | B1 | `broken`（04 の 13.5。5.4 の V3-4） |
| 検証対象からの除外 | E1 | `fresh` |
| 検証なしの実装 | N1、N3・N4 | `fresh`、`norecords` |
| 期待結果の変更 | X1 | `fresh` |
| テストが効いていない（既存） | W1 | `fresh` |
| 分岐の追加 | A2 | `fresh` |

## 3. 記録の雛形・結果・作り方

### 3.1 `tools/verify-fixture.py`

02 の 11.2 のとおり（標準ライブラリだけ）。この章が足すのは、引数 `--app`（既定 `tools/fixtures/verify-app`）、3.2 の case（`all` のほかは `all` を書き換えて作る）、3.3 の設定の塊、出力の `scenario=<パス>` の行である。

```
python3 tools/verify-fixture.py <出力フォルダ> [--case all|none|failed|partial|uifail|napp|unspec3|home|outside|fanout|sparse|rest] [--app <フォルダ>] [--check-with <ツールチェーンのチェックアウト>]
```

1. `<出力フォルダ>` が `build/` の下にあることを確かめ（realpath で比べる。違えば終了コード 2）、消して作り直す。
2. `<出力フォルダ>/repo` に `--app` のフォルダを写し、`git init -b main`、全部を `git add`、1 つのコミット `verify-app fixture` にする（環境変数 `GIT_CONFIG_GLOBAL=/dev/null`・`GIT_CONFIG_SYSTEM=/dev/null`・`GIT_AUTHOR_DATE`・`GIT_COMMITTER_DATE` = `2026-12-02T00:00:00+0000`、引数 `-c user.name=fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null`）。
3. 01 の 1.2 の手順で store key を計算し、`<出力フォルダ>/verify/` を作る。`none` 以外は `<出力フォルダ>/verify/<store key>/` も作り、3.2 の雛形から記録を書く: `inputs.files[].sha256` に実ファイルの sha256、`inputs.hash` に 01 の 4.4 の値、`responses.openapi[].sha256` に `docs/api/openapi.json` の実ファイルの sha256（00 の 8.2）。書き方は 01 の 2.2 の 2 から後（名前、バイト列、一時ファイルと置き換え）。2.2 の 1 の検査（書く前の厳しい検査）の写しは、このスクリプトの中に持たない（参照実装の `record.py` から離れていくため）。代わりに、`--check-with` があれば、書き終えた後で `<チェックアウト>/test_tools` を `sys.path` に足して参照実装を読み込み（01 の 14.3 の `check-verify-locate.py` と同じやり方）、書いた記録の全部について `read_record` が読めることと、`validate_record(doc, strict=True)` が `None` であることを確かめる。`home.<platform>.run.json` だけは、`strict=True` が `None` でないこと（X10）と、`strict=False` が `None` であることを確かめる（3.2）。合えば `checked: <n> record(s)` を出し、合わなければ `INVALID <ファイル名>: <理由コード>` を出して終了コード 1。チェックアウトや `record.py` が無ければ `CANNOT ATTEMPT: …` で終了コード 2。`--check-with` が無ければ検査をしない。
4. `<出力フォルダ>/results/` を作り、`none` 以外は 3.2 の画面テストの結果を写す。
5. シナリオの設定 `<出力フォルダ>/scenarios.json` を書く（3.3）。
6. 標準出力に `repo=`・`verify=`・`results=`・`scenario=`・`key=` を 1 行ずつ出し、`none` 以外は記録を書いた組ごとに `hash7.<screen>.<platform>=<7 桁>`（`_app` も `hash7._app.<platform>=`）を出す。パスはどれも実パスの絶対パス（環境変数 `JSONUI_TEST_VERIFY_DIR` が絶対パスを求めるため）。この出力は追跡ファイルに書かない。

case `fanout`・`sparse`（3.2）は、上の手順の「`none` 以外は」の所で、`none` と同じに扱う（記録、画面テストの結果、`hash7` の行は無い）。`none` と違うのは、2 のコミットの前に spec を 1 つ写すことと、5 の設定の `VERIFY.spec` だけ。

### 3.2 case

雛形の時刻はすべて、run が `2026-12-02T01:14:00Z`、mutation が `2026-12-02T01:20:00Z`（日本時間で 12/02 10:14 と 10:20）。**日時を比べる試験は `TZ=Asia/Tokyo` で実行する。**

置くのは `all` の雛形だけ（`tools/fixtures/verify-app-records/all/` に `register` と `_app` の run・mutation を 3 プラットフォーム分、計 12 ファイル。`tools/fixtures/verify-app-results/all/` に画面テストの結果 3 ファイル）。ほかの case は、スクリプトが `all` を読んで、表の書き換えをしてから書く。

| case | 記録 | 画面テストの結果 |
|---|---|---|
| `all` | 02 の 11.2 の `all` のとおり。`inputs.files` の役割: spec（`register.spec.json`）→ `spec`、生成済みテスト → `generated-test`、ランタイム → `runtime`、ハーネス → `harness`、そのプラットフォームの `PasswordStrength` の単体テストのファイル → `unit-test`、モック（`createUser.mock.json`・`postLogout.mock.json`）→ `mock`、そのプラットフォームの実装 6 ファイル（`ApiClient` を含む）→ `implementation`。`scope.real` は同じ 6 ファイル（02 の 11.2 の「`ApiClient` 以外の 5 つ」から変える。`ApiClient` は列 5 の部品なので、テスト範囲の表示は変わらない。02 の 6.10）。`extents` は 2.4 の冒頭の決定のとおり（`ApiClient` の範囲は無い）。`EmailNormalizer` の `extents`（`helper`、`contracted: false`）は、web が `armsTotal: 5`・`armsUnexecuted: 2`（2.4.3 のソースに 06 の 12.2 を当てた数: `if (index >= 0)` の `if-then`、`else if` の `if` の `if-then`・`if-else`、`if (out !== out.trim())` の `if-then`・`if-implicit-else`。`if (index >= 0)` の `else` は else if の規則で分岐先にしない）、iOS・Android が `armsTotal: 3`・`armsUnexecuted: 0`。`unexecuted.branches` の 2 件はどちらも `kind: "if-then"`。`responses.openapi` は `[{"path": "docs/api/openapi.json", "sha256": <実ファイル>}]`、`responses.ops` に `default` は無い。`_app` は、spec に app contracts spec、`unit-test` に `ApiClient` の単体テスト、`implementation` に `ApiClient` の実装 | 3 プラットフォームとも 5 ケース `passed` |
| `none` | 置かない（`verify/` は空で、`<store key>` のフォルダも作らない） | 置かない（`results/` は空） |
| `failed` | `register.web.run.json` の `onSubmit` 5 を `status: "failed"`・`failure: {"message": "expected 'complete' to be 'login'"}` にする（vitest の文は「expected <実際> to be <期待>」で、期待はその行の `then` の `login`）。ほかは変えない（読み方の試験なので、`unexecuted` は `all` のまま。本物の `verify run` は失敗のある実行で `unexecuted.measured` を偽にする。06 の 8 節） | `all` と同じ |
| `partial` | `register.web.mutation.json` を `complete: false`、`onPasswordChanged` の 3 行を `detected: "unknown"`・`killer: null`・`mutantsTried: 0` にする | `all` と同じ |
| `uifail` | `all` と同じ | web だけ、`busy` を `failed`（`error: "assertion failed"`）、`created` を `skipped` |
| `napp` | `register.web.mutation.json` の `onPasswordChanged` の 1 を `detected: "not_applicable"`・`killer: null`・`mutantsTried: 0` にする | `all` と同じ |
| `unspec3` | `register.ios.run.json`・`register.android.run.json` の `EmailNormalizer` の範囲を `armsUnexecuted: 2` にし、`unexecuted.branches` に、web の 2 件と同じ 2 つの分岐先（全角の `＠` の分岐先と `trim` の分岐先、`kind: "if-then"`、`suppressed: null`）をそれぞれのソースの位置で足す。位置と `id` は、スクリプトがソースから `ch == '＠'`（Swift は `ch == "＠"`）と `out != out.trim()`（Swift は `out != out.trimmingCharacters(in: .whitespacesAndNewlines)`。web と Kotlin の `trim()` と同じく改行も除く）を含む行を探して決定、`id` は 01 の `branch_id` で計算する | `all` と同じ |
| `home` | `all` に加えて、`home.<platform>.run.json` を 3 プラットフォーム分書く: `tests` は契約のある 20 本すべて `passed`、`unit: []`、`inputs.files` は `home.spec.json`（`spec`）とそのプラットフォームの `home` の生成済みテスト（`generated-test`）だけ、`scope.measured: false`、`extents` は契約のない 4 メソッド（`path` は `<root>/…/HomeViewModel.<拡張子>`。ファイルは置かない）で、`onAppear`・`onScroll`・`onDisappear` は `armsTotal: 0`、`onPullDistanceChanged` は `armsTotal: 2`・`armsUnexecuted: 0`。`unexecuted` は `{"measured": true, "reason": null, "branches": []}`、`responses` はキーの順 `measured`・`openapi`・`ops` で `{"measured": true, "openapi": [ … ], "ops": []}`（01 の 2.2 の 3）。mutation の記録は置かない。この雛形は、`extents[].path` が `inputs.files` に無く（01 の X10）、`scope.real` も代わりの一覧を持たないので、01 の書く側の厳しい検査を通らない。`--check-with`（3.1）は `home` の記録だけ、厳しい検査を通らないことと、緩い検査を通ることを確かめる（読む側は X10 を検査しないので読める） | `all` と同じ |
| `outside` | `all` と同じ記録。ただしリポジトリを作る手順で、コミットの前に `web/tests/unit/generated/register.branches.test.ts` を `e2e/register.branches.test.ts`（web の `root` の外）に移し、`register.web.run.json`・`.mutation.json` の `inputs.files` の同じ `path` もそれに替えてから sha256 と `inputs.hash` を入れる | `all` と同じ |
| `fanout` | `none` と同じ（置かない）。ただしリポジトリを作る手順で、コミットの前に、`tools/board-layout/fixtures/screens/fanout.spec.json` を、使い捨てのリポジトリの `docs/screens/json/fanout.spec.json` に写す。設定の `VERIFY.spec` は `docs/screens/json/fanout.spec.json` にする（3.3） | 置かない |
| `sparse` | `fanout` と同じ。写すファイルは `tools/board-layout/fixtures/screens/sparse.spec.json`、写す先と `VERIFY.spec` は `docs/screens/json/sparse.spec.json` | 置かない |
| `rest` | `all` と同じ記録。ただしリポジトリを作る手順で、コミットの前に `docs/screens/json/register.spec.json` の `dataFlow.viewModel.methods` の最後に `{"name": "onClear"}` を足す（契約も記録も無いメソッド。章 11 の 5h.1。V2-30 の実行 `VBOARD-rest` と V2-34 の `VKEYS-panel` が使う） | `all` と同じ |

`home`（case `home` のときだけ）・`login`・`settings`・`profile` の記録はどの case にも無い。`fanout`・`sparse` の記録も無い。

`fanout`・`sparse` は、構成図の置き方の試験（5.3 の V2-26、11 の 5g.13）のための画面で、見本のフォルダ（`tools/fixtures/verify-app`）には置かない。置くのは spec の 2 つのファイル（`tools/board-layout/fixtures/screens/fanout.spec.json`・`sparse.spec.json`）だけで、レイアウト、実装、生成済みテスト、記録、API の文書の項目は無い。この 2 つの spec から出る構成図は次のとおり（ビューアのモデルで確かめたもの。部品は id で書く）。

| 画面 | 部品 | 線 |
|---|---|---|
| `fanout` | 9 個: `screen`（列 0）、`vm:onLoad`（列 1）、`repo:FanoutRepository`（列 3）、`api:GET:/fanout/alpha`・`api:GET:/fanout/beta`・`api:GET:/fanout/gamma`・`api:GET:/fanout/delta`・`api:GET:/fanout/epsilon`（列 4）、`app:ApiClient`（列 5） | 12 本: `screen` から `vm:onLoad` へ（破線）。`vm:onLoad` から `repo:FanoutRepository` へ（実線）。`repo:FanoutRepository` から 5 つの API へ（実線）。5 つの API から `app:ApiClient` へ（破線、ラベル `401・426`） |
| `sparse` | 13 個: `screen`（列 0）、`vm:onOpen`・`vm:onSelect`・`vm:onPing`・`vm:onSort`・`vm:onShare`・`vm:onClose`（列 1）、`uc:SparseListUseCase`・`uc:SparseShareUseCase`（列 2）、`repo:SparseRepository`（列 3）、`api:GET:/sparse/list`・`api:GET:/sparse/ping`（列 4）、`app:ApiClient`（列 5） | 14 本: `screen` から 6 つのメソッドへ（破線）。`vm:onOpen` から `uc:SparseListUseCase` へ（破線）。`vm:onPing` から `api:GET:/sparse/ping` へ（破線。列 2・3 を飛ばす線）。`vm:onShare` から `uc:SparseShareUseCase` へ（破線）。`uc:SparseListUseCase` から `repo:SparseRepository` へ（実線）。`repo:SparseRepository` から 2 つの API へ（実線）。2 つの API から `app:ApiClient` へ（破線、ラベル `401・426`） |

**雛形の `armsTotal` の値について**: 雛形の `extents[].armsTotal`・`armsUnexecuted` は、ビューアの試験のために決めた状態で、実行して測った値の写しではない。数え方（06 の 12 節）から導いたのは、web の `EmailNormalizer` の 5 と 2 だけである。`_app` の `ApiClient` の 2 と、iOS・Android の `EmailNormalizer` の 3 は、「分岐先が 1 つ以上あり、実行されなかったものは 0」という状態を表す値で、06 の数え方を当てた数ではない（当てると、web の `ApiClient` は else の無い `if` が 3 つで 6 になる。Android は JaCoCo の出力が要るので、読むだけでは決まらない）。この値を照らす検査は無く、ビューアが使うのは「無い・0・1 以上」の区別と `armsUnexecuted`（01 の X11）だけなので、雛形は設計の値のまま書く。実測の値は L1 の試作（9 節の T1・T3）で出る。それが雛形と違っても、雛形は直さない。なお、共有アプリの `_app` を実際に `verify run` にかけると、`ApiClient` の `if (!response.ok)` の else 側（成功の道）は 2 つの単体テストのどちらでも実行されないので、「仕様にない分岐」が 1 件出る（web で確かめた。06 の W1 の結果）。これは道具の正しい動きで、どの試験の期待にも入れていない（通しの確認は `register` だけを実行する。6 節）。

画面テストの結果のファイル（`tools/fixtures/verify-app-results/all/` の 3 つ）。web の全文:

`web/verify-app-web/20261202T011500.000Z-22222222-2222-4222-8222-222222222222.json`

```json
{
  "format": "jsonui-test-results", "version": 1, "platform": "web",
  "generatedAt": "2026-12-02T01:15:00Z", "run": "22222222-2222-4222-8222-222222222222", "app": "verify-app-web",
  "suites": [ { "suiteName": "register", "file": "screens/register/register.test.json", "totalDurationMs": 5000,
    "results": [
      { "testName": "register", "caseName": "initial", "status": "passed", "durationMs": 1000 },
      { "testName": "register", "caseName": "valid_input", "status": "passed", "durationMs": 1000 },
      { "testName": "register", "caseName": "submitting", "status": "passed", "durationMs": 1000 },
      { "testName": "register", "caseName": "created", "status": "passed", "durationMs": 1000 },
      { "testName": "register", "caseName": "busy", "status": "passed", "durationMs": 1000 } ] } ]
}
```

Android は `android/emulator-5554/com.example.verifyapp/20261202T011500.000Z-33333333-3333-4333-8333-333333333333.json`（`platform: "android"`、`run` は名前の UUID、`app: "com.example.verifyapp"`）、iOS は `ios/com.example.verifyappUITests.xctrunner/20261202T011500.000Z-44444444-4444-4444-8444-444444444444.json`（`platform: "ios"`、`app: "com.example.verifyappUITests.xctrunner"`）。ほかは web と同じ。名前の形と読み方は 02 の 2.5。

### 3.3 シナリオの設定（スクリプトが書く）

`<…>` はスクリプトが fixture のファイルから計算して入れる値（下の表）。

```json
{
  "app": "",
  "screen": "register",
  "VMODEL": { "app": "", "screens": ["register", "settings", "profile/profile_form"], "rounds": 2 },
  "VERIFY": {
    "spec": "docs/screens/json/register.spec.json",
    "method": "onSubmit", "row": "3", "excludedRow": "500",
    "helper": "PasswordStrength", "noTests": "EmailNormalizer", "passThrough": "RegisterUseCase",
    "api": "POST /members", "appWide": "ApiClient",
    "large": "docs/screens/json/home.spec.json",
    "stills": "full",
    "noRecord": "docs/screens/json/login.spec.json",
    "tabFiles": ["ios/Sources/VerifyApp/RegisterViewModel.swift", "android/app/src/main/java/com/example/verifyapp/RegisterViewModel.kt",
                 "web/src/viewmodels/RegisterViewModel.ts", "ios/Sources/VerifyApp/RegisterUseCase.swift",
                 "android/app/src/main/java/com/example/verifyapp/RegisterUseCase.kt", "web/src/usecases/RegisterUseCase.ts",
                 "ios/Sources/VerifyApp/UserRepository.swift", "android/app/src/main/java/com/example/verifyapp/UserRepository.kt"],
    "tags": { "changed": ["onSubmit", "onEmailChanged", "POST /members"], "new": ["EmailNormalizer"],
              "rows": { "onSubmit": ["500"] }, "label": "feat/register-409" }
  },
  "S3": { "specLine": <A>, "layoutLine": <B>, "binding": "@{onSubmit}", "checkBinding": "email" },
  "KEYS": { "quickOpen": "registervm", "find": "onSubmit", "goto": "20" },
  "SPEC": { "mid": "docs/screens/json/register.spec.json", "midLine": <C>,
            "large": "docs/screens/json/home.spec.json", "largeLine": <D>, "large2Line": <E>, "large3Line": <F>,
            "component": "docs/screens/json/settings.spec.json", "componentLine": <G> },
  "ATTR": { "spec": "docs/screens/json/register.spec.json", "ids": ["email_field", "password_field", "submit_button"], "more": [] },
  "API": { "spec": "docs/screens/json/register.spec.json", "lines": [<H>], "follow": 1, "cmdPane": "", "cmdPage": "" }
}
```

| 値 | 計算（1 始まりの行番号。最初に当たった行） |
|---|---|
| `<A>` | `register.spec.json` で `"name": "onSubmit"` を含む行 |
| `<B>` | `docs/screens/layouts/register.json` で `@{onSubmit}` を含む行 |
| `<C>` | `<A>` と同じ |
| `<D>` | `home.spec.json` で `"structure"` を含む行 |
| `<E>` | `home.spec.json` で `"name": "onRefresh"` を含む行 |
| `<F>` | `home.spec.json` で `"name": "onTabChanged"` を含む行 |
| `<G>` | `settings.spec.json` で `"name": "onSave"` を含む行 |
| `<H>` | `register.spec.json` で `"endpoint": "POST /members"` を含む行 |

case `fanout`・`sparse` では、`VERIFY.spec` が `docs/screens/json/fanout.spec.json`・`docs/screens/json/sparse.spec.json` になり、`VERIFY.stills` が `short` になる。ほかの値は上と同じ。`VERIFY.stills` を読むのはシナリオ `V5G` だけ（11 の 6。`full` は `register` の全部の静止画、`short` は既定のウィンドウ・幅 1,100・1,400 の 3 枚）。`VERIFY.tabFiles` を読むのはシナリオ `VSTRIP` だけ（11 の 6 節）。ちょうど 8 つにする（9 つ目を開くと、いちばん前に見たタブが閉じるため）。

`S3`・`KEYS`・`SPEC`・`ATTR`・`API` の塊は、既存のシナリオ `KEYS`・`SPEC`・`SPEC1`・`ATTR`・`API` をこの fixture で流すためのもの（00 の 7.2。読むキーは `Sources/Scenario.swift`・`Sources/SpecApp.swift` の `cfg.str`・`cfg.int`・`cfg.list` のとおり）。設定に `project` は書かない（`tools/measure.py` が `--project` を付けず、最後の引数のリポジトリを開く）。

`VERIFY.store` は書かない（00 の I13）。置き場所は `--verify-dir <verify>`、結果は `--results-dir <results>` で渡す。ビューアを直接起こす形（5.2・5.3 の駆動のスクリプトが使う）:

```sh
TZ=Asia/Tokyo SHOT_PROTOCOL=1 build/CodeView.app/Contents/MacOS/CodeView --scenario <名前> --scenario-config <scenario> \
  --shots build/shots --no-viz --no-actions --verify-dir <verify> --results-dir <results> \
  --state-dir build/fixtures/verify/state <repo>
```

`tools/measure.py` を通す計測（7 節）は state dir を環境変数 `MEASURE_STATE`、無ければ `build/state` にする（`tools/measure.py:21`。V3 が `MEASURE_STATE` を読む 1 行を足す。アプリはその下の `mem.txt` を読む）ので、`--state-dir` を渡さない。値を取る新しいオプション（`--verify-dir`・`--results-dir`・`--transcripts-dir`）は、それを足す前のビルドに渡さない（00 の 7.2）。

### 3.4 タグの試験用の変更（V2 だけで試験するため）

03 の受け入れ試験（T1・T6・T7・T13）は「変更」「新規」のタグを前提にするが、タグを出す変更の列挙（V3）は V2 の時点では無い。V2 は、シナリオのときだけ使う小さな実装を `Sources/VerifyBoard.swift` の `extension Scenario` の隣に持つ。

```swift
/// Tags from the scenario config VERIFY.tags. Made only under --scenario.
struct VScenarioChange: VChangeRef {
    let id = "scenario"
    let label: String                                  // VERIFY.tags.label
    let changed: [String], new: [String]               // VPart.name
    let rows: [String: [String]]                       // VPart.name → VRow.title
    func files(_ p: Project) -> VFiles                 // VDiskFiles(p) (the tree being viewed)
    func tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?)
                                                       // changed and rows → .changed, new → .new; keys as in 02 §7; failure nil
}
```

差し込み方と優先順:

- `MainController` に `var vScenarioChange: VChangeRef?` を持つ。03 の 10.1 の各検証シナリオの関数の最初（`vTrace = true` の直後）で、設定に `VERIFY.tags` があれば `VScenarioChange` を作って入れる。シナリオでない起動では常に nil。
- 構成図を開く関数は 1 つ（00 の I16: `openBoard(app:screen:selectPart:row:change:changedOnly:record:)`、`change` の型は `VChangeRef?`）。`change` に渡す値は、上から最初に当てはまるもの: (1) 呼び出し側が渡した変更（変更のレビューの「構成図での位置を表示」）、(2) `vScenarioChange`、(3) V3 が入った後は、spec のあるチェックアウトの「未コミットの変更」（00 の 3.1。02 の 7 節。未コミットの変更が無ければ nil）、(4) nil。V3 が入るまでは (3) が無いので、通常の起動ではタグは出ない。
- `openPart` と、タブが持つ変更（`CodeDoc.vChange`）も同じ型 `VChangeRef?` で、同じ優先順で決める。
- 03 の 10.1 の `vOpenBoard` は `key("g")` で開く。`g` は `toggleBoard()` から `openBoard` を `change` なしで呼ぶので、上の (2) で `vScenarioChange` が渡る。

試験: 設定に `VERIFY.tags` がある (`all`) と無い（3.5 の (c)）の 2 通りを V2 で、(3) を V3 で確かめる（5.4 の V3-13）。

### 3.5 03 の「変えたサンプル」の作り方

| 03 の 11.1 | 作り方 |
|---|---|
| 基本のサンプル | `--case all`。ハッシュの先頭は 01 の固定サンプルの `25e9879` ではなく、スクリプトが出した `hash7.register.<platform>` と比べる（03 の T3・T7 の期待値は `<hash7.register.ios>` などの形で書いてある。00 の I25） |
| (a) 記録のフォルダが空 | `--case none` |
| (b) `register.ios.run.json` の中身が `{` だけ | `--case all` の後、試験のスクリプトがそのファイルを 1 バイト `{` で上書きする |
| (c) タグなし | `--case all` の後、`scenarios.json` から `VERIFY.tags` を消す |

## 4. 共有サンプルの記録

01 の 11 節のファイル。置き場所は 1 節の表の 1。中身は 01 の 11 節のとおりで、00 の I4〜I7 と 8.2 の変更（`suppressed.rule` の 5 つの値と `tags`、再スローの分岐先を抑制しない、`not_applicable` の意味、mutation の `run.command`・`run.exit`、`role` の `unit-test`、`responses.openapi`、`default` を `responses` に入れない、`killedBy` の 2 つの形、`../` で始まる `path`）を入れた後のもの。

| フォルダ | 役目 |
|---|---|
| `valid/` | `register.web.run.json`・`register.web.mutation.json`（モックの数。ハッシュの先頭 `25e9879`）、`_app.web.run.json`、`all_values.android.run.json`・`all_values.ios.mutation.json`（列挙の値の全部。`role` の 7 つ、`suppressed.rule` の 5 つ、`killedBy` の 2 つの形を含む）、`min.web.run.json`・`min.web.mutation.json` |
| `tolerated/future/` | 知らないキーと、開いた列挙の知らない値（`marker` 以外の値）。読む側は読める。書く側の厳しい検査は通らない |
| `invalid/` | 01 の 11.7 の 1 件ごとに、理由コードが 1 つ決まる |
| `vectors.json`・`expect.json` | store key、結合ハッシュ、名前、パスの値と、上の各ファイルの期待 |

件数はこの章に書かない。試験は、正本の `specs/vectors/verify-record/` の下のファイルの数（`find <正本>/specs/vectors/verify-record -type f | wc -l`）を実行のたびに数え、R-2・R-5 の `<N>` と比べる。

## 5. 作業単位ごとの受け入れ試験

設計者が上から順に実行する。「期待」に書いた行が出なければ不合格。`<…>` は実行ごとに変わる値。ビューアのコマンドはビューアのリポジトリの一番上で実行し、先に `./build.sh` を通す（警告の数を、そのまとまりを入れる前のコミットのビルドと比べ、増えていないこと。前のビルドは別の場所にチェックアウトして `./build.sh` を流し、標準エラーの `warning:` の行を数える）。ツールチェーンの pytest は、ツールチェーンのリリースの確認（`dev-guide/release/run-suites.sh` の `py_suite`）と同じ形で流す:

```sh
PP=$(printf '%s:' "$PWD"/*_tools)       # ツールチェーンのリポジトリの一番上で
(cd test_tools && PYTHONPATH="$PP" python3 -m pytest -q -rs tests/<ファイル> …)
```

以下、`pytest(test_tools: a.py b.py)` はこの形で `tests/a.py tests/b.py` を流すことを表す（`jui_tools` も同じ）。

### 5.1 R（記録の形式）

| # | コマンド | 期待 |
|---|---|---|
| R-1 | `pytest(test_tools: test_verify_record.py test_schema_drift.py)` | 失敗 0。01 の 14.1 の T1〜T17 が全部ある（T17 は 01 の 15 節の試作の結果が出るまで `pytest.skip("§15")`） |
| R-2 | `python3 dev-guide/ci/check-canonical-sync.py <スキーマの正本のチェックアウト>`（ツールチェーンの一番上で） | 最後の行が `; 3/3 vector(s) byte-identical; <N> file(s) of 1 vector dir(s) byte-identical` で終わる（`<N>` は 4 節の数え方）。終了コード 0 |
| R-3 | 正本のチェックアウトを `build/` の外の一時の場所（`mktemp -d`）に `cp -R` し、その写しの `specs/vectors/verify-record/valid/min.web.run.json` の最後に空白を 1 つ足して、写しを指して R-2 | `DRIFTED: valid/min.web.run.json: not byte-identical`、終了コード 1。一時の場所を消す（どのチェックアウトも書き換えない） |
| R-4 | `VERIFYTEST=tools/fixtures/verify-record build/CodeView.app/Contents/MacOS/CodeView` | 01 の 14.2 の行がその順で出て、最後が `VERIFYTEST ok`。終了コード 0。ウィンドウは出ない |
| R-5 | `python3 tools/check-verify-fixtures.py <スキーマの正本のチェックアウト>` | `OK: <N> file(s) byte-identical` |
| R-6 | 01 の 15 節の試作の結果 | 01 の 15 節の試作の結果が報告にあり、T17 の `pytest.skip` が外されて、期待が結果に合っている。01 の 1.3 の例 5 と 1.4 の文は設計者が直す（R の担当は報告まで） |
| R-7 | スキーマの正本のリポジトリ | `schemas/verify-record.schema.json` が 01 の 5.2 と同じ。README のスキーマの一覧に 1 行ある。入れた順が 01 の 10 節の 1 → 2 → 3 |
| R-8 | `python3 tools/check-verify-fixtures.py --app <ツールチェーンのチェックアウト>` | `OK: <n> file(s) byte-identical`（`<n>` は `find tools/fixtures/verify-app -type f \| wc -l`） |
| R-9 | `python3 tools/verify-fixture.py build/fixtures/verify --case all`。加えて、11 個の case を 1 つずつ `--check-with <ツールチェーンのチェックアウト>` を付けて流す | 終了コード 0（`--check-with` を付けた 11 回も、どれも終了コード 0 で、`none`・`fanout`・`sparse` 以外は `checked: <n> record(s)` が出る。`none`・`fanout`・`sparse` は記録が無いので `checked: 0 record(s)`）。`repo=`・`verify=`・`results=`・`scenario=`・`key=<16 桁>` と、`hash7.register.ios=`・`hash7.register.android=`・`hash7.register.web=`・`hash7._app.ios=`・`hash7._app.android=`・`hash7._app.web=` の 6 行（値は 7 桁の 16 進）。`--case none`・`--case fanout`・`--case sparse` では `hash7` の行が無い |
| R-10 | `pytest(test_tools: test_verify_app_fixture.py)`（2.2） | `register` の 3 プラットフォームと `mock generate` が `--check` を通り、`mock generate` をやり直してもモックのバイト列が変わらない |
| R-11 | `python3 tools/check-verify-locate.py <ツールチェーンのチェックアウト>`（01 の 14.3。ビューアの `VERIFYLOCATE` と Python の `locate_store` を 5 つの場面で比べる） | `OK: 5 case(s) agree`、終了コード 0 |
| R-12 | `python3 tools/board-layout/check_board_layout.py --app <ビルドしたビューアの実行ファイル>`（11 の 5g.13。fixture 162 × 閉・開 × 幅 4 つの入力を、参照の実装と比べる。ほかの R の行と同じく単独で流す。`run-verify.py` は流さず、`VERIFY UI OK <n>` の `<n>` にも入らない。実装者は、報告のたびに、その前に 1 回流す） | `layouts: 1296 inputs` で始まる行があり、最後が `BOARD LAYOUT CHECK OK 1296`。終了コード 0 |

### 5.2 V1（モデル）

駆動のスクリプト `tools/run-verify.py`（V1 が新設。標準ライブラリだけ）が、表の行を 1 つずつ実行する。`tools/run-verify.sh`（03 の 10.4）は、引数なしで全部、`model` で 5.2、`ui` で 5.3 を、このスクリプトに渡して流す。`run-verify.sh perf` は合否を判定せず、03 の 10.4 の性能の行と V2-17 の静止画を `measure.py` で撮る。

`tools/run-verify.py <model|ui> [<番号> …]` の動き（試験 1 つにつき）:

1. `python3 tools/verify-fixture.py build/fixtures/verify --case <case>` を実行し、標準出力の `repo`・`verify`・`results`・`scenario`・`key`・`hash7.*` を覚える。
2. 表の「書き換え」の列のうち、起動の前に行うものを行う。
3. 3.3 の直接起動の形でビューアを起こす（`SHOT_PROTOCOL=1`）。標準出力を 1 行ずつ読み、`STATE <名前>` の行が来たら、表の「書き換え」の列のその名前の操作を行ってから `<state-dir>/mem.txt` に `0` を書いて SIGUSR2 を送る（操作が無い名前でも同じく送る）。`READY` の行の後 1 秒待ってから SIGTERM で止める。120 秒で打ち切り（不合格）。`READY` の行より前にビューアが終わった（落ちた・出力が閉じた）ら、出ていた行が期待に合っていても不合格（`exited before READY (status <n>)`）。
4. 期待のファイル `tools/fixtures/verify-app-expected/<番号>.txt` と比べる。ファイルの各行の前の置き換え: `<key>` → 1 の `key`、`<hash7.<screen>.<platform>>` → 1 の値、`<app>` → 空、`<specs>` → `docs/screens/json`。`<ms>`・`<n>` は数字 1 つ以上に合う。標準出力から `VTIME` の行を除いた上で、期待の行がこの順で現れること（間に他の行があってよい）。期待のファイルの行は、ダンプが出す順（02 の 10.1: `VSCREEN`・`VSTORE`・`VPLAT`・`VAPP`・`VPART`・部品ごとの `VROW`・`VELSEWHERE`・`VUNSPEC`・`VEDGE`・`VPROBLEM`）に並べる。02 の 11.3 とこの表が挙げる行の順は読みやすさのためのもので、比べる順ではない。加えて、どの試験でも、駆動が次を数える: 画面のダンプごとに、部品 1 つの `VROW` の行の数が、その部品の `VPART` の `rows=` と同じ（行が落ちた・増えたことを、期待のファイルに全部の行を書かなくても見つけるため）。期待のファイルの 1 行目が `# exact: <種類> …`（例 `# exact: VSCREEN VPART VEDGE`）なら、その種類で始まる行は期待の行と数も同じであること。
5. 合えば `VERIFY TEST <番号> OK`、違えば `VERIFY TEST <番号> FAIL: <最初に合わなかった期待の行>`。

最後に `VERIFY MODEL OK <n>`（`ui` は `VERIFY UI OK <n>`）を出して終了コード 0。1 つでも違えば `VERIFY MODEL FAIL <k>/<n>` で 1。アプリが無い・`build/` の外を指したなど、試験を始められないときは `VERIFY CANNOT ATTEMPT: <理由>` で 2。

駆動のスクリプトが起こす git は、すべて 1 つの関数（`fx_git`）を通る。その関数は、起こすフォルダが試験のフォルダ（`build/fixtures/verify`）より内側にあることを確かめ、環境変数 `GIT_CEILING_DIRECTORIES` に試験のフォルダ（シンボリックリンクを解決したパス）を入れる。git はそのフォルダより上のリポジトリを探さない。起動時に、試験のフォルダの下に作った空のフォルダで `git rev-parse --show-toplevel` が失敗することを確かめ、成功したら `VERIFY CANNOT ATTEMPT` で 2（スクリプトをディスクと違う綴りのパスから起こした時もここで止まる）。`git status` が失敗したら、その試験は FAIL。fixture を作る `tools/verify-fixture.py` は、同じ変数に `build` のフォルダ（シンボリックリンクを解決したパス）を入れる（`tools/review-fixture.py` も同じ関数で環境を作る）。`build/` の下の、自分のリポジトリを持たないフォルダで起こした git は、スクリプトのあるチェックアウトに届かない。

期待のファイルの中身は、02 の 11.3 の各場合の期待する出力と、下の表の「期待」を、上の置き換えの形で書いたもの（実行して得た出力を写さない）。

| # | case | 書き換え | シナリオ・画面 | 期待（要点。全文は期待のファイル） |
|---|---|---|---|---|
| V1-1 | `all` | — | `VMODEL`、`register` | `VSCREEN … parts=10 none=1 total=33 verified=28 ineffective=1 excluded=2 unspecified=2 unmeasured=0 broken=0`。`VPART` 10 行、`VEDGE` 9 本、`VUNSPEC helper:EmailNormalizer web …` 2 行。`VPROBLEM` なし |
| V1-2 | `none` | — | 同 | `… parts=9 none=0 total=31 verified=0 ineffective=0 excluded=2 unspecified=0 unmeasured=29 broken=0`、`VSTORE … found=0` |
| V1-3 | `all` | `STATE VMODEL-1` で `web/src/viewmodels/RegisterViewModel.ts` の末尾に `// edited` の 1 行を足す | 同 | 2 回目: `VSTALE screen=register stale=1`、`… total=31 verified=11 ineffective=1 excluded=2 unspecified=0 unmeasured=17 broken=0`、`VPLAT web run=stale … api=fresh mutation=stale …`（API のレスポンスの鮮度は `responses.openapi` だけで決まり、実装ファイルの変更では変わらない。決定 C）、`VWORK specs=2 hashed=1 scanned=0 decoded=0` |
| V1-4 | `failed` | — | 同 | `VROW vm:onSubmit b5 kind=branch state=broken items=ooox ios=oooo:verified android=oooo:verified web=ooox:broken tag=- why="Web: 最新の実行で失敗"`、`VSCREEN … verified=27 … broken=1` |
| V1-5 | `all` | 起動の前に、web の生成済みテストから `onEmailChanged` の 4 の `it` を消す | 同 | `VROW vm:onEmailChanged b4 … web=ox??:broken … why="Web: テストのファイルにこの行のテストがない"`、`VPART vm:onPasswordChanged … u=3 b=0 …`、`VSCREEN … total=31 verified=11 ineffective=1 excluded=2 unspecified=0 unmeasured=16 broken=1`（消すのは、その `it(` の行から、その後で最初に `  }` で始まる行（`it` を閉じる行。生成器の出力では `  }, ROW_TIMEOUT_MS);`）まで。1 行も消せなかったら駆動が失敗にする） |
| V1-6 | `all` | 起動の前に、`register.web.run.json` を最初の 100 バイトだけ残して切る | 同 | `VPLAT web run=unreadable … api=unreadable …`、`VPROBLEM 記録を読めません（register.web.run.json: 記録が JSON として読めません）。この記録は無いものとして扱います。` |
| V1-7 | `all` | 起動の前に、同じファイルの `version` を 2 にする（`inputs.hash` はそのまま） | 同 | `VPROBLEM 記録を読めません（register.web.run.json: この記録は version 2 です。このビューアが読めるのは version 1 だけです）。この記録は無いものとして扱います。` |
| V1-8 | `partial` | — | 同 | `VPLAT web … mutation=fresh complete=0 …`、`VROW vm:onPasswordChanged b1 … web=oo?o:unmeasured … why="Web: 未実行（ミューテーションテストが途中で打ち切られた）"`（2・3 も同じ。02 の 6.12 の `incomplete`。case `partial` は `complete: false`。00 の I5） |
| V1-9 | `none` | — | `VMODEL`、`settings` | 02 の場合 9 の `VSCREEN`（`… total=12 verified=0 ineffective=0 excluded=4 unspecified=0 unmeasured=5 broken=3`）・`VPART` 10 行（`vm:onSave … rows=6 … x=3 …`）・`VROW`・`VALSO` 2 行・`VEDGE` 9 本・`VELSEWHERE vm:onSave x:saveSettings:401` のとおり。`VROW vm:onSave b5 … why="この画面の対象外のプラットフォーム向け"`、`VROW vm:onSave b6 … why="このアプリにないプラットフォーム向け"`。401 の `VROW` は無い |
| V1-10 | `none` | — | `VMODEL`、`profile/profile_form` | `VSCREEN … screen=profile record=profile … subs=2 …`、`vm:onAvatarTap … rows=2`、`vm:onSaveProfile … rows=3` |
| V1-11 | `all` | 起動の前に `git -C <repo> worktree add ../wt-v1 -b v1`（3.1 の手順 2 と同じ環境変数と `-c`）。その worktree を最後の引数にする | `VMODEL`、`register` | V1-1 と同じ出力。`VSTORE key=` がスクリプトの `key` と同じ。V1-18 の `git status --porcelain` は、開いた worktree でも確かめ、空であること |
| V1-12 | `all` | 何もしない（`rounds: 2`） | 同 | `VSTALE screen=register stale=0`。2 回目の `VWORK` が 1 回目と同じ行 |
| V1-13 | `all` | 起動の前に、結果の `web/verify-app-web/` を `web/other-app/` に改名 | 同 | `VROW screen s:register#initial kind=uiCase state=unmeasured items=---- ios=passed android=passed web=none … why="Web: 結果がない"`、`VPART screen … u=5` |
| V1-14 | `all` | 起動の前に、web の分岐テストのファイルの末尾にコメントの行を足して 9 MB にする | 同 | `VPLAT web run=stale … tests=unreadable …` |
| V1-15 | V1-1・3・5・6・22 と同じ | 同じ | 同 | `VFRESHCHECK` の値が同じプラットフォームの `VPLAT` と同じ（V1-6 の web は `VFRESHCHECK web run=- api=- mutation=fresh`。02 の場合 6・15）。画面のダンプごとに、`VPLAT` のあるプラットフォーム 1 つにつき `VFRESHCHECK` がちょうど 1 行あること（1 行も無い、足りない、対になる `VPLAT` が無い、は不合格）。元の試験（V1-1・3・5・6・22）の実行が失敗したら、V1-15 も不合格 |
| V1-16 | `uifail` | — | `VMODEL`、`register` | `VPART screen col=0 kind=screen verify=tests.screen rows=5 v=3 i=0 x=0 s=0 u=1 b=1 …`、`VROW screen s:register#busy kind=uiCase state=broken items=---- ios=passed android=passed web=failed tag=- why="Web: 失敗"`、`VROW screen s:register#created kind=uiCase state=unmeasured items=---- ios=passed android=passed web=skipped tag=- why="Web: 結果がない"`、`VSCREEN … verified=26 ineffective=1 excluded=2 unspecified=2 unmeasured=1 broken=1` |
| V1-17 | `none` | 起動の前に `VMODEL.screens` に `home`・`login` を足す | `VMODEL` | `home`: `platforms=ios,android,web parts=16`、契約のある 10 メソッドは `verify=tests.branch rows=2 … u=2`、契約のない 4 メソッドは `verify=unmeasured rows=0`。`login`: `VROW vm:onLogin b1 kind=branch state=unmeasured items=oo?? ios=oo??:unmeasured android=oo??:unmeasured web=oo??:unmeasured tag=- why="記録がない"` |
| V1-18 | 各試験の前後 | — | — | `<repo>` の `git status --porcelain` が、その試験の書き換えたファイルだけ。`<verify>` と `<results>` のファイルの更新時刻が、書き換えたもの以外は同じ（ビューアは書いていない）。駆動のスクリプトが 1 試験ごとに確かめ、違えば FAIL |
| V1-19 | 02 の 12 章の試作 1・2 の結果 | — | — | 報告に、測った値と、当てた対策（あれば）が書いてある |
| V1-20 | `unspec3` | — | `VMODEL`、`register` | `VSCREEN … total=37 verified=28 ineffective=1 excluded=2 unspecified=6 unmeasured=0 broken=0`。`VPART helper:EmailNormalizer … s=6 …`。`VUNSPEC helper:EmailNormalizer ios …` 2 行、`android …` 2 行、`web …` 2 行（プラットフォームの順。00 の M21） |
| V1-21 | `napp` | — | 同 | `VROW vm:onPasswordChanged b1 kind=branch state=unmeasured … web=oo?o:unmeasured … why="Web: 適用できるミューテーションがない"`。`VSCREEN … verified=27 … unmeasured=1 …`（00 の I5） |
| V1-22 | `all` | `STATE VMODEL-1` で `docs/api/openapi.json` の末尾に改行を 1 つ足す（文書の中身は同じ） | 同 | 2 回目の出力（`VSTALE screen=register stale=1` の後）で見る。`VPLAT` は 3 つとも `run=fresh`（OpenAPI の文書は `inputs` に無い）。`VROW api:POST:/members r:201 … state=unmeasured …`（409・422・503 も）、`r:500` は `state=excluded`。`VSCREEN … total=33 verified=24 ineffective=1 excluded=2 unspecified=2 unmeasured=4 broken=0`。ほかの部品の `VPART` は V1-1 と同じ（00 の 8.2） |
| V1-23 | `home` | 起動の前に `VMODEL.screens` を `["home"]` にする | `VMODEL`、`home` | `VPART vm:onAppear … verify=noBranch …`（`onScroll`・`onDisappear` も）、`VPART vm:onPullDistanceChanged … verify=none …`、`VSCREEN … none=1 …`。契約のある 20 行は `state=unmeasured`（mutation の記録が無い） |
| V1-24 | `outside` | — | `VMODEL`、`register` | `VPLAT web run=fresh hash=<hash7.register.web> changed=0 api=fresh mutation=fresh complete=1 tests=found passed=14 failed=0 total=14`。`VSCREEN`・`VPART`・`VROW` は V1-1 と同じ（02 の場合 17） |
| V1-42 | `all` | `web/tests/unit` のツリーのオブジェクト（git の tree）を隠す（3 回目の前に戻す）、`change=commit`、`retry=30` | `VMODEL`、3 回 | git が失敗したときに作ったモデルは `failed=1 kept=0`、待ち 30・60。戻した後は `failed=0 kept=1 n=0` と注意なし（02 の 8.4.1） |
| V1-43 | `all` | `ios` をサブモジュールにし、その `Sources` のツリーのオブジェクトを隠す（2 回目の前に戻す） | 同、2 回 | サブモジュールのツリーの失敗も数える（`failed=1`）。戻した後は欠けない |
| V1-44 | `all` | `change=commit`、`VMODEL.gitfail` で 1・2 回目の `ls-tree --name-only` を時間切れ、`race=2` | 同 | `isStale` の 2 回を作り直しより先に積む: `VRACE … builds=1 n=1->2 wait=60`（git の枝で `forget` すると builds=3） |
| V1-45 | `all` | `VMODEL.gitfail` で生成テストの blob の `cat-file` を時間切れ | 同 | 読めなかったテストを覚えず、2 回目に読む |
| V1-46 | `all` | `VMODEL.gitfail` で spec の blob を時間切れ | 同 | モデルなし（`model=0 failed=1`）、待ちが終わった後に作る |
| V1-47 | `all` | メソッドの中を 1 行変えてコミット、`VMODEL.gitfail` で `diff` を時間切れ | 同 | タグの失敗を数える（`failed=1`） |
| V1-48 | `all` | `VMODEL.gitfail` で記録の置き場所の rev-parse を時間切れ（見ているツリー） | 同 | `failed=1 records=0`、置き場所を覚えず 2 回目に聞く |
| V1-49 | `all` | `waits=1` | `VMODEL` | `VWAITS waits=30,60,120,240,480,600,600 keys=16 … mono=1`（`mono=1` は、待ちの時計が `CLOCK_MONOTONIC_RAW` であること。`Date` を元にすると 0 になる） |
| V1-50 | `all` | V1-44 と同じ ＋ 1 回目の後に記録の時刻を動かす | 同、2 回 | ふつうの「古い」が作り直しの途中に届いても、世代に関係なく数える（`builds=3`） |
| V1-51 | `all` | `ios` をサブモジュールにし、`change=sub:ios`、1 回目の後に `jui.config.json` を変える、`gitcalls=1`。数える前に、変更の一覧を読み終わるのを待つ | 同 | サブモジュールの外のファイルはディスクから読むので `deps` に入り、stat で拾う: `stale=1` |
| V1-52 | `all` | `change=commit`、`VMODEL.gitfail` で 1 回目の `jui.config.json` の ls-tree を時間切れ、`gitcalls=1`、`wait=600`（最初の待ち時間を 600 秒にする。`retrycheck` は入れない。遅い機械で 2 回目が 30 秒より後になっても、待ちが終わらないようにする）。数える前に、変更の一覧を読み終わるのを待つ | 同 | コミットから読んだものは `deps` に入れないので、問い合わせが失敗していても `isStale` は git を起こさない: `stale=0`、`VGITCALLS … n=0 failed=1` |
| V1-53 | `all` | コミットの無い worktree（`--orphan`）に同じファイルを置き、`change=work:` | 同、1 回 | タグなし・失敗なし（`failed=0 kept=1`） |
| V1-54 | `all` | `VMODEL.gitfail` で置き場所の rev-parse を終了コード 128 | 同 | 終了コードは答え: `failed=0 kept=1 n=0 records=0` |
| V1-55 | `all` | `subfail=1` | 同 | `VSUBFAIL total=1 own=0 what='ls-tree、時間切れ' long='git が時間内に終わらなかった（ls-tree）'`（`VTreeCache` の数と文だけ。レビューの `failure()` は通らない） |
| V1-56 | `all` | V1-44 と同じで `racefirst=load` | 同 | 作り直しを先に頼み、答えは失敗した結果の後に届いてキーの新しい待ちを見る: `builds=1 n=1->2 wait=60` |
| V1-57 | `all` | `recount=1`（置き場所の rev-parse を時間切れにして同じキーで 5 回） | 同 | `VRECOUNT` の n が first=1・soon=2・late=1・slow=2・near=3（頼んだ時刻で、待ちが終わる時刻から測る。失敗を書き留めた時刻からではない。届くのが 700 秒後でも 2） |
| V1-58 | `all` | V1-47 の変更、`VMODEL.gitfail` で `diff -U0` を時間切れ | 同 | タグの `diff -U0` の時間切れは失敗（`failed=1`） |
| V1-59 | `all` | 同じで `big`（出力が大きすぎる） | 同 | 失敗に数えない（`failed=0 kept=1`）。ファイルは丸ごと変わったもの |
| V1-60 | `all` | spec を消してコミット、`change=commit`、`VMODEL.gitfail` で 1 回目の ls-tree をすべて時間切れ | 同、2 回 | 1 回目 `model=0 failed=1 n=1`、2 回目は失敗なしのモデルなしで、そのキーの待ちを消す（`n=0`） |
| V1-61 | `all` | `ios` をサブモジュールにし、それを取り出さないリンクされた worktree、`change=work:`、1 回目の後に取り出す | 同、2 回 | 取り出されたことを `subGits` が拾う: `stale=1` |
| V1-62 | `all` | V1-58 と同じ変更、`VMODEL.gitfail` で `diff -U0` を起動できないことにする | 同 | タグの `diff -U0` が起動できない時は失敗（`failed=1`）。お知らせは `（diff、起動できない）` |
| V1-63 | `all` | 同じで、終了コード 1 | 同 | 終了コードも失敗（`failed=1`）。お知らせは `（diff、終了コード 1）` |
| V1-64 | `all` | `VMODEL.screens` が空、`rounds=2`、`recount=1` | `VMODEL` | `STATE VMODEL-1` が 1 行だけ出て `READY` まで進む。`VSCREEN`・`VSTALE`・`VRECOUNT`・`VINCOMPLETE` の行は無い。直す前は落ちて `exited before READY`（この時だけ、OS が `~/Library/Logs/DiagnosticReports` にクラッシュの記録を書く） |
| V1-65 | `all` | `change=work:.`、`gitcalls=1`、`refresh=status`、1 回目の後に新しい未追跡のフォルダ `scratch/new/` にファイルを置く | `VMODEL`、`register`、2 回 | 開いているチェックアウトの未コミットの変更の構成図も、一覧の署名を比べる: `stale=1`、`VGITCALLS … n=0 failed=0` |
| V1-66 | `all` | `change=work:.`、`gitcalls=1`、起動の前に未追跡の `scratch/a.json` を置き、1 回目の後に `scratch/b.json` を置く（`refresh` は入れない） | `VMODEL`、`register`、2 回 | すでに未追跡のフォルダは `deps` の stat で拾う: `stale=1`、`n=0` |
| V1-67 | `all` | `change=work:.`、`gitcalls=1`、`refresh=status`（何も変えない） | `VMODEL`、`register`、2 回 | 変わらなければ古くならない: `stale=0`、`n=0` |
| V1-68 | `all` | `ios` をサブモジュールにし、`change=sub:ios`、`gitcalls=1`、`refresh=status`、1 回目の後に一番上のリポジトリに新しい未追跡のフォルダを置く | `VMODEL`、`register`、2 回 | サブモジュールの変更の構成図は、外の一覧をディスクから読むので、一覧の署名を比べる: `stale=1`、`n=0` |
| V1-69 | `all` | リンクされた worktree、`change=work:`、`gitcalls=1`、1 回目の後にその worktree でファイルを足して `git add`（コミットしない） | `VMODEL`、`register`、2 回 | index の stat（`gitFiles`）で拾う: `stale=1`、`n=0` |
| V1-70 | `all` | 同じ worktree で、1 回目の後に HEAD だけを動かす（同じツリーの新しいコミット。index は変えない） | `VMODEL`、`register`、2 回 | `logs/HEAD` の stat（`gitFiles`）で拾う: `stale=1`、`n=0` |
| V1-71 | `all` | `ios` をサブモジュールにし、それを取り出さないリンクされた worktree、`change=work:`、`gitcalls=1`（何も変えない） | `VMODEL`、`register`、2 回 | 取り出されていないサブモジュールがあっても、変わらなければ古くならない: `stale=0`、`n=0` |
| V1-72 | `all` | V1-71 と同じ ＋ `VMODEL.gitfail` で 1・2 回目の HEAD の `rev-parse` を時間切れ、`wait=600` | `VMODEL`、`register`、2 回 | HEAD の問い合わせが失敗し続けても、`isStale` は git を起こさない: `stale=0`、`VGITCALLS … n=0 failed=1` |
| V1-73 | `all` | V1-71 の設定から `gitcalls` を外し、`VMODEL.gitfail` で 1 回目だけ HEAD の `rev-parse` を時間切れ、`retry=30` | `VMODEL`、`register`、2 回 | 失敗した問い合わせが答えるようになっても、待ちが終わる前は `stale=0`、待ちが終わった後は `stale=1`。作り直すと `failed=0 kept=1 n=0` |
| V1-74 | `all` | V1-72 と同じ ＋ 1 回目の後にその worktree でファイルを足して `git add` | `VMODEL`、`register`、2 回 | git が失敗したときに作ったモデルは `gitFiles` を比べない: `stale=0`、`n=0 failed=1` |
| V1-75 | `all` | V1-71 の設定で、起動の前にサブモジュールを取り出しておき、1 回目の後にその `.git` を同じフォルダの別の名前に付け替える | `VMODEL`、`register`、2 回 | 取り出しが無くなったことを `subGits` が拾う: `stale=1`、`n=0` |
| V1-76 | `all` | V1-61 と同じ ＋ `keyless=1` | `VMODEL`、`register`、2 回 | `cacheKey` が空のモデルも `subGits` を持つ: `stale=1`（期待のファイルは V1-61 のもの） |
| V1-77 | `all` | V1-69 と同じ書き換えで、`gitcalls` を外し `keyless=1` | `VMODEL`、`register`、2 回 | `cacheKey` が空のモデルは `gitFiles` を持たない: `stale=0` |
| V1-78 | `all` | `change=work:.`、`gitcalls=1`、1 回目の後に開いているチェックアウトの HEAD だけを動かす | `VMODEL`、`register`、2 回 | `.git` がフォルダの時の `logs/HEAD` の stat で拾う: `stale=1`、`n=0` |
| V1-79 | `all` | 起動の前にメソッドの中を 1 行変える（コミットしない）、`change=work:.`、`retry=30`、1 回目の後にコミットする | `VMODEL`、`register`、2 回 | 1 回目はタグあり（`VPART … tag=changed …`）。コミットの後は `when=before stale=1` で、作り直すと `tags=0` |
| V1-80 | `all` | リンクされた worktree、`change=work:`、1 回目の後に開いているチェックアウトの `jui.config.json` を、2 回目の後にその worktree の同じファイルを変える | `VMODEL`、`register`、3 回 | その worktree のパスで stat する: 2 回目は `stale=0`、3 回目は `stale=1` |
| V1-81 | `all` | `ios` をサブモジュールにし、`change=subwork:ios`、`gitcalls=1`、1 回目の後にサブモジュールの HEAD だけを動かす | `VMODEL`、`register`、2 回 | `.git` がファイルで `gitdir:` が相対パスの時の `logs/HEAD` の stat で拾う: `stale=1`、`n=0` |
| V1-82 | `all` | `change=work:.`、`keyless=1`、`refresh=status`、起動の前に未追跡の `scratch/a.json`、1 回目の後に `scratch/b.json` と新しい未追跡のフォルダ | `VMODEL`、`register`、2 回 | `cacheKey` が空のモデルは、一覧の署名も未追跡フォルダも見ない: `stale=0` |
| V1-83 | `all` | リポジトリの中（`.claude/worktrees/gone`。`.git/info/exclude` に `/.claude/`）にリンクされた worktree を作ってロックし、`change=work:<その worktree>`、`gitcalls=1`、`recheck=1`、1 回目の後にその worktree の `.git`（ファイル）を消す | `VMODEL`、`register`、2 回 | `.git` の無いチェックアウトのフォルダからはモデルを作らず、git を起こさない（数えるのは 2 回目の `isStale`（`n=`）、2 回目の作り（`VNOGIT` の `calls=`）、確かめ直し（`VRECHECK` の `calls=`）の 3 つ）: `stale=1`、`n=0`、`VNOGIT`（03 の `boardNoGit` の文、`calls=0`）、`none`、`VRECHECK result=gone calls=0 listed=0 notice=1 specnotice=0`（ロックで git の一覧に残るフォルダも、チェックアウトの一覧から外れる。そのフォルダをプロジェクトとして開くと「はじめに」に知らせが出る条件に当たり、追跡しているフォルダでは当たらない）。試験の無いもの: ページが `failedText` を `lost` 付きで呼ぶことと `retryKey` を入れないこと、`partNoGit`、`reviewTick` が `.git` の無いフォルダで git を起こさないことと、組み立て済みのページをその次の U4 で作り直して K6 を出すこと、「はじめに」に 1 行を出す所 |
| V1-87 | なし（`HEADTITLETEST=<フォルダ>` の自己確認。窓は出さない） | 手で書いたトランスクリプト 8 つ（`run-verify.py` の `HEAD_TITLES`）を 1 つのフォルダに置く | `run-verify.py model V1-87` | later-c C1: 中継で届いた最初の頼み（origin が channel、または `<channel` で始まる文）を名前にしない。中継の後は、人が打った文だけを名前にする（tool_result だけの user、isMeta、origin が人以外（peer など）、変更の一覧が飛ばす頭（`<command-name>`・`<system-reminder>`・`<task-notification>`・`Caveat:` など）は飛ばす）。期待は各ファイルの `HEADTITLE` の行（中継 → 次に打った文、中継だけなら `-`、custom-title が先、origin だけの中継も飛ばす、ふつうの文は今のまま、中継 → tool_result → isMeta → peer → system-reminder → 打った文なら打った文、中継 → isMeta だけなら `-`、中継の無いセッションの最初の isMeta の「Caveat:」の行は今までどおり名前） |

### 5.3 V2（構成図・部品の詳細・凡例）

駆動は 5.2 と同じ（`tools/run-verify.py ui`）。シナリオは 03 の 10.1。期待のファイルは 03 の 11.2 の各試験の期待を書いたもの。キーは 00 の M19 のとおり（`f` = 変更箇所のみ表示、`>`・`<` = 次・前のタグのある部品・行、`H`・`L` = 構成図の横の送りの左端・右端。既存の `v`・`.`・`,`・`0`・`$` は読み替えない）。

| # | 試験（03 の 11.2） | case・書き換え・シナリオ | 期待（要点） |
|---|---|---|---|
| V2-1 | T1 配置（`vDumpAt(1100)`） | `all`、`VBOARD` | 03 の T1 の `VDUMP part` 10 行と `VDUMP band y=370 h=168 parts=1`。線 9 行の `pts` が 03 の T1 と同じ（両端で突き合わせる）。同じ列で隣り合う箱の間がちょうど 14 |
| V2-2 | T2 選択とテスト範囲 | 同 | 03 の T2 の表の 7 行（`lit`・`scope`・`strong`・`tone`・`caption`）と、`VBOARD-11-large-group` の `scope=0 strong=0` |
| V2-3 | T3 合計と見出し | 同 | `totals=28/1/0/0/2/2`、`record=ios:fresh,android:fresh,web:fresh`。見出しに `部品 10（うち検証なし 1）`、`分岐・ケース・レスポンス 33 件:`。記録の行は `iOS ハッシュ <hash7.register.ios> · 12/02 10:14 · 検出 12/02 10:20`。お知らせ 0 件 |
| V2-4 | T4 既定のウィンドウ（1440 × 900） | 同 | `side=300 dense=0`、横に送れない（`truncated` は問わない。既定のウィンドウでは題を切る箱がありうる。03 の 11.1） |
| V2-5 | T5 狭いウィンドウ | 同 | `side=0`、`board=650x…`。`L` の後 `offset` が右端（`<650 - canvas の幅>`）、`H` の後 `0` |
| V2-6 | T6 キー（`VKEYS`） | `all`、`VKEYS` | 03 の T6 の表の全手順。構成図で `g` は閉じる、`m` は警告音で何も変わらない、`f` で `changedOnly=1`、`>`・`<` でタグのある部品の間を進む・戻る、の各行がある |
| V2-7 | T7 部品の詳細（`onSubmit`） | `all`、`VPART` | 行 8、最初の選択は行 3。`VDUMP row 3 kind=branch state=ineffective bars=OOGO caption='「検出」が欠けている' …`。右の欄の `verdict='3 プラットフォームとも成功のまま（バグを検出できていない）'`。行 1 の条件の表示は `data.email = ""`（03 の `vKVLine` の形。00 の I17）。見出しは `VDUMP title text='onSubmit' font=20 ident='RegisterViewModel.onSubmit' desc=1/1 descFont=13 marks=0 more=0`（03 の 6.2） |
| V2-8 | T8 種類ごと | 同 | `PasswordStrength` 行 4、`EmailNormalizer` は `verify='検証なし'` と `kind=unspec` 2 行（各行にプラットフォームの表示 `Web`）、`POST /members` は `kind=response` 5 行、`register.json` は `kind=uiCase` 5 行、`RegisterUseCase` は `kind=caller` 1 行。`PasswordStrength` と `register.json` の見出しは `ident='-'`（識別子を出さない）。説明は順に `desc=0/0` と `desc=1/1` |
| V2-9 | T9 記録なし（(a)） | `none`、`VBOARD` | `marks` に `V` が無い。`record=ios:missing,android:missing,web:missing`。お知らせに `検証の記録がありません。「検出」と「最新」は未計測です。記録は jsonui-test verify run で作成します（検出は jsonui-test verify mutate）。` |
| V2-10 | T10 壊れた記録（(b)） | `all` の後 (b)、`VBOARD` | `record=ios:unreadable,android:fresh,web:fresh`。注意が 1 件で、文は `記録を読めません（register.ios.run.json: 記録が JSON として読めません）。この記録は無いものとして扱います。`（01 の 8.2 の文言） |
| V2-11 | T11 古い記録と作り直し | `all`、`VSTALE`（直接起動に `--assume-frontmost` を付ける）。`STATE VSTALE-wait` で `web/src/viewmodels/RegisterViewModel.ts` の末尾に空行を 1 つ足す | `VERIFY built board register …` が 2 回。`VERIFY VSTALE-after` が `record=ios:fresh,android:fresh,web:stale`。お知らせに `記録が古い（Web）: 入力ファイル 1 件が変わっています（RegisterViewModel.ts）。jsonui-test verify run で更新します。`。タグは `VERIFY.tags` のもの（3.4 の (2)。未コミットの変更からは付かない） |
| V2-12 | T12 競合 | `all`、`VRACE`（新しいプロセス。そのプロセスで最初に開く画面） | `VERIFY dropped board\|docs/screens/json/register.spec.json` が 1 行。落ちない |
| V2-13 | T13 ホバーとクリック | `all`、`VKEYS`（ホバーとクリック）と、`all` の後 (c)、`VBOARD`（`V_SHORT=1`、`--suffix=-notags`） | `VERIFY hover …: onSubmit 分岐 1: 検証済み`。ボタンのヒントは `変更箇所のみ表示（f）`、クリックで `changedOnly=1`。(c) では `f` の後も `changedOnly=0` で、ヒントが `この画面に変更箇所はありません` |
| V2-14 | T14 メソッドの多い画面（`home`） | `all`、`VBOARD`（`VDUMP begin VBOARD-10`・`VBOARD-11`） | `dense=1`、`VDUMP group count=4 open=0`、`Space` の後 `open=1` で部品の行が 4 増える。列 0〜4 の `VDUMP part` の `rect` は、開閉で変わらない。「契約のないメソッド」の行のダブルクリックで、`VBOARD-11dbl0` の `open=1` が `VBOARD-11dbl` で `open=0` になり、`page=board`（開閉は 1 回だけで、`Enter` にしない。03 の 5.7 の 4） |
| V2-15 | T15 凡例 | `all`、`VLEGEND` | `VDUMP legend columns=2 sections=6 states=6 height=…`、900 × 560 で `columns=1` |
| V2-16 | T16 今までの画面 | 00 の 7.2 の形（下） | `SPEC …`・`ATTR …`・`API …` の行と `KEY …` の行が、変更の前のビルドと後のビルドで同じ（`ms`・`mem` の値を除く）。`SPEC1` の `footprint_mb` の差が ±1 MB 以内 |
| V2-17 | T17 見た目 | `all`、`VBOARD`・`VPART`・`VLEGEND` を `--appearance dark` と `light` で | `VBOARD` 13 枚・`VPART` 10 枚・`VLEGEND` 2 枚を撮り、設計者がモックと見比べる（2 段の箱、6 つのマーク、テスト範囲の注記と強い線、帯、タグ、右の欄、選んだ行の下の検証結果（03 の 6.8）。箱・線・ラベルが重なっていないこと）。部品の詳細を写す `VWIDE-colors-part` と `LOOK` の部品の詳細の静止画（11 の 5f、11:231）も見比べ直す。 |
| V2-18 | 03 の 12 章の P1・P2・P3 の結果 | — | 報告に、合否と、採った形が書いてある |
| V2-19 | 03 の 10.4 の目標 | — | 7 節 |
| V2-20 | 仕様にない分岐のプラットフォームごとの数 | `unspec3`、`VBOARD`・`VPART`（`EmailNormalizer`） | 構成図の `EmailNormalizer` の下段の文に `iOS 2・Android 2・Web 2`（03 の 13 節の `VText` の文）。部品の詳細に `kind=unspec` の行が 6 つで、各行にプラットフォームの表示（`iOS`・`Android`・`Web`）がある |
| V2-21 | `by: unit` の畳んだ一覧と、画面の対象外・アプリに無いプラットフォームの理由 | `none`、`VPART`（`settings` の `onSave`）。起動の前に `scenarios.json` の `VERIFY.spec` を `docs/screens/json/settings.spec.json`、`VERIFY.method` を `onSave` にし、`V_SHORT=1`・`V_ROWS=401`（行 401 は V2-29 で見る）で `VPART` を流す。`VDUMP begin VPART-1` の後の `row`（`byunit` を含む）を見る | 行は 6（401 の行が無い）: `VDUMP row` の行は全部で 7（表の 6 行と `byunit` の 1 行。行の数を合計で比べる）。`VDUMP fold byunit head='別のテストで検証（by: unit）1 件' open=0`。`byunit` の行は `401` で、`caption` が spec の理由の文。行 5 の理由が `この画面の対象外のプラットフォーム向け`、行 6 が `このアプリにないプラットフォーム向け` |
| V2-22 | 「分岐なし」と「検証なし」の契約のないメソッド | `home`、`VBOARD`（`home`） | `VDUMP group count=3 open=0 members=onAppear:分岐なし,onScroll:分岐なし,onDisappear:分岐なし`。この 3 つには `VDUMP part` の行が無い（それぞれ 0 行であることを比べる）。`onPullDistanceChanged` は畳まれず、下段が `検証なし`。見出しに `うち検証なし 1` |
| V2-23 | 未計測の理由の文 | `napp` と `partial`、`VPART`（`onPasswordChanged`）。起動の前に `scenarios.json` の `VERIFY.method` を `onPasswordChanged`、`VERIFY.row` を `1` にする。`VDUMP begin VPART-1` の後の行 1〜3 の `caption` と右の欄を見る | `napp`: 行 1 の `caption` が `未計測: 検出（適用できるミューテーションがない）`、右の欄のミューテーションの行（`VDUMP panel` の `mutation=`）に `Web: 未計測（適用できるミューテーションがない）`。`partial`: 行 1〜3 を順に選び、どれも `caption` が `未計測: 検出`、右の欄のミューテーションの行に `Web: 未計測（未実行。ミューテーションテストが途中で打ち切られた）`（03 の 6.6 の 2） |
| V2-24 | git の失敗とページ（02 の 8.4.1、03 の 2.6） | `all`、`VGITFAIL`（`--assume-frontmost`。`VERIFY.spec` を HEAD の親から HEAD までの変更として開き、`gitRead` の失敗の規則をシナリオの中で切り替える） | `VGF` の行が `tools/fixtures/verify-app-expected/V2-24.txt` と同じ: spec の blob が読めない構成図は git の文の `.failed` で `retryKey` あり、待ちが終わる前の `verifyTick` は作らない、時計を進めて待ちが終わった後の `verifyTick` で 1 度だけ作る。置き場所の rev-parse が時間切れの構成図は先頭に注意、待ちが終わる前は作らない。作り直しを頼んだ直後の `verifyTick` は、答えが新しいモデルの後に届くので読み直さない（`same loads=1`）。部品のページの `.failed` の文と、git が失敗したときに作ったモデルに部品が無いページの文 |
| V2-25 | 「部品が無い」ページと部品の戻り（03 の 2.6） | `all`、`VGONE`（`--assume-frontmost`）。`STATE VGONE-remove` で spec の末尾に改行を 1 つ足す、`VGONE-other` と `VGONE-late` で `web/src/viewmodels/RegisterViewModel.ts` の末尾に改行を 1 つずつ足す、`VGONE-restore` で spec の改行を取り除く、`VGONE-break` で spec の末尾に `{` を足す、`VGONE-fix` でそれを取り除く | `VGONE` の行が `tools/fixtures/verify-app-expected/V2-25.txt` と同じ（順に、全部）で、`VERIFY timeout` の行が無い: 「部品が無い」ページは、自分を作ったモデルを持つ（`goneFrom=1`）。何も変わらない時の `verifyTick` は読み直さない（`loads=0 gens=0`）。入力だけが変わると 1 度作り直す（`renewed=1`）。`models` に別のインスタンスがあれば 1 度だけ受け取る（`taken=1 loads=1`）。作り直しを頼んだ直後の `verifyTick` の答えは、読み直しを起こさない（`late loads=1`）。部品が戻ると次の `verifyTick` で `page=part`。spec が読めない間は「部品の詳細を作れません…」で、直すと次の `verifyTick` で `page=part`。`same`・`same2` は、試験の間に fixture の `.git/index` か未追跡の一覧が外から変わった時にも赤くなる（ビューアと試験は、その間 fixture の index を書く git を呼ばない） |
| V2-26 | 構成図の置き方（見本の `register`・`home` と、試験の画面 `fanout`・`sparse`。11 の 5g.13） | (1) `all`、`VBOARD`（全部の手順）。(2) `fanout`、`VBOARD`（`V_SHORT=1`）。(3) `sparse`、`VBOARD`（`V_SHORT=1`） | それぞれの出力のファイルを、`tools/board-layout/check_board_layout.py` の関数 `from_dump(<出力のファイル>, <組>)` に渡し、返る違いの一覧が空（コマンドの `--from-dump <出力> --expect <組>` が `BOARD LAYOUT DUMP OK` を出すのと同じ確かめ）。組は (1) `register:closed,home:closed,home:open,register#related:vm:onSubmit:closed,home#related:screen:closed,home#related:vm:onAppear:open,home#related:vm:onAppear:closed`（後ろの 4 つは「関連する部品のみ表示」で置いた図。名前は `<画面の id>#related:<起点の部品の id>`。11 の 5i、V2-31）、(2) `fanout:closed`、(3) `sparse:closed`。加えて、11 の 5g.13 の「入力とダンプの突き合わせ」が全部合う |
| V2-27 | 部品の詳細の見出し（03 の 6.2）: 題は名前、説明は 6 行で切り、`… 続きを表示` で全文 | `none`、`VPART`（`V_SHORT=1`・`V_ROWS=401`（行 401 は V2-28 で見る）、実行 `VPART-prose`）。起動の前に `scenarios.json` の `VERIFY.spec` を `docs/screens/json/settings.spec.json`、`VERIFY.method` を `onSave` にする。作った fixture の `settings.spec.json` の `"description": "設定を保存する。"` を、8 行の文（`入力を確かめてから保存する。` / `**保存に失敗したら**通知を出す。` / `通知は次の保存で消す。` / `` `dirty` が偽なら何もしない。`` / `保存中は二度送らない。` / `保存の後は前の画面へ戻る。` / `戻る前に通知を消す。` / `この行は 6 行目より後にある。` を改行でつないだもの）に書き換える（`edit_file`。コミットしない。`tools/fixtures/verify-app` は変えない） | `VDUMP begin VPART-1` の中に `VDUMP title text='onSave' font=20 ident='SettingsViewModel.onSave' desc=6/8 descFont=13 marks=0 more=1`。`VERIFY VPART-1-method: … sel=onSave/1 … overlay=- …` の後に `VERIFY VPART-more-hand: hand=1`（描いた `… 続きを表示` の文字の中央）と `VERIFY VPART-more: … sel=onSave/1 … overlay=peek …`（選択は変わらない）、`VERIFY VPART-more-peek: title='<題>' body=1`（開いたのは見出しの部分の全文） |
| V2-28 | 人が書いた文の `**` と `` ` ``（03 の 4.2） | V2-27 と同じ実行 `VPART-prose`。その書き換えに 3 つ足す（どれも `edit_file`、コミットしない）: 分岐 1 に `"notes": "**成功したときだけ**前の画面へ戻る（`transition` は `back`）"`、行 3 の note を `**オフライン時**の再送は別の仕組みで扱う` に、401 の `reason` を `` **共通処理テスト**で`確かめる` `` に。`V_ROWS=401` で、行 401 を選んだ塊 `VPART-row-401` も出す（左の欄に人の書いた文（401 の理由）が出る場面） | `VDUMP row 3 kind=note state=excluded … when='オフライン時の再送は別の仕組みで扱う' …`、`VDUMP row 401 kind=byunit … caption='共通処理テストで確かめる' …`、`VDUMP panel … note='成功したときだけ前の画面へ戻る（transition は back）'`（最初の選択は行 1）。`VPART-1` のブロックで、`**` を含む行も `` ` `` を含む行も 1 行だけ。その行は `VDUMP side`（03 の 10.3）で、`**` と `` ` `` は `spec の該当箇所` の後ろ（spec の原文をそのまま出す所）にだけあり、前には無い。`VPART-row-401` の塊も同じで、`VDUMP under 401 kind=byunit … text='除外理由|by: unit|共通処理テストで確かめる'` |
| V2-29 | 選んだ行の下の検証結果（03 の 6.8） | (1) `all`、`VPART`（全部の手順）。(2) `all`、`VPART-uidesc`: 起動の前に、`scenarios.json` の `VERIFY.method` を `register.json` にする。`tests/screens/register/register.test.json` の `initial` に `"description": "最初に開いたとき、メールアドレスの入力欄が見える"`、`valid_input` に `"descriptionFile": "descriptions/valid_input.json"`、`submitting` に `"descriptionFile": "descriptions/none.json"`、`created` に `"description": "登録の後に開いたとき"` と `"descriptionFile": "descriptions/created.json"`、`busy` に `"descriptionFile": "descriptions/busy.json"` を足す。`tests/screens/register/descriptions/` に `valid_input.json`（`` { "case_name": "valid_input", "summary": "**パスワード**の`入力欄`が見える" } ``。`**` と `` ` `` は、左右とも描くときに消える）、`created.json`（`{ "case_name": "created", "summary": "登録が終わると、メールアドレスの入力欄が見える" }`）、`busy.json`（`{ "case_name": "busy", "summary": "", "expected_results": ["送信中の表示が出る"] }`。生成のコマンドが作るファイルと同じく `summary` が空）を置く。どれもコミットしない。`V_SHORT=1`、`V_WINDOW=900x560`、`V_ROWS=initial,valid_input,submitting,created,busy`。(3) `none`、`VPART-settings`（今の実行に `V_ROWS=401` を足す）。(4) `all`、`VPART-fold`: 起動の前に、run-verify が build の下に作った fixture の verify の記録 `register.ios.mutation.json` に、onSubmit の生き残ったミュータントを 12 件足す（`add_survivors`。最初の生き残りの写しで、行の番号だけ 1 つずつ後ろ。書き先が試験のフォルダの外なら止める）。検出されなかったミュータントは 15 件になり、表は 10 件で畳む。`V_SHORT=1`、`V_FOLD=1`。ほかに、今ある実行 `VKEYS`・`VPART-partial`・`VPART-napp`・`VPART-unspec3` の出力も見る | 期待のファイル `V2-29.txt`・`V2-29-uidesc.txt`・`V2-29-byunit.txt`・`V2-29-fold.txt` と同じ（`VPART-1` と by: unit の行の `x`・`w`、`T7-home` の `VDUMP under -`、`VPART-dbl`・`VPART-dbltime`・`VPART-dblhit`・`VPART-dbllong`・`VPART-dblpage` が `page=file` で行 5 の spec の行（03 の 6.8 の 5 のページの比べだけを外しても赤にならない。ほかのページへ移って戻ると `SpecHost.show` が 1 回目を消し、実際の操作では時刻の確かめも外れるため）、`VPART-dblhead0` で `分岐の一覧` が `open=1`、`VPART-dblhead` で `open=0`（開閉が 1 回だけ）かつ `page=part`、`VPART-fold1`・`VPART-fold2` とも `open=1`）。加えて `check_v2_29`: 部品の詳細のダンプごとに、`VDUMP under` と `VDUMP side` がちょうど 1 行ずつある。`under` が `-` でなければ、`block` が 0 より大きく、`next` が `top + row + block` と 2 以内。`under` と `side` の文字を 6.6 の項目の見出しで区切ったとき、`under` の番号の並びが、5・3・2・6・7・8 のうち `side` にあるものの並びと同じ（4 と 9 は出さない）。番号ごとの中身が `side` と同じ。見出しより前の文字は、`side` の同じ部分（6.6 の見出しを除く）の中に同じ順で入っている（画面テストのケースは `説明` と、右の欄の `notes` と同じ値）。状態の行を出す塊（`VPART-1`（状態の行は `VPART-1-method`）・`VPART-4`〜`VPART-9` と、その `c` 付き・`VPART-row-*`・`VPART-click`・`VPART-click2`・`VPART-fold1`・`VPART-fold2`・`VPART-dblhead0`・`VPART-dblhead`・`VKEYS-5`・`VKEYS-5k`・`VKEYS-5j`・`VKEYS-5r`・`VKEYS-5n`）で、その状態の行が無ければ赤（黙って飛ばさない）。行の塊で、同じ名前の `vState` の行（`VPART-1` は `VPART-1-method`）があり `page=part` なら、その `sel` の、部品の名前（塊の `VDUMP title`。`POST /members` のように `/` を含むことがある）と `/` より後が `under` の題と同じ（`sel` は空白を含むので ` lit=` の前まで読む）（`under` は選んでいない項目のものでも出るので、違う行の下に出ていれば赤）。`sel` が塊の `VDUMP row` の題なのに `VDUMP under -` なら赤。`VKEYS-5` で、検証結果があり（`-` なら赤）、`selVisible=1` で、03 の 6.8 の 4 の規則（行と検証結果を合わせた矩形が画面の上下 8 pt の内側に全部入っていれば送らない。入っていなければ、矩形の高さが画面の 6 割以下なら行の上端を上から 3 割に、超えれば上から 12 pt に置く（`SpecHost.select` の reveal。ページの端では、そこまで））のとおり、行と検証結果が画面に全部入っているか、高さが 6 割を超えて行の上端が上から 12 pt。`VKEYS-5k`（行 5 を選び、行 4 の上端を `H − 80` に置いて `k`）で、押す前に行は画面に入り検証結果は入らない（崩れていれば、前提が崩れたとして赤）。押した後は、03 の 6.8 の 4 の規則（行と検証結果を合わせた矩形が画面の上下 8 pt の内側に全部入っていれば送らない。入っていなければ、矩形の高さが画面の 6 割以下なら行の上端を上から 3 割に、超えれば上から 12 pt に置く（`SpecHost.select` の reveal。ページの端では、そこまで））のとおり、行と検証結果が全部入っているか、高さが 6 割を超えて行の上端が上から 12 pt。加えて `VKEYS-5kpos` の `after` が、行と検証結果の高さが画面の 6 割以下なら round(0.3H)、超えれば 12（どちらも 2 以内）。`VKEYS-5j`（`End` で最後の項目を選び、その上端を `H − 120` に置いて `j`。選択は変わらない）で、押す前に行は上下 8 pt の内側に入り検証結果ははみ出す（崩れていれば赤）。前提として、`VKEYS-5j` の `sel` が、`End` の直後の `VKEYS-5end` の `sel` と同じ（どちらも ` lit=` の前まで読む。違えば赤）。押した後も、行の上端が動かない（1 以内。行が見えているので送らない）。`VKEYS-5r`（行 4 を選び、行を画面の上に隠し検証結果は見える所で、検索の `n`。選択は変わらない）で、押す前に `before + row < 0 < before + row + block`（崩れていれば赤）、押した後も行の上端が動かない（1 以内）。`VKEYS-5n`（行 1。行と検証結果がどちらも画面の上に隠れる）で、押す前に `before + row + block < 0`、かつ `row <= 0.6H < row + block`（行だけの送りと全体の送りの行き先が違う。どちらかが崩れていれば、前提が崩れたとして赤）、押した後は、行の高さが画面の 6 割以下なら round(0.3H)、超えれば 12（2 以内。行だけを見て送る）。どちらも `sel` が `onSubmit/<その行>` で、`under` の題がその行。`VKEYS` に `VERIFY select part median=… n=K` の行があり、`K` が 0 より大きい（P-23）。`VPART-click`（行 4 を選んだまま、行 5 の上端を 200 に置いて行 5 を押す）で、前提（押す前の行 5 の上端が 200、`T7-row4` の `next` − 200 が行 4 の `block` 以上、200 + 行 5 の `row` + `block` が canvas の高さ − 8 以下）が崩れていれば赤。`after` が 200（2 以内。基準を外すと 200 − 行 4 の `block` になる）。`VPART-click2`（送る側）で、押した行が配置し直しの後も押す前の高さに残り（ページの端で止まるときはそこ）、検証結果がはみ出すときは、入るだけ送った高さにある。`T7-home` の `T7-homepos` で、`top` が `T7-mutant` の `top` と、`next − top` が `T7-mutant` の `row` と、どちらも 1 以内で同じ。`VPART-dblnone0` と `VPART-dblnone` で `page`・`sel`・`offset` が同じ |
| V2-30 | 選択に関係のない部品を薄く描く・選択を外す（11 の 5h） | `all`、`VBOARD`（全部の手順）と `VKEYS`。`rest`、`VBOARD-rest`（`VERIFY.restScreen` で画面を選ぶ手順だけ） | 出力が `V2-30-look.txt`・`V2-30-clear.txt`・`V2-30-rest.txt` と合い、`check_v2_30` の 1・2 が通る（1: `VLOOK <tag>:` の行ごとに `VLOOK <tag> drawn:` の行があり、faint と lines が同じ。alpha が `-` なのは、faint が `-` のときで、そのときに限る。場面に `VBOARD-10`・`VBOARD-10-screen`・`VBOARD-11-inner` を含む。boxes は 1 以上。2: `VKEYS` の `V2-30-sel` の塊と、`V2-30-esc`（Esc で外した後）・`V2-30-clear-1`（何もない所のクリックで外した後）のそれぞれの塊で、`VDUMP board`・`part` の矩形・`edge`・`band` の行が同じで、`V2-30-sel` に `faded=1` が 1 つ以上ある。`V2-30-sel` と、`V2-30-esc`・`V2-30-clear-1` のそれぞれの `vState` の行で、`board=` と `offset=` が同じ。何も選んでいない時の Esc の後の `V2-30-esc-none` は、`vState` の行（名前の後ろ全部）と、塊の `VDUMP` で始まる行の全部が `V2-30-esc` と同じ（選び直し・送り・作り直しが起きない。警告音は見えない）。`V2-30-clear.txt` で、凡例を開いて Esc を押した後の `V2-30-esc-overlay` が `overlay=-` と `sel=RegisterUseCase`（1 回に 1 段）、選び直した後の `V2-30-sel2` が `sel=RegisterUseCase`。`VKEYS` に `VERIFY V2-30 no ` か `VERIFY no screen box` で始まる行があれば赤（押す点が見つからずにクリックしなかった）） |
| V2-31 | 関連する部品だけを出して上に詰める（11 の 5i） | all、VBOARD（vRelatedSteps と vRelatedHome の手順） | 出力が V2-31.txt と合い、check_v2_31 の 1〜12 が通る（出す部品は起点の部品を選んだときに薄くない部品と同じ、選択と作り直しで変わらない、入力は全体の入力から S の分を取り出した形、見出しの行のダンプは全体の値、切ると元の図と 1 バイトも違わない、選択を外しても動かない、入らない時は警告音だけ、ボタンのダブルクリックは 2 回押したことになり、間隔を過ぎた 2 回目は当たり判定を通る、出している部品にタグが無ければ `f` は入らず、`f` が入ならボタンは入の色のまま（VDUMP buttons）、枠を閉じたまま作り直すと選択が中のメソッドへ移って箱が見える、Esc は 1 回目で選択だけを外し、2 回目で切る（これは check_v2_31 ではなく、`V2-31.txt` の `V2-31-esc1`・`V2-31-esc2` の行で見る））。V2-26 の --expect に絞り込んだ 4 つの図が入る。試験の空き: (1) 拡大のボタンの道（`zoomClick`）でボタンの 2 回目の覚えを消すこと（拡大のボタンを押した後の部品のダブルクリックで試験を作れる）。(2) 手順の片付けで、ポインタの形を矢印に戻すこと（本物のカーソルの形は出力に出ない） |
| V2-32 | タブを閉じる（11 の 5j） | (1) `all`、`VKEYS`（T13 の後の V2-30 の手順と部品の詳細の選択の時間の後で、構成図を出し直してから。11 の 6 節）。(2) `all`、`VSTRIP` の最後の場面（暗い・明るいの 2 回。V2-33 と同じ起動） | (1) `tools/fixtures/verify-app-expected/V2-32.txt` の行が順に出る。選んでいるタブの × は 20 × 20 で列の中（`close=<n>,7 20x20 inside=1`）。ポインタを乗せたタブにも × が出る（`marks=0,4`）。表示中でないタブの × で（ポインタを乗せてから）押して外で離すと、閉じず、切り替えもしない（`TABS-1` が `page=board tabs=5`）。構成図の × で閉じると、最後に見ていた部品の詳細が出て `tabs=4`、`screenView=board` のまま。表示中でないタブの × では、表示が部品の詳細のまま `tabs=3`。ボタン 4 では閉じず（`TABS-4a` が `tabs=3`）、ホイールボタン（ボタン 3）で `tabs=2`。描かれていない × の所を押すと、閉じずに切り替わる（`TABS-4b` が `page=file tabs=2`）。押す前の × は描かれていて隠れていない（`TABS-pressDown` が `marks=0`）。× で押した後、離す前にタブの題が変わると閉じない（`TABS-press` が `tabs=2`）。⌘W で `tabs=1`（最後に見ていた部品の詳細）、`x` で `tabs=0`、タブが無い時の ⌘W の後も `READY` まで流れる。(2) `V2-32-held.txt` の行が順に出る（11 の 5j.2 の止まったポインタの下の ×。手順は 11 の 6 節の `VSTRIP` の 30）。タブを選んで広がった・見える所までずれた・‹ › で送った・閉じて次のタブが出た・列の幅が変わった後に、選んでいるタブの × がポインタにかかると `shown=0`。同じ点をもう一度押しても閉じない（`n` が変わらないか、意図して閉じた後の `closed=1` のまま。`S-closeEnd2`・`S-sameWidth2`）。隠した × の押せる範囲の中の少し離れた所を、動かさずに押しても閉じない（`S-heldBang` の `closed=0`）。ポインタを動かす・列から出る・ほかの所を押す・ウィンドウがキーでなくなる・押したまま動かす・押した所と違う所で離すと `shown=1`（`S-heldDrag`・`S-heldUp` を含む）。ホイールで送ると描く（`S-heldWheel`・`S-wheelUnder`）。題が伸びて列が元の所に戻った時は隠さない（`S-heldRetitle` の `right=0 … ar=0`）。選んでいるタブが替わったかはページで比べ、同じ番号・同じ幅・同じ所の × でも隠す（`S-sameWidth` の `same=1 xsame=1`）。端の 0.5 pt は切り上げる前の端から測る（`S-endSliver` の `pre=1 end=1`）。端は格子の上（`S-grid` の `real=1 scale=2`） |
| V2-33 | タブの列を横に送る（11 の 5j.10〜5j.16） | `all`、`VSTRIP` を `--appearance dark`・`--appearance light` で 1 回ずつ（`VSTRIP-dark`・`VSTRIP-light`）。11 の 6 節の手順 1〜30 | 両方の出力に、`tools/fixtures/verify-app-expected/V2-33.txt` の行が順に出る。8 つのタブを開いてウィンドウを 900 にしても、選んでいる最後のタブは右端に全部見え、左のボタンだけが出る（`S-0` の `ar=0 btn=1,0`）。列は自分の枠で切る（`clip=1`）。行の量 3 で 120 pt（`moved=-120`）、細かい量 30 で 30 pt、縦と横が両方ある時は大きい方（`moved=20`）。本物の事象の道でも、行の量は 40 倍、細かい量はそのまま、⌘ を付けても送る（`S-wheelLine`・`S-wheelPixel` の `ok=1`）。送るとポインタのタブの × が消える（`S-start` の `marks=7`）。`[` `]` で替わったタブは、ボタンの内側まで送られる（`ar=0`・`al=0`）。› の上ではタブのホバーにならない（`hot=1 marks=1`）。› は 1 つ分ほど送り、近いタブの隠れている部分が半分より少なければ次のタブまで送る（`cut=4 next=1`）。× の押せる範囲がボタンにかかる時は、その × の所を押しても閉じない（`S-underX` が `n=8 … under=1`）。送った後に押したタブが選ばれる（`hit=1`）。同じページを出し直しても、文書を作り直しても列は動かない（`S-reshow`・`S-rebuild` の `moved=0`）。裏のタブを閉じても右端に空きができない（`gap=0`）。› で端に着いた直後、ポインタを動かさずに同じ所を押しても何もしない（`S-dead` が `active=5`。この決まりが無いと最後のタブが選ばれる。ホイールボタンでも閉じない（`S-deadWheel` が `n=7`））。題が長くなっても、選んでいるタブは見えたまま（`S-retitle` の `ar=0`）。ホイールボタンは、ボタンの上で押しても、ボタンの上で離しても閉じない（`S-endWheel`・`S-wheelOut` が `n=6`）。幅を戻すと、送りもボタンも無くなる（`off=0 max=0 btn=0,0`） |
| V2-34 | 右クリックで右の欄だけを替える（部品に向く操作も右の欄の部品へ。11 の 5k） | `rest`、`VKEYS-panel`（シナリオ `VKEYS`、`VERIFY.panelSteps` = `"1"`、`V_SHORT=1`。`vKeys` は `vPanelSteps` だけを流す。11 の 5k.6 の手順 0〜21） | 出力が `V2-34-panel.txt` と合い、`check_v2_34` の 1〜14 が通る（1: `VERIFY V2-34 no `・`VERIFY no screen box`・`VERIFY no part `・`VERIFY no group`・`VERIFY no row`・`VERIFY timeout` で始まる行が無い。2: `V2-34-1`・`V2-34-3` の `sel`・`lit`・`scope`・`strong`・`tone`・`caption`・`crumb`・`changedOnly`・`board`・`offset` が `V2-34-0` と同じ。`V2-34-2-closed`・`V2-34-7-ctrl`・`V2-34-7-ctrlcmd`・`V2-34-12-pane`・`V2-34-14-y` も `board`・`offset` を除いて同じ。3: `V2-34-1`・`V2-34-3` の VDUMP の塊が `V2-34-0` と同じ。4: `VLOOK V2-34-1:`・`VLOOK V2-34-3:` の `faint=`・`lines=` が `V2-34-0` と同じ。5: `panel` が `-` でない場面の `VLOOK <tag> panel:` は、その部品で `ring=1`。`V2-34-1` は `faint=0`、`V2-34-3` は `faint=1`。`panel='-'` の場面に `VLOOK <tag> panel:` があれば赤。6: `VERIFY panel <tag>` が同じ tag の `vState` と合う（右クリックの見出しと `選択中: <sel か なし>`、または選択の部品か空の欄）。7: `V2-34-1`・`V2-34-13-none`・`V2-34-14-hint` の `status` に `Enter → <panel> の詳細`、`V2-34-14-hint` に `b → <b の want>`。8: 開いた 4 つの場面の `sel` が、前の場面の `panel` に `/` を続けたもので始まる。9: `carried before=v2-34-gone` と `after=-` がこの順。10: `b`・`T`・`T0`・`g` の `doc` が want と同じ（`g` は `view=raw`）、`loc` の want がペーストボードの行と同じ、`b`・`T`・`loc`・`g` の want と sel が違う。11: `V2-34-12-nav` は `focus=other`、`V2-34-12-focus` は `focus=page` で `panel` が `V2-34-3` と同じ、`V2-34-12-focus-esc` は `panel='-'` で `sel` が `V2-34-0` と同じ。12: `mark pick` が want と同じで、want と before が違う。13: `V2-34-19-ctrl` の `sel` が `ctrl-part` の want と同じで、`V2-34-19-part` と違う。14: `look_drawn_mismatch`（`check_v2_30` の 1 を分けた関数）が `VKEYS-panel` の出力で通る） |
| V2-35 | チェーンの覚えをプロジェクトごとに持ち、追跡しているファイルの一覧が変わったら作り直す（03 の 2.8） | `all`、`VCHAIN`（`--project <repo>`）。起動の前に、リポジトリの中に 2 つ目の作業木 `.claude/worktrees/chain-b`（`.git/info/exclude` で status から外す）を作り、その枝で `docs/screens/layouts/register.json` を消してコミットする（A = リポジトリ、B = その作業木。app.dir と画面 `register` は同じ）。シナリオは、A で register の spec を開き、B に切り替えて開き、A に戻って開き、そのつど `VCHAIN <tag> project= chain= shown= rail=` を出す（`chain` は `chainFor` の結果、`shown` は変数 `chain`。どちらもファイルの名前と 1・0 の並び。`rail` は右の列に描いている chainFile の行の名前の並び）。次に、A のレイアウトの `@{onSubmit}`（S3 の行）で binding の手がかりを 1 つ覚えさせて `VCHAIN hint hints=`（A の頭の `hintCache` の数）を出し、spec を開き直して、右の列の 2 つ目の chainFile の行を選ぶ（開かない）。`STATE VCHAIN-add` で `docs/screens/json/register.texts.yaml` を足して git add し、シナリオが `applyTable(A, A.readTable())`（タイマーと同じ読み取りと関数。5 秒を待たない）を呼んで `a-added` の行（`railSel=` 右の列の選んでいる行、`hints=`）を出す。同じ一覧でもう一度 `applyTable` を呼び、A の覚えが同じ物のままかを `VCHAIN same kept=` で出す。最後に、一覧で `settings`（scenarios.json の `VCHAIN.preview`）を選び（開かない）、`STATE VCHAIN-preview` で `docs/screens/json/settings.texts.yaml` を足して git add し、`applyTable` の後に `VCHAIN preview` の行を出す。続けて、`STATE VCHAIN-edit` で `docs/screens/layouts/register.json` の末尾に改行を 1 つ足し、その git の差分のタブを開いて、右の列の塊の行を選ぶ。`STATE VCHAIN-diff` で `docs/screens/json/register.notes.yaml` を足して git add し、`applyTable` の後に `VCHAIN diff picked= railSel=`（選んだ行と、その後に選ばれている行。種類と行の番号）を出す。最後に、AI の編集の無いそのファイルで `openDiff(…, edits: [])` を呼び、`VCHAIN empty-edits kind= rel=`（開いた文書の差分の種類と名前）を出す | 出力が `V2-35.txt` と合う。A と B の違いは、B に `register.json` の名前が無いことで出る（fixture の spec に relatedFiles が無く、チェーンは名前から引くので、無いファイルは `:0` で出ずに並びから消える）。`hint` は `hints=1`、`a-added` は `chain`・`shown`・`rail` の全部に `register.texts.yaml` があり、`railSel=register.json`（選び直し）、`hints=0`。`kept=1`。`preview` は `shown` と `rail` が settings のチェーン（`settings.texts.yaml` つき）のまま。`diff` は `picked` と `railSel` が同じ塊の行（差分のタブの右の列は描き直さない）。`empty-edits` は `kind=git rel=register.json`（buildNetDiffDoc は、AI の編集が無ければ git の差分を返す）。この守りの赤は流さない（外すと `es.first!` で落ちるだけ）。守りの前に、このシナリオを作る途中で openDiff を空の edits で呼んで落ちた 3 回（12-05 10:53・10:54・10:56 の CodeView の .ips。EXC_BREAKPOINT、Code.swift の buildNetDiffDoc）を、その赤の証とする。赤（1 つずつ外して、最初に合わなくなる行）: 鍵からプロジェクトを外す → 2 行目（B が A のチェーンのまま）。消す行を外す → 5 行目（`chain` に `register.texts.yaml` が無い）。中身の比べを外す（いつも消す）→ 6 行目（`kept=0`）。今のチェーンの作り直しを外す → 5 行目（`shown` に無い）。`updateRail()` だけを外す → 5 行目（`rail` に無い）。作り直しを開いているファイルの画面に戻す → 7 行目（`shown` が register のチェーン）。選び直しを外す → 5 行目（`railSel=register.spec.json`）。差分・レビューとチェーンの無い時の条件を外して毎回描き直す → 8 行目（`railSel=-`。差分の右の列が描き直されて、選んでいた塊の行が外れる）。`hintCache` の鍵の頭（プロジェクトの id）を外す → 4 行目（`hints=0`）。`hintCache` を消す行を外す → 5 行目（`hints=1`）。試験の無いもの: 5 秒のタイマーが `.git/index` の時刻の変化で `applyTable` を呼ぶ所、ウィンドウが最前面でない間に読み直さないこと、サブモジュールの中のファイルの増減、リンクされた worktree・サブモジュールを開いている時（`.git` がファイル）に表を読み直さないこと（03 の 2.8）、spec が一覧に増えた・消えた時に画面の一覧と `screen(for:)` を読み直さないこと（03 の 2.8）、選び直した時の送り位置、読んでいる間に一覧が変わった手がかりを覚えないこと（`tableGen`）、プロジェクトを切り替えた時に帯の手がかりを消すこと |
| V2-36 | 全体図（`board.map`、11 の 5l） | `all`、`VMAP`（`V_SHORT=1`）。起動の前に `build/verify-out/keys-vmap.json` に `{"format": "jui-codeview-keys", "version": 1, "preset": "fps"}` を書き、`--keys` で渡す（`board.map` は ⇧M） | 出力が `V2-36.txt` と合う。行は `VMAP <tag> pct= offX= offY= sel=<部品の id か -> map=<0|1> prefs=<prefs の boardZoom> mark=<帯の全体図の文か -> `。手順: `start`（150%、横と縦に送り（`moved=1`）、`VERIFY.method` を選ぶ）→ `map1`（全体図、prefs=150、mark が出る）→ `back1`（`same=1`: 位置が start と同じ）→ 全体図の間に `VERIFY.helper` を選んで `back2`（`centre=1`）→ 全体図の間に ⌘+ を 2 回で `zoomed`（`d=20`: map1 の縮尺との差）、`back3`（pct=150）→ 全体図の間に Esc で `back4`（`same=1`、sel=-）→ `map2`、spec のページで ⇧M の `beep`（map=1 のまま）→ `VERIFY.noRecord` の構成図で ⇧M の `other`（pct=150、map=0、`centre=1`）→ そこで `map3`、`g` で構成図を閉じて `dropped`（map=0: 忘れた）、`g` で開き直して ⇧M の `reopen`（map=1: 新しい全体図）と `reback` → `map4`、最初の構成図のタブを出して、表示中でない `map4` のタブを × で閉じた `closed`（map=0、mark=-、`gone=1`）。`centre=1` は、選んだ部品の箱の真ん中と図の真ん中（`figureCentre()`）の差が 1 pt 以内か、送りたい向きの端で止まっている時（向きごとに見る） |
| V2-37 | 次に見る所へ跳ぶ（11 の 5m。fps の `Space`、`attention.next`） | `all` に、onPasswordChanged の web の 1 件目のテストの失敗を足した記録（`fail_test`。赤の部品が onSubmit と onPasswordChanged の 2 つ）と、fps の keys.json と 1 つのセッションの AI の編集 4 件（2026-12-02 の 01:00・02:00・04:00・05:00）のトランスクリプト（`attn_files`）と、ブランチ `attn-review` の 1 コミット（先端 2026-12-02 00:00、`attn_branch`。レビュー待ちの変更 `b||attn-review`）。`VATTN` を `--appearance dark`・`light` で 1 回ずつ（`VATTN-dark`・`VATTN-light`）。`none`、`VATTN`（`V_SHORT=1`。`VATTN-none`）| 両方の出力に `V2-37.txt` の行が順に出る: 選択を外した構成図で（赤の数＋1）回押すと、図の並びの順に赤の部品を選び、最後の 1 回で先頭に戻る（`wrap=1`）。帯は `赤の部品 1 / 2` と、戻った時の ` · 最初に戻りました`。変更箇所のみ表示を入れても薄い部品へ跳ぶ。関連する部品のみ表示（onSubmit から）では隠れた onPasswordChanged を飛ばし、赤の部品の無い所（onEmailChanged から）では警告音。部品の詳細では警告音。左の一覧「変更」（前回見た所 12:00）では、薄くない AI の編集の行だけを一覧の順に選んで開き、畳んだ「生成」の群を開き、フォーカスは一覧のまま、最後の次は最初へ（帯 `新しい変更 1 / 2`）。レビュー待ちの変更は、前回見た所より前なら飛ばし、後（前回見た所 08:00）なら一覧の先頭の新しい行で、開くとレビューのページを積む（`back=+1`。差分は `+0`）。新しいタブでも、後ろで古くなった（`markReviewStale`）タブでも、`REVIEW built` の後に帯に `新しい変更 1 / 5` が残り、その後にページの選択を動かす（`j`）と消える。フォーカスが一覧に無ければ警告音。前回見た所が無ければ 5 行全部が新しい行。前回見た所が最後の編集より後なら警告音。`VATTN-none` の出力に `V2-37-none.txt` の行（赤の部品の無い構成図で警告音） |
| V2-38 | キーの受け口: 押す・離す・マウスのボタン・⌥ だけ・fps の繰り返し（03 の 15.5、I2） | `all`、`VHOLD`（`V_SHORT=1`）。受け口の純粋な部分（`KeyInput`）に、シナリオが作った事象（`KeyFake`。送らない）と、シナリオの時計の時刻を渡す。予約の押している間の 4 つは、メモリの上の表（`KeyMap.apply` の `live`）で予定のキーのまま本物にする。続けて、窓の受け口とつなぐ部分を、シナリオの時計（`inputClock` を差し替える）で通す | `VDUMP begin VHOLD-pure` と `VDUMP begin VHOLD-window` の `VHOLD`・`HOLD`・`TAP`・`LONG`・`REPEAT`・`BUSY` の行が `tools/fixtures/verify-app-expected/V2-38.txt`（手で書いたもの）と完全に一致する。場面: 押す・離す（`t`・`⇧T`・`V`・ボタン 4、ボタン 5 は 1 回の history.back、ボタン 3 は 1 回の chat.addPlace（I9b。fps の既定に mouse3 が入ったため。それまでは何もしなかった）、ボタン 6 は何もしない）、離しが届かない 3 つ（resign・deactivate・sleep。送る 2 つは取り消し、ほかは離した時と同じ、待っている ⌥ は取り消し、待っている組は何もしない）、⇧ を途中で足した離し、Tab の組（短い・0.25 秒・⇧Tab・ほかのキーやボタンで短い方・一覧では何もしない）、⌥ だけ（0.2 秒・ほかのキーやボタンや修飾で取り消し）、fps の繰り返し（0.2 秒・20 回/秒・1 秒から 40 回/秒、離し・ほかのキー・窓を離れた・文脈が変わった、で止まる。同じフォーカスでページの種類だけが変わっても続く。keys.json の速さ。classic は OS の繰り返し）、窓が出ている間のボタン（I2b: 組と ⌥ の待ちの間に一覧が出たら始まらない）、送信の準備中（I2b: 準備中の押しで繰り返しが止まり、待っている組は短い方をする。準備中のタイマーの回で繰り返しが止まる。準備中は組と ⌥ の待ちが始まらない）、⌘ を足した時（I2b: キーの離しが届かないので、t の chat.talk は取り消し、Tab の session.board は終わり、待っている組は捨て、繰り返しは止まる。ボタン 4 と ⌥ は離しまで続く。⌘ を含む cmd+g は、fps でも自分では繰り返さず（1 秒進めても REPEAT が無い）、OS の繰り返しで 1 回ずつ find.next）、classic のボタン（I2c: 割り当てが無いので、一覧でも取らず、準備中でも BUSY にならない）、チャットの入力欄（I2e: fps でも自分では繰り返さず、⇧Return の OS の繰り返しは 1 回ずつ chat.newline、Return の OS の繰り返しは受け取って何もしない）。窓の場面（I2b）: 構成図の PageDown（canvas の keyDown が同じ受け口に入り、fps で繰り返す。最後の 1 行は canvas.pageDown。I2c: canvas の繰り返しも準備中のタイマーの回で止まる。canvas が繰り返している間の ⌥ の待ちは、ページの文脈で時間になって始まる。I2d: タイマーの回で操作をした文脈は `VHOLD done in <文脈>`（繰り返しは canvas、待ちが終わって始まった ⌥ はページ））、窓を通した押す・離す（`t`・ボタン 4・Tab の長押しはタイマーで。I6 から、Tab の `LONG session.board` で本物のセッションの一覧が開き（`VHOLD sessions up`）、離しの `HOLD up session.board` で閉じる（`VHOLD sessions closed`））、短い Tab（focus.next をする）とボタン 5（`VERIFY.tabFiles` の 2 つを続けて開いてから。history.back をして、1 つ目に戻る。I2c: CodeView が前に無い時（`front` を偽に）のボタン 5 の押しは渡され、ボタン 4 の離しは押している間の操作を終える）、離しが届かない 3 つ（この中で通知を出す）と、I2c のメニュー（繰り返しの中で `NSMenu.didBeginTrackingNotification` を出すと、t の chat.talk は取り消し、繰り返しは止まる）と、離しが来ずにキーが上がった繰り返し（`KeyFake.lift`。次の回で止まる）、タイマーの繰り返し（一覧の行が動く。離しと一覧が開いたので止まる）、`?` の一覧の最後の 1 行（まだ無し・ボタン 4 は「なし」・ボタン 5 は history.back・`j`・一覧を閉じた Esc。開いた `?` は数えない。クリックで閉じてもう一度開いた時も。I2c: F1・⌦・英数は名前、Help は「キー番号 114」）、I2c のタブの列（列の外で押したホイールを列の上で離すと、押している間の操作が終わる。I9b: この場面の表では chat.addPlace の mouse3 を外し（`⇧Y` だけ）、前と同じく chat.talk だけの押しを見る）、I2c の変換中の入力欄（`setMarkedText` で変換中にすると、↓ と Return は入力欄へ行き TAP が無い。I2d: ページで押した `t` を、入力欄の一覧を開いて変換中にしてから離すと `HOLD up chat.talk`） |
| V2-39 | ⇧WASD・タブの使い回し・⌘⇧T（03 の 15.3、I3） | `all`、`VFILES`（`--keys` で `"preset": "fps"` の keys.json。`build/verify-out/keys-vfiles/fps.json` に起動の前に書く）。起動の前に、作った fixture の `web/src/helpers/EmailNormalizer.ts`・`ios/Sources/VerifyApp/PasswordStrength.swift`・`web/vitest.config.mjs` の末尾に 1 行ずつ足し（`append_line`、コミットしない。変更の一覧の git の行）、根に追跡していない `draft.txt`（中身は `draft text 7` の 1 行。`write_file`）を置く。I3e からは、もう 1 回 `VFILES-agents` を起こす（環境に `V_AGENTS`。I3e の場面だけ）: `all` に、同じ keys.json と、fixture の横（`build/verify-out/agents/transcripts`）に 1 つのセッションのトランスクリプト（本体 `main` が `.gitignore` と `web/vitest.config.mjs`、サブエージェント `a39` が `web/package.json` と `web/vitest.config.mjs` に 2026-12-02 に 1 行ずつ足す。どちらも vitest.config.mjs が後、a39 の方が後。`agents_files`）を書き、`--transcripts-dir` と `--day 2026-12-02` で渡す。fixture の `web/vitest.config.mjs` の末尾に 1 行足す（`append_line`、コミットしない。I3g の同じパスの git の行） | 出力に `tools/fixtures/verify-app-expected/V2-39.txt` の行が順に出る。最初の「はじめに」（タブではない）を ⌘W で閉じても覚えず、⌘⇧T は警告音だけ（`W-reopen` の `beeps=1`・`closed=0`）。ツリー・画面・変更の 3 つの一覧で、⇧S・⇧W（`⇧↓` と押し続けも）が一覧の順に選択を動かし（`sel=`）、フォーカスはそのまま（`focus=nav`・`focus=code`）。0.149 秒では開かず（`pending=1`）、0.150 秒で開く。押し続けは、I2 の受け口を通す（543af7b の取り込みの後。fps の繰り返しは CodeView が自分で刻み、OS の繰り返しは何もしない）: ⇧S を押したまま 0.15 秒止まっても開かず（`T-S2`・`X-S2` の `pending=1`、タブはそのまま。I2i）、0.2 秒からの繰り返しでは一覧だけが動き（`T-held1`・`T-held2`・`X-held-end`。画面の一覧では 8 回の繰り返しのうち最後の 3 回が端の警告音）、離した時に止まった行が開く（`T-held-stop`・`X-end-open`。0.15 秒を待たない）。I2i: 0.08 秒おきに 3 回軽く叩く（どれも繰り返しの前に離す）と、離した時には開かず一覧だけが動き（`T-tap1`〜`T-tap3` の `pending=1`、タブはそのまま）、最後の 1 回の後に 0.15 秒止まって 1 回だけ開く（`T-tap-stop`）。その後、一覧を押し続けの止まった行に戻して次の手順へ。送りの間は 1 つのタブを使い回し、タブの数は増えない（`reuse=` の番号のタブの中身だけが替わる）。戻るの履歴は送りで最初に開いた時に 1 回だけ（`back=`。今のプロジェクトの戻るの数（G から、履歴はプロジェクトごと）。キーを押しただけでは積まない）。変更の一覧で送りの途中に一覧を作り直すと（`C-rebuild` の `sel=-`）、次の ⇧S は止まった行の次へ（`C-S2`）。最初・最後のファイルの行と最初の画面・最後の画面と最後の git の行で警告音（`beeps=`）、反対の端へは回らない。自分のタブがあるファイルはそのタブへ。8 つの上限は使い回しのタブを閉じず、閉じたタブを覚えない（`T-limit` の `closed=0`）。ほかのキー（`r`）・`e`・マウスのボタンで送りが終わり（`reuse=-`）、次の送りは新しいタブから。`e` は使い回しのタブに開いたものをそのまま使ってコードへ（開き直さず、戻るにも積まない）、マウスはまだ開いていない行を開かない。⇧D・⇧A・`⇧→`・`⇧←`・`⌃Tab`・`⌃⇧Tab` は端で反対の端へ回る。⌘W で閉じた 11 個のうち新しい 10 個を、⌘⇧T が閉じた順の逆に、位置（12 行目、spec の項目の行、差分の表示の行）も戻して開き直し、11 回目は警告音。今開けない物（無くなったプロジェクトのタブ。シナリオが一覧に入れる）は飛ばして、その前の物を開き、開けない物は一覧に残る（`R2-reopen` の `closed=1`）。開ける物が無い時は警告音で一覧はそのまま（`R2-none`）。追跡していないファイルの行は知らせを開き、そのタブからは戻るに積まず（`U-back`）、閉じても覚えず（`U-close` の `closed=1`）、⌘⇧T でもファイルを読まない（`U-read read=0`）。構成図のタブを閉じて ⌘⇧T で開き直す（`B-reopen`。閉じたタブの位置に今のプロジェクトが入るので、別のプロジェクトのページを断る G の `openPage` を通る）。図ができた後で、開いた時の最初の部品（`B-loaded` の onRefresh）とは別の部品を選んで閉じると、開き直した図ができた後でもその部品が選ばれている（`B-sel`・`B-reopen-sel` の `vm:onSearchChanged`。閉じたタブの位置の `anchor`）。最後に、押し続けの場面（I2i。画面の一覧で、最初か最後の画面から。`opens=`・`beeps=`・`back=` は場面の始めからの数）: 既定の速さで ⇧S を 1 秒押し続けると、0.15 秒でも開かず（`H1-0.15` の `opens=0`・`pending=1`）、最後の画面の後の 11 回の繰り返しは警告音で、その間に来る止まりでも開かず（`H1-1s`）、離した時に 1 回だけ開く（`H1-up`。送りの最初に開くので戻るに 1 回）。keys.json の repeat で 1 秒に 2 回にすると（`H2-timing`）、繰り返しの間に止まりが来ても開かず（`H2-0.4`・`H2-1.1`）、離した時に 1 回（`H2-up`）。⇧S を押したまま t（chat.talk）を押し続けて ⇧S を離すと、すぐ開く（`H3-up`）。⇧W を最後の画面から繰り返しまで押し続けると開かず（`H4-held`）、離した時にすぐ開く（`H4-up`）。ボタン（I2j。`opens=`・`back=` はマウスの押しで H4 の送りを終えた後からの数、`last2=` はタブの列の最後の 2 つ）: keys.json で mouse6 にも file.next を付けて 1 秒空けて 2 回押すと、1 つの送りのまま同じタブに開き、戻るは 1 回（`M1`・`M2`）。送りの途中で一覧が動いてまだ開いていない時に fps のボタン 5（history.back）を押すと、送りは開かずに終わり（`opens=` が増えない）、その後に戻るが働く（`K-back`）。I2k: mouse7 にも file.prev を付け、K で戻ったページから ⇧W で新しい送りを始めて（`M3`。止まりで開き、戻るに 1 回）、その途中で mouse7 を押すと、送りは続き、同じタブに開き、戻るは 1 回のまま（`M4`。`opens=`・`back=` は `M3` の前からの数）。I3b（左の一覧の ↑↓、`L` の場面。`opens=`・`back=` は `L-start` からの数、`chains=` は画面の行の止まりでチェーンを替えた数）: classic で、↓ ↓ `j` を 0.08 秒おきに叩くと一覧が 3 行進み、0.149 秒では開かず、0.15 秒で 1 回だけ新しいタブ（使い回しのタブ）に開き、戻るは 1 回（`L1-*`）。↓ を押し続けると、止まりが来ても開かず（`L2-held-stop`・`L2-held`）、離すとすぐ同じタブに開く（`L2-up`）。フォルダの行に止まると何も開かず、タブは前のファイルのまま（`L5-folder`）、`k` で戻ると同じタブ（`L5-back`）。追跡していないファイルの行は、知らせを送りのタブに開く（`L-untracked`）。止まる前の Return は送りのタブに開いて普通のタブにし（`L7-return` の `reuse=-`）、次の ↓ は新しいタブ（`L7-new`）。送りの途中のクリックは、止まる前の行を開かず、クリックした行をすぐ開いて送りを終え（`L6-click`。クリックは選択の変化と行の動作で 2 回開くが、戻るには 1 つ。I4h）、次の ↑ は新しいタブ（`L6-next`）。画面の一覧（classic の `s`）では、画面の行の止まりでチェーンだけを替え（`L4-first`・`L4-stop`。`opens=` は増えない）、通り過ぎた画面では替えず（`L4-taps`）、押している間の止まりでは替えず（`L4-held`）、離すと替える（`L4-up`）。fps で、`s` ↓ `j` の送り（`L1f`）、keys.json で mouse6 にも cursor.down を付けたボタンの押しでは送りが続いて同じタブ（`LM-pressed`・`LM`）、↓ の後の ⇧S は同じ送りで同じタブ（`L3`）、止まる前の `e` で普通のタブになり、次の `s` は新しいタブ（`L7f-e`・`L7f-new`）。別のプロジェクトのタブが前の時の `s` は送りにせず、その場で開き（`L-foreign` の `pending=0`・`reuse=-`。前のページは別のプロジェクトの戻るに積むので、`back=` は増えない）、次の `s` は送り（`L-foreign-next`）。変更の一覧を送りの途中で作り直すと、次の `s` は止まった行を探し直して続き（`L-C-next`）、パスの無い行（グループ）からは探さず、送りを開かずに終えて、一覧の最初の行から新しい送りになる（`L-C-norel-next` の `reuse=-`・`sel=header:-`、止まりでも何も開かない `L-C-norel-stop`）。I3c（`opens=`・`back=` は場面のまとまりごとに数え直す）: ⇧S・⇧W も同じ。変更の一覧で、送りが EmailNormalizer.ts を開いた後に `w` で 5 行目の見出しまで上って止まり、一覧を作り直してから ⇧S を押すと、送りを開かずに終え（`L-CS` の `reuse=-`）、一覧の選択（作り直しの後は無し）から最初のファイルへ新しい送りで進み、止まりで新しいタブに開く（`L-CS-stop`）。⇧W は最後のファイル（`L-CW`・`L-CW-stop`）。画面の一覧（fps の `x`）で、↓ の後に止まる前に ⇧S を押すと、止まりは最後に一覧を動かした ⇧S のもので、画面の spec を開く（`LS` の `opens=1`・`chains=0`。仕様の 5.2）。新しい送りで ↓ が画面の行に止まると、チェーンだけを替えて開いた数にも戻るにも数えず（`LT-chain` の `opens=0 back=+0 chains=1`）、続く ⇧S の画面が、その送りの最初に開いた物になる（`LT-open` の `opens=1 back=+1`、新しいタブ。仕様の 5.3）。I3e: チェーンだけの止まりの後も同じ送りが続く（`LU`: ⇧S の A は新しいタブで戻るは +1、↓ の B はチェーンだけ、⇧S の C は同じタブに入り、戻るは +1 のまま、タブの数も同じ）。`VFILES-agents` の出力に `tools/fixtures/verify-app-expected/V2-39-agents.txt` の行が順に出る: 変更の一覧で、上の a39 の区画と下の main の区画に、種類もパスも同じ vitest.config.mjs の行がある（`LA-rows`）。main の行に止まって開いた後に一覧を作り直すと、次の `s` は main の区画の次の行（`.gitignore`）へ進み（`LA-next` の `of=main`）、止まる前に作り直した時も、止まりで選び直す行は main の行（`LA-up-stop` の `of=main`）。I3f: main の .gitignore を選んでおいて、main の vitest.config.mjs の行をクリックすると（窓への押しと、一覧の選択の変化（onSelect）と行の動作（onActivate））、どちらの後も選択は main の行のまま（`LA-click-sel`・`LA-click` の `of=main`。開くのは同じタブの steps のページ）、↓ は main の区画の `.gitignore` へ進み（`LA-click-down`）、クリックで前の送りが終わっているので、止まりで新しいタブに開く（`LA-click-stop` の `tabs=2`）。I3g（`seen=` は選んでいる行が一覧の見える所にあるか）: 一覧の最後は vitest.config.mjs の git の行（`LA-rows`）。その行を選ぶと git の差分がそのファイルの差分のタブに入り、一覧はその行のまま（`LK-git`）。ファイルのタブを開いても一覧はそのまま（`LK-file`）。窓を低くして（シナリオが窓の最小の高さを外す）一覧を一番上へ送ると git の行は見えず（`LK-top` の `seen=0`）、⇧D の送りで git の差分のタブへ回ると、行はそのままで真ん中に寄り、見える（`LK-back` の `seen=1`）。同じタブに AI の差分を出すと（右の欄の AI の編集の行の `openDiff`）、git の行はもう今のページを出していないので、一覧はそのファイルの最初の AI の変更の行（a39 の行）へ（`LK-ai` の `of=a39`）。I3h: git の行を選び直すと git の差分がそのタブに入り（`LR-git`）、そのタブを閉じると最後に見たファイルのタブが出て一覧はそのまま（`LR-close`）。main の .gitignore を選んでおいて（`LR-sel`）、閉じた git の差分を ⌘⇧T の `reopenTab` で開き直すと、一覧は今のページを出している最初の行（git の行）へ動き、同じパスの最初の行（a39 の行）ではない（`LR-reopen`）。`VERIFY timeout` と `VFILES skipped` の行が無い |
| V2-40 | プロジェクトごとに覚える・アプリとプロジェクトを替える（03 の 15.4、I4） | `all` に、2 つ目のアプリ（`second/`: `jui.config.json`・spec 1 つ・`notes.txt`）を足したコミットと、その前のコミットの worktree（`wt-places`。アプリは 1 つ）を作る。ルートは 3 つ（リポジトリ・worktree・`second/` のフォルダ。3 つ目はアプリのフォルダのプロジェクト）。`--keys` で fps、`--state-dir` は試験だけのフォルダ（`build/verify-out/state-places`）。`VPLACES` を 5 回起こす: a（places.json 無し）、b（同じフォルダのまま、worktree の最後のファイルを消して。I4b の手順も b に入る）、read（手で書いた places.json: リポジトリの外を指すパス・アプリの覚えにレビュー（リポジトリの 2 つ目のアプリの覚え。この起動ではそのアプリに替えないので、捨てなければそのまま書き戻される）・object でないプロジェクト）、corrupt（JSON でない）、newer（`version` 2）。corrupt・newer は read と同じ流れで、切り替えの前にファイルを 1 つ開く（`V_PLACES_PHASE=locked`。覚えることがあっても書かないのを見る）。settle の時計は差し替え、シナリオが 0.3 秒を進める | 各回の `PLACES` の行が全部、順に `V2-40-a.txt`・`V2-40-b.txt`・`V2-40-read.txt`・`V2-40-locked.txt`（corrupt・newer。`<read>` は `unreadable`・`newer`）と同じ。a で見ること: プロジェクトを替えて戻ると最後のページと行（`a8-repo`）、戻る・進むの積みがプロジェクトごと（worktree の `[` は何もしない、リポジトリへ戻ると `]` `[` が離れた時の積みのまま）、⇧⌘D を押すと見出しだけがすぐ替わる（`a3-pending`）、続けて 2 回押すと 0.29 秒では読み込まず 0.3 秒で最後の 1 つだけ入る（通り過ぎた worktree の `PLACES enter` が無い）、アプリが 1 つの時の警告音、アプリのフォルダのプロジェクトではそのアプリが今のアプリ、⇧⌘S・⇧⌘W がフォルダ名の順で端で回る、覚えが無い時は最初の画面、続けて 3 回押すと最後のアプリの最後のページだけ（`PLACES app` が 1 行）、画面の一覧ではアプリの行が開いて選ばれる。b: 起動するとリポジトリの最後のファイルと行、消えたファイルで警告音と「はじめに」。I4b の b: 続けて 2 回押すと通り過ぎた worktree は読み込まない（`b1-second`）。worktree の読み込みの途中で読み込み済みのプロジェクトへ替えると、後から終わった worktree の読み込みは何もしない（`b2-overtaken` の `enters=3`。`PLACES enter` が増えない）。最初の書き込みは、一時ファイルの名前に置いたリンク（試験の state フォルダの `decoy.txt` へ）をたどらずに消す（`b4-link` の `decoy=kept places=file tmp=gone`）。追跡していないファイル（`local-note.txt`）の行のページは覚えない（離れて戻ると、その前のファイルが開く `b7-repo`）。押してから 0.3 秒の前に別のファイルを開くと、見出しが戻り、切り替わらない（`b8-opened`・`b8-due`）。一覧の窓で今のプロジェクトを選び直しても、カーソルは動かない（`b9-again` の行 9）。read: 形の違う項目だけを捨てる。リポジトリの最後のページが追跡していないファイルなら、開かずに警告音と「はじめに」（I4b）。corrupt・newer: 読まないが、その起動の間はプロジェクトを替えて戻ると開いたファイルが開く。その後に、⇧⌘D の 0.2 秒後に ⇧S を押し、0.1 秒後に切り替わる（03 の 15.3、I2i）: 押した時には送りがあり（`s1-press`・`s2-press` の `run=1`・`pending=1`）、切り替わると送りは終わる。リポジトリで押し続けた ⇧S の止まりと離しが worktree で来ても、何も開かず（`s1` ははじめにのまま）、軽く叩いた worktree の ⇧S の止まりがリポジトリで来ても、ファイルのページのまま（`s2`）。どちらも切り替えた先の戻るは増えない（`back+=0`）。I2j: worktree へ替えてから戻る切り替えで、⇧⌘A の 0.2 秒後に worktree で ⇧S を押し続け、切り替えの後も 1 秒押してから離すと、切り替えでその押しを忘れるので、リポジトリで送りは始まらず（`s3` のページはそのまま、`run=0`）、何も開かず、戻るも増えず、音も出ない（`s3 keys` の `opens+=0`・`beeps+=0`・`refused+=0`）。I11b の 2 回目（03 の 15.5）: リポジトリの構成図（`VERIFY.spec`）を開き、メモリの上の表で `"file.next": ["mouse6"], "board.freeLook": ["mouse6"]`（構成図の上では組）、⇧⌘D の 0.2 秒後にボタン 6 を押す（組の待ちが 1 つ。`s4-press pairs=1`）、0.1 秒後に切り替わると、その押しを丸ごと忘れる（`s4-switched pairs=0`。ボタンの押しは離すまで受け口が持つ `button=1`）、worktree で 0.25 秒より前に離す → `TAP` は無く（`s4-release button=0`、`run=0`・`pending=0`）、送りの時計を進めても何も開かず、戻るも増えず、音も出ない（`s4 keys` の `opens+=0`・`beeps+=0`）。I3b（`s4` の後に、リポジトリへ戻り（構成図が開く。`PLACES enter project=repo/ page=board`）、そのファイルの 3 行目（そのタブ）とツリーの一覧にしてから。`s3` の終わりと同じ所で、タブは `s4` で開いた spec と構成図の分で 3 つ）: 同じ切り替えで、worktree の一覧（フォーカスあり）で `s`（cursor.down）を押し続けると一覧の送りになり（`s5-press` の `run=1`）、切り替えでその押しを忘れるので、リポジトリの一覧は動かず（`s5 keys` の `moved=0`）、何も開かず（`opens+=0`。`s5` のページのカーソルも 3 行目のまま）、戻るも増えない。I3c: 同じことを、worktree のコードのページにフォーカスを置いて行うと（`s` はカーソルの移動で、送りにならない。`s6-press` の `run=0`）、切り替えはフォーカスに関わらず ↑↓ の押しを忘れるので、リポジトリでページのカーソルは動かず（`s6` のページの 3 行目）、一覧も動かず（`s6 keys` の `moved=0`）、何も開かない。a・b・read の後の places.json が `V2-40-places-a.json`・`V2-40-places-b.json`・`V2-40-places-read.json`（プロジェクトの id `<repo>`・`<wt>`・`<second>` を 3 つのルートに置き換える）と同じで、権限 0600。corrupt・newer の後の places.json は 1 バイトも変わらない |

| V2-41 | セッションの番号の viz の要らない所（03 の 15.6、I5） | `all` のリポジトリを 1 つのルートに、`--no-viz`、`--keys` で fps、`--state-dir` は試験だけのフォルダ（`build/verify-out/state-slots`。始める前に作り直す）。セッションはチャットの snapshot と、viz の最後に読めた一覧（`viz.ok` は false のまま）に手で入れる（会員登録の修正・別の作業・工場のセッション。viz は読まない。一覧の方は I5d で、割り当てがプロジェクトと名前をそこから取るため）。番号の時計はシナリオのもの。`VSLOTS` を 5 回起こす: a（slots.json 無し）、b（同じフォルダのまま）、read（手で書いた slots.json: 1 番は良い項目、2 番は UUID でない、3 番は 1 番と同じセッション、4 番は object でない、11 番は無い番号）、corrupt（JSON でない）、newer（`version` 2）。corrupt・newer は ⌥4 で割り当てる（`V_SLOTS_PHASE=locked`） | 各回の `SLOTS` の行が全部、順に `V2-41-a.txt`・`V2-41-b.txt`・`V2-41-read.txt`・`V2-41-locked.txt`（`<read>` は `unreadable`・`newer`）と同じ。a で見ること: 送り先の無い ⌥1 の断りと文、空いた番号へは「n 番に <名前> を割り当てました。」（I5b）、替えた・移した（10 番は文では「10 番」）の文、同じ番号へもう一度は何もしない、工場のセッションの断り、空の番号を押した時の文、2 度目の押し（0.2 秒で入力欄、0.5 秒で選び直し、0.4 秒ちょうどで入力欄、間に別の番号を押せば選び直し。時計は I2 の受け口の時計 `inputClock` をシナリオが差し替える）、押し続けた番号の OS の繰り返しは何もしない（I2 の受け口が落とす。行が出ない。受け口の自分の繰り返し（fps）は本物のキーの押し状態 `KeyInput.keyState` を見るので、この起動では通らない。番号を繰り返す操作にしても V2-41 は赤にならない。繰り返しの決まりは V2-38 が偽の押し状態で見る）、q のための直前の番号。1・空の 5・1 を 0.4 秒の間に押すと、空の番号も「別の番号」に数えるので 2 度目の 1 は選び直し（I5c）。`--no-viz` なので、番号を押すたびに viz につながらない時の行（`SLOTS offline …`。灰色の行「<名前> — viz とつながっていない」）と帯の「viz につながりません。」が出る（I5b）。b: 読み戻した 1 番と 10 番、`0` で 10 番。a の後の slots.json が `V2-41-slots-a.json`（`<repo>` をルートに置き換え。`at` は UTC の形だけを見て外す）と同じで、権限 0600。corrupt・newer の後の slots.json は 1 バイトも変わらない |
| V2-42 | ⌥ を押している間だけ右の欄に出す（`board.freeLook`、11 の 5n。I11） | `all`、`VFREE` を `--appearance dark`・`light` で 1 回ずつ（`VFREE-dark`・`VFREE-light`）。起動の前に V2-36 と同じ `build/verify-out/keys-vmap.json`（`{"format": "jui-codeview-keys", "version": 1, "preset": "fps"}`）を書き、`--keys` で渡す（`board.freeLook` は ⌥ だけ）。⌥ と R・J・f の押し離しと、マウスのボタン 4・6・7 の押し離し（ボタン 6 は手順 21・22・22b・22c・23。I11b の 2 回目、I11e）は `KeyFake` で作って窓の `sendEvent` に直に渡し、受け口の時計はシナリオの時計（`inputClock` を差し替え）、タイマーの回は時計の時刻に `inputTick` を呼ぶ。ポインタは構成図の点の `mouseMoved` を canvas に直に渡し、ボタンを押している間の動きは `otherMouseDragged` の事象を作って窓の `sendEvent` に渡す（I11c）。メニューが開いたことは `NSMenu.didBeginTrackingNotification` をアプリの中で出す。一覧は `?` の一覧（`openHelp`・`closeOverlay`。手順 18 と 23）。⇧W ⇧S の送りの時計は、手順 21〜22c の間だけ手で進める（`stepClock.manual`。止まりは `advance(0.15)` で来る）。first responder は窓の `makeFirstResponder` で移す。f・ボタン・chat.talk・ボタン 6（I11b の 2 回目）の表はメモリの上だけで替える。クリックと右クリックは `vClick`・`vRightClick`。A = `VERIFY.method`（選択）、B = `passThrough`、C = `helper`、D = `api`（右クリック）、E = `noTests` | 両方の出力の `VFREE ` の行が `V2-42.txt`（手で書いたもの）と完全に一致し、静止画 `VFREE-peek`（手順 1。`STATE VFREE-peek` の行とファイル）がある（`check_v2_42`）。行は `VFREE <手順> panel=<右の欄の部品の id か -> peek=<ポインタの下の部品の id か -> sel=<選択の id か -> head=<右の欄の見出し> band=<帯の知らせか ->` と、受け口が決めたこと（`HOLD …`・`TAP …`）、⌥ だけの待ちの数（`waits=`）。手順（I11c: 押した時の点が要るので、1・7・9 は押す前にポインタを何もない所へ動かしておく。始める動きの後には、それを行った文脈 `done in page.code.board`（窓の `lastCtxs`）の行）: 1 A を選び、⌥、0.1 秒で B の上へ動かす → `HOLD down`、peek=B、sel=A、見出し「ポインタの下の部品」、帯「⌥ を離すと戻る」。2 C の上へ → peek=C。何もない所へ → peek=C のまま。3 離す → peek=-、右の欄は A、送り位置も押す前（`moved=1 back=1`）。3b 何もない所で 0.2 秒 → 始まるが peek=-、右の欄は押す前。4 D を右クリック、E の上で ⌥ を 0.2 秒 → peek=E、離す → panel=D（見出し「右クリックした部品」）。5 ⌥、0.1 秒で R → `HOLD cancel board.freeLook reason=otherKey` と `TAP column.both`、待ちは 1 → 0、0.5 秒の回でも始まらない。もう一度 ⌥R で戻す。5b ⌥、0.1 秒で J（付いていない。I5 から ⌥3 は fps の session.assign3 なので J にした） → 待ちは 1 → 0、始まらない。6 B を出して resign → `HOLD up`、右の欄は押す前。7 B を出して C をクリック → 終わり、sel=C・panel=C。⌥ のまま B の上へ戻っても出ない。8 ファイルのページで ⌥ を 0.3 秒 → 待ちが無く（`waits=0`）、受け口の行が無い。9 構成図に戻り、A を選んで関連する部品のみ表示 → A の上で peek=A、B の上で peek=B、隠れた部品の元の場所で peek=B のまま。10 B を出してほかのタブへ → 終わる。構成図に戻って ⌥ のまま動かしても出ない。I11b: 11 A の右の欄を 60 送り、⌥ で A の関連のみ表示が隠す部品（画面の部品 `screen`）の上 → ⌥ のまま関連のみのボタンを押す → peek=-、離す → panel=A、送り位置も戻る（`11-scroll moved=1 back=1`）。12 構成図で B の上、A の部品の詳細で構成図では何もない所へ動かし、`[` で戻って動かさずに ⌥ を 0.2 秒 → peek=-。B の上へ動かしてメニューが開いた通知 → ⌥ を 0.2 秒 → peek=-。B の上へ動かしてファイルのページへ行き `[` で戻る → ⌥ を 0.2 秒 → peek=-。13 メモリの上の表で `"board.freeLook": ["f"]`（組）、B の上で f を 0.25 秒 → `LONG board.freeLook`、peek=B、帯「f を離すと戻る」、離す → `HOLD up`。14 `["mouse4"]`、C の上でボタン 4 → `HOLD down`、peek=C、押したまま B へ（`otherMouseDragged`） → peek=B、押したまま右の欄の上へ（canvas の見えている範囲の外。I11d） → peek=B・帯のまま、点も書かない（`14-off pointer=kept`）、離す → 戻る。15 ⌥、押した時の点から 2 pt → 始まらない、⌥R → 取り消しと `TAP column.both`（もう一度 ⌥R で戻す）。B の上で ⌥、5 pt → `HOLD down`、peek=B。16 classic に chat.talk を `opt` で本物にした表、⌥ のまま B の上へ → 待ちのまま（`waits=1`）、0.2 秒で `HOLD down chat.talk`、右の欄は替わらない。17 ⌥、0.2 秒の前に左の一覧を first responder にする（`focus` は書かない。`responder=nav focus=code`） → `HOLD down` は出るが始まらない（band=-）。17b（I11c）`focus` を一覧にしたまま図を first responder にし（`responder=canvas focus=nav`）、⌥ を 0.2 秒 → 始まる、離す → 戻る。18 B を出して `?` の一覧を出し、C の上へ → peek=B のまま、閉じて離す → 戻る。I11c: 19 `["mouse4", "mouse7"]`、A の右の欄を 60 送り、B の上でボタン 4 → 始まる（peek=B）、ボタン 7 → `HOLD down` は出るが何もしない（peek=B のまま）、両方を押したまま C の上へ（窓の `sendEvent`。I11d） → peek=C、7 を離す → `HOLD up`、終わって戻る、4 を離す → `HOLD up` だけ。送り位置は戻る（`19-scroll moved=1 back=1`）。19b（I11d）`["opt", "mouse4"]`、B の上でボタン 4 → 始まる（帯「⌥ を離すと戻る」）、⌥、0.1 秒で R → `HOLD cancel board.freeLook reason=otherKey` と `TAP column.both`、peek=B のまま、もう一度 ⌥R で列を戻し、4 を離す → 終わる。20 ファイルのページから `[` で戻り、動かさずに ⌥、B の上へ → 待ちのまま（最初の動きは基準。`waits=1`）、2 pt → 待ちのまま、最初の点から 5 pt → `HOLD down`、peek=B、離す → 戻る。I11b の 2 回目（I2 と出会う所。03 の 15.5）: ⇧W・⇧S の送りの時計は手で進める（`StepClock` の manual。進めなければ何も開かない）。行 `VFREE <手順> opens+=<この場面での送りの開いた数> beeps+=<送りの警告音> run=<送りがあるか> page=<board|other> row=<一覧の行>`（構成図では一覧は画面の一覧なので、行は画面の名前）。21 `"file.next": ["mouse6"]`（押した時の操作）、何もない所でボタン 6 を押す → `TAP file.next`（送りがあり、開かない）、⌥ → 待ち（`waits=1`）、ボタンを押したまま B の上へドラッグ（窓の `sendEvent`） → `HOLD down`、peek=B、C の上へ → peek=C、⌥ を離す → 戻る、6 を離す → 開かない。送りはシナリオが終える。22 `"file.next": ["mouse6"], "board.freeLook": ["mouse6"]`（構成図の上では組）、一覧を構成図の行に置き、B の上でボタン 6 を叩く → 離しで `TAP file.next`、すぐもう一度押し続ける → 0.15 秒の止まり → 開かない（`opens+=0`）、0.25 秒 → `LONG board.freeLook`、peek=B、帯「マウスのボタン 6 を離すと戻る」、もう一度の止まりでも開かない、離す → `HOLD up` と、送りが止まった行がすぐ開く（`opens+=1`、page=other）、`[` で構成図へ。22b 同じ組、ボタン 6 を押し（待ち）、⌥J（付いていない。I5 から ⌥3 は fps の session.assign3 なので J にした）で組の待ちが短い押しとして終わる（送りが進む。⌥3 は窓から canvas へ渡り、canvas の結果が `lastOuts` を書き換えるので `TAP` の行は出ない。5b と同じ） → まだ押しているので止まりでも開かない、離す → すぐ開く、`[` で構成図へ。22c（I11e）同じ組、一覧を画面 home に置き、叩く（login）→ もう一度押し、止まりが来ても開かない → 0.25 秒より前に離す（短い押し: `TAP` で 1 つ進み profile、離しでは開かない）→ 0.15 秒の後の止まりで開く、`[` で構成図へ。23（I11e）ボタン 6 に file.next、? のヘルプを出したまま押す（受け口は何もせずに取り、離しまで覚える `button=1`）→ ヘルプを閉じ、⌥ を押し続けて B・C へドラッグ（右の欄が付いてくる）→ ⌥ を離すと戻る → ボタンを離す（`button=0`）。切り替えをまたいだ組の押し（⇧⌘D の後に押し、切り替わった後に離しても送りが始まらない）は V2-40 の `s4` で見る |
| V2-43 | Tab を押し続ける間のセッションの一覧の viz の要らない所（03 の 15.8、I6） | `all` のリポジトリを 1 つのルートに、`--no-viz`、`--keys` で fps（`build/verify-out/sboard-keys.json`）、`--state-dir` は試験だけのフォルダ（`build/verify-out/state-sboard`。起動のたびに作り直し、手で書いた slots.json に 1 番・3 番・10 番を置く）。`VSBOARD` を `--appearance dark`・`light` で 1 回ずつ（`VSBOARD-dark`・`VSBOARD-light`）。Tab・s・Esc・3 の押し離しは `KeyFake` で作って窓の `sendEvent` に直に渡し、受け口の時計はシナリオの時計（`inputClock` を差し替え）、0.25 秒のタイマーの回は時計の時刻に `inputTick` を呼ぶ。システムには何も送らない。窓は 1200×760 で始め、6 の前に 900×600 にする | 両方の出力の `VSBOARD ` と `BOARD ` の行が `V2-43.txt`（手で書いたもの）と完全に一致し、静止画 `VSBOARD-open`（`STATE VSBOARD-open` の行とファイル）がある（`check_v2_43`）。見ること: 一度も読めていない時の形（番号のある 3 行だけ、10 番は `0`、状態は「—」、プロジェクトとファイルは空、一番上の行は無い）、Tab を 0.25 秒で `LONG session.board` と一覧、s で次の行、離しで閉じて左の一覧にフォーカス（`why=release focus=nav`）、右の欄から開いて Esc で閉じると右の欄に戻り（`why=close focus=rail`）、その後の離しは `release none`、短い Tab は離した時に `TAP focus.next`（コードの欄へ）、幅は窓 1200 で 900・窓 900 で 820、3 で選んで閉じる（`why=number`。viz につながらない道でも true なので、すぐ閉じる。今の番号が 3） |
| V2-44 | 隅の通知の列の viz の要らない所（03 の 15.9、I10） | `all`、`--no-viz`、`VFEED` を `--appearance dark`・`light` で 1 回ずつ（`VFEED-dark`・`VFEED-light`）。`--state-dir` は ui のいつものフォルダ（起動の前に prefs.json を消す）。出来事はシナリオだけの入れ口 `feedInject` で直に入れる（`--no-viz` では `slotsVizRead` が何もしない）。列の時計はシナリオのもの（`feed.clock`）。ドラッグは `feedDragBegan`・`feedDragged`・`feedDragEnded` を root の点で呼ぶ（隅から 40・30 pt 内側で離す）。ポインタは `feedHover`。列の位置は、4 つの隅の枠（`feedFrame`）のどれと同じかで読む（`at=`）。静止画は 4 行の時に 1 枚（`VFEED-rows`）。走った後の prefs.json を `build/verify-out/prefs-VFEED-<dark|light>.json` に写す | 両方の回の `VFEED` の行が全部、順に `V2-44.txt`（手で書いた）と同じ: 既定は右上、各隅へのドラッグと寄せ、右の列を隠すと左の上（覚える隅は右上のまま）・戻すと右上、左下を選んで左を隠すと右下、両方を隠すとステータスバーに一番新しい 1 行（`■ 3 · 画面の作業 届かなかった`）、チャットの欄を開くと下の隅は欄の上、列の上のクリックは列に当たり場所を足すは無し、Esc では閉じない、× で閉じて見出しに「通知」（閉じている間はためず点滅だけ）、「通知」と feed.toggle で出し直すと空、6 秒は濃いまま・6.5 秒で 0.50・ホバーの 5 秒は止まり・離すと残りから（0.25 → 消える）、4 行に 5 つ目で一番古いものが外れる。静止画 `build/verify-out/shots/VFEED-<dark|light>/VFEED-rows.png` がある。prefs.json の `feedCorner` は `top-left`、`feedHidden` は true |
| V2-45 | 押している間話す の表・ヘルプ・README（03 の 15.10、I7） | `run-verify.py ui T18`（新しい起動は無い。T18 の期待のファイルを手で直した分）と `ui V2-38`・`ui V2-39` | K-table・K-fps-table に chat.talk の本物の行と KEYLABEL、K-hold に problems の chat.talk の行と `KEYHOLD press page.chat.input mouse4 plain -> tap=- hold=chat.talk`、classic と fps の K-text・K-probe・K-texts-* に KEYTEXT の `status.talkToInput`・`help.talkWhileMoving`、fps のヘルプに chat.talk の行と注（後の行を 2 つ繰り下げ）。V2-38 の last の行は「→ chat.talk」。K-mouse は I6 の取り込みの時に予約の例（chat.talk の `mouse8`）を外し、chat.talk の `KEYTABLE` の行（`keys='t T mouse4' hold`。board.freeLook の `mouse4` とは scope をまたぐので知らせず、両方が持つ。D12）を足した。仕様 9 の「conflict-default の行が新しく出る」は、3.5.6 の 3 の決まりで出ないREADME の fps の表の chat.talk の行と注、classic の注、許可と設定の段落を T18 の README の確かめが読む |
| V2-46 | キーの一覧（?）の説明の欄（later-c C3。完了の条件は V6-40） | `all`、`VHELP` を fps（`--keys` の preset fps）で 1440×900 と 1920×972、classic（`VHELP_CLASSIC=1`、preset classic）で 1440×900、vim・emacs・wordstar（それぞれの preset。03 の 15.11・15.12）で 1440×900 と 1920×972 と、構成図で Space・Ctrl-C・Ctrl-O を押して待っている帯と、1100×620 の窓の一覧。どれも `--appearance dark` | 各 `VHELP` の行で、行の数と本文の幅が手で書いた値（fps 43・classic 31・vim 46 は幅 788、emacs 49・wordstar 48 は幅 1048）。全部の行が、タブ位置 1 つと字下げが同じ欄の段落で、本文がキーに付けた字体で測ったキーの幅は欄より前で終わり、欄は本文の幅の半分より前。`VHELP waiting`: vim は行に収まり帯は無し、emacs と wordstar は行に収まらず、0.4 秒より前には出ていない帯に全部が切れずに並び（構成図でも、レビューのページのキーでも 2 段）、帯はステータスバーのすぐ上で、Esc で消える。`VHELP low`: 低い窓で一覧が窓に収まり、終わりまで送れて頭へ戻る（下の行に「で送る」）。`VHELP resized`: 出したまま窓の大きさを変えても、その大きさで開いた時と同じ高さ・送れる量・下の行。静止画 `build/verify-out/shots/VHELP/VHELP-1440x900.png`・`VHELP-1920x972.png`・`shots/VHELP-classic/VHELP-classic-1440x900.png` |

V2-26 は `run-verify.py ui` の試験の 1 つで、`VERIFY UI OK <n>` の `<n>` は、この試験の分だけ 1 つ増える。期待のファイルは無い。`run-verify.py` は `check_board_layout.py` をプロセスとして起こさない。`run-verify.py` は、起動のときに、自分のソースがプロセスを起こす所がちょうど今の 3 か所（`fx_git`・`fixture()`・`drive()`）であることを確かめていて、4 か所目があると `VERIFY CANNOT ATTEMPT` で止まるからである。代わりに、`tools/board-layout/check_board_layout.py` を、ファイルの場所から `importlib` でモジュールとして読み込み、関数 `from_dump(path, expect)` を呼ぶ（`path` は、その実行の出力を書いたファイル `build/verify-out/ui-<実行の名前>.txt`。返るのは違いの一覧で、空なら合格。この関数はプロセスを起こさず、ファイルも書かない）。読み込む前に `sys.dont_write_bytecode = True` にする（しないと、読み込むときに、そのファイル自身のバイトコードが `tools/board-layout/__pycache__` に書かれる。11 の 5g.13）。`UI_RUNS` には、`VBOARD-home` と同じ形の 2 つを足す（シナリオ `VBOARD`、case は `fanout`・`sparse`、起動の前の書き換えは無し、`V_SHORT=1`）。

V2-36 も `run-verify.py ui` の試験の 1 つで、`<n>` は 1 つ増える。期待のファイル `V2-36.txt` は手で書いた（出力を写さない）。プロセスを起こさず、決まった時間を待たず、クリップボードを読まず、事象をシステムへ送らない（キーと × の押しはウィンドウとタブの列へ直に渡す）。keys.json は `build/verify-out` の下（ツール自身の置き場所）に書き、fixture は変えない。赤（1 つずつ外して流し、最初の行）: 戻る時の位置を戻さない（`back1`）、選び直した部品を真ん中に置かない（`back2`）、別のタブの道で真ん中に置かない（`other`）、全体図の間に prefs を書く（`map1`）、別のタブで状態を終えない（`other`）、drop で忘れない（`dropped`）、忘れた時に帯を直さない（`closed`）。ヘルプの行をキーが無い時も足すと、T18 の classic の K-text が赤。

V2-36 で場面にしていないこと（試験の空き。11 の 5l.4）: 比べる選択を部品の id でなく項目の番号にした時（番号が変わるのはモデルを作り直した時だけで、E・「変更箇所のみ」の入・切は組み直すだけで番号を変えない。VMAP は全体図の間にモデルを作り直さないので、id でも番号でも同じ行になる）。別のタブで、そのタブに選択が無い時。プロジェクトの切り替え。全体図の間の E と「変更箇所のみ」の入・切。見出しの行（`headingPick`）。全体図の間の縮尺の変え方のうち ⌘+ 以外（ホイール・ピンチ・ボタン・⌘0・⌥⌘0）。`boardMapToggle` の始めの守り（`forgetMap` が先に忘れるので働かない）。

V2-30 も `run-verify.py ui` の試験の 1 つで、`<n>` は 1 つ増える。期待のファイルは `V2-30-look.txt`・`V2-30-clear.txt`・`V2-30-rest.txt`。プロセスを起こさず、決まった時間を待たず、クリップボードを読まない。選択を外す手順は、Esc（`board.deselect`。11 の 5h.7）と図の何もない所のクリックの両方で行う（11 の 5h.9 の表の手順 1・10・11。行の名前は、Esc が `V2-30-esc`・`V2-30-lt`・`V2-30-left`、クリックが `V2-30-clear-1`・`V2-30-clear-lt`・`V2-30-clear-left`）。

V2-31 も `run-verify.py ui` の試験の 1 つで、`<n>` は 1 つ増える。期待のファイルは `V2-31.txt`。プロセスを起こさず、決まった時間を待たず、クリップボードを読まない。
V2-32 も `run-verify.py ui` の試験の 1 つで、`<n>` は 1 つ増える。`VKEYS` の 1 回の起動の出力（T6・T13 と同じ起動）と、`VSTRIP-dark`・`VSTRIP-light` の起動の出力（V2-33 と同じ起動）を使うので、起動は増えない。`UI` には `"V2-32": ([("VKEYS", "V2-32"), ("VSTRIP-dark", "V2-32-held"), ("VSTRIP-light", "V2-32-held")], None)`。表の並びでは、`VSTRIP` を共有するので V2-33 の前に置く。プロセスを起こさず、決まった時間を待たず、イベントを post せず、クリップボードを読まない。

V2-32 で場面にしていないこと（試験の空き）: 変更のレビューの組み立ての途中でタブを閉じ、同じ変更をまた開いた時に、組み立てが 2 回走らないこと（11 の 5j.6 の `reviewRestale`）。`scheduleRelief`、本物のマウスのホイールボタン（`otherMouseDown`・`otherMouseUp`。ボタンの番号を `KeyMap.button` で読み、keys.json の `mouseN` の N（ホイールボタンは 3）にすることも、シナリオが `wheelDown`・`wheelUp` を番号で直に呼ぶので見分けられない）、`x`・⌘W で構成図を閉じた時に `screenView` が変わらないこと、本物のレビューの組み立てでタブが閉じる場面そのものも、試験を通らない（受け取りの時に手で見る）。

V2-33 は `run-verify.py ui` の試験の 1 つで、起動は 2 回（`VSTRIP-dark`・`VSTRIP-light`。V2-32 の止まったポインタの下の × と共有）。`VERIFY UI OK <n>` の `<n>` は 1 つ増える。`UI` には `"V2-33": ([("VSTRIP-dark", "V2-33"), ("VSTRIP-light", "V2-33")], None)`。静止画は `build/verify-out/shots/VSTRIP-dark/`・`build/verify-out/shots/VSTRIP-light/` に 5 枚ずつ出て、設計者が見る。待ちは静止画だけ。クリップボードを読まず、プロセスを起こさず、作った事象をシステムへ送らない。赤になることの確かめ（R1〜R27・R30a〜R30c・R31、K1〜K11・K29。番号は作った時のまま）は 11 の 6 節の表。

V2-38 は `run-verify.py ui` の試験の 1 つで、起動は 1 回（`VHOLD`）。`VERIFY UI OK <n>` の `<n>` は 1 つ増える。`UI` には `"V2-38": ([], check_v2_38)` と `UI_NEEDS` の `"V2-38": ["VHOLD"]`。プロセスを起こさず、決まった時間を待たず（時計はシナリオの数）、クリップボードを読まず、事象を送らない。窓の場面（`VHOLD-window`。I2b）は、事象を窓の `sendEvent` に渡し（送らない）、タイマーは時計の時刻で `inputTick` を呼び、窓を離れたことはこのプロセスの中で通知を出す（`NSWindow.didResignKeyNotification`・`NSApplication.didResignActiveNotification`・`NSWorkspace` の `willSleepNotification`・`NSMenu.didBeginTrackingNotification`）。I2c から、シナリオは本物のキーの状態を読まない（`Scenario.run()` の始めの `KeyFake.takeKeyState()` で、押されているキーはシナリオの事象が決める `KeyFake.down` になる。I2d から、場面ごとと窓の場面の始めに空にする。場面の行には、空にした後に残っているキーを ` down=<キーの番号>` で書くので、ふだんは何も足されない。空にする行を外すと、前の場面で離しの無いまま残ったキーが出る（away の後の shift の場面なら ` down=9`））。CodeView が前にあるかは `front` で決める（本物の窓とアプリを見ない）。場面の前に `VERIFY.spec` の構成図を開き、終わりに表・時計・受け口・最後の入力を元に戻す。各行の決めたことは、その事象のもの（送る前に `lastOuts` を空にする。窓が事象を渡さなかった時に、前の行の決めたことが出ないように）。canvas のタイマーの文脈（canvas が前にある間は canvas）は、canvas の場面の `REPEAT canvas.pageDown` で見る。待ちの文脈（I2c。canvas が繰り返している間もページ）は、同じ場面の ⌥ の `HOLD down board.freeLook` で見る。操作をした文脈は `VHOLD done in` の行で見る（I2d）。タブの列の上のホイールの押し込み（タブの列へ渡す）は、読んで確かめる（I2c の、列の外で押して列の上で離す場面は試す）。I3b から、窓の場面 3（away のメニューの所）と 4（repeat）は一覧で `s` を押すので、一覧の送りになる。そのため場面 3 の始めから場面 4 の終わりまで、止まりの時計（`StepClock`）を `manual` にし、事象とタイマーの回の前に場面の時刻まで 0.01 秒ずつ進め（本物のタイマーが場面の途中の決まらない時に開かないように）、場面 4 の終わりで止まりの後まで進めてから元に戻す。止まりは行を出さないので（送りは V2-39 で見る）、V2-38 の行は変わらない。

V2-39 も `run-verify.py ui` の試験の 1 つで、起動は 2 回（`VFILES` と、I3e からの `VFILES-agents`）、`<n>` は 1 つ増える。`UI` には `"V2-39": ([("VFILES", "V2-39"), ("VFILES-agents", "V2-39-agents")], None)`。シナリオは、変更の一覧ができるのを待った後、構成図の図ができるのを待つ 2 回（`B-loaded` と `B-reopen-sel` の前）のほかは手順を同期で行い、0.15 秒は `StepClock` を手で進める（待たない）。⇧S の押し続けの 2 つの場面（ツリーと画面の一覧）と、軽く叩く場面（ツリー。I2i）は、受け口の時計（`inputClock`）をシナリオの時刻に差し替え、受け口のタイマーの回を、その期限ごとにシナリオが呼ぶ（`inputTick`。V2-38 の窓の場面と同じ形）。最後の押し続けの場面（`H1`〜`H4`。I2i）は、止まりの時計と受け口の時計を一緒に 0.01 秒ずつ進める（止まりはその時刻に、受け口のタイマーの回は期限ごとに）。`H2` は keys.json の repeat を読む関数（`KeyTiming.read`）で繰り返しを 1 秒に 2 回にした表に、`H3` は chat.talk を本物にした表（予定のキー。V2-38・C25 と同じ）に替え、`H4` で元の表へ戻す。ボタンの場面（`M`・`K`。I2j）は、`front` で窓が前にあることにし（受け口がボタンを取る）、`M` は keys.json の bindings を読む関数（`KeyMap.apply`）で mouse6 にも file.next を、mouse7 にも file.prev を付けた表に替え（I2k で mouse7 を足した）、`K` で元の表へ戻し、`M3`・`M4` でもう一度替えて、最後に元の表へ戻す。ボタンは `KeyFake.button`（作った事象を窓に渡すだけ）。キーは `KeyFake.key`（押している間は `KeyFake.down` に入り、繰り返しの回の確かめは本物のキーを読まない）で、離した後は受け口の時計を元に戻す。キーは作ったイベントを窓に渡すだけで、マウスのボタン（ボタン 3 の押し）も同じ形でステータスバーの上に渡す。クリップボードを読まず、プロセスを起こさず、作った事象をシステムへ送らない。8 つの上限の場面は、送りの途中にキーを使わずにファイルを 7 つ開いて作る（キーを使うと送りが終わるため）。一覧の作り直しは、シナリオが `rebuildNav(keepExpansion: true)` を呼ぶ（git の状態の読み直しと同じ呼び方）。無くなったプロジェクトのタブは、シナリオが `closedTabs` に 1 つ足して作る（fixture のプロジェクトは 1 つなので。そのページの `projectId` を `gone` にする）。`back=` は `backBy` の今のプロジェクトの数（G を取り込んだ後に手で数え直し、どの行も G の前と同じ値）。はじめには、G の前は `rel` が「はじめに」で `currentPos` が位置を返していた（G の後は `noPath` で返さない）が、VFILES は何かを戻るに積む前に `W-close` ではじめにを閉じ、`rel` が空のタブが無い時の知らせに替えるので、どちらでも積まれない。タブが無い時の知らせは、G の前は `rel` が空、後は `noPath` で、どちらでも積まない。I3b の `L` の場面は、押し続けとボタンの場面の後に、受け口の時計をシナリオの時刻にして行う。キーは `KeyFake.key` を窓に渡し（軽く叩く時は押しと離し、押し続けは押したままの OS の繰り返しの印の事象）、止まりの時計は手で進める（軽く叩く間は 0.08 秒ずつ）。classic は `KeyMap.apply([:], .classic)` で表と受け口を替え、fps の場面の前に keys.json の表へ戻す。classic と fps の始めに、fps の ⌘W でタブを全部閉じ、web の `ApiClient.ts` を 1 つ開いて、一覧を ios の `ApiClient.swift` に置く。クリックは、窓に左のボタンの押しを渡し（シナリオの窓は出ていないので、窓はどのビューにも押しを渡さない。送りを終えるのは窓の `sendEvent`）、その後に一覧がクリックでする 2 つ（行を選ぶ `selectRowIndexes` の `onSelect`、行の動作の `onActivate`）をシナリオが同じ順に呼ぶ。別のプロジェクトのタブは、シナリオが今のプロジェクトのファイルから文書を作り、`projectId` を別の id にして出す（fixture のプロジェクトは 1 つなので）。`LM` の mouse6 は `KeyMap.apply` で cursor.down に足し、`front` で窓を前にする。classic の今の期待: 今のシナリオで、classic で一覧を ↑↓ で動かす場面は無い（I3b の前に試験の一式で、一覧にフォーカスがある時の cursor.up・cursor.down を数えると、fps の V2-38 の窓の場面 3・4（画面の一覧の `s`）だけ）。そのため classic の期待のファイルは、どれも変わらない。 I7 から、H3 は「⇧S を押している間の操作（`t` の chat.talk）の押しで続きが終わり、その場で開く」を見る場面（H3-held・H3-up とも `pending=0 opens=3`）。そのため H4 の送りは新しい続きになって戻るに 1 回足し（H4-up の `back=+2`）、M1 の `last2` の並びも替わった（H3 が home を別のタブで開くため。I12 の ⇧V と同じ決まり）。

V2-39 で場面にしていないこと（試験の空き）: アプリの境を越える画面の送り（fixture のアプリは 1 つ）、変更の一覧の AI の変更の行とレビューの行を飛ばすこと（fixture にトランスクリプトもレビューの行も無い。`VFILES-agents` のトランスクリプトは I3e の `LA` の場面だけで使う）、ほかのプロジェクトのタブを開き直すこと（fixture のプロジェクトは 1 つ。無くなったプロジェクトのタブは、一覧に足した物で見ている）、変更のファイル（`.change`）と部品の詳細・レビューのページを開き直すこと（構成図は、開き直すことと選んだ部品が戻ることを `B-reopen`・`B-reopen-sel` で見ている）、構成図・部品の詳細・変更のファイル・レビューが今開けない時に飛ばすこと（今開けない物で見ているのは、無くなったプロジェクトのタブだけ）、⌘W の `rememberClosed` の `code.docs` の確かめ（届く道が無い。タブの列に無い文書は、どれも `showTransient` の `messageDoc` で `noPath` なので、3976fb3 から `closedPos` が先に断る。確かめを外しても V2-39・T18 は緑のまま。守りとして残す）、ツリーと画面の一覧での送りの途中の作り直し（ツリーは `rebuildNav` がパスで選び直すので、試したのは選択が外れる変更の一覧だけ）、レビューの「見つかりません」のページ（タブではない文書は「はじめに」で見ている）、本物の押し続け（本物のキーと時計。classic の OS の繰り返しでの押し続けも、classic に ⇧W・⇧S の既定のキーが無いので場面が無い）と本物のマウス。押している間に開かないこと（I2i）のうち、ボタンに付けた ⇧W・⇧S の押し続け（fps の既定ではボタンに付いていない）、片方の送りのキーを押したままもう一方を離すこと（開かずに開く番を残す）、離しが届かないまま窓を離れた後の止まりで開くこと。⇧W の押し続けと離しは、I2i の前は場面が無く（離しの `filePrev` の確かめを外しても緑だった）、I2i で `H4` を足した。file.next（mouse6、`M1`・`M2`）と file.prev（mouse7、`M4`。I2k）を付けたボタンは、押してすぐ離す形だけを見ている（押し続けたボタンで開かないことは見ていない）。別のプロジェクトのタブの上の ⇧W・⇧S（断る）と ⇧A・⇧D・⇧⌘T（許す）は、キーを押す場面が無く、12 の C25 の `c25review` の一覧（`foreign-actions.txt`）で判定だけを見ている。別のプロジェクトのタブが前にある時の `e`・Return が、同じパスの今のプロジェクトのページを開くこと（`navRowShown`）は、C25 の `c25keys`（6i の、左の一覧の a1 の行で Enter）で見ている。I3b で場面にしていないこと: 本物のキーの押し続け、一覧の ←→・Space の後（ほかの操作として送りを終える。場面は無い）、ツリー・画面の一覧での送りの途中の作り直し、↑↓ の端（動かない時は何も変わらない）、追跡していないフォルダの行（fixture に無い）、変更のレビュー・たたみ・跳び先の行に止まること（何もしない）、cursor.up を付けたボタン（cursor.down だけ見ている）、⇧S の後の ↓（↓ の後の ⇧S だけ見ている）、別のプロジェクトのタブが前の間の ⇧S（断る。↓ の送りの途中でも）。classic では 5 つの操作に既定のキーが無いので、classic の起動の場面は無い（K-table の 5 行だけ）。`?` の一覧の行は fps の既定のキーでだけ見ている。classic で keys.json からキーを付けた時の行（次・前の画面の行の次）と、3 つのまとまりの一部だけにキーがある時の「—」は、どの起動にもその入力が無いので見ていない（試験の空き）。

V2-32（止まったポインタの下の ×）と V2-33 で場面にしていないこと（試験の空き）:
- 読んで確かめる:
  - `scrollWheel(with:)` が下へ渡さないこと（`super` を呼ばない）。修飾キーを読まないこと。
  - 押している間の動き（`mouseDragged`）と離した時（`mouseUp`）の、× がボタンにかかるかの確かめ（押した時のものと一緒にしか赤にならない。11 の 6 節の R22）。
  - `draw` が、ボタンにかかる × を描かないこと。
  - `reveal` が、全体の見えているタブを端数でも動かさないこと。列が選んでいるタブより狭い時に右端が勝つこと。
  - 5j.13 の押しを落とす決まりを立てるのは ‹ › だけで、押し・列から出る・ほかの操作で列が動くと消えること。ポインタの動きで消えるのは、点が変わった時だけ（`point()` が同じ点で呼ばれても消さない。押した所で離した時がそれに当たる）。
- 手で確かめる（受け取りの時、暗い・明るいの両方）:
  - 本物のホイールの 1 目盛りの量（40 pt）と向き。トラックパッドの 2 本指と勢い。端で止まり、跳ね返らないこと。
  - ⌘+ホイールが列を送り、構成図の縮尺が変わらないこと。
  - ‹ › にポインタを乗せた時の色。列から出ると戻ること。
  - › を続けて押して端に着いた後、ポインタを動かさずにもう一度押しても何も起きないこと。少し動かすと、ふつうに戻ること。ホイールで端に着いた時は、その場で選んでいるタブの × を押せば閉じること。
  - 本物のドラッグの後、ポインタを動かすまでホバーが出ないこと（11 の 5j.13）。
  - 画面の倍率が替わった時（倍率の違う画面へウィンドウを移した時）に、送りが新しい格子に収め直され、選んでいるタブの全体が見えたままで、ポインタの下に来た × が隠れること（11 の 5j.10。試験の機械の倍率は 2 だけで、試験の中では替えられない）。
  - レビューのタブを開いたまま列を手で送り、作業ツリーを書き換えて作り直しが走っても、列が戻らないこと。
  - 右の列を大きく広げて、タブの列を選んでいるタブより狭くした時、右端（×）が見えること。部品の詳細を右端に開いた後、題が本当の名前に替わっても、タブが列の外へ出ないこと。
  - ウィンドウの大きさを手で変えた時。送った状態で、ナビの列の上にタブが描かれないこと（画面でも）。

V2-37 は `run-verify.py ui` の試験の 1 つで、`VERIFY UI OK <n>` の `<n>` は 1 つ増える。起動は 3 回（`VATTN-dark`・`VATTN-light`・`VATTN-none`）。`UI` には `"V2-37": ([("VATTN-dark", "V2-37"), ("VATTN-light", "V2-37"), ("VATTN-none", "V2-37-none")], None)`。キーはシナリオのキーの道（`window.sendEvent`）で送り、システムへ事象を送らず、クリップボードを読まず、プロセスを起こさない。前回見た所はシナリオの中で `seenMap` を替えるだけで、seen.json を読み書きしない。静止画は `build/verify-out/shots/VATTN-dark/`・`VATTN-light/` に 5 枚ずつ（`VATTN-1-first`・`VATTN-2-round`・`VATTN-4-list`・`VATTN-5-list-round`・`VATTN-6-review`）。レビューのページの組み立ては `REVIEW built` を待つ（`vWait`。決まった時間は待たない）。ブランチは起動の前に fixture の写しで作り（`checkout -B` → 1 コミット → 元のブランチへ戻す）、開いているチェックアウトのファイルは変えない。

V2-37 で場面にしていないこと（試験の空き）:
- 畳みの中の赤の部品（`isRest` で、`vp.restGroup` が畳まれている）で、その畳みだけを開いて組み直してから選ぶこと、組み直しても位置が無ければ選ばずに警告音になること（11 の 5m.1 の 2）。今の決まりでは畳みの中の部品（分岐なし・未計測のメソッド）が赤にならないので、畳みの中に赤の部品ができない。外しても V2-37 は緑のまま（下の赤の 2）。
- レビュー待ちの変更のうち、未コミットの変更（いつも新しい行にしない）と、未プッシュのコミット。fixture に作るのはブランチの変更だけ。
- 帯の文が、タブの切り替え、構成図の上のマウス、次の帯の知らせで消えること（V2-37 で見るのは、レビューのページの選択の移動だけ）。
- 跳んだページを出したまま、その変更が動いて組み立て直す時（`openReview(id, record: false)`）に、`vOpenReviewPage` の守り（`attnHold`）で帯の文が残ること。V2-37 の古くなったタブは、跳ぶ時の組み立て直しで、帯の文はその後に置くので、この守りを通らない（下の赤の 8）。
- 一覧で、新しい行が無い時の警告音は、前回見た所を最後の編集より後にした場面だけで見る（「変更」に AI の編集の行が 1 つも無い場面は無い）。
- classic でキーを付けた時の一覧の行の位置（04 の行の次）。T18 の入力に、attention.next を付けたものが無い。

赤になることの確かめ（1 つずつ外して、最初の 1 行。コミットしない）:
1. 構成図で回るのをやめる（最後の次で警告音）: `VERIFY TEST V2-37 FAIL: VATTN-dark: VATTN board sel=vm:onSubmit n=1/2 wrap=1 beep=0 (in the output)`。
2. 畳みを開かない（`vRestFolded` の枝を通らない形）: 赤にならない（`VERIFY UI OK 1`）。上の試験の空きの 1 つ目。
3. 関連する部品のみ表示で隠れた部品を飛ばさない: `VERIFY TEST V2-37 FAIL: VATTN-dark: VATTN board sel=vm:onSubmit n=1/1 wrap=1 beep=0 (in the output)`。
4. 一覧で古い（薄い）行を飛ばさない: `VERIFY TEST V2-37 FAIL: VATTN-dark: VATTN list sel=web/src/viewmodels/RegisterViewModel.ts open=web/src/viewmodels/RegisterViewModel.ts focus=nav n=1/2 wrap=0 beep=0 back=+0 (in the output)`（register.spec.json へ跳ぶ）。
5. 一覧で開いた後にフォーカスを code へ移す: 4 と同じ行（`focus=code` になる）。
6. ヘルプの行を、キーが無い時も足す: `VERIFY TEST T18 FAIL: T18: K-text line 27: expected 'KEYTEXT help#05 z                         折りたたんだ雑音を見せる', got 'KEYTEXT help#05 —                         次に見る所へ（構成図は赤の部品、変更の一覧は新しい変更）'`（classic の K-text。I14 の取り込みで、K-text の 6 行目の後に `status.boardMap` の 1 行が増えたので、line 26 から 27 になった。I11 で、その後に `status.freeLook` の 1 行が増えたので、今は line 28 になる（I11 では流していない））。
7. レビューのページの組み立て（`reviewReady`）の守り（`attnHold`）を外す: `VERIFY TEST V2-37 FAIL: VATTN-dark: VATTN review new built=1 band=新しい変更 1 / 5 (in the output)`（組み立ての select で帯の行が消える）。
8. `vOpenReviewPage` の守りを外す: 赤にならない（`VERIFY UI OK 1`）。上の試験の空きの最後。

V2-42 は `run-verify.py ui` の試験の 1 つで、起動は 2 回（`VFREE-dark`・`VFREE-light`）。`VERIFY UI OK <n>` の `<n>` は 1 つ増える。`UI` には `"V2-42": ([], check_v2_42)` と `UI_NEEDS` の `"V2-42": ["VFREE-dark", "VFREE-light"]`。期待のファイル `V2-42.txt` は手で書いた（出力を写さない）。プロセスを起こさず（エディタを開く ⌥E は押さない）、決まった時間を待たず（時計はシナリオの数。待つのは `vWait` の条件と静止画だけ）、クリップボードを読まず、事象をシステムへ送らない（キーとボタンは窓の `sendEvent`、ポインタは canvas の `mouseMoved`、ボタンを押している間の動きは窓の `sendEvent`（I11c。直す前は canvas に届かなかった）、resign とメニューの開きはこのプロセスの中の通知、first responder の移しは `makeFirstResponder`）。終わりに受け口の時計を元に戻す。手順 13・14・16・19・19b の表はメモリの上だけで替え（keys.json は書かない）、その手順の後に起動の表へ戻す。keys.json は V2-36 と同じ `build/verify-out` の下に書き、fixture は変えない。静止画は `build/verify-out/shots/VFREE-dark/`・`VFREE-light/` に 1 枚ずつ（`VFREE-peek`）。

V2-42 で場面にしていないこと（試験の空き。11 の 5n）:
- 構成図でないページで ⌥ を押した時に警告音が鳴らないこと。アプリに警告音の数は無いので、待ちが無いこと（`waits=0`）と受け口の行（`HOLD`・`BUSY`）が無いことで見る。一覧の窓・確認の窓・入力欄の ⌥ は、T18 の K-hold（`overlay opt -` など）の純粋な表で見る。
- ⌥J の取り消しの行（`HOLD cancel board.freeLook reason=otherKey`）。⌥J は窓の側に操作が無いので（⌥3 は fps で `session.assign3` なので使わない）、窓が canvas へ渡し、canvas がもう一度受け口に入れる（03 の 15.5）。その時に `lastOuts` が canvas の側の結果（空）で書き換わるので、窓の側の行は読めない。待ちの数（`waits=1` → `0`）と、その後の時計の回で始まらないことで見る（⌥R は窓が受け取るので、行がそのまま出る）。
- deactivate・sleep・メニューが開いた時（`menu`。I2c）（resign と同じ `inputAway` の道。V2-38 が受け口の行を見る）。
- 押している間のページの作り直し（ファイルの変化）で続き、ポインタの下を出し直すこと。
- キーでの選択の変化（クリックだけを見る）。選んでいる部品をもう一度クリックした時も終わる（H と同じ `select` の道）。
- 畳みの見出しの上と、図の外（右の欄の上）で最後の部品が残ること（何もない所と隠れた部品の元の場所だけを見る）。
- 押している間の部品に向く操作（⌥E・`y`・`b`・Enter）が、ポインタの下の部品に向くこと（`panelShown` を通る。H の V2-34 の手順 14 と同じ道）。
- 選んでいる部品の上で青い枠を描かないこと（手順 9 の `9-a` の行は peek と見出しだけ。描いた枠は静止画でしか見えず、静止画は手順 1）。
- 右の欄の送り位置を戻すのは、選択の部品に戻る形だけ（H の部品に戻る形は見ない）。出していた部品が離す前に消える 3 つの道（「関連する部品のみ」のボタン、「変更箇所のみ」のボタン、作り直しで消えてポインタが図の外）のうち、見るのは「関連する部品のみ」のボタンだけ（手順 11。ほかの 2 つも同じ `peekedOnce` の道で、作り直しはその場面を作る手順が無い）。
- 始まる時の `vp.isBoard` の守り（読み込み中・失敗の構成図で始めない）。そのページで ⌥ を押す手順が無い。組の `LONG` とボタンの始まりは手順 13・14 で見る。
- ポインタの点を canvas の上の動きで毎回覚える直し（I11b）だけを外した赤は出ない。部品の詳細から `[` で構成図に戻る時に `docChanged` が点を忘れるので、手順 12 の 1 つ目は、両方を外した時（I11 の 0f09bb0 の形）に赤になる。`docChanged` の忘れだけを外すと 3 つ目（ファイルのページ）が、`menuBegan` の忘れだけを外すと 2 つ目が赤。
- 確認の窓（confirm）が出ている間にポインタの下を追わないこと。確認の窓を出す場面が無い（手順 18 は `?` の一覧だけ。赤 18 は `overlay == nil` と `confirm == nil` の 2 つを一緒に外した）。
- ボタンを押している間の動きが本物の窓で canvas に届くことは、手順 14・19 で窓の `sendEvent` に渡して見る（I11c。AppKit は受け口が取った押しを知らないので、窓が `dragsToBoard` で canvas に回す）。canvas の見えている範囲の外では回さないことは手順 14b（I11d）。システムから来る本物のドラッグそのものは送らない。
- 切り替えで忘れたボタンの押し（`dropped`）を押したまま、切り替えた先の構成図でドラッグした時に canvas へ回すこと（I11b の 2 回目）。切り替えた先が構成図になる場面が無い（worktree は「はじめに」）。V2-40 の locked の `s4` で、忘れた後も受け口がボタンの押しを持つ（`holdsButton` の `button=1`、離すと `0`）ことを見る。`dragsToBoard` はその値だけを見る。
- 組の押しが `LONG` で始まった後に切り替えで忘れた時（押している間の操作のまま続き、離しは `HOLD up` だけで送りの離しにならない。I11b の 2 回目）。0.25 秒より前に切り替わる場面（`s4`）だけを見る。
- 受け口が何もせずに取ったボタンの押しを `dropped` に入れる 3 つの道のうち、busy の時の押しと、`advance` がページの外か busy で捨てた組の待ち（I11e）。場面があるのは、窓（`?` のヘルプ）が出ている時の押し（手順 23）だけ。3 つとも同じ `dropped` に入り、`holdsButton` と `dragsToBoard` はその後の道が同じ。
- 2 つのキー（ボタンでないもの）に付けた時の 2 回目の始まり。ボタン 2 つ（手順 19）と同じ `verifyFreeLookBegin` の道。
- classic で board.freeLook にキーを付けた時に、一覧の右クリックの行の次に行が出ること。T18 の K-texts の入力に、board.freeLook にキーを付けたものが無い。
- 押している間の CPU（受け取りの時に依頼者の Mac で見る）。

赤になることの確かめ（1 つずつ外して、最初の 1 行。コミットしない。1〜6 は前の形で測った物: `check_v2_42` が起動の名前を付ける前で、行番号は I11b・I11c の行を足す前の物）:
1. ポインタの動きで始めない（`freeLookPointerMoved` から `inputPointerMoved` を外す）: `VERIFY TEST V2-42 FAIL: V2-42: V2-42 line 4: expected 'VFREE 1-move HOLD down board.freeLook', got 'VFREE 1-move panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-'`。
2. 離した時に戻さない（`HOLD up` で何もしない）: `VERIFY TEST V2-42 FAIL: V2-42: V2-42 line 9: expected 'VFREE 3-release panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-', got 'VFREE 3-release panel=helper:PasswordStrength peek=helper:PasswordStrength sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る'`。
3. H の `panelPart` にも書く（終わりで `panelPart = nil`）: `VERIFY TEST V2-42 FAIL: V2-42: V2-42 line 19: expected 'VFREE 4-release panel=api:POST:/members peek=- sel=vm:onSubmit head=右クリックした部品 band=-', got 'VFREE 4-release panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-'`。
4. 待ちの間のほかのキーで取り消さない（`KeyInput` の `endWaits` が ⌥ だけの待ちを残す）: `VERIFY TEST V2-42 FAIL: V2-42: V2-42 line 22: expected 'VFREE 5-r HOLD cancel board.freeLook reason=otherKey', got 'VFREE 5-r TAP column.both'`。
5. 選択が替わっても続ける（`SpecHost.select` で終えない）: `VERIFY TEST V2-42 FAIL: V2-42: V2-42 line 39: expected 'VFREE 7-click panel=helper:PasswordStrength peek=- sel=helper:PasswordStrength head=選択中の部品 band=-', got 'VFREE 7-click panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=helper:PasswordStrength head=ポインタの下の部品 band=⌥ を離すと戻る'`。
6. 構成図でないページで始める（scope を global にする）: `VERIFY TEST V2-42 FAIL: V2-42: V2-42 line 44: expected 'VFREE 8-press waits=0', got 'VFREE 8-press waits=1'`。
7. ヘルプの行を、キーが無い時も足す: `VERIFY TEST T18 FAIL: T18: K-text line 45: expected 'KEYTEXT help#22 a  d  u                   レビュー: 承認 / 差し戻し・依頼 / 保留（もう一度で外す）', got 'KEYTEXT help#22 —                         構成図: 押している間、ポインタの下の部品を右の欄に出す'`（classic の K-text）。
8. 帯の文をキーから作らず「⌥」を直に書く: `VERIFY TEST T18 FAIL: T18: K-text line 7: expected 'KEYTEXT status.freeLook ', got 'KEYTEXT status.freeLook ⌥ を離すと戻る'`（classic の K-text。T18 は最初の違いで止まるので、K-fps-probe の «board.freeLook» の印の行が違うことは読んで確かめた）。
I11b の直し（仕様の 8 節）の赤（同じく 1 つずつ外して、最初の 1 行。I11c の後の形で、起動の名前を付けて測り直した。行番号は I11c の時の物で、I11d の行を足す前）:
9. この押しの間に部品を出した印を見ない（`verifyFreeLookStop` を `back && shown` に戻す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 71: expected 'VFREE 11-scroll moved=1 back=1', got 'VFREE 11-scroll moved=1 back=0'`。
10. ポインタの点を、構成図の上の動きでだけ書き、`docChanged` で忘れない（I11 の 0f09bb0 の形）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 74: expected 'VFREE 12-held panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=⌥ を離すと戻る', got 'VFREE 12-held panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る'`。
11. メニューが開いた時に点を忘れない（`menuBegan` の 1 行を外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 77: expected 'VFREE 12-menu panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=⌥ を離すと戻る', got 'VFREE 12-menu panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る'`。
12. ページやタブが替わった時に点を忘れない（`docChanged` の 1 行を外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 80: expected 'VFREE 12-file panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=⌥ を離すと戻る', got 'VFREE 12-file panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る'`。
13. 組のキーの `LONG` で始めない（`act` の `.long(.boardFreeLook)` を外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 84: expected 'VFREE 13-long panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=f を離すと戻る', got 'VFREE 13-long panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-'`。
14. ボタンを押している間の動きを通さない（canvas の `otherMouseDragged` を外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 89: expected 'VFREE 14-drag panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=マウスのボタン 4 を離すと戻る', got 'VFREE 14-drag panel=helper:PasswordStrength peek=helper:PasswordStrength sel=vm:onSubmit head=ポインタの下の部品 band=マウスのボタン 4 を離すと戻る'`。
15. 押した時の点からの 4 pt を見ない（動けばいつも `inputPointerMoved`）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 92: expected 'VFREE 15-2pt panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-', got 'VFREE 15-2pt HOLD down board.freeLook'`。
16. `pointerMoved` が操作を見ない（どの ⌥ だけの待ちも始める。I11c で、窓の側の 2 つ（`handleInput` が押した時の点を覚える所と `freeLookPointerMoved`）の board.freeLook の見方も一緒に外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 102: expected 'VFREE 16-move waits=1', got 'VFREE 16-move HOLD down chat.talk'`。
17. 始まる時に first responder を見ない（`verifyFreeLookBegin` の `pageContext()` の守りを外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 108: expected 'VFREE 17-held panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-', got 'VFREE 17-held panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る'`。
18. 一覧・確認の窓が出ている間もポインタの下を追う（`verifyFreeLookPointer` の `overlay == nil, confirm == nil` を外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 119: expected 'VFREE 18-c panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る', got 'VFREE 18-c panel=helper:PasswordStrength peek=helper:PasswordStrength sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る'`。
19. 終わって同じ物に戻った時に右の欄の送り位置を戻さない（`VerifyPanel.freeLookEnded` の戻しの行を外す）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 11: expected 'VFREE 3-scroll moved=1 back=1', got 'VFREE 3-scroll moved=1 back=0'`
I11c の直し（仕様の 9 節）の赤（同じく 1 つずつ外して、最初の 1 行。行番号は I11d の行を足す前の物）:
20. 始まりの守りを、前の `focus == .code` の形に戻す（I11b の頼み 7 の形）。手順 17 で first responder だけを一覧へ移すと、`focus` は `.code` のままなので始まってしまう: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 108: expected 'VFREE 17-held panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-', got 'VFREE 17-held panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る'`。
21. 窓の受け口がボタンを押している間の `otherMouseDragged` を構成図の canvas に回さない（`MainWindow.sendEvent` の `dragsToBoard` の行を外す）。窓に渡したドラッグはどの view にも届かない: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 89: expected 'VFREE 14-drag panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=マウスのボタン 4 を離すと戻る', got 'VFREE 14-drag panel=helper:PasswordStrength peek=helper:PasswordStrength sel=vm:onSubmit head=ポインタの下の部品 band=マウスのボタン 4 を離すと戻る'`。
22. 押した時の点が無い時に、最初の動きを基準にせず、すぐ始める（I11b の形）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 130: expected 'VFREE 20-first waits=1', got 'VFREE 20-first HOLD down board.freeLook'`。
23. もう始まっている時の 2 回目の始まりも、始め直す（`verifyFreeLookBegin` の同じページの return を外す）。2 回目が送り位置を覚え直すので、終わりで戻らない: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 129: expected 'VFREE 19-scroll moved=1 back=1', got 'VFREE 19-scroll moved=1 back=0'`。
24. `inputPointerMoved` で `lastCtxs` を書かない: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 5: expected 'VFREE 1-move done in page.code.board', got 'VFREE 1-move done in '`。
I11d の直し（3 回目のレビュー）の赤（同じく 1 つずつ外して、最初の 1 行）:
25. 始まっていない待ちの取り消し（`holdCancel`）でもいつも終える（I11c の形）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 140: expected 'VFREE 19b-r panel=uc:RegisterUseCase peek=uc:RegisterUseCase sel=vm:onSubmit head=ポインタの下の部品 band=⌥ を離すと戻る', got 'VFREE 19b-r panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-'`。
26. ボタンを押している間のドラッグを、点が canvas の見えている範囲の外でも回す（`dragsToBoard` の `visibleRect` の確かめを外す）。右の欄の上には部品が無いので peek と帯の行は同じで、点の行が赤になる: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 92: expected 'VFREE 14-off pointer=kept', got 'VFREE 14-off pointer=moved'`
I11b の 2 回目（I2 と出会う所。03 の 15.5）の赤（同じく 1 つずつ `Sources/Keys.swift` で外して、最初の 1 行。27・28 は設計者の決めた赤の形。28 は 3 つを一緒に外し、29〜31 はその 1 つずつ）:
27. ドラッグを回すのを、押している間の操作の押し（`held`）だけにする（`holdsButton` が `taps`・`dropped` を見ない）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 157: expected 'VFREE 21-drag HOLD down board.freeLook', got 'VFREE 21-drag panel=vm:onSubmit peek=- sel=vm:onSubmit head=選択中の部品 band=-'` と、V2-40 でも `VERIFY TEST V2-40 FAIL: V2-40: V2-40-corrupt: PLACES line 25: expected 'PLACES s4-switched pairs=0 button=1' got 'PLACES s4-switched pairs=0 button=0'`（切り替えで忘れたボタンの押しを見ない）。
28. 組の押しを見ない（`holding`・`forget`・離しの `released` の 3 つとも、組を見ない I2 の形）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 165: expected 'VFREE 22-stop opens+=0 beeps+=0 run=1 page=board row=settings', got 'VFREE 22-stop opens+=1 beeps+=0 run=1 page=other row=settings'` と `VERIFY TEST V2-40 FAIL: V2-40: V2-40-corrupt: PLACES line 25: expected 'PLACES s4-switched pairs=0 button=1' got 'PLACES s4-switched pairs=1 button=1'`。
29. `holding` だけが組を見ない（押している間に止まりで開く）: V2-42 の line 165（28 と同じ行）。
30. `forget` だけが組を見ない（切り替えの後も組の待ちが残る。離すと切り替えた先で `TAP file.next` になり送りが始まる）: V2-40 の line 25（28 と同じ行）。
31. 離しの `released` だけが組を見ない（押している間に止まりが来ても、離しで開かない）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 170: expected 'VFREE 22-up2 opens+=1 beeps+=0 run=1 page=other row=settings', got 'VFREE 22-up2 opens+=0 beeps+=0 run=1 page=board row=settings'`。
32. 組の待ちがほかの押しで短い押しとして終わった時に、その押しを `taps` に移さない: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 173: expected 'VFREE 22b-stop opens+=0 beeps+=0 run=1 page=board row=settings', got 'VFREE 22b-stop opens+=1 beeps+=0 run=1 page=other row=settings'`。
33. `holdsButton` が忘れた押し（`dropped`）を見ない: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 185: expected 'VFREE 23-down6 button=1', got 'VFREE 23-down6 button=0'`（I11e の手順 23 から）と `VERIFY TEST V2-40 FAIL: V2-40: V2-40-corrupt: PLACES line 25: expected 'PLACES s4-switched pairs=0 button=1' got 'PLACES s4-switched pairs=0 button=0'`。

I11e（受け口が何もせずに取ったボタンの押し。03 の 15.5）の赤（同じく `Sources/Keys.swift` で外して、最初の 1 行。27〜33 も I11e の形で流し直して、行は上のとおり）:
34. 窓（ダイアログ・オーバーレイ）が出ている時のボタンの押しを `dropped` に入れない（設計者の決めた赤の形）: `VERIFY TEST V2-42 FAIL: V2-42: VFREE-dark: V2-42 line 185: expected 'VFREE 23-down6 button=1', got 'VFREE 23-down6 button=0'`。

「入力とダンプの突き合わせ」では、`VDUMP part`・`VDUMP edge` の行（部品の名前で書いてある）と、`VLAYOUT input`・`VLAYOUT layout` の行（部品の id で書いてある）を、同じダンプの `VLAYOUT names` の行でつなぐ。1 つのダンプに同じ名前の部品が 2 つあれば、突き合わせができないので、その名前を書いた行を出して不合格にする（11 の 5g.13）。

V2-34 も `run-verify.py ui` の試験の 1 つで、`<n>` は 1 つ増える。新しい実行は `UI_RUNS` の `VKEYS-panel` の 1 つで、ビューアの起動が 1 回増える。期待のファイルは `V2-34-panel.txt`。プロセスを起こさず（`e` は押さない）、決まった時間を待たず（待つのは `vWait` の条件だけ）、クリップボードを読まない（`y` は `vPasteboard`）。右クリックは view に直に渡し、システムには送らない。`UI_NEEDS["V2-30"]` には `VKEYS-panel` を足さない（`ui V2-30` で V2-34 の実行まで流れるため。`check_v2_34` が `look_drawn_mismatch` を呼ぶ）。手順 20 は依頼 E の `i`（右の欄の部品は見えている間は残り、隠れれば終わる）と Esc の 3 段（右の欄の部品 → 選択 → 絞り込み）。手順 20 の最後は、「関連する部品のみ表示」のボタンを押し、部品を右クリックし、すぐに別の部品（`POST /members`）を左クリックする（`-press`・`-next`・`-back`）。左クリックは `clickCount` 2 で送る（1 回目のクリックでは、ボタンの 2 回目の道（`clickCount >= 2`）を通らないので、右クリックが `relatedPress` を消さない形の赤が見えない）。消してあれば 1 回目が無いので、当たり判定をしてその部品を選び、ダブルクリックとして部品の詳細を開く（`-next: page=part`）。`[` で戻ると、絞り込みはボタンを押した後のまま（`relatedOnly=1`）で、選択はその部品。続けて、同じことを構成図の ⌃クリック（`mouseDown` の ⌃クリックの行）で行う: もう一度ボタンを押し（絞り込みは切れる。`-press2`）、`pass` を ⌃クリックし（`-ctrl`。右の欄は `pass`）、すぐに `api` を `clickCount` 2 で左クリックする（`-next2`・`-back2`）。⌃クリックの行の `relatedPress = nil` を外すと、`-next2` が赤になる。手順 6 のボタン（「変更箇所のみ表示」・拡大・「関連する部品のみ表示」）は、`changedOnly=0` と、`board=`・`offset=` が `V2-34-6-near` と同じこと（`V2-34-6-related` は `relatedOnly=` も）で「何も押されない」を見る（`canvas=` は拡大で変わらないので使わない。右クリックする拡大のボタンは「全体」（`zoomRects.first`）で、押されると縮尺は変えずに送りを列の名前の下へ動かすので `offset=` で見える。「+」「−」は次の回で縮尺を変える（async）ので、`vState` の時にはまだ見えない）。手順 16 の前で、選択の部品（onSubmit。右の欄が送れる長さの部品）の右の欄の送りを 40 に置き（`partSide.offset` に直に。事象は送らない）、同じページを作り直して（`loadVerify`）、送りが 40 のままかを見る（`V2-34-16-set`・`V2-34-16-scroll`）。手順 17 の開閉では、右の欄が作り直されないので見分けられない。ボタンの門（`verifyPanelClick` の、拡大・「変更箇所のみ表示」・「関連する部品のみ表示」のボタンの行）は、外しても見分けられない。ボタンは図の上（`keepsSelection`）にあるので、門が無くても何もしないため。手順 6 が見るのは、右クリックでボタンが押されないこと（押す形は赤）。手順 12 の右の欄のボタンは、選択の欄のボタンの点を先に取り、右クリックの後、描かずにその点を押す（`VerifyPanel.mouseDown` の `rebuildIfNeeded` が無いと、前の欄の押せる所で onSubmit が開き、`V2-34-12-button` と `check_v2_34` の 8 が赤になる）。部品の点（`vPartPoint`）は構成図のページでだけ返す。試験で確かめられないこと（本物の右ボタン・2 本指のクリック・⌃クリックが届くこと、後ろの窓での右クリック、構成図でないページへの右クリック、実装の見つからない部品の `b`、依頼 G のチャット、仕切りを動かしている間の作り直し）は 11 の 5k.6。試験の空き: 仕切りを動かしている間（dragging）は並べ直しが後回しになり、開いた「契約のないメソッド」の部品の rect が `.zero` のまま残る。その間の作り直しで、その部品が右の欄に残ること（`loadVerify` の戻しは、まだ並べ直していない時の塊の部品なら塊の開閉で決める）は、動かしている最中の作り直しを試験で作りにくいので見ていない。作り直しで、置き方が外した部品や、E の絞り込みで隠れた部品（`vp.hides(i)`）を右の欄に戻さないことも、その場面を作る手順が無いので見ていない。右の欄の送りの覚え（`shownFor`）の鍵のうち、部品の詳細の行の鍵（行が増えたり減ったりしても同じ行で残る）と、タブの identity（2 つのプロジェクトで同じ画面を開いた時に混ざらない）も、見分ける手順が無い（見るのは手順 16 の前の、同じ部品・同じページの作り直しだけ）。タブは弱い参照（`shownDoc`）で持って `===` で比べるので、閉じたタブの番地に新しいタブができても送りを受け継がないが、番地の使い回しは試験で作れないので見ていない。もう 1 つの空き: `verifyToggleRelatedOnly` で、右の欄の部品が隠れた時に右の欄を作り直す行（`panelWas` と `partSide.invalidate()`・`caretChanged()`）は、見分けられない。選択が見えている間は `h.select(s, keepPanel: true)` が毎回右の欄を作り直すので、この行が効くのは選択が見えていない時だけのため。`?` の一覧の 21 行目で「⌃クリックも」を出さない道は、T18 の 13a（pointer.panel を `[]`）が通す（keys.json の右クリックでない形は bad-chord で既定の `rightclick` のままになり、T18 の 13d が `cmd+click` で見る。`KeyText.ctrlClick()`、11 の 5k.5）。

V2-27 は `run-verify.py ui` の試験の 1 つで、`VERIFY UI OK <n>` の `<n>` は 1 つ増える。実行 `VPART-prose` の起動が 1 回増える。書き換えは作った fixture の作業ツリーだけなので、R-8 はそのまま通る。V2-28 も `run-verify.py ui` の試験の 1 つで、`<n>` はもう 1 つ増える。V2-27 と同じ実行の出力を見るので、起動の回数は増えない。

V2-29 は `run-verify.py ui` の試験の 1 つで、`VERIFY UI OK <n>` の `<n>` は 1 つ増える。
- 新しい実行は `UI_RUNS` の `VPART-uidesc` の 1 つで、ビューアの起動が 1 回増える。プロセスを起こす所（`fx_git`・`fixture()`・`drive()`）は増やさない。
- 起動の前の書き換えは、試験のフォルダ（OUT）の中の写しだけを変え、コミットしない（`edit_file` と、新しい `write_file`）。どちらも書いたファイルを `("repo", rel)` で返す。`git_status` は `--untracked-files=all` を使うので、`write_file` が作るファイルも `git status` の確かめを通る。
- fixture（`tools/fixtures/verify-app`）は変えない。`tools/check-verify-fixtures.py --app` が、ツールチェーンの写しとのバイトの一致を見ているため（`MODES` :22-26）。

V2-16 の流し方（00 の 7.2）:

```sh
python3 tools/verify-fixture.py build/fixtures/verify --case all          # scenario= と repo= を控える
for s in SPEC ATTR API KEYS; do
  CODEVIEW_BIN=<前のビルドの実行ファイル> SCENARIOS=<scenario> python3 tools/measure.py $s --suffix=-before --no-viz <repo>
  SCENARIOS=<scenario> python3 tools/measure.py $s --suffix=-after --no-viz <repo>
done
CODEVIEW_BIN=<前のビルドの実行ファイル> SCENARIOS=<scenario> SPEC1_FILE=mid python3 tools/measure.py SPEC1 --suffix=-before --no-viz <repo>
SCENARIOS=<scenario> SPEC1_FILE=mid python3 tools/measure.py SPEC1 --suffix=-after --no-viz <repo>
```

前のビルドは、その作業単位を入れる前のコミットを別の場所にチェックアウトして `./build.sh` で作る。比べる行は `build/logs/` ではなく `build/results.jsonl` の各実行の `lines`。前後とも `--verify-dir` などの新しいオプションは付けない。残りの 8 個のシナリオ（`S1`〜`S5`・`S5x`・`WAIT`・`ALL`）は、設計者が受け取りのときに手元の設定で流す。

V2-40 は `run-verify.py ui` の試験の 1 つで、`<n>` は 1 つ増える。起動は 5 回（`UI` には `"V2-40": ([], check_v2_40)`。VWIDE と同じく自分で起こす）。0.3 秒は差し替えた時計で進めるので待たない。locked の最後の ⇧S の場面（I2i・I2j）は、止まりの時計（`StepClock` の `manual`）と受け口の時計（`inputClock`）もシナリオが進め、キーは `KeyFake.key`（本物のキーは読まない）。プロセスは drive の 1 つだけを起こし、git は `fx_git` だけ。既定の状態のフォルダは読まない・一覧も取らない（どの起動にも `--state-dir` を付ける）。クリップボードを読まず、作った事象をシステムへ送らない。

V2-40 で場面にしていないこと（試験の空き）: 終わる時の書き込み（シナリオでは書かない。prefs.json と同じ条件の 1 行）。起動の直後に、覚えたレビューのページが変更の一覧の届いた後に開くこと（`placesChangesListed`。I4b。レビューのページを作るには REVIEW の fixture（トランスクリプトのフォルダ・変更の設定）が要り、V2-40 の起動には無い）。確認の窓・その準備・ウィンドウを閉じる時の取り消しと、待ちが終わった時の窓の確かめ（V2-40 は、別のファイルを開いた時の取り消しだけを流す。一覧の窓は、出すと取り消すので、選び直しの手順で通るだけ）。prefs.json の一時ファイルの作り方（places.json と同じ関数）。`--state-dir` の無いシナリオで読み書きしないこと（既定の状態のフォルダを見ないため。式は prefs.json と同じ）。構成図・部品の詳細・レビューのページを覚えて開くこと（ファイルのページだけを流す）。アプリの覚えのファイルが消えていた時（警告音と最初の画面）。レビューの変更がまだ一覧に無い時の「はじめに」。同じパスのファイルを 2 つのプロジェクトで開いた時のタブ（`projectId` での使い回し）。本物のタイマーの 0.3 秒。一覧の窓で選んだ時に待っている切り替えを取り消すこと。見出しが長い時の「…」。切り替えをまたいで押し続けた ⇧W・⇧S の OS の繰り返し（classic。fps の起動だけなので、fps の繰り返しが止まることだけを見ている）と、ボタンに付けた ⇧W・⇧S を押したまま切り替えること。

V2-41 は `run-verify.py ui` の試験の 1 つで、`<n>` は 1 つ増える。起動は 5 回（`UI` には `"V2-41": ([], check_v2_41)`）。どの起動にも `--state-dir` と `--no-viz` を付ける（既定の状態のフォルダと本物の viz を見ない）。プロセスは drive の 1 つだけ、git は `fx_git` だけ。クリップボードを読まず、作った事象をシステムへ送らない（キーはシナリオの中で窓に直に渡す）。viz の要る所（番号を押した時のプロジェクトと最後に書いたファイル、うまく行かない時の表、返事あり、⇧Q、四角の色、送り先の行の頭の番号、ページから送る・送ってページへ、入力中の表示）は run-chat の T-SL（V6-26）に置く（設計者の決め、12-06）。キーの表と一覧の文は T18。

### 5.4 V3（変更のレビュー）

`tools/run-review.sh`（04 の 13.1）が、変種ごとに「作る → 流す → `--check`」を行い、最後に `REVIEW ALL OK` を出す。ビューアは、実行ごとの空の HOME（`build/fixtures/review-home/<名前>`。13.6 の計測の `REVIEW0` と 13.7 の静止画も同じ）で起こし、`--check` は、その HOME の中の既定の場所（00 の 7.2）と、本物の `~/.local/state/jui-codeview` だけを前後で比べる（04 の 13.4。本物の `~/.local/state/jsonui-test` には、ほかのプロセスが結果を書くので比べない）。期待の行の `where`・`before`・`after` は 03 の `vKVLine` の形（JSON の値のまま、区切りは `, `。00 の I17）で、`button=`・`enabled=` は 05 の 1.3 の規則（00 の I18。`--no-actions` のマークは付けない）で書く。V3 だけの版では、押せるボタンを押すと警告音だけが鳴る。

| # | 変種 | 期待（要点。全文は 04 の 13.4・13.5） |
|---|---|---|
| V3-1 | `fresh` | `REVIEW CHECK OK fresh (<n> lines)`。`REVIEW list: … landed=1 …` で、取り込み済みの `fix/cherry` と `fix/landed` は一覧に無い（00 の M17）。札は `chips=worktree`（00 の I21）。項目 5 件が E1・N1・X1・W1・A2 の順。`REVIEW item 2` が `where='onSubmit › api.createUser = "error_409"'`、`before='data.emailError = "@register_email_taken"'`、`after='transition = "login"'`。`REVIEW page all` が `button='AI エージェントに修正を指示する（1 件）' enabled=true`、`REVIEW page merge` が `button='マージする' enabled=true`。`REVIEW file` の判断が 5 件。`state/` にあるのは `review.json`・`review.lock` と、`measure.py` が書く `mem.txt` だけ（04 の 13.4）。使い捨てのリポジトリの `git status --porcelain`・`git for-each-ref`・`git worktree list` が前後で同じ `run-review.sh` は `REVIEW_TABCLOSE=1` で流し、`REVIEW tabclose b\|\|feat/register-409 was=1 open=0 reviews=1 current=w\|\|../wt-feat` の 1 行が出る（11 の 5j.6）。 |
| V3-2 | `again`・`edit` | キーが保たれること、X1 と A2 のキーだけが変わって判断が外れること（A2 は、画面に出る文は同じで、キーのもとの `content` だけが違う。04 の 7.12・13.5） |
| V3-3 | `norecords`・`stale` | 項目 6 件（E1・N3・N3・N4・X1・A2）。未計測の理由の文 |
| V3-4 | `broken` | 04 の 13.5 の `broken` の行（作り方と項目の全文）。要点は下の「変種 `broken`」 |
| V3-5 | `malformed`・`nosession`・`big` | `blockers=1`、`REVIEW request: kind=none chars=0 truncated=false at=- head='作成したセッションが分からない'`（ページには「依頼内容は見つからない（作成したセッションが分からない）」と出る。00 の 3.4）、`items=300 overflow=26` |
| V3-6 | `corrupt`・`newer`・`foreign` | 壊れた `review.json` を退けること、新しい版に書かないこと、別の変更の判断を消さないこと |
| V3-7 | 04 の 13.6 の計測 | 7 節 |
| V3-8 | 04 の 13.7 の静止画 | `REVIEW-2-page`・`REVIEW-3-decided` を 2 つの見た目で。カードの順、札の色と形、下の欄の構成図、押したボタン |
| V3-9 | 04 の 14 章の試作 14.1・14.2 の結果 | 14.1 は V3 の最初に。14.2 は L1 の後で（それまでは 04 の 8.5.1 のまま） |
| V3-10 | `grep -n '"/usr/bin/git"' Sources/*.swift` と `gitRead` の呼び出し | V3 が足した git の呼び出しが、04 の 3.2 の表の読み取りのコマンドだけ |
| V3-11 | `request-page`・`request-agent`（04 の 13.5） | `fresh` の 13.2 のトランスクリプトの 09:20 の人のプロンプトを、同じ時刻・同じ文の viz のページからのプロンプト／ほかのエージェントからのメッセージに替えたもの。期待は `REVIEW request: kind=vizPage …`／`kind=agent …` で、`at=01/15 09:20` と `head` は `fresh` と同じ。人が打ったプロンプトは `fresh`（V3-1）が確かめる（00 の 3.4） |
| V3-12 | `unpushed`（04 の 13.5 の `unpushed`。下） | 一覧に「未プッシュのコミット（main）」の行があり、そのページにマージのボタンが無い（04 の 13.5 の `unpushed`。00 の 3.4、M20） |
| V3-13 | spec から開いた構成図のタグ（00 の 3.1） | `review-fixture.py --variant fresh` の後、その `scenarios.json` に `"app": "app"` と、`VERIFY` の塊（`spec` は `app/docs/screens/json/register.spec.json`、`tags` は書かない）を足し、`wt-feat` を最後の引数にして `--scenario VBOARD`（3.3 の直接起動の形で、`--no-viz --no-actions` はそのまま、`--verify-dir $PWD/build/fixtures/review/verify --results-dir $PWD/build/fixtures/review/results --transcripts-dir $PWD/build/fixtures/review/transcripts --state-dir build/fixtures/review/state` にする。値は 04 の 13.1 と同じ）。構成図で `onSubmit` に「変更」のタグがある（`wt-feat` の未コミットの変更が `RegisterViewModel.ts` の `onSubmit` の中にあり、02 の 7 節の規則でコードの変わった部品に付く）。同じ設定で `repo`（メインのチェックアウト。未コミットの変更なし）を開くと、タグは 1 つも無く、`f` の後も `changedOnly=0` |
| V3-14 | 既存の画面が変わらない | 00 の 7.2 の形で、V3 を入れる前と後のビルドを比べる（5.3 の V2-16 と同じコマンド）。`SPEC …`・`ATTR …`・`API …`・`KEY …` の行が同じ。例外は 00 の 7.2 の 1 つ（「ワークツリー」の札と注記が `worktree` になる）で、`KEYS` の fixture では出ない |
| V3-15 | `gitfail-two`（04 の 13.5） | 画面が 2 つのページで、記録の置き場所の rev-parse を時間切れにする: `page=failed`（`gitfail` と同じ文）、`rev-parse --git-common-dir=1`（画面の間でやめなければ 2）、`REVIEW gitfail retry page=ready screens=2 unreadable=0 models=2 place=1` |
| V3-16 | `gitfail-run`（04 の 13.5） | 2 画面とも spec を読めず、実行記録の読み取りが最初に置き場所を聞くページで、同じことをする: `page=failed`（同じ文）、`rev-parse --git-common-dir=1`（記録の読み取りが失敗の後も聞き続ければ 4）、`REVIEW gitfail retry page=ready screens=2 unreadable=2 models=0 place=1` |
| V3-17 | `failed-gone`（04 の 13.5） | 失敗したレビューのタブを、変更が一覧から消えていても作り直す（`a3 page=ready listed=0`）。失敗したタブは、待ちが終わる前の U4 では作り直さない（`a2w before built=0 n=1`）。待ちが終わった後の U4 で 1 度だけ作り直し、また失敗すると n が 2 になる（`a2w after built=1 page=failed later=1 n=2`。待ち時間の 60 秒は、n と V1-49 の `waits=` で決まる）。失敗のページには、自動で読み直すことを言う 1 行がある（`later=1`）。一覧から開き直すと、待ちが終わる前でもすぐ作り直す（`a2o built=1 page=failed n=3`）。ページができると待ちを消す（`b1w n=1`）。待ちは時計（`clockSkew`）を進めて越え、実際には待たない。確かめ直しが「消えた」と答えたら、表示中のタブは文を出して閉じ（`b2 tab=closed notfound=1`）、表示中でないタブは文を出さずに閉じる（`e tab=closed notfound=0 current=b\|\|feat/register-409`）。確かめ直しの git の失敗は「消えた」と読まない（`c`・`d` が `tab=open page=failed`）。ベースを選び直す読み取りは失敗した所でやめ、残りの git を起こさない（`c` の行の `calls rev-parse --abbrev-ref=0 symbolic-ref -q=0`。やめなければ 1 と 1。04 の 4.8）。確かめ直しの `.gone` は待ちを消す（`c` の行の終わりが `wait=-`。消さなければ `wait=1`）。`REVIEW failedgone` で始まる行は 04 の 13.5 の 12 行だけ |
| V3-18 | `nocommit`（04 の 13.5） | コミットの無いチェックアウトの未コミットの変更を開くと、ページを作らず、文を出してタブを閉じる: `REVIEW nocommit tab=closed text=このチェックアウトにはまだコミットがありません。最初のコミットの後に、変更のページを開けます。 calls rev-parse --verify=1 diff=0` の 1 行（git は G5 の 1 回だけ） |
| V3-19 | `failed-keep`（04 の 13.5） | 保存できなかった判断と取り消し、知らせ K7 が、作り直しの失敗（2 回続けても）の後にできたページに残る（`c page=ready k0=approve k1=- k7=1 stored=1`）。その次の作り直しでも残る（`d` が同じ値）。最後のタブとして閉じると無くなり、一覧から開き直したページは失敗の間も K7 を出さず（`e page=failed k7=0`）、次にできたページは `review.json` のとおり（`f page=ready k0=- k1=approve k7=0 stored=1`）。失敗の間も、失敗のページに K7 の文が出る（`b1`・`b2` が `page=failed k7=1`）。この回の state のフォルダの `review.json` は、保存できた 1 件（承認）だけ。`REVIEW failedkeep` で始まる行は 04 の 13.5 の 7 行だけ |

**変種 `broken`**（`tools/review-fixture.py --variant broken`。作り方と項目の全文は 04 の 13.5 の `broken` の行。ここは要点）: `fresh` と同じに作り、記録だけを変える: `register.web.run.json` の `onSubmit` の 3（`api.createUser = "default"` → `transition = "done"`）を `status: "failed"`・`failure: {"message": "expected 'login' to be 'done'"}` にし、`unexecuted` を `{"measured": false, "reason": "not every test passed (1 failed, 0 missing)", "branches": []}`、`extents` を `[]` にする（06 の 8 節）。mutation の記録は置かない。項目は、04 の 7.8 の規則と 7.9 の並び順から、この順の 4 件になる:

1. `cat=broken rule=B1 state=broken`、`where='onSubmit › api.createUser = "default"'`、`before='-'`、`after='transition = "done"'`、`note` は `最新の実行で失敗: Web` で始まる（影響がある部品の変わっていない行で、状態がテストなし・失敗）。
2. E1（`fresh` と同じ項目。`note` は `norecords` の E1 と同じく除外理由の文だけ。実行されなかった分岐先の数は未計測なので出さない）。
3. X1（`state=unmeasured`。mutation の記録が無いので検出が未計測）。
4. A2（`state=unmeasured`）。

`REVIEW page open` は `items=4 … notices=records,uncommittedLayer … button='残り 4 件が未判断'`。`EmailNormalizer.ts` は記録の `extents` が空なので部品にならず、04 の 7.6 の手順 7 で `unmapped` に入るが、記録の `inputs.files` に c4 と同じ sha256 で載っているので、04 の 7.8 の N4 の細則で項目にならない。W1 は出ない（mutation の記録が無いので「効いていない」を判定できない）。`REVIEW code` は `unmeasured=web`。各項目の `after`・`note` の文は 04 の 7.10 のテンプレートから作った文で、04 の 13.5 の `broken` の行に全文を書く。実行して得た出力をそのまま期待値にしない。

**変種 `unpushed`**: 04 の 13.5 の変種 `unpushed` を使う（ブランチ `upstream` を c2 に作って `main` の上流にし、`main` に c8 `docs: 手順` を足す。リモートは作らない）。期待は 04 の 13.5 の `unpushed` の行のとおり（`REVIEW row 1: id=u||main title='未プッシュのコミット（main）' line2='main · 1 コミット · 上流 upstream' …`、`REVIEW page unpushed: … ahead=1 … button='-' enabled=false …`）。ビューアは `fetch` を呼ばない（`GIT_TRACE2_EVENT` の記録に無い）。

### 5.5 V4（送信とマージ）

| # | コマンド | 期待 |
|---|---|---|
| V4-1 | `python3 tools/run-actions.py` | 偽の受け口の自己確認 23 件、送信 43 件（05 の 14.6）、マージ 24 件（05 の 14.7）がすべて通り、シナリオ `VPRIMARY`（05 の 14.3）が `VPRIMARY all ok` を出す。終了コード 0 |
| V4-2 | `python3 tools/check-verify-fixtures.py --cases <ツールチェーンのチェックアウト>` | `OK: 2 file(s) byte-identical`（7 と 8。12 章で 8 が増えた） |
| V4-3 | V4-1 の各場合の `build/actions/<場合>/trace.jsonl`（`GIT_TRACE2_EVENT`） | 記録された git の引数が、05 の 3.4 の表の読み取りの形と `merge-tree --write-tree …`・`merge --no-ff …`・`merge --abort` だけ。`push`・`fetch`・`pull`・`rebase`・`reset`・`stash`・`checkout`・`switch`・`branch`・`commit`・`clean` を最初の引数にした呼び出しが無い（`run-actions.py` が確かめ、違えばその場合を不合格にする）。あわせて `grep -n '"merge"' <VGit を定義するファイル>` が `VGit` の中だけ |
| V4-4 | `grep -n 'method: "POST"' Sources/*.swift` | 1 行 |
| V4-5 | `send-noactions`・`merge-noactions` | ボタンは押せて（`enabled=true`）、`send-noactions` は `dialog mode=copy-only code=no-actions`、`merge-noactions` は `dialog mode=disabled code=no-actions`。POST が 0 件（`requests.jsonl` は `GET /api/snapshot` だけ）。`trace.jsonl` に、最初の語が `merge` か `merge-tree` の呼び出しが 0 件（05 の 14.1 の読み方。00 の I18） |
| V4-6 | `build/actions/*/` のログ | `fake-token-` と `修正してほしい` が現れない |
| V4-7 | `send-ok` の `text` | `tools/fixtures/actions/fix-2.txt` と 1 バイトずつ同じ。`<`・`>` を含まない |
| V4-8 | 静止画 4 枚（05 の 14.8） | ダイアログの配置、警告の色、選ばれているボタンが `キャンセル`、箱の中に全文 |
| V4-9 | 待機の CPU（下。設計者が行う） | 変更の前と後の差が 0.02 ポイント以内 |
| V4-10 | 05 の 15 章の試作 15.1・15.2 の結果 | 報告に書いてある |
| V4-11 | README | 05 の 12 節の文が入り、「書くファイル」の節が `seen.json` と `review.json` の 2 つになっている |
| V4-12 | `python3 tools/run-actions.py send-ok merge-ok` | 名前を挙げた場合だけを流す（偽の受け口の自己確認は常に先に行う。05 の 14.1）。2 件とも通る |
| V4-13 | 操作の記録の保存（00 の I19） | V4-1 の後、`build/actions/send-ok/state/review.json` と `build/actions/merge-ok/state/review.json` に、その変更の値の下の `"actions"` が 1 件ずつあり、送信は `sent`（か `arrived`）、マージは `merged` の結果を持つ。`state/` の外に書いていない（05 の 11.2: シナリオでも `--state-dir` が sandbox の下なら `setAction` が書く） |
| V4-14 | 既存の画面が変わらない | 5.4 の V3-14 と同じ確かめを、V4 を入れる前と後のビルドで |
| V4-15 | V3 の実物の項目からの送信とマージ | 6 節の E-10（V1〜V4 と L1・L2 が入った後） |
| V4-16 | V4 を入れた後のビルドで `tools/run-review.sh --with-actions`（04 の 13.5 の変種 `press` が最後に流れる。`--no-actions` のもとで、ページの下のボタンを押す） | 出力に `REVIEW CHECK OK press (<n> lines)` と、最後に `REVIEW ALL OK` がある（`press` では `ACTION fix begin … kind=branch …`・`ACTION fix dialog mode=copy-only code=no-actions warn=-`・`VDIALOG … bad=no-actions … primary=none …` が出る） |

V4-9 の測り方: V4-9 は設計者が受け取りのときに行う。変更の前と後のビルドを `CODEVIEW_BIN` で指し、同じ日に 2 回ずつ `python3 tools/measure.py S5 --frontmost`（実在のプロジェクトを指す手元の設定）を流し、`idle_cpu_pct` の平均の差が 0.02 ポイント以内（05 の 16 の 9）。

### 5.6 L1（`verify run`・`verify status`）

| # | コマンド | 期待 |
|---|---|---|
| L1-1 | `pytest(test_tools: test_verify_config.py test_verify_expected.py test_verify_parsers.py test_verify_source_scan.py test_verify_coverage_web.py test_verify_coverage_android.py test_verify_coverage_ios.py test_verify_unexecuted.py test_verify_inputs.py test_verify_responses.py test_verify_run_cli.py test_verify_status.py test_verify_cleanup.py)` | 失敗 0。06 の 21.1〜21.9 の値のとおり |
| L1-2 | 06 の 19.2 の既存の試験: `pytest(test_tools: test_cli.py test_branch_tests_check.py test_unit_contracts_pair_target_with_case.py test_contracts_coverage.py test_schema_drift.py)` と `pytest(jui_tools: test_every_tool_launch_goes_through_tool_command.py)` | 緑 |
| L1-3 | `bind_screen` の切り出し | 既存の生成の試験が緑で、生成ファイルのバイト列が切り出しの前後で同じ（`test_verify_expected.py`） |
| L1-4 | 実行する試験 3 本（06 の 19.4。`verify-app` の `register` を 2.4.6 で実行） | web は必ず実行。Android・iOS は、変数（`JSONUI_REQUIRE_ANDROID_GRADLE`・`JSONUI_REQUIRE_IOS_SIMULATORS`）があるとき実行して緑、無いとき理由つきで skip。実行した数と skip した数が報告にある。期待は 6 節の E-3・E-5 と同じ数（プラットフォームを読み替える） |
| L1-5 | R-10 | L1 を入れた後も緑（`test.verify` を読むようになっても、フラグが設定に勝つ） |
| L1-6 | 試験の前に `touch build/l1-start.stamp`（ビューアのリポジトリで）、試験の後に確かめる | `find ~/.local/state/jsonui-test/verify -newer build/l1-start.stamp` が空（無いフォルダは空とみなす）。試験が作った一時ディレクトリとシミュレーターが残っていない（06 の 21.9）。`verify run` が使う Gradle の既定のデーモンは残ってよい（00 の 7.1 の Gradle の行。止めない） |
| L1-7 | 06 の 20 章の試作（W1・A1〜A4・I1・I2・P1・X1）の結果 | 報告に、合否と採った分岐が書いてある |
| L1-8 | 記録の形 | `run_verify` の出力を 01 の厳しい検査（`validate_record(strict=True)`）に通して `None`。`unit` の `missing` は 01 の形（00 の I2）、`unexecuted.branches[].id`・`excerpt` は 01 の規則（I3）、`suppressed.rule` と `tags` は 06 の値（I4）、単体テストのファイルの `role` は `unit-test`、`responses.openapi` があり `default` が無い（00 の 8.2） |
| L1-9 | `verify clean`（06 の試作 P1 が不合格で足したときだけ） | `HOME` を一時の場所に向け、2 つの store key の下に `~/Library/Caches/jsonui-test/verify/<key>/DerivedData` を作ってから、片方のアプリで `jsonui-test verify clean` を実行。そのアプリの `<key>/DerivedData` だけが消え（`<key>` のフォルダは残る）、もう片方の `DerivedData` は残る。終了コード 0。P1 が合格で足さなかったときは、`jsonui-test verify clean --help` が「知らない操作」で終わることだけを確かめる |
| L1-10 | 利用者向けの文書とリリースノート（00 の G13） | ツールチェーンの利用者向けの文書に、`test.verify` のキーの表（06 の 3.1）、`verify run`・`verify status` の終了コードの表（06 の 2.3）、記録の置き場所と `JSONUI_TEST_VERIFY_DIR` がある。リリースノートの `<VERIFY_RELEASE>` の節に `verify run`・`verify status` の項目がある |
| L1-11 | `verify status` の数え方 | 6 節の E-5 の 2 行目の `excluded` と理由の英文が、ビューアと同じ規則（00 の 3.3、I5、I27）で出る。`test_verify_status.py` に、`not_applicable` の行が `unmeasured (no applicable mutation)`、`unknown` の行が `unmeasured (mutation not run)` になるケースがある |

### 5.7 L2（`verify mutate`）

| # | コマンド | 期待 |
|---|---|---|
| L2-1 | 07 の 17.2 のミュータターの単体試験 | 3 言語の fixture から、07 の表のミュータント（ID・演算子・位置・`[E]`）がそのまま出る |
| L2-2 | 07 の 17.3 | スイッチ付きのソースが 3 言語でコンパイル・型検査を通る（プラットフォームごとに、実行したか skip したか） |
| L2-3 | 07 の 17.4 の通しの試験 3 本（`verify-app` の `register`。2.4.6） | 終了コード 1、`verify mutate: register [<p>] onSubmit#3 not detected (<n> mutants tried)` の行がその 1 つだけ。`rows` は分岐 3 だけ `detected: "no"`、ほかの 13 行は `yes`。`unit` の 4 件は `yes`。2 回目は `cached` で、呼ばれたのは `locate_store` の git の 1 回だけ（`Engine.prepare`・`Engine.run` は 0 回。07 の 17.4 の 7） |
| L2-4 | 07 の 17.5 の試験 | 戦略の表（実行 1〜7）、分類、前提、キャッシュ、記録、作業ディレクトリ、不変条件 |
| L2-5 | 不変条件 S1〜S8（07 の 15.1） | S1: 07 の `tree_digest` が、試験の前後で等しい（追跡していないファイル、無視されるファイル、`.git`、`node_modules` を含む）。S2: `verify mutate` の一時コピーが起こしたデーモン（`--no-daemon` で起こしたもの）、一時コピー、試験が作ったシミュレーター、ロックが残っていない。S3: `gradlew --stop` を呼んでいない。ほかは 07 の表のとおり |
| L2-6 | 記録の形 | 書かれた `mutation.json` を 01 の厳しい検査に通して `None`。`inputs` が `run.json` の `inputs` と等しい。`run.command` は `verify mutate` のコマンド、`run.exit` はその終了コード（00 の I6）。`killedBy` は分岐テストが `{method, branch, also}`、単体テストが `{target, case}` |
| L2-7 | 07 の 7.3.4・7.4.4・7.5.4 の試作の結果 | 報告に、合否と、採った方式（スイッチ方式か、代替か）と、測った時間（07 の 16 章の仮の値を置き換えたもの）が書いてある |
| L2-8 | 利用者向けの文書とリリースノート（00 の G13） | 利用者向けの文書に、`test.verify.mutate` のキー、予算（7 節の P-21）、`JSONUI_TEST_VERIFY_WORK_DIR`、終了コードの表（07 の 2.4）がある。リリースノートの `<VERIFY_RELEASE>` の節に `verify mutate` の項目がある |

### 5.8 L3（viz の送信の口）

| # | コマンド | 期待 |
|---|---|---|
| L3-1 | `pytest(jui_tools: test_viz_review_send.py)` | 失敗 0。08 の A14.1〜A14.3 と、共有の事例 23 件 |
| L3-2 | 08 の A14.4（ブラウザ） | 08 の A14.4 に書かれたコマンド（一時の `JUI_VIZ_HOME` で起こした viz と、`run.py --only history`）で、履歴に見出し `hist.who.review` の項目が出る |
| L3-3 | 08 の A14.6 | 既存の viz の試験が触らずに緑 |
| L3-4 | `POST /api/prompt` | 動きが変わっていない（ページ専用のまま） |
| L3-5 | プラグインの写し | `channel.py` が 2 か所で 1 バイトずつ同じ。`VERSION` が `"3"`、プラグインの版が `1.5.0` |
| L3-6 | 08 の A15 の試作 1・2 の結果 | 報告に書いてある。依頼者の作業中のセッションに送っていない |

### 5.9 L4（エージェントの手順書）

| # | コマンド | 期待 |
|---|---|---|
| L4-1 | 08 の B7.1 の 1〜12 を、同期の対象のリポジトリそれぞれの一番上で | どのリポジトリでも表のとおり。対象のリポジトリの一覧（ツールチェーンのリリース手順が手順書を同期させているもの。実装の取りまとめ役が決める。00 の 7.5）が報告に書いてある |
| L4-2 | 08 の B7.2 の筋書き P1〜P6（設計者が段 7 で手で行う確認。L4 の完了の条件ではない。10 の 2.9） | L1・L2・L3 が入った後に、使い捨てのリポジトリと一時の HOME の viz で。合否は 08 の B7.2 の書き方で読む（自分の変更で増やした仕様にない分岐は P3、前からある分は P1 が確かめる。筋書きの持ち主は 08） |
| L4-3 | 版 | `<VERIFY_RELEASE>` が、`verify run`・`mutate`・`status` を含む最初の版の番号に置き換わっている |

### 5.10 K（キーの割り当て）

| # | コマンド | 期待 |
|---|---|---|
| K-1 | `python3 tools/run-verify.py ui T18`（03 の 11.2 の T18） | `VERIFY TEST T18 OK` と `VERIFY UI OK 1`。依頼 D の Esc で board.deselect が予約から既定 `escape` の操作になり、期待が変わった: K-table（`KEYTABLE board.deselect` の行と `KEYLABEL` の 1 行）、K-grid（page.code.board の escape の行）、K-text・K-probe・K-texts-*（ヘルプの 20 行目に Esc、後ろは 1 つずつずれる）、K-errors・K-errors-stderr（予約の見本を `board.deselect` から `chat.newline` に替えた）。依頼 G のキーで chat.toggle・chat.send・chat.newline が予約から既定のキーの操作になり、chat.focus・chat.leave・chat.edit.* を足して、期待が変わった: K-table（チャットの 11 行と `KEYLABEL` の 10 行）、K-grid（page の文脈の `'C'` に chat.toggle、page.chat.input・page.chat.box の塊）、K-ctx（chat・chatBox の 2 行）、K-text・K-probe・K-texts-*（ヘルプの 23・24 行目にチャットの欄（依頼 H の右クリックの行を取り込んだ後の番号）、後ろは 2 つずつずれる。末尾にチャットの欄の 4 つの文。K-texts-rebind では chat.toggle を `opt+c` にして `⌥C`）、K-errors・K-errors-stderr（予約の見本を `chat.newline` から、残っている予約の `board.relatedOnly` に替えた）。keys-b（キーのコミットのレビューの直し）で期待が変わった: K-errors・K-errors-stderr（chat.toggle を `escape`・`cmd+c` にした入力で、chat.leave・chat.edit.copy から外す conflict-default の 2 行。K-errors の知らせの「ほか 14 件」が「ほか 16 件」）、K-texts-fallback（chat.toggle・chat.send を外した入力で、text と probe のそれぞれ 6 行: ヘルプの 23・24 行目とチャットの欄の 4 つの文）。main 8f62305 の取り込みで board.relatedOnly も既定 `i` の操作（依頼 E）になり、表に予約の id が無くなったので、K-errors・K-errors-stderr から reserved の見本の行を外した（**試験の空き**: keys.json に予約の id を書いた時の `problem=reserved` は、今はどの起動でも見ていない。依頼 I の I2 が予約の行を足すので、I2 と G のうち後から main に入る方が見本を戻す）。同じ取り込みで、errors の入力の column.rail の `i` が board.relatedOnly から外れる conflict-default の行（main の E）とチャットの 2 行が並ぶ。予約の操作が全部本物になった時は、reserved の行の見本に新しい予約の id を使うか、試験の空きとして書く。依頼 H（pointer.panel、既定 `rightclick`。11 の 5k.5）で: K-table（`KEYTABLE pointer.panel` と `KEYLABEL pointer.panel first='右クリック'`）、K-text・K-probe・K-texts-*（ヘルプの 21 行目に右クリックの行、後ろは 1 つずつずれる。21 行目の括弧は、⌃クリックの文字に「も」（`KeyText.ctrlClick()`）と、board.deselect のキーに「で戻る」を「。」でつないだもので、無い方は出さない: 既定は `（⌃クリックも。Esc で戻る）`、13a（pointer.panel を `[]`）は「—」で `（Esc で戻る）`、13b（board.deselect を `[]`）は `（⌃クリックも）`。`KEYTEXT panel.back`）、K-texts-fieldnamed（13d の pointer.panel の `cmd+click` の bad-chord の行。21 行目は既定のまま）、K-pointer（入力の `opt+rightclick`、`VERIFY pointer panel` の 5 行、`KEYTEXT help#21`。`check_keys_json` が、`⌥右クリック` を含み `（⌃⌥クリックも。Esc で戻る）` で終わる help の行を見る）、K-pointer-forms（`ctrl+rightclick` の pointer-mods）、K-errors・K-errors-stderr（board.changedOnly の `rightclick` と pointer.panel の `cmd+click` の bad-chord）。K-grid・K-match・K-ctx・K-files・K-rebind・K-statedir は変わらない（右クリックはキーの探す道に入らない）。依頼 I（fps）と合わせた時: K-fps-table（`KEYTABLE pointer.panel` と `KEYLABEL pointer.panel` の 2 行）、K-fps-text・K-fps-probe・K-texts-fps-conflict・K-texts-fps-updown（fps の 30 行目（依頼 G のチャットの 2 行と、I9 の chat.addPlace の行と、I3 のファイル・タブの行（05）と、I4 のアプリの行（07）を取り込んだ後の番号）に右クリックの行。Esc の行の次で、後ろは 1 つずつずれる。`KEYTEXT panel.back`）、K-texts-sides（classic の 21 行目と `panel.back`）。K-fps-grid・K-preset・K-preset-files・K-repeat・K-caps は変わらない。README の 2 つの表にも、Esc の行の次に一覧と同じ文の右クリックの行（T18 の 18）。I9b（fps の chat.addPlace の既定に `mouse3`）で、手で直した: K-fps-table（`KEYTABLE chat.addPlace` の keys が `'Y mouse3'`。`KEYLABEL` はボタンがどの種類のキーでもないので変わらない）、K-fps-text・K-texts-fps-conflict・K-texts-fps-updown（10 行目のキーの欄が `⇧Y マウスのボタン 3`、文が「選んでいる場所（ボタンではポインタの下の場所）をチャットの入力欄に足す」。欄の幅は変わらない）、K-fps-probe と K-texts-fps-* の目印の形（`«chat.addPlace» マウスのボタン 3`。ボタンはラベルのまま）、K-hold（`mouse3 plain -> tap=chat.addPlace`）。README の fps の表の行は `` `⇧Y` `マウスのボタン 3` ``（`readme_key_row` が `マウスのボタン N` を 1 つのキーに数えるようにした）。classic の K-table・K-text・K-probe・K-texts-* と K-fps-grid は変わらない（ボタンは表の格子に入らない） |
| K-2 | `./build.sh`、`python3 tools/run-verify.py model`、`python3 tools/run-verify.py ui`、`tools/run-review.sh`、`python3 tools/run-actions.py` | どれも緑。`VERIFY UI OK <n>` の `<n>` は T18 の分だけ 1 つ増える |
| K-3 | `git diff --stat <取り込んだ main のコミット> -- tools/fixtures`（今は 96ccc7d。K より前のコミットからだと、merge で入った main の V2-* も出る） | 出るのは `tools/fixtures/verify-app-expected/K-*.txt` だけ（今ある期待のファイルは変えない） |
| K-4 | V2-16 の流し方（5.3）を、各コミットの前後で | `build/results.jsonl` の各実行の `lines` が前後で同じ（時間の値は除く） |
| K-5 | 赤になることの確かめ | 作業ツリーで 1 行だけ壊して `ui T18` を流し、赤を見たら元に戻す（コミットしない）。ここに書いた行の番号（line n・n 番目・n 行目）とヘルプの番号（help#n・ヘルプの n）は、どれも赤を見た時のもので、依頼 D の Esc（ヘルプの 20 行目、K-table の board.deselect の行）より前の番号である。K0 では、`KeyResolve` の `N` を find.next にすると `K-grid` の不一致、`handleKey` に `_ = e.keyCode` を足すとソースの決まり、`check_keymap` の自己確認の見本から keyCode を消すと「自己確認が通らない」。K1 では、表の cursor.down の既定から `j` を消すと K-grid と K-table、合わせ方で lead の一致を見ないと K-grid（`'p' opt` が project.switcher になる）、修飾の多い方を選ばず最初に合ったものにすると K-grid（`tab shift` が focus.next になる）、bare の戻りで ⇧ も外すと K-grid（`dialog tab opt+shift` が dialog.next になる）、app.help の既定に `q` を足すと K-table だけ（`KEYCHECK duplicates`。動きは app.quit が先なので変わらない）。動きの違いは K-grid にだけ出る。K2a では、⌃ のラベルを `⌃` にすると K-table の KEYLABEL の行（file.quickOpen）、`KeyHints.switcher` を文字に戻すと K-probe だけ（overlay.switch。K-text は緑）、`helpText` の keys の後のタブを空白 1 つにすると K-text の help#01（later-c C3 の前は `openHelp` の幅を `最も長い + 2` にして見た）。⌃ と幅のときは、その後の比べ（K-text・印を埋めた形との比べ）でも違うが、T18 は最初の赤で止まるので、そこまで行かない。K2b では、`boardKeys` を文字の `"（g で閉じる · l で凡例）"` に戻すと K-probe だけ（K-text は緑。直書きのキーをプローブが捕まえる）、印を埋めた形との比べで違いを見ないようにすると、比べ方の自己確認（`key_fill_self_check`）が赤。K3 では、fixed-kept の段（外せないキーを戻す）を除くと K-errors の line 2（overlay.close の fixed-kept が出ず、次の行が来る）、ぶつかりで、ファイルに書いた操作のうち表で最後のものを勝たせると K-errors の line 13（conflict-file が column.nav になる）、シナリオでも `<state-dir>/keys.json` を読むと K-statedir（`read=off` が出ない）。キーを付け替えた文（T18 の 13）では、`duo` をいつも間を空けずにつなぐと K-texts-rebind の line 17（overlay.switch が `⇧↑⇧↓`）、find の first への戻りを除くと line 19（overlay.find から次が消える）、text のヘルプで keys.json の知らせの行を除かないと line 25（help#01 が `keys.json について`）。K4 では、SpecCanvas.swift の構成図でないページの ⌘クリック（b6664b2 の :712）を `e.modifierFlags.contains(.command)` に戻すとソースの決まりだけ（構成図のクリックは verifyMouseDown に行くので、pointer の段は緑のまま）、VerifyBoard.swift の verifyMouseDown（b6664b2 の :1714）を戻すとソースの決まりと pointer（`-3-cmdclick` で開き、K-pointer の行が現れない）。T18 は最初のソースの決まりで止まるので、pointer の赤は keys.json の段だけを流して見た。K3b（K3 のレビュー）は、直しを 1 つずつ外し、keys.json の段の 1 つだけを流して見た。T18 の 13b（K-texts-fallback）では、`kf` を `k` にすると line 18（overlay.quick に `Tab 開く · q 閉じる`）、`fieldKind` で後ろの効くキー（field）に行かないと line 18（overlay.quick が空）、find の次・前に欄の決まりを掛けると line 19（`⌥G / ⌥⇧G 次・前` が消える）、`duo` をいつも空白でつなぐと line 17（overlay.switch が `← →`）、いつも詰めると line 18（`Ctrl-NCtrl-P`）、ヘルプの 04 の first への戻りを「上 下」にすると line 28（`⌥K ⌥J`）、arrows の戻りを「上 下」にすると line 18（`Ctrl-P Ctrl-N`）、ダイアログの選ぶの first の any を除くと line 55（dialog.send から `h l で選ぶ` が消える）、ヘルプの 23 の first の any を除くと line 47（`—  0  $`）、drop の「—」を除くと line 49（help#25 のキーが空）、slotHead の数字への戻りを除くと line 69（nav.slotHead が空）。書いたまま出す文字（`shown`）をそのまま返すと K-errors と K-errors-stderr の line 10（tag.next）、標準エラーの chord の欄で `""` を使わないと K-errors-stderr の line 11 だけ（K-errors は緑。標準エラーの比べが捕まえる）。keys.json の読みを前の `contents(atPath:)` に戻すと files の big が `read=ok`（赤）。fifo はこの機械の Foundation では前の読みでも待たずに `unreadable` だった。大きさの確かめは fstat の大きさと読んだバイト数の 2 つで、片方だけ外しても、もう片方で big は `unreadable` のまま。重なりの確かめ（手順 3）を Set でなく一覧で比べると、1 つの操作に 20000 個のキーを書いた 140 KB のファイルで、起動から READY の後の終わりまでが 3.5 秒から 149.7 秒になった（-Onone の作り。赤の試験にはしていない）。K4b（K4 のレビュー）も、直しを 1 つずつ外し、keys.json の段の 1 つだけを流して見た。マウスの操作の形の確かめ（`pointerForm`）を前の「マウスの形かどうか」だけに戻すと、errors の K-errors の line 13（pointer.jump の `cmd+wheel` の bad-chord が出ない。K-errors-stderr も 13 行目が違うが、T18 は K-errors で止まる）と、pointer の形の起動の K-pointer-forms の line 3（pointer.zoom の `cmd+click` が bad-chord でなく、pointer.jump から ⌘クリックを外す conflict-default になる）。`pointer-mods` の確かめを外すと K-pointer-forms の line 2 と、pointer の段の K-pointer（`problem=pointer-mods id=pointer.zoom` の行が現れない）。⌃ だけを外すと K-pointer-forms の line 2、ホイールの ⇧ だけを外すと K-pointer。`KeyMap.pointer` の修飾の比べを `isSubset` でなく `==` にすると K-pointer（`VERIFY pointer match flags=cmd+opt+shift -> true` が現れない）。SpecCanvas.scrollWheel の拡大で構成図かどうかの確かめを逆にすると K-pointer（`flags=cmd zoom=100 -> 110` が現れない）、pointer.zoom の確かめを外すと K-pointer（`flags=- zoom=100 -> 100` が現れない。修飾なしでも拡大する）。ヘルプの 08 の行を keys.json の知らせの行を除かずに数えると K-pointer（`KEYTEXT help#08` の行が現れない）。ソースの決まりの 3 つの形（`.cgEvent`・`CGEventSource`・`charactersByApplyingModifiers`）は、SpecCanvas.swift にそれぞれの 1 行を（メモリの上で）足すと `key_source_rule` が 1 件ずつ見つけ、形を除くと 0 件、見本だけを除くと自己確認が通らない（`12 sample lines for 13 patterns`）。K3c（K3b のレビュー）も、直しを 1 つずつ外し、keys.json の段の 1 つだけを流して見た（9b・9c は T18 の全部）。find で選ぶのキーが欄で効かない時に次・前も落とすのを外すと、K-texts-fallback の line 19（`⌥G / ⌥⇧G 次・前` が残る）。`fieldKind` の named で、欄で効く最初のキー（field）が名前のキーの時に field にするのを外すと、K-texts-fieldnamed の line 17（quick が `↓↑`、逆に読める）。ヘルプの 09・10 の first への戻りを外すと K-texts-fallback の line 34（help#10 が `/` だけ。T18 ではこちらが先に止まる）と K-texts-updown の line 32（help#09 の進むが `—`）、09 だけで外しても K-texts-updown の line 32（history.forward は `opt+]` だけなので、first の `⌥]` に戻るのはこの入力だけ）、cmd のキーがあっても first に戻すと K-texts-rebind の line 34（`/  ⌘G` で、括弧の ⌘G と 2 度出る）。updown の first への戻りを「上 下」にすると K-texts-updown の line 16（`← j`）。標準エラーの path= で制御文字を `\u{XX}` にしないと K-errors-stderr の line 1（制御文字がそのまま出る）、`shown` で出すと同じ line 1（40 字で切れる）。どちらも K-errors は緑。1 字のスカラーの数の確かめを外すと K-errors と K-errors-stderr の line 12（board.scrollStart の bad-chord が出ない）、4 つまででなく 3 つまでにすると同じ 2 つの line 13（board.scrollEnd も bad-chord になる）。`shown` で `\u{XX}` の途中で切ると K-errors と K-errors-stderr の line 10（`bbb\u{…`）。ふつうのファイルかの確かめは守りの重ねで、場所での確かめ（stat）だけ、記述子での確かめ（fstat）だけ、`O_NONBLOCK` だけのどれを外しても、big・fifo は `unreadable` のまま（見える赤は無い。fifo は O_NONBLOCK で開けば待たず、読んだ 0 バイトが JSON にならない）。stat の確かめと `O_NONBLOCK` の両方を外した時だけ、fifo の起動が開くところで待ち、20 秒の時間切れで赤になる（files の段の 1 つ）。`actsInField` のマウスの形の守り（`isPointer`）を外すと、T18 が K-table の比べる行の 188 番目（ファイルの 189 行目。pointer.jump の KEYLABEL に `field='⌘クリック'` が付く。190 行目の pointer.zoom も同じだが、T18 は最初の違いで止まる）で赤。statedir の確かめだけが捕まえる壊し（keys.json を読まない時だけ `KEYMAP read=off path=-` をもう 1 行出す）は、T18 の statedir の段で赤（`stderr's KEYMAP lines are [... 2 行]`）。errors の段は read=ok なので緑のまま。K4c（K4b のレビュー）も、直しを 1 つずつ外し、keys.json の段の 1 つだけを流して見た。bad-chord の文で、マウスの操作の形の文を外す（キーボードの文になる）と K-errors の line 15（pointer.jump。K-errors-stderr も 15 行目が違うが、T18 は K-errors で止まる）、キーボードの操作の文を外す（前の「キーとして読めません」に戻る）と K-errors の line 10（legend.open）。並びの最初でなく最後の読めないキーを名指すと K-errors の line 15（`cmd+wheel` を名指す）。キーボードの操作にマウスの形を読めないキーとする確かめを外すと K-errors の line 10（legend.open の bad-chord が出ず、tag.next の行が来る）。クリックの ⇧ も pointer-mods にすると K-pointer-forms の line 2（`cmd+shift+click` を名指す）、⌃ をクリックだけで見ると K-texts-fieldnamed の line 2（pointer.zoom の pointer-mods の行が出ない）。構成図の拡大の道で縦の量を見ないと、K-pointer の横だけの回しの行が `x=0.0 -> 0.0`（送られない）で赤。拡大の道の `.began`・`.mayBegin` での `scrollAxis`・`zoomAcc` の消しは、T18 が段階（phase）の付いたホイールのイベントを渡さないので見えない（試験の空きだった。K6 からは、消すかどうかを `SpecCanvas.wheelWay` が決め、T18 の 16 の表で見える。下の K6）。ソースの決まりは、run-verify を読み込んでファイルを変えずに確かめた。`.flags` か `CGEventFlags` の型（と見本）を外すと、植えた行（`let f = event.flags`・`let f: CGEventFlags = []`）は見つからず、許す行が使われずに残る違反（`allowed line not used`）だけになる。許す行の 1 つを外すとその行が違反になり、T18 15 も無くなった行を出す。許す行を 1 つ足すと（足した行を植えても決まりは 0 件のまま）、T18 15 が足した行を出して赤。`.characters` の型（と見本）を外すと、自己確認が Swift の書き方の見本（`e.characters(byApplyingModifiers: [])`）を見つけられず赤。K5 も、直しを 1 つずつ外して見た。構成図の選ぶヒントを表から作らず前の文字に戻すと、T18 が K-probe の line 91（board.pick に印が無い。K-text は既定のキーなので同じ文字で緑）。上下の first への戻りを外すと、K-texts-fallback の line 28（ヘルプの 04 が `—`。board.pick も同じ `cursorUpDown` を使う）。上下のキーが 1 つも無い時にヒントを出さないこと（`boardPick` が nil）は、どの起動にも上下のキーを消した入力が無いので見ていない（試験の空き）。ホイールのイベントの場所を画面の点にすると、K-pointer の最初のホイールの行が `at=(325.0, 301.0) not p (325.0, 395.0)` の形で赤（窓の原点の分ずれる）。横の回しの前に左端へ戻すのを外すと、K-pointer の横の行が `x=32.5… -> 48.5…`（p を軸にした拡大で右へずれた所から）で赤。K6 も、直しを 1 つずつ外して見た（ホイールの行き先は `SpecCanvas.wheelWay` の表、T18 の 16 の K-wheel）。K4c の形（縦の量があれば、向きを決める前に拡大の道へ入る）に戻すと、K-wheel の line 3（cmd-pad 2 で向きが決まらず `axis=-`。続く dy=0 のイベントが横に固定される）。始まりでの向きの消しを横に送れる時だけにすると、line 30（pad-narrow 1 が `axis=v` のまま）。`.mayBegin` を始まりと見ないと、line 9（cmd-pad-sideways 1 に `reset` が無い）。慣性の `.cancelled` を終わりと見ないと、line 28（pad-cancel 3 が `axis=v` のまま）。横の向きでも ⌘ で拡大すると、line 10（cmd-pad-sideways 2 が `zoom`）。`scrollWheel` が答えを使う 2 行（`scrollAxis = w.axis`・`if w.begins { zoomAcc = 0 }`）は、T18 が phase の付いたイベントをビューに渡さないので見えない（試験の空きだった。K7 で閉じた。下の K7。phase から始まり・終わりを読むのは `wheelWay` の中なので、表で見える）。T18 15 を並びで比べると、自己確認の「2 行を逆の順」で赤（`more [], missing []`）。数を見ずに集合で比べると、「1 行を 2 回」で赤（多い 1 回が出ない）。ソースの決まりに足した 4 つの型は、run-verify を読み込んでファイルを変えずに確かめた。どれも、植えた見本の行を 1 件ずつ見つけ（`GetCurrentEventKeyModifiers`・`forKey:"keyCode"`（空白なし）・`forKey: "characters"` も）、型だけを外すと自己確認が「19 sample lines for 18 patterns」で赤、型と見本を外すと植えた行は 0 件（見つからない）。今のソースは 0 件。K7 も、直しを 1 つずつ外して見た。慣性の始まり（`.began`）でも向きを消すと、K-wheel の line 7（cmd-pad 6 の mbegin に `reset`）。⌘ をイベントごとに読む形（K6 の形。拡大を向きと一緒に決めない）に戻すと、line 3（cmd-pad 2 が `axis=v`）。拡大の行き先を残したまま、⌘ をイベントごとに読むと、line 23（cmd-let-go 3、⌘ を離した change が `vertical`）。拡大の動きの慣性も拡大すると、line 7（cmd-pad 6 の mbegin が `zoom`）。`scrollWheel` が答えの行き先を `scrollAxis` に残さないと、K-pointer の `cmd+changed-sideways` の行が無い（横の位置が動く）。始まりで `zoomAcc` を消さないと、K-pointer の 2 つ目の `cmd+changed` の行が無い（0.9 + 0.2 で `120 -> 130`）。ホイールの 1 目盛りも `zoomAcc` にためると、K-pointer の `cmd+down` の行が無い（端数 0.2 に飲まれて `120 -> 120`）。K6 で空きだった `scrollWheel` の 2 行（`scrollAxis = w.axis`・`if w.begins { zoomAcc = 0 }`）は、T18 の 14 が phase の付いたイベントをビューに直に渡すので、今は見える。K7b も、直しを 1 つずつ外して見た。構成図でないページで z を縦として読まないと、K-pointer の `VERIFY pointer off-board moved=10.0` の行が無い（拡大の道に行き、縦に送られない）。ホイールの 1 目盛りで `zoomAcc` を 0 にしないと、K-pointer の `cmd+changed-after-notch` の行が無い（0.2 + 0.9 で 1 段上がる）。forKey の型の `\s*` を ` *` に戻すと、自己確認が赤（タブを入れた見本 `forKey:\t"specialKey"` が見つからない） |

### 5.11 L5（チャットの送信。12 章）

| # | コマンド | 期待 |
|---|---|---|
| L5-1 | `pytest(jui_tools: test_viz_review_send.py)` | 失敗 0。12 の 6.10 の C1〜C12 と、共有の事例（`review_send_cases.json` と `chat_send_cases.json`） |
| L5-2 | `test_viz_plugin.py`・`test_viz_attachments.py`・`test_viz_codex_history.py`・i18n の試験 | 変えずに緑（`test_viz_attachments.py:288` と `test_viz_codex_history.py:268` は変えない。12 の 6.6） |
| L5-3 | プラグインの写し | `channel.py` が 2 か所で 1 バイトずつ同じ。`VERSION` が `"4"`、プラグインの版が `1.6.0` |
| L5-4 | `git grep -n "a confirmation before every send"` | 0 行 |
| L5-5 | レビューの送信 | 動きが変わっていない（digest・結果・HEAD・SENDER・ログ・履歴の source。12 の 11.2） |

### 5.12 V6（チャットの欄。12 章）

| # | コマンド | 期待 |
|---|---|---|
| V6-1 | ビルド | 通る |
| V6-2 | `python3 tools/run-actions.py` | V4-1 のとおり。レビューの `ACTION` の行はバイト列まで同じ |
| V6-3 | `python3 tools/run-chat.py` | 12 の 8.5・8.6 の場合が全部 `CHAT CHECK OK <場合>`、最後に `CHAT ALL OK` |
| V6-4 | `python3 tools/check-verify-fixtures.py --cases <ツールチェーンのチェックアウト>` | `OK: 2 file(s) byte-identical`（L5 が入るまでは `CANNOT ATTEMPT` か差。12 の 0.5） |
| V6-5 | `grep -n 'method: "POST"' Sources/*.swift` | 1 行（`vizPost`） |
| V6-6 | `grep -n -E 'runTool\|posix_spawn\|Process\(' Sources/Chat*.swift` | 0 行 |
| V6-7 | `grep -n -E 'NSPasteboard\.general\|NSPasteboard\(name:' Sources/Chat*.swift` | 4 行（`chatCopy` の中の general、入力欄の `paste(_:)` の上書きの general（J2）、シナリオの `NSPasteboard(name:)` が 2 つ（試験の名前付きの pasteboard を作る `namedPasteboard` と、J2 の貼り付けの手順 `pasteFrom`）。`grep -n 'NSPasteboard'` は 18 行で、ほかは型の名前だけ。12 の 9.2） |
| V6-8 | `grep -n -E 'keyCode\|charactersIgnoringModifiers' Sources/Chat*.swift` | 0 行 |
| V6-9 | `grep -n 'time.sleep' tools/run-chat.py` | 0 行 |
| V6-10 | 名前の確かめ（10 の 2 章。絶対パスを含む） | 0 行 |
| V6-11 | 既存の画面が変わらない | V3-14 と同じ確かめを、欄を閉じたまま |
| V6-12 | 待機の CPU（V4-9 と同じ測り方。設計者が行う） | 欄が閉じていて見張りが無いとき、前後の差が 0.02 ポイント以内 |
| V6-13 | 静止画（12 の 8.7） | 12 枚（1〜3・5〜13。4 は欠番。I9 で 8 を、J1 で 9・10 を、J2 で 11・12 を、I12 で 13 を足した）を、暗い・明るいで（J1 の 9・10 は V6-18、I5 の 14・15・16 は V6-27） |
| V6-14 | `grep -n 'hasMarkedText' Sources/*.swift` | 1 行（`composing(_:)` の中。窓の受け口・`handleInput`・シナリオがそれを呼ぶ。12 の 5.2 の 4 の 1） |
| V6-15 | `python3 tools/run-chat.py T-AP T-AP-5` と `run-verify.py ui T18`（I9。12 の 12.6） | `CHAT CHECK OK T-AP`・`CHAT CHECK OK T-AP-5`、T18 OK。静止画 `CHAT-8-place`（暗い・明るい）。赤（1 つずつ外して最初の 1 行。c955621 で取った。行と番号は main 738378f の取り込みの前の物）: 確かめを通さずページの rel を足す → `T-AP place 10: … text="ab（… config/credentials.json"`、別のプロジェクトのタブを断らない → `T-AP place 11: … foreign=0 … note="足せる場所がありません"`、取り消しに 1 回分を積まない（`shouldChangeText`・`didChangeText` を通さない）→ `T-AP 4 undo [… ' web/src/helpers/EmailNormalizer.ts:6〜8']`、上限を見ない → `T-AP place 12: … refused=1 … note=""`、欄を開く時にフォーカスを入力欄へ移す → `T-AP place 1: … focus=chat`、ヘルプの行をキーが無い時も足す → T18 `K-text line 45: … got 'KEYTEXT help#24 — … 選んでいる場所をチャットの入力欄に足す'`。12-05 のレビューの直し: 字の形と色を付けない（文字列のまま入れる）→ `T-AP place 1 look: … font=Helvetica 12.0 fg=-`、押した時に前の知らせを消さない → `T-AP place 13: … note="長すぎて送れない（…）"`、帯に知らせを出さない → `T-AP 5, 6 band ["CHAT status 'config/credentials.json  ·  隠し'", …]`、上限を chatTextRefusal で見る → `T-AP place 14: … refused=2 … note="" … text="<channel あ…"`、知らせを notices の最初にする → `T-AP-5 place [… note="変更の後のファイルがあるチェックアウトが無いので、…場所を添えた…"]`、帯だけの形を断らない → `T-AP place 15: … note="" … text="band web/src/helpers/EmailNormalizer.ts:6〜8"` |
| V6-16 | J1: `python3 tools/run-chat.py T-MD-1 T-MD-2 T-MD-3 T-MD-5 T-MD-6 T-LK-1 T-LK-6 T-LK-7 T-LK-8 T-MN-1`（12 の 4.8〜4.10） | 全部 `CHAT CHECK OK`。T-MD-2 の `CHAT mdtime` の中央値が 10 ms 以内 |
| V6-17 | J1: `grep -n 'NSWorkspace' Sources/Chat*.swift` | 1 行（`MainController.chatOpenURL`。12 の 4.9） |
| V6-18 | J1: 静止画（12 の 8.7 の 9・10） | 返事の Markdown と、リンクの確かめの窓を、暗い・明るいで |
| V6-19 | J1: 赤になることの確かめ（1 つずつ外して、最初の赤の 1 行） | 整えない（平たい文字列に戻す）→ T-MD-1。表を平たくする → T-MD-1。http(s) 以外にも `.link` を付ける → T-MD-1。コードの字の形を外す → T-MD-1。揃えを無視する → T-MD-1。区切り線に「⸻」を残す → T-MD-1。窓を出さずに開く → T-LK-1。http(s) 以外も開く → T-MN-1 か T-LK。覚えた後も窓を出す → T-LK-1。違うホストの 1 行を出さない → T-LK-6。ポインタで URL を出さない → T-MD-1（`tips`）。文が同じでも組み立て直す → T-MD-2。J1b: 文の途中の「://」を scheme とみる・ホストの取れない文を同じとみる → T-LK-6。押しを `onLink` に渡さない → T-LK-1。太字を最初に出てくる文字に付ける → T-LK-6（`boxBold`）。読んだ後の文を chatClean に通さない → T-MD-5。注の前の改行・段落の終わりにリンクの種類を残す → T-MD-6・T-MD-1（`loose`）。prefs.json の `chatLinksOpenWithoutAsking` を読まない → T-LK-7。Force Click（`quickLook(with:)`）は手で確かめる（12 の 9.3）。J1c: 空になった升に段落を持たせない → T-MD-5（`cells=5`）。注の前の改行に `.toolTip` を残す → T-MD-6（`noteBreak`）。J1d: 表の最初の升の空を見ない・最後の升を `endCell` で閉じない → T-MD-5（`cells=5`）。リンクの文の中の改行にリンクを残す → T-MD-6（`kind=link`）。J1e: 改行を LF だけにする（`isBreak`）→ T-MD-6: md-note-2028 の終わった後が `ch=000A link=0 url=0 tip=0 kind=- after=plain`（期待は `ch=2028 … after=-`）。J1f からは、注と升の改行は `isParagraphEnd` で決まり、この赤では変わらない（書いている途中の行は期待のまま）。U+2028 がリンクの文から分けられずリンクの中に残り、手順 `noteBreak` も U+2028 を改行とみないので、それを飛ばして返事の頭の LF（見出しの行の終わり）を読むため。注の前を LF だけで見る → T-MD-6（書いている途中が `ch=000A`）。升の終わりを LF だけで見る → T-MD-6（升の中の `&#x2029;` が `ch=000A`）。押した部分だけで注意を決める → T-LK-8。J1f: U+2028 も段落の終わりとみる → T-MD-6（`&#x2028;` の返事の書いている途中が `ch=2028`、升の中は `after=block`）。つなぎを LF だけにする → T-LK-8（3 番目の部分 y が `lines=0`）。前向きのつなぎを外す → T-LK-8（6 番目の部分 x が `lines=0`）。メニューが押した部分だけを渡す → T-LK-8（メニューの「リンクを開く」が `lines=0`） |
| V6-20 | `python3 tools/run-chat.py T-IM-1 T-IM-8b T-IM-9 T-IM-10 T-IM-12 T-IM-14 T-IM-15 T-IM-16 T-IM-17 T-IM-18 T-IM-19 T-IM-20 T-IM-21 T-IM-22 T-IM-23 T-IM-24`（J2・J2b・J2c・J2g・J2i。12 の 8.6b） | 全部 `CHAT CHECK OK`、最後に `CHAT ALL OK` |
| V6-21 | `grep -n 'NSPasteboard\.general' Sources/ChatScenario.swift tools/run-chat.py` | 0 行（J2。試験は general を読まない・書かない） |
| V6-22 | `python3 tools/run-chat.py T-WH` と `run-verify.py ui T18`（I12。12 の 14.6。番号は main の V6-21（J2）の次） | `CHAT CHECK OK T-WH`、T18 OK。静止画 `CHAT-13-wheel`（暗い・明るい）。赤（1 つずつ外して最初の 1 行）: 24 pt の遊びを無くす → `T-WH line 9: … VWHEEL wh2-10 … sel=2 … draws=1`、動かさずに離した時も 1 番目を送る → `T-WH line 5: … VWHEEL wh12-up … sent=1 … panel=1`、取り消しを離したものとして送る → `T-WH line 24: … VWHEEL wh5-resign … sent=2`、Esc を構成図に渡す → `T-WH line 35: … VWHEEL wh7 … cards=3`（Esc が選択を外し、次の押しが選択なしの 3 枚になる。`T-WH ctx` も赤）、離しをキーの位置でなく文字で比べる（⇧ の有無で別のキーにする）→ `T-WH line 42: … VWHEEL wh8 open=0`（7 の `v` の離しが合わず V が押されたままになり、8 の押しで始まらない）、送った後に欄を閉じる（開かない）→ `T-WH line 15: … VWHEEL wh3 … panel=0`、送れない時も札を出す → `T-WH line 56: … VWHEEL wh10 open=1 cards=5 … beep=0`、文字を打つ欄で始める → `T-WH line 60: … VWHEEL wh11 … beep=2 … text="abc"`、閉じた後の離しで送る（設計者の足し）→ `T-WH line 32: … VWHEEL wh6-up … sent=2`、act の別のプロジェクトのタブの判定を通さず札を出す（I2f の後に足した 13）→ `T-WH line 52: … VWHEEL wh13 open=1 cards=3`（`T-WH 13 foreign ['0', '0', '0']` も赤）。ここまでの赤の行の番号は I12b の前の物（I12b で場面を足したので、14 より後の場面の行は後ろへずれた）。I12b（12-05 のレビュー）で足した赤: `LONG` で始めない → `T-WH pair [… VWHEEL lp-long open=0 cards=0 …]`、クリックで開いた欄も閉じる → `T-WH line 66: … VWHEEL wh16-click … panel=0`、向きだけで選ぶ（札の中を見ず、押した点から）→ `T-WH line 53: … VWHEEL wh14-upright … sel=5`。I12b の赤の行の番号は I12c の前の物。I12c（12-05 の再レビュー）で足した赤: 札の上のクリックを通す → `T-WH line 66: … VWHEEL wh22-click … sent=4`、最初の流れの wheelAt を外す → `T-WH a press with no pointer placed`、札が出た時に acceptsMouseMovedEvents を入れない → `T-WH line 4: … VWHEEL wh12 … moves=0`、閉じた時に戻さない → `T-WH line 5: … VWHEEL wh12-up … moves=1`、寄せた後の中心の代わりに押した点からの向き → `T-WH line 60: … VWHEEL wh15-moved … sel=1`。I12d（12-06 の 3 度目のレビュー）で足した赤: 食べる離しを 1 つの印にする（ボタンを覚えず、離しでだけ消す）→ `T-WH clicks [… 'wh24-lone passed=0 …', … 'wh25-right passed=1 …', 'wh25-leftup passed=1 …']`、右の押しを見ない → `T-WH line 71: … VWHEEL wh23-click open=1 cards=5 …`、右の離しを見ない → `T-WH clicks [… 'wh23-click passed=1 …']`、離しを食べない → `T-WH clicks ['wh22-click passed=1 …']`。I12e（12-06 の 4 度目のレビュー）で足した赤: 食べる離しの印を 1 つにする（左と右で上書き）→ `T-WH clicks [… 'wh26-leftup passed=1 …']`、そのボタンの次の押しで忘れない → `T-WH clicks [… 'wh27-handle passed=1 downs=2 ups=1' …]`。I12c・I12d・I12e の赤の行の番号は今（I12e）の物（I12d・I12e で足した場面は 22 より後なので、これらの行はずれない）。I12g（12-06 の取り込みのレビュー）で足した赤: 札の始まりで ⇧W・⇧S の送りを終えない → `T-WH line 148: … VWHEEL wh28-later open=0 cards=0 …`（`T-WH 28 page` も赤。札が PasswordStrength.ts で出て、時計を進めると EmailNormalizer.ts が開き、札も欄も閉じる。行の番号は I12h で 28 に `wh28-clock` を足す前の物）、タブの列のボタン 3 で札を閉じない → `T-WH line 154: … VWHEEL wh29-strip open=1 cards=3 sel=2 …`（`T-WH posts 4` も赤。離すと送る）。I12g の場面 28・29 は 21 と 13 の間なので、13 から後の行は I12g から後ろへずれた。I12h（12-06 の I12g のレビュー）で足した赤: タブの列のボタン 3 で札の上かどうかを見ない → `T-WH 30 strip ['CHAT wheel strip wh30-strip passed=2 tabs=5->4']`（札の下のタブが閉じる）。I12i（12-06 の I12h のレビュー）で足した赤（別の起動 `wh-btn`、場面 31〜33）: 食べる離しを事象の種類で覚える → `T-WH button` の `VWHEEL bt31-again open=0`（ボタン 4 の離しが食べられ、次の押しで札が出ない）、ボタン 3 の次の押しで印を忘れない → `T-WH button passed` の `bt32-next-up passed=0 tabs=3->3`（離しが食べられ、タブが閉じない）、ボタンのドラッグを札より先に構成図へ渡す（取り込み 8201285 の並び）→ `T-WH button` の `VWHEEL bt33-drag … sel=-`（札が選ばれない）。I12k（札の上のボタンの押し、場面 34・35）で足した赤: 札の外のボタンの押しを今までの形（キーの押しと同じ道）で扱う → `T-WH button` の `VWHEEL bt34-card … text="web/tests/unit/generated/register.branches.test.ts:18"`（札の下の行の場所が足され、`places=1`、離しも渡る）、ボタンの押しで欄を残さない → `VWHEEL bt34-card … panel=0`。試験の空き: ボタンに付けた時 |
| V6-23 | I9b・I9c: `python3 tools/run-chat.py T-AP-6 T-AP-7 T-AP-8 T-AP-9 T-AP-10`（12 の 12.7）と、T-AP・T-AP-5・C25、`run-verify.py ui T18 V2-38 V2-39 V2-40` | 全部 `CHAT CHECK OK`・`VERIFY TEST … OK`。T18 と V2-38 の期待は手で直した（K-1 と V2-38 の行）。赤（1 つずつ外して最初の 1 行）: ボタンでも選んでいる場所を使う（`chatAddPlace` が `at` を見ない）→ `T-AP-6 place 0: … text="x onSubmit（ios/Sources/VerifyApp/RegisterViewModel.swift:44〜73）"`。ポインタの道でファイルごとの確かめを外す（`chatContext` で pt がある時、`chatChecked` を通さず、集めた `root` と `files` をそのまま返す）→ `T-AP-6 place 14: … text="… deploy-credentials.json"`（T-AP-9 は緑のまま。根の違いは集める所で断るため）。`chatChecked` ごと外して集めた `x` だけを返す形では、`root` が無いので最初の押しから足せない（`place 0: adds=0 refused=1 … note="足せる場所がありません"`）。欄が開かないので、最初に出る赤の行はその前の確かめの `T-AP-6 pointer [… 'CHAT pointer b8 found=0 …' …]`（入力欄が出ていない）。タブの列の上のボタン 3 を受け口に渡す（`sendEvent` の `stripTakes` を外す）→ `T-AP-6 outs ['1', …, '1']`（続いて `7 tabs ['5', '5']`、断りが 1 つ増える）。I9c: レビューのページで断らない（`chatPointed` の `isReviewTab` を外す）→ `T-AP-10 place 1: … adds=1 refused=0 … text="docs/screens/json/register.spec.json:43"`（選んでいる札 1 枚目の場所が足される）。変換中のボタンの押しを受け口に渡す（`sendEvent` の `composing` を外す）→ `T-AP-10 outs ['1', '1', '1', '1', '1']`（続いて `place 0: … adds=1 … text="xあ PasswordStrength（…）"` と、変換が消える `marked []`） |
| V6-24 | `git grep -nw 'layoutManager' -- Sources ':!Sources/Chat*.swift'` と `git grep -nw 'layoutManager' -- 'Sources/Chat*.swift'`（`run-review.sh` が流す前に見る。注だけの行（`//` で始まる行）は数えない） | チャットの外は 0 行、チャットの中は 3 行（違えば `REVIEW FAIL` で止まる）。注だけの行を数えないのは、I9b の `ChatPlace.swift`・`ChatScenario.swift` の「layoutManager は聞かない」という注の 2 行が、使う所ではないため（main 32bb45c の取り込みの後）。理由: コードの欄の NSTextView に TextKit 1 の `layoutManager` を聞くだけで、その欄は TextKit 1 に替わり、`textLayoutManager` が nil になって `lineFrames` で落ちる（12-06）。`Chat*.swift` の 3 行（`ChatMarkdown.swift` の返事の表の高さ、`ChatPanel.swift` の新しいセッションの帯の文の 2 行）は、チャット自身の text view を TextKit 1 で組む所で、コードの欄とは別の view なので外す。ただし 3 行から増えたら赤にする（チャットの中で TextKit 1 を使う所が新しくできた時に気づくため） |
| V6-25 | I13（12 の 8.6c。番号は枝ごとに決めた V6-25）: `python3 tools/run-chat.py T-FO-1 T-FO-7 T-FO-1r T-FO-11 T-FO-16 T-FO-6n T-FO-13b` と V6-5〜9 の grep | `CHAT CHECK OK` が 7 行。V6-5〜9 の数は I13 の前と同じ（追う側は `Sources/Follow.swift`・`FollowScenario.swift` で Chat*.swift の外。`git check-ignore` は今ある `gitRead` を通す。T-FO は `time.sleep` を使わず、時計はシナリオの段で進める）。`layoutManager` は Chat*.swift の外で 0 行（5.3 の見ている所は TextKit 2 の断片だけで測る） |
| V6-26 | I5: `python3 tools/run-chat.py T-SL T-SL2 T-SL3 T-SL4 T-SL5`（12 の 15.5、03 の 15.6。番号は設計者が枝ごとに決めた物。V6-24 は linefr、V6-25 は I13） | `CHAT CHECK OK T-SL`・`CHAT CHECK OK T-SL2`・`CHAT CHECK OK T-SL3`・`CHAT CHECK OK T-SL4`・`CHAT CHECK OK T-SL5`。T-SL: `SLOTS s0`〜`s26` の行の欄が期待（run-chat.py に手で書いた表）と同じ、rows は送り先の一覧が描いた項目の文（I5b）、`SLOTS note` の文が順に 14 個（I5b で空の番号の文が 4 つ増えた）、断りと最後に書いたファイルの行が順に、帯の「入力中 · Esc で戻る」、送りが 2 回、slots.json の中身（6 番は読んだまま、8 番は落ちる。`at` は UTC の形）。T-SL2（I5b）: `SLOTS u0`〜`u18` の欄が期待（手で書いた表）と同じ、作業木の行の印・受け取れない・終わった・viz とつながっていない行（`~` の灰色）、`SLOTS note` の初めの 8 つ（空の番号と、移して前を替えた 1 文）と終わりの 2 つ（viz につながりません。）、⇧Q が待つものの無い時に `next none`、四角の 2 度目が `press 2 input`、最後に書いたファイルが開く・タブの列のクリックの後は `last moved`・z x c の後は開く、履歴が上限で `sendLeave taken=1`、偽の viz を PID で止めた間の `SLOTS offline` と `CHAT entry … state=failed code=viz-unreachable`、viz の足したプロジェクトが `SLOTS added project=c-wt/` の 1 行、slots.json（7 番は project が空、8 番は足したプロジェクト）。T-SL3（I5c・I5d）: `SLOTS v1`〜`v8` の欄が期待（手で書いた表）と同じ、`SLOTS last open=src/b.ts` があって `last moved` が無い、消えたセッションの灰色の行が「2 · B の作業（作業中）」より前、どこにも無い終わったセッションの灰色の行と文、`SLOTS offline` は最後の 1 行だけ（B の行で名前は fill）、viz が戻った後の「~2 · B の作業 — 終了している」、送りが `CHAT send refused code=cannot` の 2 行だけで `CHAT entry` が無い（v4b の後と v7 の後）、v2b・v2c・v3b の行が v2・v3 と同じ、v4b に「~6 · どこにも無い — 終了している」、v8 に「~2 · fill — 終了している」と最後の文「2 番のセッション（fill）は終わっています。」、slots.json の 9 番が (どこにも無い, nope)。T-SL4（I5d）: `SLOTS w1` が b-repo/ で送り先 33333333、`SLOTS offline` が「質問の作業 — viz とつながっていない」の 1 行、slots.json の 7 番が (質問の作業のセッション, A, 質問の作業)。T-SL5（I5d）: `SLOTS a1`・`b1`・`d1`・`c1` が b-repo/、`SLOTS offline` が 0 行 |
| V6-27 | I5: 赤になることの確かめ（1 つずつ外して、最初の赤の 1 行） | 1 つずつ外して、最初の赤（scratchpad の赤のスクリプトで、外したファイルは毎回バイトのまま戻し、最後にビルドし直した）: slots.json を書かない → V2-41 `V2-41-a: no slots.json`。I4 の切り替えを通らずすぐ読む → T-SL `s3: project cv-actions/ → b-repo/, pending b-repo/ → -`。2 度目の押しの時間を見ない → V2-41 `SLOTS line 31: expected … choose 1 … got press 1 input`（t0.7。I5b で前に行が増えて 31 になった）。navGen を見ない → T-SL `missing: SLOTS last moved`。送り先の一覧で選んだ時も q の直前に数える → T-SL `s2: now - → 1`。⇧Q が番号の無いセッションを飛ばす → T-SL `s16: now - → 3, target 22222222 → 33333333`。選んだ時に返事あり を消さない → T-SL `s19: replied - → 88888888`。断られても送ってページへ戻る → T-SL `s25: focus chat → code, typing 1 → 0`。キーが無くても番号の行を出す → T18 `K-text line 45: … help#23 — 番号のセッションへ…`（classic）。入力中の判定を外す → T-SL `s9: typing 1 → 0`。起動の時に四角を描かない → T-SL `s0: squares 6:idle → -`。I5b（e700de8 のレビュー。1 つずつ e700de8 の形に戻して、最初の赤）: 送れたかを履歴の数で決める（1）→ T-SL2 `u15: focus code → chat, typing 0 → 1`。今のプロジェクトの番号で待っている切り替えを残す（2）→ T-SL2 `u1: pending - → cv-actions/`。プロジェクトの無い番号で切り替えを落とさない（3）→ T-SL2 `u3: pending - → b-repo/`。viz につながらない時を前の形に（7）→ T-SL2 `u16` の行に「~2 · B の作業 — viz とつながっていない」が無い。四角のクリックで navGen を進める（8）→ T-SL2 `u10: page src/b.ts:1 → はじめに`。ページが出ても動いたと数えない（9）→ T-SL2 `missing: SLOTS last moved`。一覧の行に番号を描かない（13）→ T-SL `s2 rows`（`会員登録の修正（待機）|…`。前の形の rows は番号を自分で付け直していたので、これは緑のままだった）。I5c（I5b のレビュー。1 つずつ前の形に戻して、最初の赤）: 空の番号を数えない（1）→ V2-41 `SLOTS line 55: expected … choose 1 … got press 1 input`。切り替えを落としても灰色の行の待ちを残す（2）→ T-SL3 `offline` に B の行が 2 回。移す時に作った行のプロジェクトを持たせる（3）→ T-SL3 `slots.json` の 9 番が cvtest000001。時計の回を包まない（5）→ T-SL3 `v1: page src/b.ts:1 → はじめに`。組み立ての答えを包まない（5）→ 同じ。消えたセッションを前の形で（6）→ T-SL3 `v2 rows`（`~1 · セッション — 終了している` が B の行の後）。プロジェクトを先に見る（7）→ T-SL3 `v3 rows`（どこにも無いの行が無く、プロジェクトの無い文）。履歴の名前を見ない（13）→ T-SL3 `offline`（`B の作業 — viz とつながっていない`）。I5d（I5c のレビュー。同じく 1 つずつ前の形に戻して、最初の赤）: 割り当てがチャットの行から取る（1）→ T-SL4 `slots.json 7` の project が cvtest000002。終わった行を 1 回だけの写しに入れる（2）→ T-SL3 `v2b rows`（`~1 · セッション — 終了している`）。帯の文が履歴を飛ばす（3）→ T-SL3 `v8 note`（`2 番のセッション（B の作業）は終わっています。`）。`offlineTarget` を viz に届いた作り直しの時だけ消し、送る道で状態を見ない形（I5c の 8）→ T-SL3 `send`（`CHAT entry … state=posting`。v4b の後の送り）。灰色の行の待ちを消す道を 1 行ずつ外す（5。selectProject・時が来た時の一覧の下・cancelSwitch）、viz が戻っても行を作る形 → どれも T-SL5 `offline`（`B の作業 — viz とつながっていない` の 1 行）。赤にならない形: `setFocus` の後の入力中の確かめだけを外す（first responder の見張りが同じ確かめを呼ぶので、表示は付く。守りとして両方残す）。静止画: `CHAT-14-slots`・`CHAT-15-typing`・`CHAT-16-slots-gone`（暗い・明るい。12 の 8.7 の 14・15・16。番号は main の I12 の 13 の次。16 は I5c で、選んでいる番号が終わった時の四角。I5b で、終わった 4 番の四角の数字をコメントの色のまま描くようにした）。I5b で足せなかった試験は無い（⇧Q の待つもの無し・作業木・受け取れない・viz の足したプロジェクトは T-SL2）。<br>試験の空き: 本物の窓が前にあるかどうか（シナリオでは前にあるものとして扱う）。返事あり の、窓が後ろにある間は消えないこと。四角のクリックは T-SL2 の手順 `square` でクリックの道（`onPress`）を直に呼んで見る（2 度目は入力欄、q の数え、返事あり を消す、ダブルクリックでも最後に書いたファイルを開く）。マウスの事象は作らない。四角のツールチップの文。警告音そのもの（数で見る）。I7 の話す印は手で立てる（I7 が入るまで、その印を立てる道は無い）。classic で keys.json から番号のキーを付けた時の動き（fps と同じ道を通る）。slots.json の一時ファイルの作り方（places.json と同じ関数）。 |
| V6-28 | I6: `python3 tools/run-chat.py T-SB C25`（12 の 16 節、03 の 15.8。番号は前もって決めた物）と `python3 tools/run-verify.py ui V2-43 V2-38 T18`。赤になることの確かめ（1 つずつ外して、最初の赤の 1 行） | `CHAT CHECK OK T-SB`・`CHAT CHECK OK C25`、V2-43・V2-38・T18 が OK。T-SB: `BOARD <tag>` の行（開いているか・選んでいる行・一番上の行・知らせの行・行・first responder）が期待（run-chat.py に手で書いた表）と同じ、`SLOTS s1`〜`s10` の欄、`s11` と `s12` が警告音の数のほかは同じ、受け口の行・閉じた理由・`release none`・`SLOTS choose`・断り・帯の文の行が順に、⇧W の送りの止まった行（`CHAT nav sel=`）が開いたページと同じ、2 つ目の run（`sb2`。`overlay.assign2` を外した keys.json）で ⌥2 が何も決めず、一覧が開いたまま、`SLOTS` の行が同じ。<br>赤（scratchpad の赤のスクリプトで、外したファイルは毎回バイトのまま戻し、最後にビルドし直した）: 離しで閉じない → V2-43 `line 7: expected 'BOARD close why=release focus=nav', got 'VSBOARD 3-up HOLD up session.board'`、T-SB `t2-closed: (1, 5, …)`（一覧が出たまま）。離しを一覧に結び付けない（離しで今出ている一覧を閉じる）→ T-SB `missing: BOARD release none`（選んで閉じた後に開いたプロジェクトの一覧を閉じる）。factory を出す → T-SB `t1` の行に `5\|工場\|待機\|nonexistent-f\|`。番号の順にしない（10 から 1 へ）→ V2-43 `line 2: … got … rows=["0\|設定の画面\|—\|\|","3\|別の作業\|—\|\|","1\|会員登録の修正\|—\|\|"]`、T-SB `t1` の行が 6・4・2・1 の順。⌥ 数字が今の送り先に割り当てる（`slotAssign(n)`）→ T-SB `t5-a` の知らせ「B の作業 を 1 番から 3 番に移しました。」。開いた時の first responder を覚えない（`closeOverlay` の focus の値の戻しだけ）→ T-SB `t8-rail: (0, 'nav')`（`setFocus(.rail)` で入った時も、`closeOverlay` は code でない focus を左の一覧へ戻すので、クリックで入った時と同じく nav になる）。つながらない時に slotState を使う → T-SB `t10-offline` の行の状態が全部「終了」。⌥ 数字が数字に落ちる（`KeyMap.hit` の ⌥ の時の除きを外す）→ T-SB `u-opt2 (0, 'nav')`（⌥2 が overlay.slot2 になり、2 番を選んで一覧を閉じた）。開く時に送りを終えない → T-SB `t9 run ['jui.config.json'] ['web/src/helpers/PasswordStrength.ts']`（開いたのは送りの始めのファイルのまま）。<br>試験の空き: 0.25 秒の長さと、日本語の入力（ローマ字・かな）が入っている時の Tab の押し続け（受け取りの時に依頼者の Mac で。I-fps-design 5.3）。ポインタを置いた行の選びは、一覧の tracking の持ち主の `mouseMoved` に作った事象を直に渡して見る（窓とポインタは使わない）。静止画は一度も読めていない時の形だけ（状態の語の色・一番上の行・知らせの行は行の文で見る）。classic で keys.json から session.board を付けた時の動き（fps と同じ道を通る）。<br>I6b（I6 の動きのレビューの直し）: T-SB に 3 つ目の run（`sb3`）と 4 つ目の run（`sb4`）を足した（12 の 16.1 の 13・14）。`sb3`: ⌥3・⌥7 で割り当てた後に、4（終わったセッション）と `e`（どのプロジェクトにも無いセッション）で選んで閉じると、帯（`CHAT status`）は選んだ時の文。`sb4`: 左の一覧から Tab を押したまま ⌥A で `TAP focus.next; TAP review.approve`（決めた数 0 → 1、フォーカスは code）、コードの欄からは `TAP focus.next` だけ（決めた数 1 のまま、フォーカスは rail）。赤（scratchpad の赤のスクリプトで、外したファイルは毎回バイトのまま戻し、最後にビルドし直した）: 選んで閉じる時に割り当ての文を帯に回す（`sessionBoardNote?.band = false` を外す）→ T-SB `v status ["CHAT status 'はじめに  ·  3 番に 質問の作業 を割り当てました。'", "CHAT status 'はじめに  ·  7 番に 許可の作業 を割り当てました。'"]`。押されたキーを押した時の文脈で引く（`KeyInput` の 2 か所の `again` の早い戻りを外す）→ T-SB `w decided ['CHAT review decided=0 focus=nav', 'CHAT review decided=0 focus=code', 'CHAT review decided=0 focus=code', 'CHAT review decided=1 focus=rail']`（左の一覧からは効かず、コードの欄からは右の欄へ移った後に効く）。<br>試験の空き（I6b）: 送信やマージの準備中に組の待ちをほかのキーで終えた時の引き直し（`busy` の道。V2-38 の純粋な場面は 1 つの文脈なので、行は前と同じ）。Tab 以外の keys.json の組。 |
| V6-29 | I10: `python3 tools/run-chat.py T-FD`（12 の 17）と `run-verify.py ui T18 V2-44`、赤になることの確かめ（1 つずつ外して、最初の赤の 1 行） | `CHAT CHECK OK T-FD`、`VERIFY TEST T18 OK`・`VERIFY TEST V2-44 OK`。T18 の期待は手で直した（K-table・K-fps-table の feed.toggle の行）と foreign-actions.txt。赤: 1 つずつ外して、最初の赤（scratchpad の赤のスクリプトで、外したファイルは毎回バイトのまま戻し、最後にビルドし直した。main 0f5d2a0 を取り込んだ木）: 土台を作らない → T-FD `line 1: expected 'FEED f0 …' got 'FEED event n=7 word=許可待ち front=1 closed=0'`。つながり直しで土台を作り直さない → T-FD `line 21: expected 'FEED f11 …' got 'FEED event n=3 word=回答待ち front=1 closed=0'`。番号の無いものも出す → T-FD `line 6: expected 'FEED f4 …' got 'FEED event n=9 word=作業が終わった …'`。チャットの欄で前で見ているセッションにも作業が終わったを出す → T-FD `line 5: expected 'FEED f3 …' got 'FEED event n=1 word=作業が終わった front=1 closed=0'`。跳んでも行を残す（slotChoose の先頭・chatPickTarget・行のクリックの 3 か所の外しを外す。slotChoose の先頭だけでは chatPickTarget が外すので緑）→ T-FD `line 26: expected 'FEED f13 rows="1 · …"' got 'FEED f13 rows="1 · … | 3 · 質問の作業 回答待ち@1.00"'`。断られた時も行を消す → T-FD `line 28: expected 'FEED f14 rows="1 · …"' got 'FEED f14 rows="" place=none …'`。裏でもためずに出す → T-FD `line 42: expected '… front=0 …' got 'FEED event n=1 word=作業が終わった front=1 closed=0'`。ホバーで止めない → V2-44 `line 31: expected 'VFEED hover-5s rows="2 · … | 1 · …@0.50"' got 'VFEED hover-5s rows="" place=none'`。離れた時に 6 秒から数え直す → V2-44 `line 32: expected 'VFEED hover-off … 1 · 会員登録の修正 作業が終わった@0.50' got '…@1.00'`。点滅が作り直しで消える → T-FD `line 4: expected 'FEED f2 … flash=2' got '… flash=-'`。足し直しで幕の上に出る → V2-44 `line 22: expected 'VFEED overlay under-scrim=1 under-list=1' got 'VFEED overlay under-scrim=0 under-list=0'`。 I10b（レビューの直し。1 つずつ直す前の形に戻して、最初の赤）: 列が縮んでも止まりを解かない → V2-44 `line 43: expected 'VFEED hover-shrunk paused=0 hidden=0', got '… paused=1 …'`。作業が終わったも土台が無ければ出さない → T-FD `line 57: expected 'FEED event n=8 word=作業が終わった …' got 'FEED f29 rows="まだ通知はありません@1.00" …'`。「通知」の文字がクリックを受ける → V2-44 `line 50: expected 'VFEED head-hit=handle', got 'VFEED head-hit=NSTextField'`。作り直した四角に脈を付け直さない → T-FD `line 4: expected 'FEED f2 … flash=2' got '… flash=-'`（flash= は脈が層にある四角）。 |
| V6-30 | I7（押している間話す）: `python3 tools/run-chat.py T-TK T-TK-c T-TK-none T-TK-404 T-TK-unknown T-TK-wait T-TK-wait2 T-TK-5 T-TK-10 T-TK-11 T-TK-12 T-TK-13 T-TK-14 T-TK-16 T-TK-17 T-TK-r1 T-TK-r2 T-TK-r3 T-TK-r4 T-TK-r5 T-TK-r6 T-TK-r7 T-TK-r8`（12 の 18.5）と C25（`c25hold`）、赤、重さ | 全部 `CHAT CHECK OK`。赤（1 つずつ外して最初の 1 行。外したファイルは毎回バイトのまま戻し、最後にビルドし直した）: 添える場所を押した時の物にする → T-TK の mine が onSubmit。setText → tk3-undo が「abc\\n途中まで」。same-pending を見る → tk9t-up sent=1。離れた時に取り消さない → tk6r-away sent=1。posting で待たずに断る → tk9b-up waiting=0。タイマーを残す → T-TK の idle が timers=1。slotPress の断りを外す → tk12-5 refused=1（空いている番号の道に入る）。`slotChoose` の頭の断りは守りで、外しても赤にならない。離しの読みを外す → tk7t-085 run=1。`KeyInput.lost` の押しを外す所を外す → tk7t-again run=0。切り替えを済ませない → tk12n-up の送り先が A。源を覚えない（`refusedHolds` に入れる所と `talkRelease` の源の確かめは互いの守りなので、両方を外して 1 つの赤）→ tk18-b4-up run=0。改め 3: 3-1 tkr1-down に変換中の文と警告音、3-2 tkr2-esc run=0、3-3 2 回目の target now が SID、3-4 tkr4-sent に送り先が無い、3-5 帯が「→ 工場 · 離すと送る」と待ちの cannot、3-6 tkr6-05 で lost。改め 4: 3-7 tkr7-2 run=1、3-8 tkr8-05 で許可を聞く、3-9 帯が「離すと送る」、3-10 opens が 1 と 2（3-7・3-10 は台本の口の順と dropAt を外した物。本物の口はビルドと weak のリンクだけを確かめる）。重さ（i13a-measure.py の形 1、各 3 回。I7 の後 14aff43 と土台の main 0f5d2a0 を別の作業木でビルドした物。I13 の前の土台でそろえた。設計者の決め）: CPU の中央値 0.027%（後）と 0.037%（前）、メモリ 28.0 MB と 29.0 MB。差は CPU -0.010 ポイント・メモリ -1 MB で、目標（+0.03 ポイント・+5 MB まで）の中 |
| V6-31 | I4h: `python3 tools/run-chat.py C25`（12 の C25 の I4h の手順と行、03 の 2.5・15.4）と `python3 tools/run-verify.py ui V2-39`。番号は設計者が決めた物（V6-28 は I6、V6-29 は I10、V6-30 は I7） | `CHAT CHECK OK C25`、V2-39 OK。C25: `c25click` で a1 を開いた後に a2 の行をクリックすると `pages` が (0, 0) → (1, 0)、a2 の 5 行目から `[` で a1 の 1 行目（`caret` が `file|<a2>` の 1 行目・5 行目、`file|<a1>` の 1 行目）、`pages` が (0, 1)。`c25specback` で手順 `board` の後のページが `board|<spec>`、`[` で `file|<spec>`、`]` で `board|<spec>`（`pages` が (1, 0)・(0, 1)・(1, 0)）。V2-39: L6 のクリックの戻るが 1 つ（`L6-click` が `back=+3`、その後の同じ区間の数も 1 つずつ少ない。期待のファイルを手で直した）。<br>赤（scratchpad の赤のスクリプトで、外したファイルは毎回バイトのまま戻し、最後にビルドし直した）: 行の動作でも積む（`navSelected` の `.file` を `openFile(r)` に戻す）→ C25 `click history [(0, 0), (2, 0), (1, 1)]`（`[` の後の caret は a2 の 1 行目）、V2-39 `VFILES L6-click … back=+3 (in the output)`。戻るのファイルの項目を `openMaybeScreen` で開く → C25 `specback pages [(40, 'board|docs/screens/json/register.spec.json'), (40, 'board|…'), (40, 'board|…')]`（`[` で構成図がもう一度出る）。<br>試験の空き: クリックは V2-39 の `click()` と同じく、一覧の選択の変化と行の動作を直に呼んで作る（窓とポインタは使わない）。⌘クリック・ダブルクリック（`dbl`）と、行の動作だけが来る道（Return の item.open は `navRowShown` で開き直さない）は見ていない。差分の行（`.gitFile`）と変更の行（`.change`）は記録しない道のまま |
| V6-32 | I12m: `python3 tools/run-chat.py T-SL6`（12 の 3.2。番号は設計者が決めた物）、T-SL〜T-SL5 と T-WH も（送り先は I5 の番号と G にも効くため。最後の木で一式を 1 回） | `CHAT CHECK OK T-SL6`。欄を閉じたまま、(2) A の送り先を選んでから B へ替える → `SLOTS t3` の送り先は B のただ 1 つの送れるセッション（88888888）、⌥3 がそれを割り当て、開いた後（t4）も同じ。(1) viz の読みで B のそのセッションが終わり、B のもう 1 つ（D。それまで終わっていた）が送れるようになる → `t5` の送り先は D、⌥4 が D を割り当て、開いた後（t6）も同じ。(3) A の送り先を回答待ちのセッションにして閉じ、B へ替えて ⇧Q → 一回りの始まりは B の送り先の後ろ（「回答待ち 1 / 2」、33333333 を選び A へ。t7）。`SLOTS note` は 3 つ（3 番・4 番の割り当てと「回答待ち 1 / 2」）。赤（木の写しで 1 つずつ、最初の 1 行）: 今の形（b016134 の App・ChatPanel・ChatScenario）→ `T-SL6 t3: {'target': ('88888888', '11111111')}`（t5 は 88888888、t7 は 22222222、⌥3 の行が無い）。見張りの作り直しだけ chatOpen の後ろに残す → `T-SL6 t5: {'target': ('dddddddd', '88888888')}`（⌥4 は B の作業を 3 番から 4 番に移す）。プロジェクトの替わりの作り直しだけ残す → `T-SL6 t3: {'target': ('88888888', '11111111')}`（t7 は 22222222）。試験の空き: 閉じている間は描かないこと（作り直しが一覧・行・やりとりの列を描かない）は行で見ていない |
| V6-33 | 記録が古い時も、変わっていない実装のファイルの行を使う（02 の 6.9 の 2）: `run-verify.py model V1-84 V1-85` と、赤になることの確かめ | `VERIFY TEST V1-84 OK`・`VERIFY TEST V1-85 OK`（V1-84 は spec だけを変え、3 つのプラットフォームの記録が stale でも各部品の `VIMPL` が残る。V1-85 は web の RegisterViewModel.ts も変え、web のメソッド 3 つの行だけが消える。記録だけが知っている部品（helper:EmailNormalizer）は 6.9 の 1 が fresh だけなので無い。`_app` の記録は fresh のまま）。モデルの出力に `VIMPL` の行を足した（ほかの期待は順に当たるかだけを見るので変わらない）。run-chat の T-AP-10 は、カードの場所が spec の行だけなので変わらなかった。赤（今の形に戻す）: stale の run では使わない → V1-84 `VIMPL vm:onSubmit ios ios/Sources/VerifyApp/RegisterViewModel.swift:44-73` が無い |
| V6-34 | 一番上のアプリの名前を、プロジェクトのフォルダの名前に（03 の 15.4）: `run-verify.py ui V2-40` と、赤になることの確かめ | `VERIFY TEST V2-40 OK`。V2-40 の期待（-a・-b・-locked・-read）の `(root)` を、見出しはそのプロジェクトのフォルダの名前、`app=` は今のプロジェクトのフォルダの名前に手で直した。`JApp.name` を使う所は 6 つ（見出し・チェーンの頭・画面の一覧のアプリの行・AI の変更のまとまりの見出し・PLACES の app=・S2b）で、鍵には使っていない（places.json・prefs・タブは `app.dir`）。赤（今の形に戻す）: `(root)` → V2-40 `PLACES a0: … expected … head='repo/ ▾  repo  J' … got … head='repo/ ▾  (root)  J' … app=(root)`。 small-a-b（レビューの直し）: 名前はリポジトリの一番上のフォルダから取り、ほかのアプリの dir と同じ時はそのアプリを「<一番上の名前>/<dir>」と出す。`run-verify.py model V1-86`（作業木のフォルダの名前を web にし、一番上と web/ にアプリ。モデルの出力の `VAPPS .=web web=web/web`）と V2-40-a（second/ で開いた時の一番上のアプリは repo）。赤（今の形に戻す）: root の名前を使う → V2-40 `PLACES a11-second: … expected head='second/ ▾  second  J' … got head='second/ ▾  second/second  J' … app=second/second`。ぶつかる時の名前を付けない → V1-86 `VAPPS .=web web=web/web` が無い |
| V6-35 | I13w（03 の 15.7・15.6、12 の 3.1・3.2。番号は設計者が決めた物）: `python3 tools/run-chat.py T-FO-wt T-FO-1r T-SL2`、T-FO の残り・T-SL〜T-SL6・C15 も（送り先の印と番号の移る先が替わるため。最後の木で一式に入る） | `CHAT CHECK OK` が 3 行。T-FO-wt は worktree のセッションを追う形（移る・断る・待ちを消す）と印、T-FO-1r は wt のセッションの新しい断りの文、T-SL2 は初めて読むプロジェクトの印と、番号の最後のファイルが worktree の書き換えを選ばないこと。赤（木の写しで 1 つずつ外し、その場合を流した。最初に合わなくなった行）は報告に書く |
| V6-36 | later-a（I13・I10・I4h・I6 の小さい直しと、試験と文書の抜け。`build/reports/req/later-small.md` の A。番号は設計者が決めた物）: `python3 tools/run-chat.py T-FO-18 T-FO-19 T-FO-16 T-FD C25 T-SB` と `python3 tools/run-verify.py ui V2-44 V2-38`、`python3 tools/run-chat.py --stills` の 17。赤になることの確かめ（A1〜A6 の直しを 1 つずつ今の形に戻し、最初の赤の 1 行） | `CHAT CHECK OK` が 6 行、V2-44・V2-38 OK。T-FO-18: 追っている間の `feed.toggle`（perform）と見出しの「通知」の押し（`FOLLOW press … hit=feedButton class=none`）で追い続け、静かに出したページ（`navQuiet`。c5）でも追い続ける（A1）。T-FO-19: 一覧の番号で B のセッション → 3.1 の文で止まり、B に替わった後も文が残る。viz につながらない時に通知の行の 2 番 → 止まる（A6）。T-FD: 片方の列が隠れている時に頭を押して離すだけ → `FEED corner kept`（A2）。動かないポインタの下に行が出る → `FEED hover on`・`FEED paused=1`（A3）。C25: `c25screen2` の画面の行のダブルクリックで戻るは 1 つ（A4）、`c25diffrow` の作った回数が 1・0・1（A5）、`c25dbl`・`c25cmd`・`c25ret` でファイルの行のダブルクリック・⌘ の押し・Return でも戻るは 1 つ。T-FO-16: `laid` はページ全体で並べた行で数え、見えている行の 40 倍以内（頭から並べる形では約 12000 になり赤）。T-SB `sb4` の w3: busy の間に Tab の組を ⌥A で終える → `TAP focus.next; BUSY`、決めた数は 1 のまま。V2-38 の `pair-q`: keys.json で session.board を q に付けた組 |
| V6-37 | I-default（03 の 15.1）と I7 の帯の時計: `python3 tools/run-verify.py ui T18`、`python3 tools/run-chat.py T-TK T-TK-c`、`run-chat.py --stills`（暗い・明るい）。番号は設計者が決めた物 | `VERIFY TEST T18 OK`。K-preset の 2 行だけが替わる（`KEYPRESET launch-default=fps` と `KEYPRESET launch scenario=0 read=off -> fps from=default`）。シナリオの既定は classic のまま（出どころ `scenario`）なので、ほかの試験の期待は替わらない（classic を前提にした場面を試験の側で classic に書き直す必要は無かった）。README の「既定のキー」の冒頭と「キーの設定」の `preset` の行は「書かない時は fps です。」、見出しは `### fps（preset を書かない時）` と `### classic`（T18 の README の確かめは「（」の前で読むので替わらない）。帯の文は等幅の数字（`monospacedDigitSystemFont`、大きさは `Fonts.ui` のまま）で、黙っている間に毎秒の時計で幅と縁が揺れない。CHAT-30〜32 を暗い・明るいで作り直した（`build/shots`） |
| V6-38 | later-b（`build/reports/req/later-small.md` の B）: `python3 tools/run-chat.py T-FO-wt T-TK-band`、`run-chat.py --stills`（暗い・明るい）。番号は設計者が決めた物 | `CHAT CHECK OK T-FO-wt`・`CHAT CHECK OK T-TK-band`。赤（1 つずつ外して最初の 1 行。外したファイルは毎回バイトのまま戻し、最後にビルドし直した）: `cancelSwitch` の `followWant = nil` を外す → w10b want が残る（w11b も）。切り替えを断った時（`settleProject` の `switchBlocked`）の `followWant = nil` を外す → w12b want が残る。`followWantGo` の navGen の確かめを外す → w13b on=1（待ちが追い始める）。帯の右の欄の幅を引かない → `TALK bandbox board … clear=0`。どれも試験だけの直しで、コードの抜けは無かった。CHAT-30〜32 は右の欄の左に収まった形で作り直した（`build/shots`） |
| V6-39 | video（REC は紹介動画の撮影専用です。`tools/video-rec.py` の舞台（`build/video/stage`、HOME は `build/video`）でだけ流します（試験 T-RC は `build/chat` の中で流します）。送信は舞台の偽の受け口へだけ、マージは `REC.merge` の時だけ舞台の中で行います。利用者の状態のフォルダ・トランスクリプト・中継には触れません（状態のフォルダ・`--transcripts-dir`・`JUI_VIZ_HOME` のどれかを指さない起動は `REC refused not-isolated` で断ります）。紹介動画のコマを撮るシナリオ `REC` と舞台。`build/reports/video/capture-spec.md`・`capture-spec-p.md`・`capture-p-retake-1.md`。番号は設計者が決めた物）: `python3 tools/run-chat.py T-RC`。撮りは `python3 tools/video-rec.py tools/video-scenes/<場面>.json`（`--scale 1`、`--draw cache`、`--clock real` で替える。合否は終わりの値、数は `build/video/out/<場面>[-1x][-cache][-real]/stats.json`） | `CHAT CHECK OK T-RC`。a はケースのフォルダ `build/chat/rc-a` の中で流す REC（そこが sandbox）: `REC gate send=1 merge=no`、話した文が偽の受け口に 1 件届く（`CHAT send … spoken=1`）。`REC begin size=800x500`、`REC first frame` が 0 秒の手順（`REC hit move`）より前。events.jsonl の `place` 以外が手で書いた 17 行（種類・ラベル・x・y・ボタン。時刻は 0.15 秒以内）と同じで、そのうちボタン 1 を押したままの dur 0.3 の動きは fps 10 で 3 つ（404.44・415.56・420）、ボタンなしの dur 0.2 は 2 つ（430・440）。`REC hit` の view の種類が手で書いた 5 行と同じ。events.jsonl の `place` の行（出しているプロジェクトかタブが替わったコマ）が 2 行: 0 秒の `cv-actions/ · はじめに` と、s の押し続けを離した後のコマ（3.7）の `cv-actions/ · jui.config.json`（押し続けで木を下りた所が開く）。アプリの読むポインタが `REC pointer x=420 y=140`。T と s の押し続けの hold（0.7〜1.1 秒・1.1〜1.3 秒）、s 1.2 秒の繰り返しが outs.jsonl に 24 回（fps の繰り返しの設定から計算した数）。コマの数が 40（4 秒・10 fps）、PNG の名前が frames.jsonl の番号と同じ、f000000.png の IHDR が 800×500。b: sandbox が偽の受け口の置き場所を含まない REC は `send=0`、`TALK unsent why=outside-sandbox`、届いた物 0（a と同じ見方も通る）。c: `REC.merge: true` の舞台の中の REC は `merge=yes`、準備の `mergeConfirm`（レビューのページで全部を承認して押す）で `REC mergeConfirm button="マージする" enabled=1`、`ACTION merge dialog mode=run warn=-`、マージは実行しない。d: `REC.merge: true` でも sandbox がホームを含めば `merge=no`、確認の窓は `mode=disabled code=outside-sandbox`。赤（1 つずつ外してビルドし T-RC を流した。ファイルはバイトのまま戻した）: 0 秒の手順をコマの前に出す → a・b first frame。押下で先に取ったドラッグを分けない → a events。dur の分け方を 30 コマ/秒に決め打ち → a hits・events。`REC.merge` を読まない → c gate・dialog。ホームを含む sandbox の断りを外す → d gate・dialog。アプリのポインタの y を返さない → a・b pointer（y=360）。05 の 11.3 (a) の門から REC を外すと a が赤（`send=0`、届いた物 0）。断った警告音（main の前の直し 2.1）: a・b の手順に、はじめにのページで `v`（差分でないページの AI の差分の見た目の切り替え、0.22 秒）と、準備に `v` を 1 つ。`REC beep t=0.220` が 1 行（b は送れなかった話の 1.200 も）、beeps.jsonl が同じ行数、`REC end … beeps=1 prepBeeps=1`（b は beeps=2）。赤: `appBeep` から `recBeepHook` を外すと a・b の beeps が 0。エディタ（2.2）: 0.31 秒の ⌥E で `EDITOR plan beep` が 1 行、`REC beep` は増えない。赤: `openInEditor` のシナリオの守りを外すと `EDITOR plan` が無く、`REC beep t=0.310` が増える。d（2.3）: 確認の窓が `ACTION merge dialog mode=disabled code=outside-sandbox`。e（1.4、5.5）: `--state-dir`・`--transcripts-dir`・`JUI_VIZ_HOME` のどれか 1 つを付けない REC（3 つの形）は、どれも `REC refused not-isolated` で終わり、`REC begin`・`REC gate` は無く、--shots に何も書かない。赤: 断りを外すと `REC begin` が出てコマを書く。a・b（5.1）: env は video-rec.py と同じ形（`XDG_STATE_HOME` をホームの下、sandbox の外）で、a の門は `send=1`。赤: `XDG_STATE_HOME` を sandbox の下にすると a が `send=0` |
| V6-39 時計 | REC の時計（既定 `--clock step`）: 1 コマごとに 1/fps 進め、その時刻より前の手順を出し、時計を進めて時計の出来事（キーの受け口の inputClock・隅の通知の feed.clock・聞き取りの帯の秒・`uiTimer` のタイマー・窓の層の speed 0 と timeOffset）を出してから描く。T-RC a と、段 M の 3 場面（m-s15・m-s17・m-s18） | T-RC a の繰り返しの数・hold・コマの数・出来事の時刻（上）。m-s15 の d 1.2 秒の歩数が繰り返しの設定から計算した数と同じ、m-s17 で通知の行が薄れる途中が写る、m-s18 で帯の秒が REC の時計どおり（段 P の報告）。時計の一覧（REC の時計に通した物と本物のままでよい理由）は報告に付けた |
| V6-39 待つ | 本物の時間で待つ手順: `realWait`（決まった秒）・`settle`（プロジェクトの表・変更の一覧・AI の変更の読みが終わるまで）。コマを描く前の待ち（`recSettle`、プロジェクトの読み込み・AI の変更・レビュー・ページ・ファイルの読み・確認の窓の確かめ（`action`、確かめている…の間）が残る間、3 秒まで）は `REC end … waits= waitMax= waitOver=` と stats.json の `waits`・`wait_max_s`・`wait_over` | 撮りごとに waits と一番長い待ちを報告に書く。3 秒を超えると `REC wait over` で、video-rec.py はその撮りを不合格（終わりの値 1） |
| V6-39 中継を読む | 手順 `poll`（偽の受け口を 1 回読む。チャットのシナリオの poll と同じ）。偽の受け口の `--reply`・`--reply-after-gets`・`--deliver-after`（場面の `reply`・`replyAfter`・`deliverAfter`） | D16・D18・E21・B11 の撮りで、返事あり・番号の四角が読みの後に替わる（コマで見た） |
| V6-39 AI の変更を読み直す | 手順 `aiReread`: 変更の一覧を読み直し（60 秒の読みと同じ）、読み込んだプロジェクト全部の AI の変更を読み直して左の一覧を作り直す。`REC aiReread <プロジェクト>=<数> …` | A1 で変更の数が増える、D19c で書き換えが 1 番の AI の編集として読まれる（印）、E21 の q で開くファイルに AI の印（コマとログで見た） |
| V6-39 追う時の読み | 手順 `foTick`（⇧O の 2 秒のタイマーの 1 回）。撮りの中では追う読みは手順でしか進まない | D19c・E21 で `FOLLOW read` の後に差分のタブが替わる（ログとコマ） |
| V6-39 マージの門 | `REC.merge: true` の時だけ、mergeRoot を REC の sandbox にする（VMERGE と同じ決まり）。既定は送るだけ | T-RC c・d（上）。R10b の撮り（確認の窓を出して Esc） |
| V6-39 断った数 | 断った操作（警告音）を `beeps.jsonl` と `REC end … beeps= prepBeeps=` に書く。撮りの中の数を stats.json の `beeps` に | 撮りごとに 0（報告に書く）。1 つでもあれば video-rec.py はその撮りを不合格 |
| V6-39 準備 | 場面の `prep`: コマを撮らずに流す頭の手順。撮りの始めに `REC film` の行。最初のコマは準備の後の姿 | T-RC a の first frame（上）。撮りの PLACES の行（D15・D16 の page=file）をログで見た |
| V6-39 見本の引数 | `verify-fixture.py --name`（上のアプリのフォルダの名前、既定 repo）、`review-fixture.py --out <フォルダ> --repo-name <名前>`。舞台は sample-app・sample-actions・sample-review。舞台の写しの sample-review だけ、機能の枝の spec の長い notes を 1 回の文にして、そのコミットを作り手と日時のまま amend し、expect.json の id と、記録（verify の run・mutation）の入力にある spec の sha256 と `inputs.hash` を合わせる（`video-rec.py` の `shorten_review_note`。舞台の版 p3）。場面の `cleanWorktree`（R10b）: その撮りの間だけ、舞台の写しの worktree の未コミットの変更を外し、撮った後にバイトのまま書き戻す | 舞台で Tab の一覧・上のアプリの名前が sample-* で出る（コマ）。R10a のレビューのページで記録が新しい（「（古い）」が無い、確認するコード 19 行と 3 つのまとまり、項目 5 件）。R10b の確かめで worktree-clean ok、撮った後の wt-feat に未コミットの変更が戻る（git status）。review-fixture.py の既定の出力と試験の見本は変わらない（`git diff` に review-fixture.py の既定の出力の変更なし）。E21 の最後のカードが崩れない（コマ） |
| V6-40 | later-c（`build/reports/req/later-c-spec.md`、紹介動画の撮影で写った小さな直し）: C1 `run-verify.py model V1-87`（`HEADTITLETEST` で、手で書いたトランスクリプト 8 つの名前を読む）。C2 `run-verify.py ui V2-40`（VPLACES a に `a2-crumb`・`a4-crumb`・`a8-crumb`・`a20-notabs`。メッセージのページ（はじめに・タブがない・読み込み中…）は showTransient でいつもパンくずを空にする）。C3 `run-verify.py ui V2-46 T18`（V2-46 の行。T18 は、ヘルプの行の期待（K-text・K-fps-text・K-rebind・K-pointer・K-texts-* の 7 個とほかの 4 個、11 ファイル）を keys・タブ・desc の形に替え、`key_fill_compare`・`key_fill_self_check` もタブの形にした）。C4 `run-chat.py T-FO-1 T-FO-6n`（`FOLLOW state` の `first=`。m3 は同じファイルの作り直し（keep）でも残ること） | `VERIFY TEST V1-87 OK`（中継の包みの次の文・中継だけなら名前なし・custom-title が先・origin だけの中継も飛ばす・ふつうの文は今のまま・中継の後は tool_result・isMeta・peer・飛ばす頭を飛ばして打った文・中継の後が isMeta だけなら名前なし・中継の無いセッションでは最初の isMeta の「Caveat:」の行が今までどおり名前）。`VERIFY TEST V2-40 OK`（はじめにのページのパンくずは空、ページのあるプロジェクトに戻るとそのパンくず）。`VERIFY TEST V2-46 OK`・`VERIFY TEST T18 OK`。`CHAT CHECK OK T-FO-1,…`・`CHAT CHECK OK T-FO-6n,T-FO-14b`（追う時の git の差分の 1 行目は「作業ツリーの git の差分 — 追っている「<番号> · <名前>」が書き換えたファイル（ほかの編集も含む）」、番号の無い時は名前だけ。git の一覧から開く形の差分 m46 は今の文のまま。T-FO 6 の止まりは m46 の分だけ 1 つ増える）。赤（1 つずつ外し、外したファイルはバイトのまま戻し、最後にビルドし直した）: 中継の見分けを外す → V1-87 `not found: HEADTITLE a-relay-first.jsonl`。showWelcome の `updateCrumb` を外す → V2-40 `a4-crumb` が前のページのパンくず（a2 で前のページのパンくずが出るのを待ってから切り替えるので、待たない形では赤にならなかった）。追う時の 1 行目を渡さない → T-FO m1・n1 の `first=`。C3: keys の後のタブを空白にすると T18 の K-text line 28（help#01）と V2-46 の `rows=0`。レビューの直し: 中継の後の決まりを外すと V1-87 `not found: HEADTITLE f-relay-then-others.jsonl`、showTransient の updateCrumb を外すと V2-40 の `a4-crumb`。試験の空き: whoLine の viz の名前（トランスクリプトに名前が無い時）と、キーの欄の 45% の上限は、行で見ていない |
| V6-41 | later-d（`build/reports/req/later-d-spec.md` の D1〜D3。番号は設計者が決めた物）: `python3 tools/run-verify.py ui V2-45 V2-47` | `VERIFY TEST V2-45 OK`・`VERIFY TEST V2-47 OK`。V2-45（シナリオ VSCHEMA、D2）: fixture の docs/api/openapi.json（15 行目に Schemas の見出しと CreateUserRequest、5 行目に members の行と POST /members）と、同じ JSON を 1 行に 1 キーで書いた物（試験の間だけ書き換え、後でバイトのまま戻す）の 2 回。ページの表の ⌘クリック・右の欄の ⌘クリック・操作の b で、選ばれるのはスキーマの表（`schema:CreateUserRequest`）で、畳まれていた Schemas の節が開く。[ で POST /members に戻る。register の spec の POST /members の箱から b で POST /members の行に着き、2 秒後も動かない（覚えた選択を消してから、起動の直後と同じ形で）。期待は V2-45-shared・V2-45-split（手で書いた）。静止画 VSCHEMA-page。V2-47（シナリオ VSCREENSTEP、D3）: 画面の開き方が構成図の時、一覧の profile/profile_header の行で開くと profile の構成図で、タブの名前は「profile 構成図」、一覧の強調は profile。⇧K・⇧J は sub spec（type が screen_sub_spec）を飛ばす。期待は V2-47（手で書いた）。赤（1 つずつ外して最初の 1 行。外したファイルは毎回バイトのまま戻し、最後にビルドし直した）は次のとおり。リンクのスキーマの名前を外す → 1-page `sel=section:Schemas … schemas=folded`。表を開く（reveal）を外す → 1-page `shown=0 schemas=folded`。跳ぶ前の場所を覚えるのを外す → 1-back `sel=tag:members`。b の着いた行で操作を選ぶのを外す → 4-b `sel=tag:members`。sub spec を飛ばすのを外す → 6-J `title=profile 構成図`（profile から J で sub spec に移り、同じ profile の構成図に戻り続ける）。タブの名前の直しを外す → 1-sub `title=profile_header 構成図`。一覧の強調は、sub spec の構成図が親に直る時に、もう親の行へ移っていた（直しは要らなかった） |
| V6-44 | vim の配置と、続けて押すキー（03 の 15.11。計画の段階 1。番号は設計者が決めた物。V6-42・V6-43 は別の枝が使う）: `python3 tools/run-verify.py ui T18 V2-46`、`python3 tools/run-chat.py C25`（別のプロジェクトのタブで許す操作の一覧に 5 つ足した）、`python3 tools/keys-doc.py --check`、最後の木で一式を 1 回 | `VERIFY TEST T18 OK`・`VERIFY TEST V2-46 OK`・`CHAT CHECK OK C25`・`KEYS DOC OK`。classic と fps の期待のファイルの差分は、新しい操作 5 つの行（既定のキー無し）と、preset・大文字固定・繰り返しの一覧に vim と新しい操作が足された行だけ（グリッド・文言・印の文言は 0 行）。赤になることの確かめ（木の写しで 1 つずつ外し、ビルドして T18）: 待つ間に別の種類のページになった時の守りを外す・続きに無いキーを別の操作として読み直す・フォーカスが動いた時にやめない・窓を開く時にやめない・マウスの押しでやめない、のどれも T18 が赤。最初はマウスだけ緑だった（窓を通した押しの場面が無かった）ので、`KEYLIVE mouse` を足した。公開の前の見直しの直し（15.11・15.4。プロジェクトの切り替えをまたいで続ける・別のレビューに替わった時・待つ間に来た文・止まった行・keys.json どうしの重なりが先・半画面の高さでの数え方・使う人が開いたのでないページで切り替えを取り消さない）も、同じように 1 つずつ外して T18 が赤（14 個。`KeyMap.sameKeys`、`pageChanged`、入力欄でやめる、プロジェクトでやめない、番号の文、追う文、`fileStepStop`、重なりの順、`halfRows`、空の最終行、上の端にかかる行、隠れかけた行、先に配置を済ませる、`navQuiet`）。最初は `halfRows` と先の配置の 2 つが緑だったので、行の高さを 5 倍にした場面と、`gg` を描く前の場面に直した |
| V6-45 | emacs と wordstar の配置（03 の 15.12。計画の段階 2・3）: `python3 tools/run-verify.py ui T18 V2-46`、`python3 tools/run-chat.py T-TK-LK C25 T-TK T-WH`（話して送る操作と、よく使う文の札を、input.cancel のキーでやめる・別のプロジェクトのタブで許す操作の一覧）、`python3 tools/keys-doc.py --check`、最後の木で一式を 1 回 | `VERIFY TEST T18 OK`・`VERIFY TEST V2-46 OK`・`CHAT CHECK OK T-TK-LK`・`C25`・`T-TK`・`T-WH`・`KEYS DOC OK`。classic・fps・vim の期待のファイルの差分は、新しい操作の行（既定のキー無し）と、一覧が窓に入らない時の案内の行、input.cancel の印だけ（キーと文言は 0 行）。赤になることの確かめ（木の写しで外し、ビルドして T18 と V2-46。1 回のビルドで何個か外し、それぞれの期待の行が変わることを見た）: やめるキー（⇧ を押したまま・keys.json で替えた時に配置の既定の続きを外す・keys.json の続きが先・チャットの入力欄では文字のまま・話している間の帯の文のキー）、確認の窓の ⌘A、Ctrl を受けない操作（終了・エディタ）、Ctrl を押したままの 2 つ目のキー、入力欄のものになる Ctrl のキー、検索（続けて押すキーは全部で 1 回・クリックで続きが終わる・窓の Enter の後は窓から・最初に始めた場所・本文のスクロール・折り返す本文で同じ行へ戻る・横のスクロール・折りたたみ・矢印で戻る部品・縮尺が変わった後・作り直したページには戻さない）、1 画面送りで残る 2 行、タブの一覧（入れ替わったタブ・並び）、一覧の中の Ctrl-S・Ctrl-L、操作の無い Ctrl・⌥ のキー、keys.json で図だけに付けた Ctrl のキー、帯（0.4 秒待つ・出す）、低い窓のキーの一覧（送る・窓の大きさが変わった時）。どれも、外した所の行が変わって赤。見直しの前は、クリックの場面が数を手で増やしていただけで、戻る場面はスクロールも図も見ていなかった（外しても緑だった）ので、窓を通した押し・離れた行・折りたたみの中・横に広い構成図の場面に直した。折り返す本文は、一致が先頭の近くにある場面では外しても緑だった。測ると、6000 行の 3000 行目の一致からは、スクロールの数だけで戻すと一致の所に残るので、一致を途中の行にした。見ていない所: レビューのページで、下の欄の高さが違うカードの間を戻る時のスクロール。本物の macOS がアプリより先に取るキー（Ctrl と数字・Ctrl と矢印は、設定で macOS のものになっていることがある）は試験に出ない |

試験の空き（I9）: `breakUndoCoalescing` を外しても T-AP は緑のまま（`shouldChangeText` を通した挿入は、前後の打鍵とまとまらないため。守りとして残す）。取り消しの赤は undo を積まない形で見る。まだ試していない形: 名前だけ（実装のファイルが落ちて files が空）、spec の項目の題、表示できない名前で名前を落とす形（fixture にその場面が無い）。警告音そのものは聞かない（断りの数と帯の文で見る）。

赤になることの確かめ（J2。12 の 8.6b。木の写しで 1 つずつ外し、ビルドしてその場合を流す）: 上げに失敗した時に外さないと T-IM-9 が赤（attach-remove が無い）。tiff を png に替えないと T-IM-3（種類が `image/tiff`。J2b からは、4 つの種類でないので断られる）。画像のファイルと一緒に文も貼ると T-IM-4・5 と Finder の形（入力欄の文）。10 枚の上限を見ないと T-IM-6（11 枚目を断らない）、20 MB を見ないと T-IM-6（21 MB を断らない）。シナリオが general を使うと T-IM-14。画像でないファイルの URL があっても画像のデータを見ると Finder の形（アイコンが足される）。古い viz の断りで外さないと T-IM-10（attach-remove が無い）、画像を戻すと T-IM-10（画像が 0 枚でない）。画像と画像でないファイルの URL が混ざった時に文を貼ると T-IM-16。仕様 2.6 の赤「パスを出す（11）」は、パスを持つ所が無いので作らない（J-spec 2.4 の答え）。

赤になることの確かめ（J2b。12 の 8.6b）: 送っている間も足すと T-IM-17。種類を名前の拡張子で決めると・送る名前の拡張子を替えないと・拡張子の表で断ると T-IM-21。知らせと帯の高さに絵の列を入れないと T-IM-18。普通のファイルかを見ないと T-IM-22。unknown でも外すと T-IM-19。400 なら何でも古い viz と読むと T-IM-20。どれも赤になった。

赤になることの確かめ（J2c。12 の 8.6b）: 404 `no such attachment` を古い viz と読むと・添付のある 404 を何でも画像が無いと読むと T-IM-23。偽の viz が画像の行の前に空行を入れると T-IM-8b。どれも赤になった。

赤になることの確かめ（J2g。12 の 8.6b）: メニューの「コピー」・⌘C の `copy:` の平たい文・シナリオの ⌘C のどれか 1 つで U+FFFC を外さないと T-IM-24 の menu・copy:・cmd+c の行がそれぞれ赤。`chatBubbleCopyText` で外さないと 3 つとも赤。どれも赤になった。

赤になることの確かめ（J2i。12 の 8.6b）: 型の確かめを外して全部の型に平たい文を書くと T-IM-24 の rich の行。2 つの範囲を "" でつなぐ・最初の範囲だけにすると T-IM-24 の menu と copy: の行。手順の終わりで名前付きの pasteboard を片付けないと T-IM-24 と T-MN の released の行。どれも赤になった。

試験の空き（keys-c）: 欄を閉じるときに、戻す focus を隠す前に決めること（12 の 5.1）は、試験の窓が画面に出ないので、試験では見えない。赤の確かめも無い。

### 5.13 I（FPS の配置）

| # | コマンド | 期待 |
|---|---|---|
| I-1 | `python3 tools/run-verify.py ui T18`（03 の 11.2 の T18。I1 からは 17〜19 も。I1c からは texts の段に fps の 2 つの入力（13e `K-texts-fps-conflict.txt`・13f `K-texts-fps-updown.txt`）と classic の左・右の英字の入力（13g `K-texts-sides.txt`）も。入力の一覧は 03 の 11.2 の 13 にある） | `VERIFY TEST T18 OK` と `VERIFY UI OK 1`。3 回流して同じ |
| I-2 | K-2 と同じ（`./build.sh`、`model`、`ui`、R-12、`tools/run-review.sh --with-actions`、`run-actions.py`）と K-4（V2-16） | どれも緑。REVIEW の標準エラーの確かめは、シナリオの起動の 2 行（`KEYMAP read=off path=-`・`KEYMAP preset=classic from=scenario`）だけを通す |
| I-3 | `git diff --stat <取り込んだ main のコミット> -- tools/fixtures` | 出るのは `K-*.txt` だけ（I4 からは、新しい `V2-40-*` の期待のファイルも）。今ある期待のファイルで変わるのは、I1 の `K-errors-stderr.txt`（配置の行を 1 行足した）と、I4 の `K-table.txt`（`app.next`・`app.prev` の 2 行。classic のキーは無し）・`K-fps-table.txt`・`K-fps-grid.txt`・`K-fps-text.txt`・`K-fps-probe.txt`・`K-texts-fps-conflict.txt`・`K-texts-fps-updown.txt`（fps のアプリのキーと、一覧のアプリの行 `help#07`（I3 のファイル・タブの行が入る前は `help#06`、I8 の `attention.next` の行が入る前は `help#05`）。後ろの行は 1 つずつ下がる）だけ（classic の期待は変えない。I3b だけはその場面の期待を直す）。I3 では、新しい 5 つの操作の分だけ K-table（KEYTABLE の 5 行。classic は既定のキーなし）・K-repeat（繰り返す操作の一覧に file.next・file.prev・tab.next・tab.prev）・K-caps（fps の ⇧W が file.prev）・K-fps-table・K-fps-grid（ページの 3 つの塊の tab・↑↓←→・`A` `D` `S` `T` `W` `t` の行と数）を手で直し、`V2-39.txt` を足す。`?` の一覧の行（fps の help#05。I8 の行の後）の分だけ、K-fps-text・K-fps-probe・K-texts-fps-conflict・K-texts-fps-updown も手で直す（help#05 を足し、後ろの番号を 1 つずつ送る）。classic の K-text・K-probe・K-texts-*・K-grid と、ほかのシナリオの期待は変わらない。I3b（左の一覧の ↑↓ の送り）で変わる期待のファイルは、`V2-39.txt`（`L` の場面の行を足す）と `V2-40-locked.txt`（`s5` の行を足す）だけ。I3c も同じ 2 つ（`L-CS`・`L-CW`・`LS`・`LT` と `s6` の行を足す）。I3e は `V2-39.txt` に `LU` の行を足し、新しい `V2-39-agents.txt`（`VFILES-agents` の期待）を足す。I3f は `V2-39-agents.txt` に `LA-click` の 4 行を足す。I3g は `V2-39-agents.txt` の `LA-rows` に git の行を足し（`rows=5`）、`LK` の 5 行を足す。I3h は `V2-39-agents.txt` に `LR` の 4 行を足す。main f3cec94（I11b の 2 回目）の取り込みで、`V2-40-locked.txt` の I3b・I3c の行は I11b の `s4` の後の `s5`・`s6` になり、`s5` の前にリポジトリへ戻る行（`PLACES enter project=repo/ page=board`）が増え、`enters=`・`tabs=` が替わった（10 の I3e）。classic の期待のファイルは変わらない（classic で一覧を ↑↓ で動かす場面が無い。V2-39 の段落）。V2-38 の場面 3・4 は止まりの時計を手で進める形にしたが、`V2-38.txt` は変わらない。I6 では、session.board が本物になり、一覧の中の 20 の操作が増えた分だけ、K-table（overlay の 20 行と session.board の行。classic のキーは無し）・K-fps-table（同じ行と KEYLABEL）・K-fps-grid（overlay の数字の 10 行と合計）・K-fps-text・K-fps-probe・K-texts-fps-conflict・K-texts-fps-updown（一覧の下の案内 `KEYTEXT overlay.sessions` と、`?` の一覧の `help#10`（`Tab を押し続ける`）。後ろの番号を 1 つずつ送る）を手で直す。一覧の下の案内は KEYTEXT の行なので、classic の K-text・K-probe・K-texts-*（rebind・fallback・updown・fieldnamed・sides）にも空の `KEYTEXT overlay.sessions` の行が 1 行ずつ増える（classic ではキーが無いので空。文の行はほかに変わらない）。K-mouse は予約の例を chat.talk に移す。V2-38（窓の場面で一覧が開き、閉じる 2 行）と `V2-43.txt`（新しい）、`tools/fixtures/chat/foreign-actions.txt`（session.board と 20 の操作を許す） |
| I-4 | 赤になることの確かめ（K-5 と同じ形） | I1 では、1 つずつ外して T18 が赤: Caps Lock の直しを外すと `K-caps` の不一致（classic の Caps Lock の `W` が peek.open でなくなる）、`dropped` を繰り返しの印で見ないと `K-repeat`（押し続けた `x` が tab.close を `done`）、`handleKey` の `dropped` を外すと fps の段の押し続けた `g`（page が file でなくなる）、fps の ⇧ のラベルを外すと `K-fps-table`（`KEYLABEL jump.test first='B'`）、シナリオの既定を classic にしないと `K-preset`（`def=fps scenario=1` が fps）、preset を大文字・小文字を区別せずに読むと `K-preset`（`"FPS"` が fps）、表の自己確認を classic の既定で行うと `K-fps-table`（`KEYCHECK planned-free` に board.relatedOnly の `f`）、fps の予定を見ないと `K-fps-table`（board.relatedOnly の `planned='i'`）、`KEYMAP preset=` の行を消すと `K-errors-stderr` の 2 行目、fps の上・下の順を外すと `K-fps-text`（一覧の窓の案内が `s w`）、配置の 1 行を classic でも出すと `K-text`（`help.top` が `help#01` の前に入る）、README の fps の表の 1 行を変えると README の確かめ（`README fps row 5`）。I1b では、fps の並びを外すと `K-fps-text` の `help#01`（移動の行でなくプロジェクトの行）、「—」の代わりの最初のキーを外すと `K-fps-text` の `help#10`（`⌥E` が `—`）、かっこから同じキーを外す決まりを外すと `help#17`（`プロジェクト内検索（⇧⌘F）`）、チェーンの枠の最初のキーを外すと `help#05`（`—`）、01 の左・右の英字を外すと `help#01`（`← →` だけ）、02 の英字を外すと `help#02`（`←→` だけ）。I1c では、dialog.next の繰り返す印を外すと `K-repeat` の 1 行目（繰り返す操作の一覧）、preset の問題を先頭に入れずに後ろに足すと `K-preset-files` の 8 行目（綴りを誤った id の問題が先に出る）、`forLaunch` が既定に fps を使うと `K-preset` の 2 行目（`launch … -> fps`）、ぶつかりの文のラベルを書いた形（`c.text`）にすると `K-texts-fps-conflict` の 2 行目（`B を peek.open に…`）、fps の最初のキーの組を「下 上」にすると `K-texts-fps-updown` の `overlay.switch`（`Ctrl-S Ctrl-W`）、表に planned の無い fpsPlanned を書くと起動の前に止まる（`VKEYMAP: exited before READY`。I2a から、この前提は「予約でない行に予定のキー（planned・fpsPlanned）を書くと READY の前で止まる」に変えた。予約の押している間の 4 行は、classic の予定が無く fpsPlanned だけを持つため）、確認の窓の `perform` に `if e.isARepeat { return }` を戻すとソースの決まり（`VerifyActions.swift:1089`）、`VConfirm.key` の `KeyResolve.dropped` を外すと run-actions の `send-held`（押し続けた Enter で窓が閉じ、`focus=cancel … shown=true` の行が出ない）。左・右の最初のキーへの戻りを名前のキーだけで決める（I1b の形）と、01・04 の行は `K-texts-fps-updown` の `help#01`（`a d a d`）、classic だけを I1b の形に戻すと `K-texts-sides` の `help#01` の詰め物（04 の行が `l h l h` で長くなる）、02・25 の行は `K-texts-fps-updown` の `help#02`（`a d a d`）。チェーンの枠のかっこを 9 つ全部が同じ時だけ外す（I1b の形）と `K-texts-fps-updown` の `help#05`（かっこに `⌘1 ⌘2 ⌘4 … ⌘9`）。I3 では、1 つずつ外して V2-39 が赤（行の名前は最初に合わなかった期待の行）: 8 つの上限が使い回しのタブも選ぶと `T-limit`（使い回しのタブが閉じる）、止まる時間を 0.1 秒にすると `T-0.149`（もう開いている）、止まった時に使い回さないと `T-0.150`（`reuse=-`）、ほかの操作で送りを終えないと `T-other-key`、マウスのボタンで終えないと `T-mouse`、タブを端で回さないと `D-round`、閉じたタブを 11 個覚えると `R-closed11`、古い方から開き直すと `R-reopen1`、開き直しで行を戻さないと `R-reopen1`（`line=1`）、送るたびに戻るへ積むと `T-S2`（`back=3`）、上限で閉じたタブを覚えると `T-limit`（`closed=1`）、使う人が閉じたタブを覚えないと `R-close1`（`closed=0`）。file.next の繰り返す印を外すと T18 の `K-repeat` の 1 行目と、V2-39 の `T-held1`（押し続けが落ちて一覧が動かない）。I3 のここまでの番号の `back=` は、レビューの直しの前（送りの最初のキーで積んでいた時）の値。I3 のレビューの直しは、1 つずつ外して V2-39 が赤（行の名前は最初に出なかった期待の行）: タブの列に無い文書も覚えると `W-close`（はじめにを覚えて `closed=1`。3976fb3 の前の記録: 今は `closedPos` が `noPath` を断るので、この確かめを外しても赤にならない。V2-39 の試験の空き）、`closedPos` が追跡していないファイルの知らせを覚えると `U-close`（`closed=2`）、`currentPos` がそれを返すと `U-back`（`back=17`）、⌘⇧T が開けるかどうかを見ずにいちばん新しい物を取ると `R2-reopen`（無くなったプロジェクトのタブで警告音、前の物が開かない）、送りの行を種類とパスで探し直さないと `C-S2`（作り直しで選択が外れ、次の ⇧S が最初の行の PasswordStrength.swift に戻る）、戻るへ積むのを送りの最初のキーに戻すと `T-S`（`back=1`）、`e` が出ているページを開き直すと `T-e`（`back=3`）。I3d では、`closedPos` の構成図の位置に選んでいる部品を入れないと `B-reopen-sel`（開き直した図が、最初の部品の `vm:onRefresh` を選ぶ）。`?` の一覧のファイル・タブの行は、1 つずつ外して T18 が赤: fps の並びから外すと `K-texts-fps-conflict` の line 29（13e が 18 より先に流れる。help#04 がプロジェクトの行）、キーが無くても出すと classic の `K-text` の line 48（help#27 が `—  —  —`）、キーを文字で書くと `K-texts-fps-conflict` の line 145（probe の help#04 に印が無い）、README の fps の表から行を消すと README の確かめ（`README fps row 4`）。一覧の行の赤の番号（line n・help#04・row 4）は、I8 の `attention.next` の行を取り込む前のもので、今の help# は 05。I1b・I1c の fps の `help#n` は赤を見た時の番号で、I8 の行（02）、I3 の行（05）、I4 のアプリの行（07）、I5 のセッションの番号の 2 行（08・09）、I6 の session.board の行（10）、依頼 G のチャットの 2 行（11・12）、I9 の chat.addPlace の行（13）、I13 の session.follow の行（14）、I12 の chat.wheel の行（15）、依頼 H の右クリックの行（35）、I11 の board.freeLook の行（36）より前（今の番号は、元の 02・03 が 1 つ、04 が 2 つ、05 から 23 が 11、24 から後ろが 13 大きい。たとえば元の 05 のチェーンの枠は今の 16、元の 25 のレビューは今の 38。K-texts-fps-conflict の一覧の文で突き合わせた）。I4 では、1 つずつ外して V2-40 が赤（T18 の 1 つを除く）: 戻る・進むの積みを全部のプロジェクトで 1 組にすると `V2-40-a` の 9 行目（`a5-wt-back` で worktree の `[` がページを開く。`tabs=3`）、続けて押した時に待ちを最初の押しから数えると 18 行目（`a10-wait` で、最後に押してから 0.29 秒なのに `second/` に入っている）、押した時に見出しを替えないと 6 行目（`a3-pending` の `head='repo/ ▾  (root)  J'`）、アプリが 1 つの時の警告音を外すと 11 行目（`a7-one-app` の `beeps=0`）、見出しのアプリの名前を外すと 3 行目（`a0` の `head='repo/ ▾  J'`）、プロジェクトを替えた時の書き込みを外すと `V2-40-a: no places.json`、消えたファイルの確かめを外すと `V2-40-b` の 4 行目（`enter project=wt-places/ page=file`）、パスの `..` を通すと `V2-40-read` の 1 行目（リポジトリの外を指すページが開く `page=file`）、アプリの覚えのレビューを捨てないと `V2-40-read` の places.json（リポジトリの `second` の覚えにレビューが残る）、読めないファイルにも書くと `V2-40-corrupt: places.json was changed`、権限を 0644 で作ると `places.json mode 0o644`、アプリのフォルダのプロジェクトの今のアプリを外すと 20 行目（`a11-second` の `app=(root)`）、画面の一覧でアプリの行を選ばないと 34 行目（`a18-screens` の `navApp=-`）、アプリを替えた時に覚えたページを開かないと 31 行目（`PLACES app project=second/ app=. page=file` が無い）、fps の `app.next` のキーを外すと T18 の `K-texts-fps-conflict` の 30 行目（`help#05` が `⇧⌘W  前のアプリ`。赤を見た時の番号で、今は `help#07`）。I4b では、1 つずつ外して V2-40 が赤: 読み込みの完了で今のプロジェクトか見ないと `V2-40-b` の 7 行目（後から終わった worktree の読み込みが入る `PLACES enter project=wt-places/ gone=…`）、一覧の窓で選び直した今のプロジェクトにも入ると 22 行目（`PLACES enter project=repo/ page=file` が出てカーソルが戻る）、覚える時に追跡しているか見ないと 16 行目（覚えた `local-note.txt` が開けず `enter project=repo/ gone=local-note.txt`）、開く時に追跡しているか見ないと `V2-40-read` の 1 行目（`local-note.txt` が開く `page=file`）、別のページが出た時の取り消しを外すと `V2-40-b` の 19 行目（`b8-opened` の見出しが `wt-places/ ▾  J` のまま）、一時ファイルを前の形（`O_CREAT | O_WRONLY | O_TRUNC`、先に消さない）に戻すと 12 行目（`b4-link` が `decoy=written places=link`）。I3b では、1 つずつ外して赤（行の名前は最初に合わなかった期待の行）: 一覧の移動ですぐ開く今の形（`perform` の cursor.up・cursor.down を `outline.move` に戻し、ほかの操作として送りを終える）にすると V2-39 の `L1-taps`（`tabs=4 tab=RegisterUseCase.swift pending=0 back=+3`: 1 行ごとに開いて戻るに積む）、通り過ぎた画面の行でもチェーンを替えると `L4-taps`（`chain=login`）、クリックの選択の変化を送りに入れると `L6-click`（`pending=1 back=+3`）。5 節の決めの分は、切り替えの `forget` に ↑↓ を入れないと V2-40-corrupt の `PLACES line 35`（`s5` が `page=jui.config.json:1 tabs=4`。`s5 keys` は `opens+=1 moved=1`: 忘れなかった `s` の繰り返しがリポジトリの一覧を動かして開く。main f3cec94 の取り込みと b422b96 の合わせの後に撃ち直した値）、`buttonSteps` で cursor.down のボタンを見ないと `LM-pressed`（`reuse=-`: ボタンの押しで送りが終わる）、別のプロジェクトのタブの上でも送りにすると `L-foreign`（`tabs=4 tab=jui.config.json reuse=2 pending=1`）、パスの無い行も `runRow` で探すと `L-C-norel-next`（種類だけで別のグループ `git:commits:hand` に当たり、送りが続く）。I3c では: ⇧W・⇧S の作り直しの後の rel の確かめを外す（`fileStep` を I3b の前の、`runRow` だけで探し直す形に戻す）と V2-39 の `L-CS`（`reuse=1`: 一番上の見出しに当たって送りが続き、止まりで使い回しのタブに開く。⇧W の `L-CW` は一番上の見出しから前のファイルが無く、音を鳴らして見出しに残る）、止まりを送りの最初のキーで決める（↓ で始めた送りの ⇧S の画面を、チェーンだけの止まりにする）と `LS`（`tabs=4 … opens=0 back=+0 chains=1`）、チェーンだけの止まりをその送りの最初に開いた物にする（`recordPage` して `opened`）と、最初に合わないのは `L1f-start`（`back=+6`: L4 のチェーンの止まりが戻るに積む）で、`LT-chain` は `back=+1`。`opened` だけにする（戻るに積まず、後で開いた物を最初に開いた物にしない）と `LT-open`（`back=+0`。この形はほかの場面では赤にならない）。切り替えの `forget` を一覧の送りの時だけにすると V2-40-corrupt の `PLACES line 41`（`s6` のページが `RegisterViewModel.swift:24`: 忘れなかった `s` の繰り返しがリポジトリのページのカーソルを動かす。b422b96 の後に撃ち直した値）。I3e では: 変更の行の鍵にエージェントを入れない（`FileRun.agent(of:)` をいつも nil にする）と V2-39 の `VFILES-agents` の `LA-next`（`sel=change:package.json of=a39`: 作り直しの後に上の a39 の行に当たり、その区画から進む。止まる前に作り直した `LA-up-stop` も、選び直す行が `of=a39`）、チェーンだけの止まりで送りを終える（`fileStepSettle` の `.chain` の分かれ道で、return の前に `fileStepInterrupt(keep: false)`）と `LU-B`（`reuse=-`。続く `LU-C` は新しいタブに開き `tabs=8 back=+2`）。I3f では: `revealInNav` の変更の一覧で、選んでいる同じパスの行を残さず、今までの同じパスの最初の行を選ぶ形に戻すと V2-39 の `VFILES-agents` の `LA-click-sel`（`of=a39`: クリックの onSelect で開いたページに合わせて、上の a39 の行へ飛ぶ。`LA-click` も `of=a39`、続く ↓ は a39 の区画の `package.json` へ進む）。I3g では（木の写しで V2-39 だけ）: 選んでいる行を残す時に種類を見ない（I3f のパスだけの形。寄せるのはそのまま）と `VFILES-agents` の `LK-ai`（`sel=gitFile:vitest.config.mjs of=-`: 同じタブに AI の差分が入っても git の行に残る）、残す時に寄せない（I3f の `break` だけ）と `LK-back`（`seen=0`: 一覧の一番上へ送って見えない git の行が、タブを替えて戻っても見えないまま）。I3h では（木の写しで V2-39 だけ）: 残せない時に今のページを出している行を探さず、同じパスの最初の行だけを選ぶ（I3g の形）と `LR-reopen`（`sel=change:vitest.config.mjs of=a39`: 開き直した git の差分で、上の a39 の行を選ぶ） |

| I-5 | I2（03 の 15.5）: `python3 tools/run-verify.py ui T18`（20〜22 の K-hold・K-mouse・K-repeat-fps も）と `ui V2-38`、I2f から `python3 tools/run-chat.py C25`（`c25hold`）、543af7b の取り込みの後は `ui V2-39` と `ui V2-40` も | どれも OK。3 回流して同じ。I2 で変わる期待のファイルは K-table・K-fps-table（4 つの行、history.back の mouse5、`KEYCHECK hold-cmd ok`・`KEYCHECK forms ok`、I2b の `KEYCHECK pairs`）、12 の C25 の `tools/fixtures/chat/foreign-actions.txt`（I2e: 予約の 4 行を refuse で足した。I2f で、押している間の操作も `act` の判定を通すようになり、本物の断りになった）、543af7b の取り込みの後の `V2-39.txt`（押し続けの注の 1 行、I2i の押し続けの行の直しと `T-tap*`・`H1`〜`H4`、I2j の `M1`・`M2`・`K-*`、I2k の `M3`・`M4`）と `V2-40-locked.txt`（I2i の `s1`・`s2`、I2j の `s3`）だけで、ほかは新しいファイル（K-hold・K-mouse・K-repeat-fps・V2-38）。I2b は V2-38 に、窓の場面、ページの種類とフォーカスが動いた時の場面、一覧と準備中の待ちの場面、⌘ の場面を足し、K-repeat-fps の文をそろえる。I2c は V2-38 だけに、classic のボタン、canvas の準備中と ⌥ の待ち、前に無い時のボタン、メニューと離しの来ない繰り返し、名前の無いキー、タブの列の離し、変換中の入力欄の場面を足す。I2d は、変換中の t の離しと、タイマーの回で操作をした文脈を足す。I2e は、チャットの入力欄の繰り返し（fps でも OS の繰り返し）の場面を足す。I2f は、run-chat の C25 に、別のプロジェクトのタブで押している間の操作を断る場面（`c25hold`。12 の 8 の C25）を足す。I2g は `c25hold` に、A に戻った後の押しと、同じ操作を 2 つの源（ボタン 4 と `t`）で押さえる場面を足す。I3・I4（main 543af7b）を取り込んだ後は、V2-39 の ⇧S の押し続けの 2 つの場面を受け口に通し（fps の繰り返しはシナリオの時計で刻む）、I3 の「離した時に開く」を足す（`V2-39.txt` の期待の行は変えない。押し続けの注の 1 行だけを、受け口の繰り返しと離した時に開くことに直す）。I2i は、送りのキーを押している間は何も開かず、離した時に、押し続けた押しか止まりが来ていた押しならすぐ開くようにし（`V2-39.txt` の `T-S2`・`T-held1`・`T-held2`・`X-S2`・`X-held-end` を手で直し、軽く叩く場面の 4 行 `T-tap*` と押し続けの場面 `H1`〜`H4` を手で足す）、プロジェクトの切り替えで送りを開かずに終え（`V2-40-locked.txt` に `s1`・`s2` の行を手で足す）、別のプロジェクトのタブでの断りを押しごとに 1 回にする（`c25hold` に、fps の ⇧S の押し続けと classic の `J` の OS の繰り返しの場面を足す）。I2j は、切り替えをまたいで押している ⇧W・⇧S を受け口が忘れ（`V2-40-locked.txt` に `s3` の行を手で足す）、file.next・file.prev を付けたボタンの押しでは送りを終えない（`V2-39.txt` に `M1`・`M2` と、送りの途中の戻るのボタンの `K-moved`・`K-back` を手で足す。I2k で file.prev のボタンの `M3`・`M4` を手で足す）。赤は、直しを 1 つずつ外して V2-38 か T18 か C25 か V2-39 か V2-40 が合わなくなること（最初に合わなくなる行は I2b・I2c・I2d・I2e・I2f・I2g と、543af7b の取り込みの後の直しの報告に書く） |
| I-6 | I11（11 の 5n）: `python3 tools/run-verify.py ui V2-42 T18`（I11b の 2 回目から `V2-40` も）、`python3 tools/run-chat.py C25`（`c25look`。I2 の取り込みの後） | どれも OK。V2-42 は `V2-42.txt` と行ごとに一致（暗い・明るい）。C25 の `c25look` は、別のプロジェクトのタブ（B の下の A の構成図）で、ボタン 4 の押しで見回しが始まり（`CHAT look on=1 peek='RegisterUseCase'`、`passed=1 refused=0`）、7 の押しは通るが何もせず、7 の離しで終わり、`CHAT foreign refused=` が 0 のまま。I11 で変わる期待のファイルは、K-table・K-fps-table・K-hold・K-mouse と K の text・probe（帯の文の行、fps のヘルプの行）、`tools/fixtures/chat/foreign-actions.txt`（`board.freeLook allow`）と、新しい `V2-42.txt`。I11b の 2 回目で、`V2-42.txt` に手順 21・22・22b、`V2-40-locked.txt` に `s4` の行が増えた。I11e で `V2-42.txt` に手順 22c・23 の行が増えた。赤は 09 の V2-42 の 1〜34 と、12 の C25 の `c25look`（断る側に戻すと `4-down` が `passed=0 refused=1`） |
| I-7 | I13（03 の 15.7、12 の 8.6c）: `python3 tools/run-chat.py T-FO-1 T-FO-7 T-FO-1r T-FO-11 T-FO-16 T-FO-6n T-FO-13b`（T-FO-1 の組は T-FO-1〜6・8〜10、T-FO-1r の組は T-FO-1r・T-FO-6c・T-FO-cls、T-FO-11 の組は I13b の T-FO-11〜15・17、T-FO-16 は I13b の長いファイル、T-FO-6n は I13c の番号と I13d の T-FO-14b、T-FO-13b は I13d の stat の作り直し）と `python3 tools/run-verify.py ui T18` | `CHAT CHECK OK` が 7 行と `CHAT ALL OK`、T18 OK。I13 で変わる期待のファイルは、K-fps-text・K-fps-probe・K-texts-fps-conflict・K-texts-fps-updown（fps のヘルプの `chat.addPlace` の次に `session.follow` の行が 1 行入り、後ろの行の番号が 1 つずつずれる）、K-fps-table（`KEYTABLE session.follow scope=global keys='O'` と `KEYLABEL`）、K-table（`KEYTABLE session.follow scope=global keys=''`）、K-fps-grid（`page.nav.none`・`page.code.board`・`page.code.review` の `'O'` の行と、`page.nav.*`・`page.code.*`・`page.rail.*` の数が 2 ずつ増える）、`tools/fixtures/chat/foreign-actions.txt`（`session.follow refuse`）。classic のヘルプの行は変わらない。赤（木の写しで 1 つずつ入れてビルドし、その 3 つを流した。最初に合わなくなった行）: 固定した id でなく今の送り先を見る → T-FO-7 の `d2 on='0', not 1`。subagent を見ない → T-FO-4 の `m21 page='diff|…/Long.ts', not 'diff|…/Other.ts'`。場所を realpath で比べない → T-FO-5 の `m23 note=`（外を指すリンクの下の書き換えが、外の知らせでなく safeRead の「ルートの外を指しているので開きません」）。使う人の動きで止めない → T-FO-6 の `m31 on='1', not 0`（`w`）と T-FO-6c の `c3`。⌘クリックを見ているに数える → T-FO-6 の `m35 on='1', not 0` と仕分けの表（`leftDown codeText jump=1 … -> look`）。チャットの入力で止める → T-FO-6 の `m30 on='0', not 1`。3 秒の待ちを外す → T-FO-3 の `m13 page='diff|…/Long.ts', not 'diff|…/Other.ts'`。押している間を見ない → T-FO-3 の `m16 page='diff|…/Other.ts', not 'diff|…/Long.ts'`。目印を一番上の行そのものにする → T-FO-2 の `m7 view='288@-19', not '300@20'`（消した行が頭の時）。自動の添える場所を止めない → T-FO-9 の `m29 chip='Fresh.ts 1 行'` と送る文、T-FO-6c の `c1 chip`。裏でも読む → T-FO-8 の `a read in the back` と `m42 page`。秘密のファイルも開く → T-FO-5 の `m27 page='file|web/.env.local'`。どれも赤になった。I13b・I13c の赤（8212f21 の木の写しで 1 つずつ入れてビルドし、T-FO-11 の組・T-FO-16・T-FO-1r の組・T-FO-6n のうちその赤の組を流した。最初に合わなくなった行）: 前に出すだけの押しを見ない → T-FO-11 の `f2 on='0', not 1`。押した時刻を見ない（前にある時の押しを全部止める）→ T-FO-11 の `f3 on='0', not 1`。印を使う人のタブへ移す → T-FO-12 の `f8 followTab='diff|…/Long.ts', not 'diff|…/Other.ts'`。見ている所を保つ条件を追う用のタブ（`code.current === code.follow`）にする → T-FO-12 の `f10 view='top', not '200@0'`。記録の道で tracked を古いまま → T-FO-13 の `f13 page='file|…/New.ts', not 'diff|…/New.ts'`。`project.next` で替わらなくても文無しで止める → T-FO-14 の `f6 note=''`（止めは user・quiet・user）。stat のファイルを見ない → T-FO-15 の `f16 rebuilds='2', not '1'`。置く時に頭から並べる → T-FO-16 の `laid out from far above: … laid=0,11850 seen=25`。覚える時に頭から並べる → 赤にならなかった（T-FO-16 OK。T-FO-16 の数え方では、覚える時に頭から並べたことを捉えていない。試験の抜けとして残す）。最初の書き換えを開く・時刻で並べない → T-FO-17 の `f14 page='diff|…/Other.ts', not 'diff|…/Long.ts'`。表が取らなかったボタン（otherDown）を外す → T-FO-cls の仕分けの表（`otherDown codeText … -> none`、look でなく）。番号の数字を四角の色にしない → T-FO-6n の `n1 headNum='1:other', not '1:square'`。番号でいつも止める → T-FO-6n の `n2 on='0', not 1`。送り先が替わっても止めない → T-FO-6n の `n6 on='1', not 0`。切り替えで文を消す → T-FO-6n の `n7 note=''`。使う人の動きでない出し方（`navQuiet`）でも止める → T-FO-6n の `n2 on='0', not 1`（1 が開く最後のファイルで止まる）。覚える時の 1 つのほかは赤になった |
| I-8 | I13: `python3 tools/i13a-measure.py cpu --forms 1,4 --rounds 3`（形 4 は形 1 のまま追っている形。書き換えは無く、2 秒の読みだけ。I13a の形 1〜3 と同じ取り方） | 形 4 の CPU の中央値が形 1 の + 0.03 ポイント以内、footprint が + 5 MB 以内（越えたら設計者に相談）。I13 のビルドで測った値（2026-12-06、18 コア、3 回とも形 1・形 4 の順）: 形 1 は 0.024・0.023・0.034 %（中央値 0.024）、形 4 は 0.043・0.041・0.046 %（中央値 0.043）で、差は + 0.019 ポイント。footprint の後の中央値はどちらも 28.0 MB（形 4 の 3 回目だけ 34.0 MB）。形 4 は 2 秒ごとに読み（60 秒の窓で約 30 回）、何も開かない |

## 6. 通しの確認（生成 → 実行 → ミューテーション → 表示 → レビュー → 送信 → マージ）

全部の作業単位が入った後に、設計者が 1 回通す。使うのは `build/` の下の使い捨てのリポジトリ、一時の置き場所、偽の受け口だけ。動いている viz とその state は読まない・書かない。web は必ず行う。Android・iOS は、Gradle・Xcode で実行できる環境でだけ、6 節の最後の形で行う。

前提: ツールチェーンのチェックアウト（`<TC>` とする）の `test_tools/tests/fixtures/vitest-pin` に、L1 が `@vitest/coverage-v8` を足した後の `package.json` があり、`npm ci --prefix test_tools/tests/fixtures/vitest-pin` が済んでいる（この確認の中ではネットワークを使わない）。`jsonui-test` はそのチェックアウトのもの。

| 手順 | すること | 期待 |
|---|---|---|
| E-0 | `mkdir -p build && touch build/e2e-start.stamp`。`find <TC>/test_tools/tests/fixtures/vitest-pin/node_modules -newer build/e2e-start.stamp -not -name .vite-temp` が空であることを控える（`.vite-temp` は、vite が設定を読む時に `node_modules` の直下に作る空のフォルダ。06 の W1 の結果） | — |
| E-1 | `python3 tools/verify-fixture.py build/fixtures/e2e --case none`。以下 `R` = 出た `repo`、`V` = `verify`。`export JSONUI_TEST_VERIFY_DIR=$V JSONUI_TEST_VERIFY_WORK_DIR=$PWD/build/fixtures/e2e/work TZ=Asia/Tokyo`。`ln -s <TC>/test_tools/tests/fixtures/vitest-pin/node_modules R/web/node_modules` | `key=<16 桁>` が出る |
| E-2 | `R` で 2.5 の web のコマンドに `--check` を付けて実行 | 終了コード 0（fixture の生成ファイルが最新） |
| E-3 | `R` で `jsonui-test verify run register --platform web` | 終了コード 0（テストは 14 本と単体テスト 4 件が全部成功し、範囲・カバレッジ・レスポンスが計測できている。「仕様にない分岐」は `verify run` の終了コードには効かず、`verify status` で 1 になる。06 の 2.3）。`$V/<key>/register.web.run.json` ができる。`R` の `git status --porcelain` が空（リンクと `web/.vite-cache/` は `.gitignore` で無視される） |
| E-4 | `R` で `jsonui-test verify mutate register --platform web` | 終了コード 1。標準出力に `not detected` の行が `onSubmit#3` の 1 つだけ。`register.web.mutation.json` ができる。07 の `tree_digest` が E-3 の後と同じ |
| E-5 | `R` で `jsonui-test verify status register --platform web` | 下の「E-5 の出力」 |
| E-6 | ビューア: 3.3 の直接起動の形で `--scenario VMODEL`（`--verify-dir $V --results-dir <E-1 の results>`、最後の引数は `R`） | `VPLAT web run=fresh hash=<E-5 の 7 桁> changed=0 api=fresh mutation=fresh complete=1 tests=found passed=14 failed=0 total=14`。`VROW vm:onSubmit b3 … web=ooxo:ineffective`、web のほかの 13 行は `web=oooo:verified`。`VUNSPEC helper:EmailNormalizer web …` が 2 行。iOS・Android は `run=missing` |
| E-7 | ビューア: 同じ形で `--scenario VBOARD`、`VPART` | 静止画で、Web の記録だけがある姿を確かめる: 行の状態は、分岐 3 がテストが効いていない、ほかの 13 行が未計測（iOS・Android の記録が無い。行の状態はプラットフォームの中で最も強いもの。00 の 3.3）。部品の詳細の `onSubmit` の行 3 の Web の札が `成功のまま` |
| E-8 | `R` の隣に worktree を作る: `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null git -C R worktree add ../wt-e2e -b feat/e2e`。以下 `W` = その worktree。`W` で、`register.spec.json` の `onSubmit` の 5 の `then` から `"data.loginEmail": "@data.email"` を消し、2.5 の 3 プラットフォームのコマンドで生成し直し、`GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_AUTHOR_DATE=2026-12-02T03:00:00+0000 GIT_COMMITTER_DATE=2026-12-02T03:00:00+0000 git -C W -c user.name=fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -am "register: 409 のときにメールを渡さない"`。`W/web/node_modules` に E-1 と同じリンクを張り、`W` で `verify run register --platform web` と `verify mutate register --platform web` を実行する | 記録が同じ置き場所（`$V/<key>/`。worktree が違っても同じ）に、`W` の内容のハッシュで書き直される。`R`（main）の作業ツリーは変わらない |
| E-9 | E-1 の `scenarios.json` に `"day": "2026-12-02"` と `"REVIEW": {"change": "b\|\|feat/e2e", "uncommitted": "w\|\|../wt-e2e", "codeRow": 0}` を足す（表の中の `\|` は縦棒 1 文字）。`W/web/src/viewmodels/RegisterViewModel.ts` の最後に `// note` の 1 行を足す（コミットしない）。ビューア: `R` を開いて `--scenario REVIEW`（`--verify-dir $V --results-dir <E-1 の results>`（E-6 と同じ）、`--state-dir build/fixtures/e2e/state`、`--transcripts-dir` は空のフォルダ `build/fixtures/e2e/transcripts`、`--no-viz --no-actions`）。終わったら `git -C W checkout -- web/src/viewmodels/RegisterViewModel.ts` で足した行を戻す | `REVIEW built b\|\|feat/e2e items=<n> …`。項目に `cat=expected rule=X1`（`where='onSubmit › api.createUser = "error_409"'`、`before` に `data.loginEmail = "@data.email"` を含む。`checks` は空）と `cat=ineffective rule=W1`（分岐 3）がある。`REVIEW records: \|register web run=fresh mutation=fresh`（変更の「後」のツリー = ブランチの先端で照合するので、main を開いていても最新になる）と、`REVIEW records: … ios run=missing mutation=missing`・`… android run=missing mutation=missing` の行。`REVIEW author: session=- via=none …`、`REVIEW request: kind=none … head='<見つからない理由の文>'`（04 の 13.3 の形）。手順 9 の `REVIEW page uncommitted` は `items=1` で、項目は `rule=N3`（`where='RegisterViewModel（メソッドの外）'`、`after='実装が変更されたが、変更後の実装で成功した記録がない（Web）'`）、`REVIEW records: \|register web run=stale mutation=stale`。未追跡のファイルの知らせは無い（`W/web/node_modules` のリンクと `W/web/.vite-cache/` は `.gitignore` で無視される） |
| E-10 | 送信とマージ: `python3 tools/run-actions.py --repo R --verify-dir $V e2e-send e2e-merge`（下。`R`・`$V` は E-1 のもの） | 2 件とも通る |
| E-11 | 後片付けの確認 | `find ~/.local/state/jui-codeview -newer build/e2e-start.stamp` が空。`~/.local/state/jsonui-test/verify` の下に `<key>` のフォルダが無い。`find ~/.local/state/jsonui-test/verify-work ~/Library/Caches/jsonui-test/verify -newer build/e2e-start.stamp` が空（無いフォルダは空とみなす）。`find <TC>/test_tools/tests/fixtures/vitest-pin/node_modules -newer build/e2e-start.stamp -not -name .vite-temp` が空（vitest のキャッシュは `web/.vite-cache/` に書かれた。空のフォルダ `.vite-temp` だけは残ってよい）。`build/fixtures/e2e/work` の下に一時コピーが残っていない。試験が作ったシミュレーターが残っていない。`build/actions/e2e-*/vizhome/requests.jsonl` 以外に POST の記録が無い（動いている viz は読まない） |

**E-5 の出力**（1 行目 `verify status: store <絶対パス>` は実行ごとに違い、追跡ファイルに残さない）:

```
[web] register: run <at> hash <h7> fresh; mutation <at> fresh
[web] register: rows verified 13, ineffective 1, unmeasured 0, broken 0, excluded 1; unit verified 4, ineffective 0, unmeasured 0, broken 0; unspecified 2
[web] register:   ineffective onSubmit branch 3
[web] register:   unspecified web/src/helpers/EmailNormalizer.ts:<行> if-then in EmailNormalizer
[web] register:   unspecified web/src/helpers/EmailNormalizer.ts:<行> if-then in EmailNormalizer
[web] exit 1 (not_verified)
verify status: exit 1
```

- `excluded 1` は `onSubmit` の 500（`by: unreachable`）。数え方はビューアと同じ（`note` だけの行、`by` が `unreachable`・`unexpressible` の除外、`unreachedOps`、この画面の対象外のプラットフォームだけを指す行、アプリに無いプラットフォームだけを指す行。`by: "unit"` は数えない。00 の 3.3、I27）。`verify status` は API のレスポンスを数えないので、ビューアの `excluded=2` のうち `POST /members` の 500 の分は入らない。
- `<at>` は `YYYY-MM-DDTHH:MM:SSZ`、`<h7>` は 7 桁の 16 進、`<行>` は数字。

**E-10 の 2 つの場合**（05 の 14.1・14.9 の `e2e-send`・`e2e-merge`。`run-actions.py` は、`--repo <パス>` があると 05 の 14.2 のリポジトリを作らず、そのリポジトリを M として使う。`--repo` と `--verify-dir` は組でだけ受け付け、この 2 つの場合だけが受け付ける（片方だけ、またはほかの場合と一緒なら終了コード 2）。アプリに渡す `--verify-dir` は空のフォルダではなく `$V`（E-1 の `verify=`）、`--results-dir` は E-1 の `results=` で、スクリプトは実行時にこれを `$V` と同じ親フォルダの `results`（ここでは `build/fixtures/e2e/results`。3.1 の手順 3・4）として求める。そのフォルダが無ければ `CANNOT ATTEMPT: results dir not found` を出して終了コード 2。記録を読ませるのは、記録が無いと W1 の項目が出ず、`decide` の `"ineffective": "fix"` が当たらないため。`REVIEW` のキー `decide`・`act`・`keys`・`pick` の定義は 04 の 13.3。ここは要点で、正は 05 の 14.9）:

- `e2e-send`: `build/actions/e2e-send/` に `vizhome/`・`state/`・`transcripts/`（空）を作り、偽の受け口を起こす（スナップショットに、プロジェクトのルートが `R` の生きているセッションを 1 つ）。アプリを `--scenario REVIEW` で起こし（起こし方は 05 の 14.1 の手順 5 と同じで、シナリオの名前と設定、`--verify-dir $V` と `--results-dir`（上の `results`）だけが違う）、設定は E-9 の `REVIEW` に `"decide": {"ineffective": "fix", "*": "approve"}`、`"act": "primary"`、`"keys": ["right", "enter"]`、`"pick": 0` を足したもの（キーの意味は 04 の 13.3。作成したセッションが分からないので送信先を選ぶ一覧が出て、`pick` の行を選ぶ）。`--no-actions` は付けない。期待: `requests.jsonl` の `POST /api/review/send` がちょうど 1 件で、その `text` が `onSubmit` の分岐 3 を、05 の 5 節の形（ファイルと行、spec のキー）で指す。`text` に spec やコードから取った文（`excerpt`・`when` の値）が入っていない（05 の 5 節）。
- `e2e-merge`: 同じく、`"decide": {"*": "approve"}`、`"act": "primary"`、`"keys": ["right", "enter"]`。期待: `git -C R rev-list --parents -n 1 main` が `<新しいコミット> <前の main の先端> <feat/e2e の先端>`（後ろの 2 つは、スクリプトがアプリを起こす前に `git -C R rev-parse main`・`git -C R rev-parse feat/e2e` で読む）、件名が `Merge branch 'feat/e2e'`。ブランチ `feat/e2e` と worktree `W` が残っている。`trace.jsonl`（05 の 14.1 の読み方）で、最初の語が `merge-tree` の呼び出しが `merge-tree --write-tree …` の 1 回、`merge` の呼び出しが `merge --no-ff …` の 1 回だけ。

E-3〜E-6 の数（検証済み 13、効いていない 1、仕様にない分岐 2）は、2.4 のソースの設計から決まる値で、まだ実行して確かめていない（9 節の試作 T1）。

**Android・iOS の通し**（Gradle・Xcode で実行できる環境だけ）: 別の使い捨てのリポジトリで行う。`python3 tools/verify-fixture.py build/fixtures/e2e-native --case none` の `repo` に 2.4.6 のビルドのファイルを書き足し（ツールチェーンのチェックアウトで `PYTHONPATH=<TC>/test_tools python3 -c 'from pathlib import Path; from tests import _verify_native as n; n.android_project(Path("<repo>")); n.ios_package(Path("<repo>"))'` を実行してビルドのファイルを書き足し、3.1 の手順 2 と同じ設定で 1 つのコミットにする）、E-1 と同じ環境変数（置き場所はこのリポジトリの `verify`）で、E-3〜E-6 を `--platform android`・`--platform ios` で繰り返す（iOS は `JSONUI_TEST_VERIFY_IOS_UDID` に、この確認のために作ったシミュレーターの UDID を渡し、終わったら消す）。期待は E-3〜E-5 の数をそのプラットフォームに読み替えたもの。E-6 では、記録のあるプラットフォームの `VPLAT` が `run=fresh`、そのプラットフォームの `VUNSPEC helper:EmailNormalizer <p> …` が 2 行。数が違えば 9 節の T3 の扱い。

## 7. 性能とメモリの目標と測り方

測る道具は今の `tools/measure.py`（V3 の `MEASURE_STATE` の 1 行のほかは変えない）。値は `build/results.jsonl`・`build/verify-results.jsonl` の行から読む。fixture は `python3 tools/verify-fixture.py build/fixtures/verify --case all` で作り、`<scenario>`・`<repo>`・`<verify>`・`<results>` はその出力の値。

計測の共通の形（P-1〜P-6。`<名前>`・`<環境変数>`・`<suffix>` は表の値）:

```sh
TZ=Asia/Tokyo SCENARIOS=<scenario> <環境変数> python3 tools/measure.py <名前> --suffix=<suffix> \
  --no-viz --no-actions --verify-dir <verify> --results-dir <results> <repo>
```

| # | 項目 | 目標 | 測り方 | 章 |
|---|---|---|---|---|
| P-1 | メモリ（構成図を開いて 10 秒後。中 = `register`） | 同じ spec を文書で開いた値 + 5 MB 以内 | 共通の形で `V1`（`V1_PAGE=board`、`-board`）と `SPEC1`（`SPEC1_FILE=mid`、`-v-doc`）を流し、`footprint_mb` の差 | 03 の 10.4 |
| P-2 | メモリ（部品の詳細） | 同じく + 5 MB 以内 | `V1_PAGE=part` | 03 |
| P-3 | メモリ（メソッドの多い画面 = `home`） | その spec の文書の値 + 5 MB 以内 | `V1_PAGE=large` と `SPEC1_FILE=large` | 03 |
| P-4 | メモリ（最も大きい spec、分岐 540 行、テスト 600 本 × 3、ミュータント 1,000 件） | 今の spec 表示 + 5 MB 以内 | 02 の 12 章の試作 1（生成した spec と記録で `VMODEL`） | 02 |
| P-5 | 待機の CPU（30 秒） | 0.01 % 以下 | P-1 と同じ実行の `idle_cpu_pct` | 03 |
| P-6 | 待機の CPU（最前面とみなす） | 文書を同じ条件で測った値 + 0.02 ポイント以内 | 両方に `--frontmost` | 03 |
| P-7 | 待機の CPU（入力ファイル 1,500 個の記録） | 今の同じ計測との差が 0.03 ポイント以内 | 02 の 12 章の試作 2 | 02 |
| P-8 | ページを作る時間（メインスレッド） | 中 30 ms 以下、多 120 ms 以下 | `VERIFY built … in N ms` | 03 |
| P-9 | 配置 1 回と、置き方 1 回 | 配置 1 回は今のまま（中 16 ms 以下、多 60 ms 以下）。置き方 1 回（覚えた結果を使わない回）も、中 16 ms 以下、いちばん遅い fixture で 60 ms 以下（5 回の中央値） | 配置は `VERIFY laid out … in N ms`。置き方は `placed=1` の行の `place=` と、`check_board_layout.py --app … --time`（単独で 3 回流し、数字を報告する。合否には入れない） | 03、11 の 5g.11 |
| P-10 | 選択を 1 つ動かす（構成図で） | 8 ms 以下 | `VERIFY select max=N ms` | 03 |
| P-11 | 開く操作がメインスレッドを止める時間 | 50 ms 以下 | `VERIFY open <pageKey> shown in N ms` | 03 |
| P-12 | レビュー: メモリ | `REVIEW` − `REVIEW0` が、3 組の中央値で 9 MB 以内（どの組も `fresh` を作り直して測る） | `tools/run-review.sh` の最後の計測 | 04 の 13.6 |
| P-13 | レビュー: 待機の CPU | `REVIEW` − `REVIEW0` が、3 組の中央値で 0.05 ポイント以内、かつ、どの組も 0.10 ポイント以内 | 同上（`--frontmost`） | 04 |
| P-14 | レビューの組み立て | 1,500 ms 以内（`fresh`） | `REVIEW built … in <ms> ms` | 04 |
| P-15 | 変更の一覧が出るまで | 3,000 ms 以内 | `REVIEW list` が出るまで | 04 |
| P-16 | コミットのツリーのハッシュ（入力 450 ファイル） | 1 回目 800 ms 以内、2 回目以降 200 ms 以内 | 04 の 14.1 | 04 |
| P-17 | 送信もマージもしていない間の待機の CPU | 変更の前との差が 0.02 ポイント以内 | 5.5 の V4-9（測るのは設計者） | 05 の 16 |
| P-18 | 今までの画面 | `SPEC1` の `footprint_mb` の差が ±1 MB 以内。`SPEC`・`ATTR`・`API`・`KEY` の行が同じ | 5.3 の V2-16 | 03 |
| P-19 | 記録の大きさ | 1 つ 8 MiB まで（超えたら書かない・読まない）。目安は 1 画面 100 KB 前後 | 01 の T13、R-4 の `limit=64` の行 | 01 |
| P-20 | `verify run` の制限時間 | web 600 秒、Android 1,800 秒、iOS 3,600 秒（設定で変えられる） | 06 の 3.1 | 06 |
| P-21 | `verify mutate` の予算 | 全体 60 分、1 組は web 10 分・Android 20 分・iOS 30 分。超えたら `complete: false` | 07 の 13。実測は L2-7 | 07 |
| P-22 | 送信のタイムアウト | 40 秒 | 05・08 の A16 | 05 |
| P-23 | 部品の詳細で選択を 1 つ動かす（6.8 の配置し直しと `computeScope` を含む。右の欄の作り直しと描画は含まない。fixture でいちばん行の多い `onSubmit` の詳細） | 中央値 16 ms 以下 | `VERIFY select part median=N.N ms max=M.M ms n=K`（`VKEYS`） | 03 |

タイマーを足さない（今の 10 秒ごとの確認に載せる）ことは、P-5・P-6・P-13・P-17 とコードの確認で見る。

## 8. 文言の確認（レビューする人の一覧）

### 8.1 必ずこの語で出ているか

静止画（V2-17、V3-8、V4-8）とソースの文字列（`VText`、04・05 の文言の表）で確かめる。

| 分類 | 語 |
|---|---|
| 画面の名前 | 構成図、部品の詳細、変更のレビュー、凡例 |
| 状態 | 検証済み、テストが効いていない、検証対象外、仕様にない分岐、未計測、テストなし・失敗 |
| 4 項目 | 仕様、テスト、検出、最新 |
| 検証の名前 | 分岐テスト、単体テスト、画面テスト、共通処理テスト、レスポンスのカバレッジ、呼び出し元のテストで検証、検証なし、分岐なし、別のテストで検証（by: unit）n 件 |
| 理由 | この画面の対象外のプラットフォーム向け、このアプリにないプラットフォーム向け、適用できるミューテーションがない、未実行 |
| 範囲 | テスト範囲、範囲内: 実コードで動く、モック、範囲外: 別のテストで検証 |
| レビュー | 依頼内容、依頼内容は見つからない、レビュー項目、判断、承認、差し戻し、依頼、保留、判断済み、構成図での位置、影響がない部品、確認が必要なコード、レビュー状況、未プッシュのコミット（T） |
| 項目の種類 | テストなし・失敗、検証対象からの除外、検証なしの実装、期待結果の変更、テストが効いていない（既存）、分岐の追加 |
| 操作 | AI エージェントに修正を指示する、マージする、マージを依頼する、変更箇所のみ表示 |
| チャット（12 章） | チャット、送り先、送る内容、よく使う文、添えた情報 |
| 言い換えない技術用語 | ハッシュ、モック、ミューテーションテスト、マージ、アサーション、カバレッジ、プラットフォーム（表示名は iOS・Android・Web、つなぐ字は「・」）、worktree |
| 英字のまま出す語 | spec、ViewModel、UseCase、Repository、API、OpenAPI、branchContracts、unitContracts、excludedOutcomes、unreachedOps、note、summary、worktree、`jsonui-test verify run`・`verify mutate` |

凡例の文は 03 の 7 節の表と 1 文字ずつ同じ。画面テストの注記「画面テストはミューテーションテストの対象外。」があること。

### 8.2 出ていてはいけない語

画面の文言、指示文、README に次が無いことを確かめる。探すのは、作業単位で**足した行**だけ:

```sh
git diff <前>..<後> -- Sources README.md tools/fixtures/actions | grep '^+' | grep -v '^+++' | grep -n -e '<語>'
```

当たった行は、文脈を見て人が判定する（コードの識別子・コメントの英語は対象外）。`OS`・`範囲`・`置き場所` は、ほかの語の一部（`macOS`、`テスト範囲`）に当たるので、画面の文言の中で単独の語として使われているかを見る。左は例で、同じ種類の言い換え・造語は全部対象。

| 使わない語（例） | 使う語 |
|---|---|
| 指紋、チェックサム、ダイジェスト | ハッシュ |
| 偽物、代役、スタブ、ダミー | モック |
| 変異テスト、突然変異テスト、バグ注入テスト | ミューテーションテスト |
| 統合する、取り込む（ボタンと確認ダイアログの中で） | マージする |
| 表明、検査文、アサート文 | アサーション |
| 網羅率、被覆率 | カバレッジ |
| 環境、OS、ターゲット（iOS・Android・Web を指して） | プラットフォーム |
| ワークツリー | worktree（00 の I21。既存の札 2 か所と注記 1 か所も直す） |
| 検証 OK、合格、グリーン、緑 | 検証済み |
| 未検証、未確認、不明 | 未計測（記録がない・ハッシュが合わない）／検証なし（専用のテストがない） |
| 無効なテスト、弱いテスト | テストが効いていない |
| 対象外（単独で状態の名前として）、スキップ | 検証対象外 |
| 未定義の分岐、野良の分岐 | 仕様にない分岐 |
| テスト欠落、赤 | テストなし・失敗 |
| 却下、リジェクト | 差し戻し |
| 分岐先、範囲（エクステント）、置き場所、store key、行のキー | 画面に出さない（設計書の中だけの語） |

- 「依頼内容と一致」「実装前の失敗」「（検証済み）のまま」の類の、データに無い判断の文が無いこと（00 の M2〜M4・M16）。
- 人が書いた文がない行に、条件・期待結果を言い換えた日本語の文が作られていないこと（M7）。
- 指示文（`fix-2.txt`、`merge-request.txt`、`send-ok` の `text`）に、spec やコードから取った文（`whereText`・`before`・`after`・`note`・`excerpt`）が入っていないこと。
- チャットのよく使う文（12 の 2.3）に、「直して」「書き直して」「テストを足して」「消して」「削除して」「マージして」「push して」「コミットして」が無いこと（12 の 8.5 の T-TX-6）。
- 画面・指示文・README に「ワークツリー」が無いこと（`grep -rn 'ワークツリー' Sources README.md` が 0 行。「作業ツリー」は別の語で、残ってよい）。

### 8.3 追跡ファイルの確認（会社・プロジェクトの名前、絶対パス）

変更したファイルの一覧に対して実行する。実装者が実行するのは W-1・W-3・W-4・W-5。W-2 は、「書かない名前」の一覧を設計者だけが持つので、設計者が受け取りのときに実行する（00 の 7.4）。

道具自身の識別子（ビューアのアプリと実行ファイルの名前、コマンドの名前 `jsonui-test`・`jui`、ツールチェーンのファイルを指す前置き `jsonui-cli:`、state のフォルダの名前 `jui-codeview`・`jsonui-test`・`jui-viz`、08 の 0.2 が固定した文字列）は、00 の 7.4 の例外で、書いてよい。

| # | コマンド | 期待 |
|---|---|---|
| W-1 | `git diff --name-only --diff-filter=d -z <前>..<後> \| xargs -0 grep -n -E '/[U]sers/\|/[h]ome/[a-z]\|/[p]rivate/\|/var/[f]olders/'`（角かっこは、この文書自身がその並びを含まないようにするためのもの。`--diff-filter=d` は消したファイルを除く。`-z`・`-0` は空白を含むパスのため） | 0 行（試験の出力先は `build/`、一時の場所は実行時に決まる） |
| W-2 | 同じ一覧に、設計者が持つ「書かない名前」の一覧（会社・製品・顧客・プロジェクト・実在の画面の名前。追跡ファイルには置かない）で `grep -n -i -f <一覧>` | 0 行 |
| W-3 | `git log --format='%an <%ae>%n%B' <前>..<後> \| grep -n -i -E 'co-authored-by\|generated with\|session'` と、AI の道具・モデルの名前 | 0 行 |
| W-4 | `git show --stat <コミット>` を 1 つずつ | `build/`、手元のシナリオの設定、`.DS_Store` が入っていない |
| W-5 | fixture とサンプル | 人の名前・メールアドレスは `example.com`・`example.invalid` だけ。ホストの名前は `example.invalid` と `.test` で終わるものだけ。セッションの ID は `11111111-…` の形の作り物だけ |

## 9. 要試作（この章の分）

**T1 `verify-app` の `register`（web）が、本物の実行で設計どおりの状態になるか**

- 問い: 2.4 のソースとハーネスで、E-3〜E-5 が「分岐 3 だけ `detected: "no"`、ほかの 13 行と単体テスト 4 件は `yes`、抑制されていない実行されなかった分岐先は `EmailNormalizer` の 2 件だけ」になるか。あわせて、vitest のキャッシュが `web/.vite-cache/` に書かれ、ツールチェーンの `vitest-pin/node_modules` の下に新しいファイルができないか（E-11 の最後の確認）を、最初に確かめる。
- 試し方: L1 と L2 の web の実行ができた時点で、6 節の E-0〜E-5 を実行する。
- 合格: E-5 の行が 6 節のとおり。
- 合格のとき: 6 節のまま。E-5 の出力を、1 行目（`verify status: store …`）を除き、`<at>`・`<h7>`・`<行>` を置き換えた形で `tools/fixtures/verify-app-expected/e2e.web.status.txt` に残し（ビューアのリポジトリだけ。写しは持たない）、以後は同じ置き換えをした出力と比べる。
- 不合格のとき: (a) ほかの行が `no`・`unknown` になる → 生き残ったミュータントを読み、その行の `then` が見る書き込みを ViewModel に足すか、ハーネスの初期値（2.4.4 の 1）を直す。spec の行と期待（13・1・2）は変えない。(b) 分岐 3 が `yes` になる → 成功の道で `isSubmitting` を戻していないかを確かめる。それでも検出されるなら、検出したミュータントを設計者に示し、分岐 3 の `then` を保ったまま検出されない実装にできるかを決める。(c) 分岐先の数が 2 でない: 0 件 → `EmailNormalizer` の範囲が作られていない（2.4 の冒頭の決定が 06 の 11.5 に入っているか確かめる）。4 件 → `ApiClient.ts` の 401・426 の分岐先が入っている（2.4 の冒頭の (d) が入っているか確かめる）。それ以外 → 余分な分岐先の `kind` と行を読み、2.4.1 の要点の 3 つ目に反する書き方（`&&`・既定値・三項）を外す。06 の抑制の規則に当たるべきものなら、L1 の担当に戻す。(d) キャッシュがツールチェーンの側に書かれた → `web/vitest.config.mjs` が読まれているか（`verify run` の argv と 06 の 6.3）を確かめ、読まれていなければ 06 の 6.3 に `--config` か `cacheDir` の引数を足すよう L1 の担当に戻す。
- どの場合も、V1・V2 の雛形（3 節）は変えない（雛形は記録の読み方の試験で、本物の実行の結果に依らない）。

**T2 生成器が `register` を 3 プラットフォームで束縛できるか**

- 問い: 2.3 の spec・モック・文書で、今の生成器（`generate branch-tests`）が `bindings.errors` なしに 14 本を出すか。`arg.value` の行と、`then` の `@data.email`・`"transition"` の値、`apiOutcomeRules` の `postLogout` の副作用の経路が通るか。
- 試し方: R の最初に、fixture を一時ディレクトリに写し、2.5 のコマンドを順に実行する（ハーネスは 2.4.4 のものを先に置く）。
- 合格: 終了コード 0 で、3 つの生成ファイルに 01 の 3.4 の形の行が 14 本ずつある。`contracts coverage` が `postLogout` を誤りにしない。
- 不合格のとき: エラーの文に従って、spec の値の書き方（モックのシナリオの名前を合わせる、`params` の書き方）を直す。行の数・番号・`when` のキー（V1-1 の期待に効く所）は変えない。変えないと通らないなら設計者に戻す（V1・V2 の期待値を作り直すことになる）。

**T3 Android・iOS の写しが、本物の実行で web と同じ状態になるか**

- 問い: 2.4.4・2.4.5 のハーネスと実装、2.4.6 の部品で、Android・iOS の生成テスト 14 本と単体テスト 4 件が成功し、ミューテーションで分岐 3 だけが検出されず、仕様にない分岐が `EmailNormalizer` の 2 件になるか。
- 試し方: L1 の Android・iOS の実行ができた時点で、6 節の最後の「Android・iOS の通し」を行う。
- 合格: 各プラットフォームの E-5 の 2 行目が web と同じ数。
- 不合格のとき: テストが通らない → ハーネスの `settle`・`invoke`・`setState` の書き方を、生成器の雛形（`branch_tests.py:5005`・`:6459` の skeleton）と照らして直す。分岐先の数が 2 でない → JaCoCo の行単位の分岐先（06 の 12.3）や Swift の region（06 の 12.4）で、1 つの `if` が 2 件に数えられていないかを読み、実装の書き方（1 行に 1 つの文）を直す。分岐 3 が検出される → T1 の (b) と同じ。数を変えないと通らないなら、そのプラットフォームの期待の数を設計者が決め直す（V1・V2 の雛形は変えない）。
