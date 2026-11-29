import Foundation
import Speech
import AVFoundation
@MainActor
final class SpeechRecognitionService: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    func toggle(onUpdate: @escaping (String) -> Void) { isRecording ? stop() : start(onUpdate: onUpdate) }
    func start(onUpdate: @escaping (String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioSession.sharedInstance().requestRecordPermission { _ in }
            guard status == .authorized else { return }
            Task { @MainActor in self.begin(onUpdate: onUpdate) }
        }
    }
    private func begin(onUpdate: @escaping (String) -> Void) {
        try? AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
        request = SFSpeechAudioBufferRecognitionRequest()
        guard let request, let recognizer, recognizer.isAvailable else { return }
        request.shouldReportPartialResults = true
        let input = audioEngine.inputNode
        task = recognizer.recognitionTask(with: request) { result, _ in
            if let result { let text = result.bestTranscription.formattedString; Task { @MainActor in self.transcript = text; onUpdate(text) } }
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
        audioEngine.prepare(); try? audioEngine.start(); isRecording = true
    }
    func stop() {
        audioEngine.stop(); audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); task?.cancel(); isRecording = false
    }
}
