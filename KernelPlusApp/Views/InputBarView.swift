import SwiftUI
/// ChatGPT-style floating composer: one rounded capsule containing the
/// text field, a mic button, and a black circular send/stop button.
struct InputBarView: View {
    @Binding var text: String
    let isGenerating: Bool
    let isRecording: Bool
    var onSend: () -> Void
    var onStop: () -> Void
    var onMic: () -> Void

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField("メッセージを入力…", text: $text, axis: .vertical)
                .lineLimit(1...8)
                .padding(.leading, 10)
                .padding(.vertical, 8)
            Button(action: onMic) {
                Image(systemName: isRecording ? "mic.fill" : "mic")
                    .font(.system(size: 17))
                    .foregroundStyle(isRecording ? .red : .secondary)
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
                Button(action: onSend) {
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
