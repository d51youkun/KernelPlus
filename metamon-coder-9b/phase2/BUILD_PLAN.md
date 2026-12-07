# Metamon-Coder-9B — BUILD_PLAN (Phase 2: 実制作)

最終更新: 2026-12-07 / 実行ルート: **Google Colab 無料枠（T4）で1日以内に完走する規模**（ユーザー決定）
成果物の中心: `notebooks/metamon_coder_9b_build.ipynb`（開いて上から実行するだけ）

---

## 1. 正直な前提（誇張しない）

- 「GPT-5.3 Codex と同等」は 9B では到達できない。フロンティア級コーディングモデルは桁違いの規模と計算で学習されており、9B QLoRA SFT で得られるのは **「9B級で到達可能な最大限」** = 強い9Bコードベースの能力を保ったまま、(a) 拒否なし、(b) GPT-OSS風の推論/最終チャンネル分離、(c) KernelPlus のツール形式と IPA/GitHub エージェントフローへの適応、を焼き込んだモデルである。
- 「1から作る」= ベースモデルの重みをゼロから学習することではない（9B の事前学習は個人では不可能）。本制作は **abliteration 済みベースへの本格 QLoRA ファインチューニング + 独自データ（ツール呼び出し合成データ）+ 独自テンプレート運用 + GGUF 化** を指す。Phase 1（既存GGUFをプリセットに入れただけ）とは別物。

## 2. ベースモデル選定（2026-12-07 に HF API で実在・ライセンス・ファイル構成を検証済み）

| 候補 | 実在 | ライセンス | 形式 | 判定 |
|---|---|---|---|---|
| **huihui-ai/Huihui-Ornith-1.5-9B-abliterated** | ✅ safetensors 4分割・計19.31GB | MIT | Qwen3.5系 9B・32層・hidden 4096・262K ctx・**abliteration 済み** | **採用（学習ベース）** |
| ornith-ai/Ornith-1.5-9B（素） | ✅ safetensors | MIT | 同上・検閲あり | 予備（自前 abliteration が必要） |
| OBLITERATUS/Ornith-1.5-9B-OBLITERATED | ✅ GGUF のみ（Q4_K_M 5.78GB） | MIT | Phase 1 で使用 | 学習には使えない（GGUFのみ） |
| Qwen/Qwen3-Coder-30B-A3B-Instruct | ✅ | Apache-2.0 | 30B MoE | 9B級でない（大きすぎ） |
| Qwen/Qwen2.5-Coder-7B-Instruct | ✅ | Apache-2.0 | 7B・旧世代 | 世代とサイズで劣る |
| ByteDance-Seed/Seed-Coder-8B-Instruct | ✅ | MIT | 8B | 対抗候補だがエージェント型コーディング適性と 262K ctx で Ornith が優位 |
| mistralai/Devstral-Small-2-24B | ✅ | — | 24B | 9B級でない |

**採用理由**: (1) 9B級で最も新しいエージェント型コーディング特化ベース（Qwen3.5 系、262K ctx、MIT）。(2) huihui-ai 版は **abliteration 済みの safetensors** が公開されており、自前 abliteration の工程とリスクを省略できる（検閲なしはベース側で担保し、SFT データに拒否例を一切含めないことで再学習させない）。(3) Phase 1 と同じ系統なので KernelPlus 側の挙動（テンプレート・思考チャンネル）が既知。

**アーキテクチャ上の注意**: 実体は `Qwen3_5ForConditionalGeneration`（視覚+言語のマルチモーダル構成、言語部 32 層）。テキストのみで学習し、GGUF 化では言語部を出力する（Phase 1 の GGUF が言語部+別途 mmproj の形で実在することが裏付け）。Unsloth がこのアーキを直接ロードできない場合に備え、学習スクリプトは **transformers+peft への自動フォールバック** を持つ。

## 3. KernelPlus のツール形式（実ソースで検証済み — d51youkun/KernelPlus main, v1.12.0）

KernelPlus に構造化 function calling の実行基盤は **無い**。実在するのは次の2つで、データはこの実形式に合わせてある:

