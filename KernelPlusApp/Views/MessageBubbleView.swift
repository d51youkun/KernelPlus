import SwiftUI
/// ChatGPT-style message row: user messages are soft gray bubbles on the
/// right; assistant messages are plain full-width text with a small avatar.
/// While streaming, assistant text is rendered plain; Markdown comes from
/// MarkdownCache so completed messages are parsed only once, ever.
/// Conforms to Equatable so SwiftUI can skip re-rendering rows whose
/// inputs did not change (used via .equatable() in the message list).
struct MessageBubbleView: View {
    @EnvironmentObject var vm: ChatViewModel
    let message: Message
    var assistantName: String = "KernelPlus"
    var streaming: Bool = false
    var streamingSuffix: String = ""

    private var displayContent: String { message.content + streamingSuffix }

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 90)
                Text(message.content)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 18))
                    .contextMenu {
                        Button { UIPasteboard.general.string = message.content } label: { Label("コピー", systemImage: "doc.on.doc") }
                        Button { vm.editingMessage = message } label: { Label("編集して再送信", systemImage: "pencil") }
                    }
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7).fill(Color.primary).frame(width: 28, height: 28)
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .systemBackground))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(assistantName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Group {
                        if streaming {
                            Text(displayContent.isEmpty ? " " : displayContent)
                        } else {
                            Text(MarkdownCache.shared.attributed(for: displayContent))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contextMenu {
                    Button { UIPasteboard.general.string = displayContent } label: { Label("コピー", systemImage: "doc.on.doc") }
                    Button { TTSService.shared.speak(displayContent) } label: { Label("読み上げ", systemImage: "speaker.wave.2") }
                    Button { TTSService.shared.stop() } label: { Label("読み上げを停止", systemImage: "stop.circle") }
                }
            }
        }
    }
}

extension MessageBubbleView: Equatable {
    static func == (lhs: MessageBubbleView, rhs: MessageBubbleView) -> Bool {
        lhs.message == rhs.message && lhs.assistantName == rhs.assistantName && lhs.streaming == rhs.streaming && lhs.streamingSuffix == rhs.streamingSuffix
    }
}
