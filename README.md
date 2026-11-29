# KernelPlus
GGUFモデルをiPadでオンデバイス推論するAIチャットアプリ（Ollama風・完全オフライン推論）。

- iPad専用 / iOS 17+ / SwiftUI / llama.cpp (llama.xcframework, ggml-org公式prebuilt b10549)
- ChatML対応（モデルの埋め込みチャットテンプレート優先、無ければChatMLにフォールバック）
- モデル管理: Hugging Face / 直接URLからGGUFをダウンロード（進捗表示・削除・切替・会話ごとに選択可）
- ストリーミング生成＋停止ボタン、音声入力（日本語）、Markdown表示
- 会話ごとにシステムプロンプト、生成パラメーター調整、RAM / tokens/sec 表示、会話のMarkdown書き出し

## ビルド
push すると GitHub Actions が未署名IPAをビルドし、Release `build-<番号>` に `KernelPlus.ipa` を添付します。
ローカル: `bash scripts/fetch_llama.sh && xcodegen generate && xcodebuild ...`
