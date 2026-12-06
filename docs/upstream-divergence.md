# upstream divergence 棚卸し

fork / subtree が upstream に対して持つパッチの一覧と、各パッチの要否・処分を記録する。運用は**最小パッチ方針**（[CONTEXT.md](../CONTEXT.md) 参照: upstream 既存ファイルへの差分を最小化、新規ファイル追加は許容）に従う。

調査基準日: **2026-12-04**。upstream は動き続けるため、rebase / subtree pull のたびに本ドキュメントを更新すること。2026-12 の追従は Issue #73。

## サマリ

| リポジトリ | fork 独自パッチ | upstream からの遅れ | 方針 |
|---|---|---|---|
| mozc（`unok/mozc` `patch-myime-next`） | 57 コミット（+9,682/−94、98 ファイル。シナリオテスト集を含む） | **0**（2026-12-04 に `26a0f5ee9`（2026-12-01）へ rebase 済み） | 定期追従。次回の衝突箇所は §1 |
| AzooKeyKanaKanjiConverter（`unok/AzooKeyKanaKanjiConverter` `windows-llama-patch`） | 3 コミット（vendored ヘッダ、CZenzBackend への Windows 対応、tokenizers fork 指定） | **0**（2026-12-04 に upstream main `6da8174`（2026-11-29）の上へ移植し直し） | 定期追従。移植の要点は §2 |
| swift-tokenizers（`unok/swift-tokenizers` `windows-upstream-patch`） | 2 コミット | **0**（2026-12-04） | 定期追従 |
| swift-huggingface（`unok/swift-huggingface` `windows-patch`） | 2 コミット | **0**（2026-12-04） | 定期追従 |
| EventSource（`unok/EventSource` `windows-patch`） | 1 コミット（3 行） | **0**（2026-12-04、基点 1.6.1 以降の main） | Swift 6.3.x のコンパイラ不具合の回避。upstream で解消したら廃止 |

## 1. mozc fork（`patch-myime-next`）

### rebase 履歴

| 日付 | upstream の位置 | 結果 |
|---|---|---|
| 2026-06-12 | `fea1ebace`（2026-06-11） | 旧 `patch-myime` から `patch-myime-next` へ。独自コミット 14 → 12（陳腐化パッチ・ノイズ・ARM64 関連を破棄、`ConversionOptions` API 移行、universal installer 構造へ移行） |
| 2026-09-02 | `4b1953a93`（2026-08-27、109 コミット分） | 41 コミットをそのまま rebase し、proto 番号の振り直しと DLL リスト整理を追加して 43 コミット。旧先端はブランチ `patch-myime-next-backup-20260902` に温存 |
| 2026-12-04 | `26a0f5ee9`（2026-12-01、283 コミット分） | 54 コミットを rebase し、API 追従 1 コミットを追加して 55 コミット。旧先端はブランチ `patch-myime-next-backup-20261204` に温存 |

2026-12-04 の rebase では 54 コミット中 14 コミットで衝突した。大半は `gui/config_dialog/config_dialog.h/.cc` の同じ箇所で、upstream がポインタ表記を `T*` に整形し直し、`#ifdef _WIN32` の分岐を `if constexpr (port::IsWindows())` に書き換えたことによる。fork の宣言追加と非 Windows で隠す widget 一覧をこの新形式へ載せ替えた。その他の衝突と、ビルドで判明した追従は次のとおり。

