import SwiftUI
struct MessageBubbleView: View {
    let message: Message
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .user { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.role == .user ? "あなた" : "KernelPlus").font(.caption).foregroundStyle(.secondary)
                // Lightweight Markdown rendering via AttributedString
                Text((try? AttributedString(markdown: message.content.isEmpty ? "…" : message.content)) ?? AttributedString(message.content))
                    .textSelection(.enabled)
            }
            .padding(10)
            .background(message.role == .user ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if message.role != .user { Spacer(minLength: 60) }
        }
    }
}
