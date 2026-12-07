import SwiftUI
import UniformTypeIdentifiers

/// ChatGPT-style floating composer: one rounded capsule containing the
/// text view, attach/mic buttons, and a black circular send/stop button.
///
/// The text editor is a UITextView (see GrowingTextView), NOT a SwiftUI
/// TextField: SwiftUI's multiline TextField (axis: .vertical) has a
/// severe lag bug with Japanese IME composition — keystrokes and marked
/// text took ~1 second to appear. UITextView handles composition
/// natively and stays instant. The text state lives in this view, so
/// keystrokes never re-render the chat screen.
struct InputBarView: View {
    let isGenerating: Bool
    var onSend: (String) -> Void
    var onStop: () -> Void
    var isImageMode: Bool = false
    var onToggleImageMode: () -> Void = {}
    @State private var text = ""
    @StateObject private var speech = SpeechRecognitionService()
    @State private var showImporter = false

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Button(action: onToggleImageMode) {
                Image(systemName: isImageMode ? "photo.fill" : "photo")
                    .font(.system(size: 16))
                    .foregroundStyle(isImageMode ? Color.accentColor : .secondary)
                    .frame(width: 32, height: 34)
                    .background(isImageMode ? Color.accentColor.opacity(0.15) : Color.clear, in: Circle())
            }
            .accessibilityLabel("画像生成モード")
            Button { showImporter = true } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 34)
            }
            .accessibilityLabel("テキストファイルを添付")
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(isImageMode ? "作りたい画像を入力…" : "メッセージを入力…")
                        .foregroundStyle(.secondary)
                        .padding(.leading, 9)
                        .padding(.top, 8)
                }
                GrowingTextView(text: $text)
            }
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
        .liquidGlass(cornerRadius: 26)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.plainText, .text, .json, .commaSeparatedText, .xml],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { attach(url) }
        }
    }

    /// Reads a text file and appends its contents to the draft, so the
    /// model can answer questions about it (ChatGPT-style attachment
    /// for text formats; the local models here are text-only).
    private func attach(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let content = String(data: data, encoding: .utf8) else { return }
        let clipped = String(content.prefix(8000))
        text += (text.isEmpty ? "" : "\n") + "[添付ファイル: " + url.lastPathComponent + "]\n" + clipped
    }
}

/// Self-sizing UITextView wrapper. External text changes (mic input,
/// file attach, clearing after send) are applied only when they differ
/// from what the editor itself last reported, so an update never
/// disturbs an in-progress IME composition.
struct GrowingTextView: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.font = UIFont.preferredFont(forTextStyle: .body)
        tv.backgroundColor = .clear
        tv.isScrollEnabled = false
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 4)
        tv.textContainer.lineFragmentPadding = 0
        tv.text = text
        context.coordinator.lastKnownText = text
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        if text != context.coordinator.lastKnownText {
            // Change came from outside the editor: apply it.
            tv.text = text
            context.coordinator.lastKnownText = text
        }
    }

    /// SwiftUI asks for the size; the text view measures its own
    /// content. No height state and no async dispatches per keystroke.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView tv: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 200
        let c = context.coordinator
        // SwiftUI re-asks for the size many times per layout pass (and
        // during the keyboard animation); measuring the text view is a
        // full TextKit layout, so cache by (text, width).
        if c.measuredText == tv.text, c.measuredWidth == width, let size = c.measuredSize {
            return size
        }
        let fitting = tv.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let size = CGSize(width: width, height: min(max(fitting.height, 36), 170))
        c.measuredText = tv.text; c.measuredWidth = width; c.measuredSize = size
        return size
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let parent: GrowingTextView
        var lastKnownText: String = ""
        var measuredText: String?
        var measuredWidth: CGFloat = 0
        var measuredSize: CGSize?
        init(_ parent: GrowingTextView) { self.parent = parent }

        func textViewDidChange(_ tv: UITextView) {
            lastKnownText = tv.text ?? ""
            parent.text = lastKnownText
        }
    }
}
