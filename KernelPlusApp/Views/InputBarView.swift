import SwiftUI
struct InputBarView: View {
    @Binding var text: String
    let isGenerating: Bool
    let isRecording: Bool
    var onSend: () -> Void
    var onStop: () -> Void
    var onMic: () -> Void
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button(action: onMic) { Image(systemName: isRecording ? "mic.fill" : "mic").foregroundStyle(isRecording ? .red : .primary) }
            TextField("メッセージを入力", text: $text, axis: .vertical).lineLimit(1...6).textFieldStyle(.roundedBorder)
            if isGenerating {
                Button(action: onStop) { Image(systemName: "stop.circle.fill").font(.title2).foregroundStyle(.red) }
                    .accessibilityLabel("生成を停止")
            } else {
                Button(action: onSend) { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(8)
    }
}