- `MODULE.bazel`: rules_cc の版数行が隣接。upstream の 0.2.22 を採用（fork の rules_swift ピンは後続コミットで撤去済み）
- `server/BUILD.bazel`、`gui/config_dialog/BUILD.bazel`: upstream が `config/stats_config_util` を `gui/base/` へ移動。fork の `engine_config` 依存だけを足す
- `ipc/ipc_path_manager.cc`: upstream の `if constexpr` 化と fork の「Windows も random 16 バイト」変更が衝突。fork 側を採用
- `rewriter/rewriter_test.cc`: upstream がコマンド候補数を `kHasCommandRewriter ? n : 0` に変更。fork の単語登録候補分を `+ 1` で足す
- `prediction/BUILD.bazel`、`dictionary_predictor_myime_test.cc`: upstream が `dictionary_prediction_aggregator` を `DictionaryPredictor` へ統合し、`strings::Assign` を廃止（`242f6f967`）。テストのスタブと依存を追従
- `prediction/dictionary_predictor.cc`: upstream が前回トップ候補の再挿入位置を変更。fork の `result_filter` 改名（#64）に合わせる
- `session/BUILD.bazel`: upstream の benchmark テストと fork のシナリオテストを両方残す
- 内部属性 `SPELLING_CORRECTION` → `READING_CORRECTION` の改名（`64c4cb9de`）。fork のタイポ補正（`azookey_candidate_parser`、`dictionary_predictor`、`merger_rewriter`）を追従し、fork 独自の関数名も揃えた。protocol の `commands::SPELLING_CORRECTION` は upstream も残しているので変えない
- upstream が `UserDictionaryInterface::GetFileName()` を廃止し `UserDictionaryStorage` を `client/user_dictionary` へ移した（`c60e7d476` / `694d64642`）。`PushMozcUserDictionaryToAzooKey` は `GetUserDictionaryFileName()` の proto を直接読む形にし、引数から辞書インスタンスを外した。`dictionary:user_dictionary_util` の visibility が絞られたため `//converter:__pkg__` を 1 行追加
- upstream の `mozc_version.py` に追加されたチャネル処理で、CHANNEL 未指定（`mozc_select_release_channel` の既定は dev）だと REVISION が 100 に固定され、自動バージョンの時刻部分が捨てられていた（同日の CI ビルドが全部 `3.35.6403.100` になり、MSI が再構成で終わってファイルを置き換えない）。`base/BUILD.bazel` の `mozc_version_txt` だけ、CHANNEL 未指定時に `--channel` を渡さないよう変更。`mozc_select_release_channel` 自体は mac/BUILD.bazel が dev 既定に依存するので変えない。あわせて build-x64.bat と CI のバージョン文字列の `3.33` 固定をやめ、`version.bzl` の MAJOR.MINOR（3.35）を使う

検証（2026-12-04）: PR Tests の 10 テストと DLL 有りの `session_test` / `session_handler_test` / `session_handler_myime_scenario_test` / `azookey_user_dictionary_test` がローカルで全件通過。CI の Build x64（run 47270651709、LLVM 23.1.6）も成功。

実機確認（2026-12-05）: CI の MSI と、#71・#76 を重ねたローカル MSI をインストールし、通常変換、Zenzai（実機は GPU 設定で確認。CPU 推論は 2026-12-04 にエンジン DLL 単体で確認、§2 参照）、タイポ補正（「もしかして」候補）、【辞書登録】からの単語登録を確認。【辞書登録】を Enter で選ぶと読みが空になる不具合は rebase 前からのもので、#76 で別途修正。

2026-09-02 の rebase で解決した衝突は 4 件。

- `prediction/realtime_decoder.cc`（2 件）: upstream が `MakeSegments` / `ConversionSegmentsToResult` を `converter/converter_util.cc` へ移動。fork 側の変更（`description` 引き継ぎ）は後続コミットで撤回済みだったため upstream 側を採用
- `converter/BUILD.bazel` と `converter/converter.cc`: upstream の `converter_util` 追加と fork の `engine_config` 追加が隣接。両方を残す
- `session/session.cc`: upstream が `SuggestWithPreferences` を `Suggest(composer, context, preferences)` に改名。fork のアイドル再サジェスト分岐を新名で書き直す。他の呼び出し箇所は自動的に新名で適用された

検証: `//win32/tip:tip_text_service_impl` のビルドと PR Tests の 8 テストがローカルで通過（Bazel 9.0.2）。upstream の MODULE.bazel 追加分（abseil-py 2.1.0、google_benchmark 1.9.5、re2）はそのまま取り込み。ツールチェーン（Qt 6.9.1、LLVM 20.1.1、Ninja 1.13.2）は変更なし。

### proto 番号

fork が追加した `SessionCommand::REQUEST_TYPO_SUGGESTION` と `Output.launch_tool_arg` は、2026-09-02 に **1000** へ移した。それまでの 28 / 27 は upstream の次の追加番号（`REQUEST_NWP = 27`、`server_version = 26` の直後）と正面衝突する位置だった。以後 fork で proto フィールドを足すときは 1000 番台を使う。クライアント（TIP）とサーバは同じ MSI で更新されるため互換性の問題はない。

