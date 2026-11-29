import SwiftUI
struct ChatView: View {
    @EnvironmentObject var vm: ChatViewModel
    @StateObject private var speech = SpeechRecognitionService()
    @State private var input = ""
    @State private var showConvSettings = false
    @State private var exportURL: URL?
    var body: some View {
        VStack(spacing: 0) {
            if let conv = vm.selected {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(conv.messages.filter { $0.role != .system }) { msg in
                                MessageBubbleView(message: msg).id(msg.id)
                            }
                            if let s = vm.statusText { Text(s).font(.footnote).foregroundStyle(.secondary) }
                        }
                        .padding()
                    }
                    .onChange(of: conv.messages.last?.content) { _, _ in
                        if let last = conv.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                Divider()
                statusBar(conv: conv)
                InputBarView(text: $input, isGenerating: vm.isGenerating, isRecording: speech.isRecording,
                             onSend: { vm.send(input); input = "" },
                             onStop: { vm.cancelGeneration() },
                             onMic: { speech.toggle { text in input = text } })
            } else {
                ContentUnavailableView("会話がありません", systemImage: "bubble.left.and.bubble.right", description: Text("左上のボタンから新しい会話を作成してください"))
            }
        }
        .navigationTitle(vm.selected?.title ?? "KernelPlus")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let conv = vm.selected {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("モデル", selection: Binding(get: { conv.modelId }, set: { id in vm.updateSelected { $0.modelId = id } })) {
                            Text("既定のモデル").tag(UUID?.none)
                            ForEach(vm.modelManager.models) { m in Text(m.name).tag(Optional(m.id)) }
                        }
                        Button { showConvSettings = true } label: { Label("会話の設定", systemImage: "slider.horizontal.3") }
                        Button { exportURL = vm.exportMarkdown(conv) } label: { Label("Markdownで書き出し", systemImage: "square.and.arrow.up") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .sheet(isPresented: $showConvSettings) { ConversationSettingsView() }
        .sheet(item: Binding(get: { exportURL.map { ExportItem(url: $0) } }, set: { exportURL = $0?.url })) { item in
            ShareSheetView(url: item.url)
        }
    }
    private func statusBar(conv: Conversation) -> some View {
        HStack(spacing: 12) {
            Text(vm.activeModel(for: conv)?.name ?? "モデル未選択").lineLimit(1)
            Spacer()
            if vm.isGenerating || vm.llama.generatedTokens > 0 {
                Text(String(format: "%.1f tok/s", vm.llama.tokensPerSecond))
                Text("\(vm.llama.generatedTokens) tokens")
            }
            Text(String(format: "RAM %.0f MB", LlamaService.memoryUsageMB))
        }
        .font(.caption).foregroundStyle(.secondary).padding(.horizontal).padding(.vertical, 4)
    }
}
struct ExportItem: Identifiable { let url: URL; var id: String { url.path } }
struct ShareSheetView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
