import SwiftUI
/// ChatGPT-style message row: user messages are soft gray bubbles on the
/// right; assistant messages are plain full-width text with a small avatar.
/// While streaming, assistant text is rendered plain (Markdown parsing of a
/// growing string on every frame was a source of lag); Markdown is applied
/// once generation completes.
struct MessageBubbleView: View {
    let message: Message
    var streaming: Bool = false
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
                        Text(message.content.isEmpty ? " " : message.content)
                    } else {
                        Text((try? AttributedString(markdown: message.content)) ?? AttributedString(message.content))
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