### 独自差分の所在（次回 rebase の衝突ホットスポット）

いずれも myime 固有機能のため upstream PR 候補ではない。

| 領域 | ファイル | 内容 |
|---|---|---|
| converter | `azookey_immutable_converter.cc/.h`（新規）、`azookey_candidate_parser.cc/.h` + `_test.cc`（新規）、`azookey_user_dictionary.cc/.h`（新規） | AzooKey DLL のロード（bazel test 文脈では `MYIME_AZOOKEY_DLL_DIR` で配置先指定）、JSON 候補のパースとセグメント展開（DLL 非依存のライブラリとテスト）、Mozc ユーザー辞書の AzooKey へのプッシュ |
| converter | `engine_config.h` | レジストリ読み取り（ZenzaiEnabled / ZenzaiUseGpu / TypoCorrectionEnabled / IdleResuggest / TypoCorrectionUseAi / パススルーキー）とモデルパス探索。`MYIME_HERMETIC_TEST=1` で hermetic test-mode（レジストリ・モデル探索を無視、学習データを `TEST_TMPDIR` へ、bazel test から `--test_env` で渡す） |
| converter | `converter.cc` | AzooKey 時の `CompletePosIds` 早期 return、`Reload` でのユーザー辞書プッシュ |
| engine | `engine.cc`、`engine_converter.cc`、`engine_converter_interface.h` | `NoOpImmutableConverter`、`ConversionPreferences.idle_resuggest`、辞書登録候補の確定抑止 |
| protocol | `commands.proto` | `REQUEST_TYPO_SUGGESTION = 1000`、`Output.launch_tool_arg = 1000` |
| session | `session.cc/.h`、`session_handler_tool.cc/.h` | `REQUEST_TYPO_SUGGESTION` ハンドラ、ヘッドレス検証コマンド |
| request | `options.h` | `ConversionOptions.idle_resuggest` |
| prediction | `dictionary_predictor.cc`、`result.cc` | READING_CORRECTION（旧 SPELLING_CORRECTION）と辞書登録候補のトリム後再追加、AZ / AZ1 デバッグラベル |
| rewriter | `merger_rewriter.h`、`word_register_rewriter.cc/.h`（新規） | サジェスト件数トリムからの保護、辞書登録候補の注入 |
| gui | `config_dialog/*`、`zenzai_download/*`（新規）、`about_dialog/*` | Conversion engine グループとパススルーキー表、Zenzai モデル DL、バージョン表示 |
| win32/tip | `tip_text_service.cc`、`tip_keyevent_handler.cc`、`tip_edit_session_impl.cc` | アイドルタイマー → REQUEST_TYPO_SUGGESTION、パススルー IME オフキー、単語登録ダイアログ起動 |
| win32/installer、custom_action | `BUILD.bazel`、`*.wxs`、`custom_action.cc` | AzooKey DLL とリソースバンドルの同梱、Zenzai モデルの DL |
| bazel | `BUILD.azookey_dlls.bazel` | 同梱 DLL の一覧（Swift ランタイム 15 本 + llama.cpp 5 本） |

2026-09〜12 の追従で衝突が集中したのは `gui/config_dialog/*` と BUILD ファイルの依存列。upstream は依存ターゲットの移動・統合と `#ifdef` → `if constexpr` の書き換えを続けているので、次回もこの 2 種類から確認する。

### ARM64 の扱い

**棚上げ（凍結）**。ARM64 CI も無効化済み（`03fe68b8b`）。再開する場合は fork 独自方式ではなく、upstream の universal installer（#1434 `enable_win_universal_installer`、#1460 ARM64 ネイティブ Ninja）への乗り換えを前提に再設計する。`build-arm64.bat` は動作しないまま意図的に残している。

### rebase 手順