1. **JavaScript 自動実行**（開発者モード）: モデルが通常返信に ```js フェンスブロックを書くと JavaScriptCore で実行され、結果が **user 発言** `[JavaScript実行結果]\n```\n<出力>\n``` ` として差し戻される（最大3往復）。→ 合成データ `scenario_js_exec` はこの往復をそのまま再現。
2. **Web検索**: アプリ側が自動検索（Bing 主系）し、結果を **システムプロンプト末尾** に `[Web search results - reference]` ブロックで差し込む。モデルは検索を呼ばない。→ 合成データ `scenario_web_search` は「差し込み済みシステムプロンプトを読んで回答し、末尾に『出典：URL』を付ける」形式。

そして **GPT-OSS風ツール層**（GitHub Actions で IPA ビルド、IPA 解析など）は、モデルのネイティブ形式で学習させる:
- ベースの実テンプレート（検証済み）: 推論は `<think>` チャンネル、ツール呼び出しは Hermes 式 `<tool_call><function=...><parameter=...>`、結果は `<tool_response>`。合成データは `reasoning_content`（= analysis チャンネル）と `tool_calls` を分離して持ち、実トークナイザでのレンダリングを本 VM で検証済み（§8）。
- 正直な注記: **このツール層を KernelPlus が実行するコードはまだ無い**（現状はペルソナ文面のみ）。モデル側は形式を習得するが、実際に GitHub を叩くには KernelPlus 側のツールブリッジ実装が別途必要。これは残課題として §10 に明記する。

## 4. 学習データ設計（1日・質優先ミックス）

公開データは全て 2026-12-07 に HF API でライセンス確認済み。合計キャップ約17,000件 + 合成ツールデータ約1,300件 → フィルタ後 **約17〜18k件**。

| ソース | ライセンス | 件数（上限） | 役割 |
|---|---|---|---|
| ise-uiuc/Magicoder-OSS-Instruct-75K | MIT | 9,000 | コード指示の中核（自己完結した問題+解法） |
| m-a-p/CodeFeedback-Filtered-Instruction | Apache-2.0 | 4,000 | 実クエリ+検証済み回答（質が高い） |
| ise-uiuc/Magicoder-Evol-Instruct-110K | Apache-2.0 | 2,500 | 複雑な指示への追従 |
| sahil2801/CodeAlpaca-20k | CC-BY-4.0 | 1,000 | 短い基礎タスク |
| Salesforce/xlam-function-calling-60k | CC-BY-4.0 | 500 | 汎用 function calling の地ならし |
| 自前合成（gen_tool_data.py） | 自作 | 約1,300 | KernelPlus 実形式（JS往復・検索出典）+ IPA解析/GitHub Actions ビルドのツールフロー + 「ツール不要時は呼ばない」例 |

フィルタ（prepare_data.py 実装済み・単体テスト済み）:
- **拒否フィルタ**: 拒否文面を含む例を全除外（検閲なしを SFT で壊さない）
- **長さフィルタ**: 合計10,000文字超は除外（2048トークン枠に収める）
- **重複除去**: 正規化ハッシュによる完全重複 + 単語8-gram シングルの Jaccard ≥0.8 の近重複
- 保持した eval 用 1% を自動で分離

## 5. 学習設定（Colab 無料 T4 16GB プロファイル）

| 項目 | 値 | 根拠 |
|---|---|---|
| ロード | 4bit NF4（double quant） | 9B bf16 19.3GB → 4bit 約5.3GB |
| LoRA | r=16, alpha=32, dropout 0, 全線形層（q/k/v/o/gate/up/down） | T4 の VRAM と1日の時間枠での最大実用値 |
| max_len | 2048 | T4 での速度優先。これ以上の長文はデータ側で除外済み |
| バッチ | per-device 1 × 勾配蓄積 16（実効16） | VRAM 安全圏 |
| packing | ON（Unsloth 経路） | パディング浪費を消す。1日完走の可否を分ける要素 |
| 学習率 | 1e-4, cosine, warmup 3% | QLoRA の標準域 |
| optimizer | paged_adamw_8bit | optimizer 状態を最小化 |
| epoch | 2 | 質と時間のバランス（§6 の分岐あり） |
| チェックポイント | 400ステップ毎、Drive へ、保持2個 | セッション切断対策 |

**VRAM 見積もり（T4 16GB）**: ベース4bit 約5.3GB + LoRA勾配/8bit optimizer 約0.6GB + 活性化（seq2048・勾配チェックポイント）約2〜3GB + CUDA/断片化 約1.5GB = **約10〜11.5GB**。16GB に収まる見込み（実測はスモークテストで確認）。

## 6. 所要時間見積もりと1日のセッション計画

前提: 学習トークン量は約17.5k件 × 平均約800トークン × 2 epoch ≈ **約28M トークン**。T4 での 9B QLoRA（packing 有効）の実効スループットは公開実績が乏しく **600〜900 tok/s と幅を持って見積もる** → 学習本体 **約9〜13時間**。これは「1日」の上限に近い。だから次の分岐を先に決めてある:

- **スモークテスト（500件・約10分）で実測 tok/s を出す**。700 tok/s 未満なら、その場で `--max-samples 14000` に絞る（約22M トークン → 約8〜10時間）。品質への影響は小さい（質優先で選んだ残りを使うため）。
- 1 epoch 終了時点のアダプタは常に使える状態で Drive にある（最悪でも「1 epoch 版」が成果物になる）。

| セッション | 内容 | 目安 |
|---|---|---|
| S1 | セル1〜6: GPU確認・Drive・依存・データ構築・ドライラン | 約40分 |
| S1 続き | セル7 スモークテスト → tok/s 実測 → 必要なら件数調整 | 約10分 |
| S1〜S3 | セル8 本番学習（切断されたら開き直してセル1〜3+8を再実行、自動再開） | 合計 約8〜12時間 |
| S4 | セル9〜10: llama.cpp 準備・マージ・GGUF変換・量子化 | 約40分 |
| S4 続き | eval_checklist.md の A〜C（拒否率/コード/ツール形式）を llama.cpp で確認 | 約30分 |

Colab 無料枠の現実: セッション最長約12時間だが GPU 割り当ては保証されず、長時間学習は切断されやすい。**チェックポイント再開が前提の設計**であり、ユーザーの作業は「切れたら繋ぎ直してセル8を再実行」だけ。

## 7. パイプライン全体

```
huihui-ai/Huihui-Ornith-1.5-9B-abliterated (MIT, abliteration済み)
  └─ [任意] 自前 abliteration は不要（abliterate.py は素の ornith-ai 版から作る場合の予備として同梱）
