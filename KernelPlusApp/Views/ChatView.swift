import SwiftUI
import PhotosUI
/// ChatGPT-for-iPad style chat screen: model picker in the top bar,
/// a centered reading column, a greeting + suggestion chips when the
/// conversation is empty, and a floating composer at the bottom.
struct ChatView: View {
    @EnvironmentObject var vm: ChatViewModel
    @State private var showConvSettings = false
    @State private var exportURL: URL?
    @State private var basePhotoItem: PhotosPickerItem?

    private let suggestions: [(title: String, prompt: String)] = [
        ("アイデアを出す", "面白いアプリのアイデアを5つ提案して"),
        ("文章を書く", "友人への丁寧なお礼のメールを書いて"),
        ("要約する", "長い文章を貼るので、要点を3行で要約して"),
        ("計画を立てる", "京都への2泊3日の旅行プランを立てて"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            if let conv = vm.selected {
                let visible = conv.messages.filter { $0.role != .system }
                if visible.isEmpty {
                    emptyState
                } else {
                    MessageListView(visible: visible)
                }
                if vm.isTransient(conv) {
                    Label("一時チャット：この会話は保存されません", systemImage: "hourglass")
                        .font(.caption).foregroundStyle(.orange)
                        .padding(.top, 4)
                }
                if !vm.isGenerating, visible.last?.role == .assistant, !(visible.last?.content.isEmpty ?? true) {
                    Button { vm.regenerate() } label: {
                        Label("再生成", systemImage: "arrow.clockwise")
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                if !vm.isGenerating, let s = vm.statusText {
                    Text(s).font(.footnote).foregroundStyle(.secondary)
                        .padding(.horizontal).padding(.top, 4)
                }
                composer(conv: conv)
            } else {
                ContentUnavailableView("会話がありません", systemImage: "bubble.left.and.bubble.right", description: Text("サイドバーから新しいチャットを作成してください"))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let conv = vm.selected { modelPicker(conv: conv) }
            }
            ToolbarItem(placement: .primaryAction) {
                if let conv = vm.selected {
                    Menu {
                        Toggle("Web検索", isOn: $vm.settings.webSearch)
                        Divider()
                        Button { showConvSettings = true } label: { Label("会話の設定", systemImage: "slider.horizontal.3") }
                        Button { vm.extractMemories() } label: { Label("この会話からメモリを抽出", systemImage: "brain") }
                        Button { exportURL = vm.exportMarkdown(conv) } label: { Label("Markdownで書き出し", systemImage: "square.and.arrow.up") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .sheet(isPresented: $showConvSettings) { ConversationSettingsView() }
        .sheet(item: Binding(get: { exportURL.map { ExportItem(url: $0) } }, set: { exportURL = $0?.url })) { item in
            ShareSheetView(url: item.url)
        }
        .sheet(item: $vm.editingMessage) { msg in
            EditMessageView(initialText: msg.content) { newText in
                vm.editAndResend(messageId: msg.id, newText: newText)
            }
        }
    }

    private func modelPicker(conv: Conversation) -> some View {
        Menu {
            Picker("モデル", selection: Binding(get: { conv.modelId }, set: { id in vm.updateSelected { $0.modelId = id } })) {
                Text("既定のモデル").tag(UUID?.none)
                ForEach(vm.modelManager.models) { m in Text(m.name).tag(Optional(m.id)) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(vm.activeModel(for: conv)?.name ?? "モデル未選択")
                    .font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .liquidGlassCapsule(interactive: true)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle().fill(Color.primary).frame(width: 52, height: 52)
                Image(systemName: "sparkles").font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .systemBackground))
            }
            Text("何かお手伝いできますか？")
                .font(.title2.weight(.semibold))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(suggestions, id: \.title) { s in
                    Button { vm.send(s.prompt) } label: {
                        HStack { Text(s.title); Spacer(); Image(systemName: "arrow.up.left").foregroundStyle(.secondary) }
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .liquidGlass(cornerRadius: 14, interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 560)
            Spacer()
        }
        .padding()
    }

    private func composer(conv: Conversation) -> some View {
        VStack(spacing: 6) {
            if vm.isGenerating {
                GeneratingBarView(status: vm.statusText, onStop: { vm.cancelGeneration() })
            }
            if vm.imageMode {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $basePhotoItem, matching: .images) {
                        Label("元画像", systemImage: "photo.badge.plus")
                            .font(.subheadline)
                    }
                    if let img = vm.chatBaseImage {
                        Image(uiImage: img)
                            .resizable().scaledToFill()
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text("変化")
                            .font(.caption).foregroundStyle(.secondary)
                        Slider(value: $vm.chatStrength, in: 0.1...1.0)
                            .frame(width: 110)
                        Text("\(Int(vm.chatStrength * 100))%")
                            .font(.caption).foregroundStyle(.secondary)
                        Button { vm.chatBaseImage = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("選ぶと、その写真をもとに生成します")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 4)
                .onChange(of: basePhotoItem) { _, item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let ui = UIImage(data: data) {
                            vm.chatBaseImage = ui
                        }
                    }
                }
            }
            InputBarView(isGenerating: vm.isGenerating,
                         onSend: { vm.send($0) },
                         onStop: { vm.cancelGeneration() },
                         isImageMode: vm.imageMode,
                         onToggleImageMode: { vm.imageMode.toggle() })
            GenerationStatsView(llama: vm.llama, isGenerating: vm.isGenerating)
        }
        .frame(maxWidth: 780)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
    }
}
/// Always-visible "the AI is alive" bar shown above the composer
/// while generating: spinner, current phase, elapsed seconds, and a
/// labeled stop button (the composer's icon-only stop was too easy
/// to miss, and a long model load looked like a freeze).
private struct GeneratingBarView: View {
    let status: String?
    let onStop: () -> Void
    @State private var started = Date()
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            TimelineView(.periodic(from: started, by: 1)) { ctx in
                let elapsed = max(0, Int(ctx.date.timeIntervalSince(started)))
                Text("\(status ?? "生成中…")（\(elapsed)秒）")
                    .font(.subheadline)
                    .lineLimit(1)
            }
            Spacer()
            Button(role: .destructive, action: onStop) {
                Label("停止", systemImage: "stop.circle.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .liquidGlass(cornerRadius: 16)
    }
}

/// The scrolling message list. While generating, the in-progress
/// reply is rendered by StreamingRowView (observing StreamingState
/// only), so token updates never re-render this list or the sidebar.
private struct MessageListView: View {
    @EnvironmentObject var vm: ChatViewModel
    let visible: [Message]
    private let streamingRowId = "streaming-row"
    private var rows: [Message] {
        if vm.isGenerating, let last = visible.last, last.role == .assistant, last.content.isEmpty {
            return Array(visible.dropLast())
        }
        return visible
    }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(rows) { msg in
                        MessageBubbleView(message: msg, assistantName: vm.settings.aiName)
                            .equatable()
                            .id(msg.id)
                    }
                    if vm.isGenerating {
                        StreamingRowView(streaming: vm.streaming, assistantName: vm.settings.aiName)
                            .id(streamingRowId)
                    }
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .background(StreamScrollWatcher(streaming: vm.streaming) {
                if vm.isGenerating { proxy.scrollTo(streamingRowId, anchor: .bottom) }
            })
            .onChange(of: rows.last?.content) { _, _ in
                if vm.isGenerating { proxy.scrollTo(streamingRowId, anchor: .bottom) }
                else if let last = rows.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }
}

/// Invisible watcher: scrolling follows the stream without the list
/// itself observing the streaming text.
private struct StreamScrollWatcher: View {
    @ObservedObject var streaming: StreamingState
    let onTick: () -> Void
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: streaming.text) { _, _ in onTick() }
    }
}

/// The in-progress assistant reply: plain text, updated per token.
private struct StreamingRowView: View {
    @ObservedObject var streaming: StreamingState
    let assistantName: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(Color.primary).frame(width: 28, height: 28)
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .systemBackground))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(assistantName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if streaming.text.isEmpty {
                    Text("考え中…").foregroundStyle(.secondary)
                } else {
                    Text(streaming.text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Isolated stats line: observes LlamaService directly so its ~4 Hz
/// tok/s updates re-render only this tiny view, not the whole chat.
private struct GenerationStatsView: View {
    @ObservedObject var llama: LlamaService
    let isGenerating: Bool
    var body: some View {
        Group {
            if isGenerating || llama.generatedTokens > 0 {
                Text(String(format: "%.1f tok/s ・ %d tokens ・ RAM %.0f MB", llama.tokensPerSecond, llama.generatedTokens, LlamaService.memoryUsageMB))
            } else {
                Text("KernelPlus はこの iPad 上でローカルに動作します")
            }
        }
        .font(.caption2).foregroundStyle(.secondary)
    }
}
/// Edit-and-resend sheet for a user message (ChatGPT-style).
struct EditMessageView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    let onSend: (String) -> Void
    init(initialText: String, onSend: @escaping (String) -> Void) {
        _text = State(initialValue: initialText)
        self.onSend = onSend
    }
    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding()
                .navigationTitle("メッセージを編集")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("送信") { onSend(text); dismiss() }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
    }
}
struct ExportItem: Identifiable { let url: URL; var id: String { url.path } }
struct ShareSheetView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