1. `patch-myime-next` をバックアップブランチ（`patch-myime-next-backup-<日付>`）に温存する
2. 別 worktree で `git rebase upstream/master` を実行し、衝突は上記ホットスポット表で意図を確認しながら解決する
3. `//win32/tip:tip_text_service_impl` のビルドと PR Tests のテスト（`.github/workflows/pr-tests.yml` の一覧）、DLL 有りのテスト（[build.md](build.md)「Mozc のテストをエンジン DLL 有りで走らせる」。`--spawn_strategy=local` を忘れると DLL ロードが error 126 で失敗する）をローカルで通す
4. push は SSH URL で行う（gh の OAuth トークンには `workflow` スコープが無く、upstream の workflow 変更を含む push が拒否される）
5. myime 側で submodule ポインタを更新し、本ドキュメントのサマリと rebase 履歴を書き換える

## 2. AzooKeyKanaKanjiConverter subtree（`windows-llama-patch`）

fork `windows-llama-patch` は 2026-12-04 に upstream main `6da8174`（2026-11-29）の上へ作り直した（先端 `7eae5fa`、旧先端 `5d97c99` はブランチ `windows-llama-patch-backup-20261204` に温存）。myime の subtree は同日に `git subtree pull --squash` で取り込み、fork と subtree の差分は 0。辞書 submodule は upstream の指定（#374）どおり azooKey_dictionary_storage v3.1.3-beta.3、絵文字辞書 v0.3。

### fork 独自パッチ（3 コミット）

| 変更 | 内容 |
|---|---|
| `chore: vendor fkunn1326/llama.cpp b4846 headers` | `Sources/llama.cpp/include/`（Zenzai トークナイザパッチ入り b4846、myime が DLL をビルドしている世代。由来は同ディレクトリの README.md）と `module.modulemap`（`include/llama.h` のみ）。upstream 直下の `llama.h`（`GPT2_SMALL_JAPANESE_CHAR = 29` の別 fork 世代）は upstream のファイルなので触らない。実ビルドでは modulemap 経由で `include/` 側だけが使われる。旧 fork にあった `llama.pc` / `llamacpp.pc` は `pkgConfig:` 未宣言で誰にも読まれていなかったため削除 |
| `feat: port Windows/llama.cpp support onto the CZenzBackend architecture` | upstream は #381 で llama.cpp 呼び出しを C の `Sources/CZenzBackend/backend.c`（関数テーブル `azk_neural_api_v1`）へ移し、Swift 側は `NeuralRuntime.swift` 経由で呼ぶ構造になった。Windows 固有処理はすべて `backend.c` の `#if defined(_WIN32)` 内に置く: vendored `include/` の b4846 ヘッダを使う、llama.dll と同じディレクトリから ggml-cpu.dll / ggml-vulkan.dll を `ggml_backend_load` で明示ロード（GGML_BACKEND_DL）、`cpu_only = false` のとき `n_gpu_layers = 999`、Vulkan のロード・モデル生成・コンテキスト生成のどこで失敗しても CPU-only デバイスリストで再試行。API テーブルは変えず、既存の `cpu_only` 引数で GPU 指定を表す。`Package.swift` は `CZenzBackend` に llama / ggml / ggml-base のリンクと `Context.packageDirectory` 基準の `-L` を追加。Swift 側は `ZenzaiMode.on(..., useGpu:)` を `NeuralRuntimeModel` まで伝播し、共有キャッシュのキーに GPU フラグを含める。`module.modulemap` は `llama-shim.h` 経由で Windows は `include/`、Linux は upstream 直下のヘッダを読む |
| `chore: use the Windows-patched swift-tokenizers fork` | `Package.swift` の swift-tokenizers を `unok/swift-tokenizers` の `windows-upstream-patch` に差し替える（§3） |

Vulkan でコンテキスト生成だけが失敗した場合、`backend.c` は CPU 用のモデルを別途ロードしてそのコンテキストに持たせる（GPU 側のモデルも共有キャッシュに残るため、その間はモデル 2 本分のメモリを使う）。2026-12-04 の検証（zenz-v3 Q5_K_M）: Zenzai 無効 / CPU / GPU の変換結果が旧 DLL と一致、GPU は 13/13 層オフロードで旧 DLL と同等の所要時間、ggml-vulkan.dll を外すと CPU で推論が続く。`.gitmodules` の辞書 URL が旧組織 `ensan-hcl/*` なのは upstream も同じで、GitHub のリダイレクトで解決するため触らない。

### llama.cpp バージョンの単一ソース化

