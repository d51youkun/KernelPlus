import AVFoundation
/// Read-aloud for assistant messages (ChatGPT-style), using the system
/// speech synthesizer with a Japanese voice.
final class TTSService {
    static let shared = TTSService()
    private let synth = AVSpeechSynthesizer()
    func speak(_ text: String) {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "ja-JP")
        utterance.rate = 0.52
        synth.speak(utterance)
    }
    func stop() { if synth.isSpeaking { synth.stopSpeaking(at: .immediate) } }
}