データ: prepare_data.py（公開4+1ソース + gen_tool_data.py 合成）→ train.jsonl
学習:   train_qlora.py（Unsloth主系 / HF+peft フォールバック、Drive チェックポイント、--resume auto）
変換:   merge_and_convert.sh（LoRA マージ bf16 → convert_hf_to_gguf.py → llama-quantize）
成果物: Metamon-Coder-9B-Q4_K_M.gguf（本命・約5.8GB想定）/ -Q5_K_M.gguf（約6.6GB想定）
公開:   ノートブック セル11（任意）で自分の HF リポジトリへ upload（トークンは対話入力のみ）
```

## 8. この VM で実施済みの検証（GPU なしで可能な範囲）

- ✅ 全スクリプトの構文チェック（py_compile / bash -n）
- ✅ gen_tool_data.py 実行 → tool_calls.jsonl 生成（ツール付き会話・JS往復・検索出典の各形式を確認）
- ✅ **実トークナイザ（huihui-ai 版）でのレンダリング検証**: `# Tools` ブロック注入、`<think>` チャンネルへの reasoning 分離、Hermes 式 `<tool_call>`、`<tool_response>` 変換、JS往復形式 — すべて実テンプレートで正しく描画されることを確認。合成データの平均 768 トークン/件
- ✅ prepare_data.py のマッパー（CodeFeedback / xlam 変換）と拒否フィルタ・重複除去の単体テスト
- ✅ HF API でベース・データセットの実在とライセンスを確認（§2・§4 の表）

**この VM では不可能**（RAM 約6〜7.7GB / GPU なし）: 9B の学習・abliteration・マージ（bf16 19GB 級）・GGUF 量子化の実行そのもの。これらは全て Colab ノートブック側の工程。

## 9. KernelPlus 連携で必要な変更（モデル完成後）

実ソースで確認した注意点: KernelPlus の Metamon-Coder 専用ペルソナは **GGUF ファイル名が `Ornith-1.5-9B-OBLITERATED-Q4_K_M.gguf` のときだけ** 発動する（`ChatViewModel.isMetamonCoder`）。新モデルのファイル名は `Metamon-Coder-9B-Q4_K_M.gguf` になるため、KernelPlus 側で (1) 判定ファイル名の差し替え、(2) プリセット URL の差し替え（自分の HF リポジトリ or Drive からの手動配置）が必要。これは KernelPlus の通常のビルド作業で対応可能（モデル制作とは別タスク）。

## 10. 残課題・ユーザーに必要な最小の手続き

**ユーザーの手続きはこれだけ**:
1. ノートブックを Colab で開く（§11 の URL）→ ランタイムを GPU(T4) に → セルを上から実行
2. セッションが切れたら、開き直してセル1〜3とセル8を再実行（それ以外は自動スキップ/自動再開）
3. （任意）GGUF を自分の HF に公開する場合のみ、セル11で HF の write トークンを対話入力

**課金・アカウント作成は一切不要**（Colab 無料枠 + Google アカウントのみ）。HF 公開も任意（Drive に GGUF が残るので、公開しなくても手元利用は可能）。

**残課題（正直な一覧）**:
- 学習そのものは未実行。**学習済みモデルはまだ存在しない** — 「完成」と言えるのはノートブックが完走し、§7 の評価を通した後。
- Unsloth の Qwen3.5 (ForConditionalGeneration) 対応は実機未検証。フォールバック経路を用意したが、そちらも Colab 実機での初回確認が必要（スモークテストで判明する）。
- ツール層（GitHub/IPA フロー）を KernelPlus が実際に実行するには、KernelPlus 側のツールブリッジ実装が別途必要（本制作の範囲外として切り分け）。
- T4 の実効 tok/s は見積もり幅が大きい。スモークテスト実測で §6 の分岐を必ず通すこと。

## 11. 受け渡し

- GitHub: https://github.com/d51youkun/KernelPlus/tree/main/metamon-coder-9b （scripts / configs / notebook / 本計画）
  ※ 専用リポジトリの新規作成は現在の GitHub トークン権限では不可（403）だったため、KernelPlus リポジトリ内のフォルダに配置した。Colab はどのリポジトリのノートブックでも開けるので実用上の差はない。
- **Colab で開く**: https://colab.research.google.com/github/d51youkun/KernelPlus/blob/main/metamon-coder-9b/phase2/notebooks/metamon_coder_9b_build.ipynb