**正準定義: `scripts/llama-cpp-version.env`**（`LLAMA_CPP_REPO` + `LLAMA_CPP_VERSION`）。CI ワークフロー・`build-x64.bat`・`scripts/ci/build-llama-cpp.bat` はすべてここを参照する。

- vendored ヘッダの出自は `fkunn1326/llama.cpp` release b4846（commit `10131b23ee`、2025-03-07）。この fork は 2025-03-10 以降更新がない
- `include/llama.h` には Zenzai 用トークナイザパッチ（`LLAMA_VOCAB_PRE_TYPE_GPT2_SMALL_JAPANESE_CHAR = 30`）が入っている。**vanilla をビルドすると zenz モデルの読み込み/トークン化が壊れる**
- `ggml-webgpu.h` 等 4 本のスタブヘッダのみ b7310 以降の世代から追加コピーされたもの（実害なし）
- 更新先候補は `azooKey/llama.cpp` の `b9637-azookey.1`（2026-07-28、同トークナイザ互換入り）。upstream AKKKC は 2026-11 に Apple 向けを自前の ZenzBackend XCFramework（v4）へ移したが、その中身も b4846（`backend.c` の `AZK_REVISION`）のままなので保留を継続（#54）。llama.cpp 呼び出しが `backend.c` に集約されたため、更新時の差分は C 側だけで済む

### 2026-12-04 の追従（#73）で吸収した upstream 変更

`93766c4` から `6da8174` までの 18 コミット。Zenzai の C バックエンド化（#381〜#385）のほか、ユーザ辞書の単語が Zenzai の結果から消える問題（#370）、変換ごとのプレフィックス分離（#372）、相対 URL のモデル読み込み（#380）、大小文字を保持した英字辞書（#362）、学習データ破損時の破棄（#367）、AZIK 規則の補完（#376、#377）。旧 Windows パッチは `Package.swift` / `Zenz.swift` / `ZenzContext.swift` で正面衝突したため、コミット単位の rebase はやめて新構造へ移植し直した。myime 側（`src/swift-engine`）のコード変更は不要で、`Package.resolved` の更新のみ（swift-jinja 3.2.1、yyjson 0.13.0 など）。Python 回帰テスト 3 本（`typo_conversion` / `typo_clean_sweep` / `user_dictionary`）は旧 DLL と同じく全件通過。upstream CI は Swift 6.4 系へ移ったが、myime の 6.3.3 でビルドできている。

### 2026-09-02 の追従（#49）で吸収した upstream 変更

旧分岐点 `75c7c2b`（2025-08-26、v0.11.1 相当）から main `93766c4` までの 69 コミット。破壊的変更 `custom(URL)` → `tableName(String)`（#298）、新辞書フォーマット（#339、辞書 submodule は v3.0.1 → v3.1.0-beta.15、絵文字辞書は v0.2 → v0.3）、Zenz リファクタ（#325）、右文脈入力（#340）、Zenzai 高速化（#350〜#354）、Converter 共有（#353）、LM タイポ訂正（#326）。

コミット単位の `git rebase upstream/main` は `ZenzContext.swift` の 3 箇所（`WinSDK` / `Darwin` import、`cpuBackendLoaded` と upstream の `inferenceThreadCount`、`reset_context` → `resetContext` 改名）で衝突したため、upstream main の上に Windows パッチを移植し直した。myime 側（`src/swift-engine`）で必要だった追従は 2 点。`ConvertRequestOptions` の `requireJapanesePrediction` / `requireEnglishPrediction` が Bool から `PredictionMode`（`.autoMix` / `.disabled`）に変わったこと（2 行）と、予測候補（入力より長い読み）の `value` が変換候補と別スケールになったこと（実測: 「ほにゃらら」が −19.5 → −2.1、「京都府」が −12.0 → +1.2。入力全体をカバーする候補の値は −11.5 → −11.8 程度でほぼ不変）。後者はタイポ補正パスの「1 パス目最良との 1 モーラあたり比較」を狂わせ、本屋・京都の補正候補が消えたため、比較対象から入力より長い予測候補（`rubyCount > key.count`）を外した（`TypoCorrectionPass.swift`）。接頭辞断片は変換候補と同じスケールでマージンが断片込みで校正されているため残す（入力全体をカバーする候補だけにすると「がっこう」に顎骨が誤検出される）。辞書 v3.1 で基準側の断片「が」の値が −1.48 → −1.79 に下がり、顎骨（差分 −1.95）が旧マージン −2.0 を通り抜けたため、マージンを −1.8 に詰めた（真の補正の実測最悪 −1.66 との余裕 0.14）。再校正用に環境変数 `AZOOKEY_TYPO_DEBUG` で候補の値を stderr に出す診断出力を追加した。upstream が追加した `typoCorrectionMode` は既定の `.automatic`（Windows では無効）のままで、旧 `needTypoCorrection` のプラットフォーム既定と同じ挙動。myime 独自のタイポ補正（`TypoCorrectionPass.swift`）はこの設定と独立に動く。

