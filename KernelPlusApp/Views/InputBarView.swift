import SwiftUI
/// ChatGPT-style floating composer: one rounded capsule containing the
/// text field, a mic button, and a black circular send/stop button.
///
/// The text state lives HERE, not in ChatView: when the text was a
/// @State of ChatView, every keystroke re-evaluated the whole chat
/// screen (message list included), which made typing feel drastically
/// slow. Now a keystroke re-renders only this small capsule.
struct InputBarView: View {
    let isGenerating: Bool
    var onSend: (String) -> Void
    var onStop: () -> Void
    @State private var text = ""
    @StateObject private var speech = SpeechRecognitionService()

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField("メッセージを入力…", text: $text, axis: .vertical)
                .lineLimit(1...8)
                .padding(.leading, 10)
                .padding(.vertical, 8)
            Button { speech.toggle { recognized in text = recognized } } label: {
                Image(systemName: speech.isRecording ? "mic.fill" : "mic")
                    .font(.system(size: 17))
                    .foregroundStyle(speech.isRecording ? .red : .secondary)
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel("音声入力")
            if isGenerating {
                Button(action: onStop) {
                    ZStack {
                        Circle().fill(Color.primary).frame(width: 34, height: 34)
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(uiColor: .systemBackground))
                    }
                }
                .accessibilityLabel("生成を停止")
            } else {
                Button {
                    let current = text
                    text = ""
                    onSend(current)
                } label: {
                    ZStack {
                        Circle().fill(canSend ? Color.primary : Color.primary.opacity(0.25)).frame(width: 34, height: 34)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color(uiColor: .systemBackground))
                    }
                }
                .disabled(!canSend)
                .accessibilityLabel("送信")
            }
        }
        .padding(6)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }
}
