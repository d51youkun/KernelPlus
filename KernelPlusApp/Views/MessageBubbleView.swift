import SwiftUI
/// ChatGPT-style message row: user messages are soft gray bubbles on the
/// right; assistant messages are plain full-width text with a small avatar.
/// While streaming, assistant text is rendered plain; Markdown comes from
/// MarkdownCache so completed messages are parsed only once, ever.
/// Conforms to Equatable so SwiftUI can skip re-rendering rows whose
/// inputs did not change (used via .equatable() in the message list).
struct MessageBubbleView: View {
    let message: Message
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
                    .textSelection(.enabled)
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7).fill(Color.primary).frame(width: 28, height: 28)
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .systemBackground))
                }
                Group {
                    if streaming {
                        Text(displayContent.isEmpty ? " " : displayContent)
                    } else {
                        Text(MarkdownCache.shared.attributed(for: displayContent))
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

extension MessageBubbleView: Equatable {
    static func == (lhs: MessageBubbleView, rhs: MessageBubbleView) -> Bool {
        lhs.message == rhs.message && lhs.streaming == rhs.streaming && lhs.streamingSuffix == rhs.streamingSuffix
    }
}