次回の追従手順: fork の clone で `windows-llama-patch` を upstream main に rebase（衝突は上記 3 コミットの範囲に限られる。Windows 固有処理は `backend.c` に寄せてあるので、upstream が Swift 側を変えても衝突しにくい）→ `swift build` で確認 → SSH で force-with-lease push → myime で `git subtree pull --squash`（前回 pull 以降にローカルで subtree を直接編集していると衝突する。その場合は squash コミットのツリーで `src/AzooKeyKanaKanjiConverter` を丸ごと置き換える。`git rm -r` は `.gitmodules` の辞書エントリを消すので復元すること）→ 辞書 submodule を `git submodule update --init` → `swift build` / `swift test`（PATH に `lib/windows`）。

## 3. swift-tokenizers / swift-huggingface

`src/swift-tokenizers/` subtree は廃止し、upstream `huggingface/swift-transformers` 系を SwiftPM のリモート依存で使う（[ADR-0002](adr/0002-retire-swift-tokenizers-fork.md)）。

- AzooKey の Package.swift → `unok/swift-tokenizers` の `windows-upstream-patch` ブランチ。基点は `huggingface/swift-transformers` main（2026-12-04 時点の `bd29696`）。差分は 2 コミット（fnmatch シム、swift-huggingface フォークへの依存差し替え）
- その依存 → `unok/swift-huggingface` の `windows-patch` ブランチ。基点は `huggingface/swift-huggingface` main（2026-12-04 時点の `322423a`）。差分は 2 コミット（FileLock スタブ・fnmatch シム・cachesDirectory シム、EventSource 依存の fork 差し替え）
- 旧ブランチ `windows-swift621-patch` は履歴として fork に残置
- swift-huggingface の依存 EventSource → `unok/EventSource` の `windows-patch` ブランチ（基点 `mattt/EventSource` main、2026-12-04 時点の `21863bc`）。差分は 1 コミット 3 行: `waitForLinuxCompletion()` の `CheckedContinuation` を `UnsafeContinuation` に置換。Windows の swift-frontend 6.3.3（+Asserts）が同関数の IR 生成で `Cannot dereference a null Type!` のアサーションで落ちるための回避で、6.2.1 では不要だった（2026-09-03、#50）。upstream の EventSource か Swift 側で解消したら fork を廃止し `mattt/EventSource` に戻す

3 つの fork は 2026-12-04 に upstream 先端へ rebase 済み（旧先端は各 fork の `*-backup-20261204` ブランチ）。swift-tokenizers の衝突は `Package.swift` と `Package@swift-6.1.swift` の依存版数行（upstream が swift-jinja を `2.4.2..<4.0.0` 等の範囲指定に変更）、EventSource は upstream のインデント変更のため同じ 3 行のパッチを手で当て直した。swift-huggingface は衝突なし。EventSource のパッチを外して 6.3.3 でビルドできるかは未検証（Swift 6.4 へ上げる際に確認する）。

Windows で必要なパッチは swift-huggingface 側の FileLock スタブ・fnmatch シム・cachesDirectory シムと、swift-tokenizers 側の fnmatch シム・依存差し替えに限られる。myime が使う API（`HubApi.shared`、`AutoTokenizer.from(tokenizerConfig:tokenizerData:)` 等）は upstream 最新でも変更なし。`huggingface/swift-huggingface` への Windows 対応 PR を検討する。

## 4. 関連する未 push / 未整理事項

2026-12-04 時点で未 push のローカルコミットはない。llama.cpp の更新（#54）は保留中。
