import Foundation
/// Wraps LlamaBridge and streams tokens. Cancellation: cancelling the
/// consuming Task (or calling cancel()) stops generation immediately.
/// Token statistics are published at most ~4x/sec: updating @Published
/// properties per token was a major source of UI lag.
@MainActor
final class LlamaService: ObservableObject {
    static let shared = LlamaService()
    @Published var isLoaded = false
    @Published var isGenerating = false
    @Published var loadedModelId: UUID?
    @Published var tokensPerSecond: Double = 0
    @Published var generatedTokens: Int = 0
    private let bridge = LlamaBridge()
    private init() { LlamaBridge.initializeBackend() }

    func configure(_ p: GenerationParams) {
        bridge.temperature = Float(p.temperature)
        bridge.topP = Float(p.topP)
        bridge.topK = Int32(p.topK)
        bridge.contextLength = Int32(p.contextSize)
        bridge.maxNewTokens = Int32(p.maxTokens)
        bridge.nGpuLayers = 99
    }
    func loadModel(_ entry: ModelEntry, params: GenerationParams) async throws {
        if loadedModelId == entry.id, bridge.isModelLoaded { return }
        configure(params)
        let path = entry.fileURL.path
        let b = bridge
        try await Task.detached(priority: .userInitiated) {
            try b.loadModel(fromPath: path)
        }.value
        isLoaded = true; loadedModelId = entry.id
    }
    func unload() { bridge.unloadModel(); isLoaded = false; loadedModelId = nil }
    func cancel() { bridge.cancelGeneration() }

    func generate(messages: [[String: String]]) -> AsyncThrowingStream<String, Error> {
        isGenerating = true; generatedTokens = 0; tokensPerSecond = 0
        let start = Date()
        // Counters live off the main actor (the bridge invokes its callback
        // serially); stats are published throttled to ~4x/sec.
        final class Stats: @unchecked Sendable { var count = 0; var lastPublish = Date.distantPast }
        let stats = Stats()
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { [weak self] _ in
                self?.bridge.cancelGeneration()
            }
            bridge.generate(fromMessages: messages) { piece, isDone, error in
                if let error { continuation.finish(throwing: error); return }
                if isDone { continuation.finish(); return }
                if let piece {
                    continuation.yield(piece)
                    stats.count += 1
                    let now = Date()
                    if now.timeIntervalSince(stats.lastPublish) > 0.25 {
                        stats.lastPublish = now
                        let c = stats.count, s = start
                        Task { @MainActor in
                            self.generatedTokens = c
                            let elapsed = Date().timeIntervalSince(s)
                            if elapsed > 0.2 { self.tokensPerSecond = Double(c) / elapsed }
                        }
                    }
                }
            }
        }
    }
    func generationFinished() { isGenerating = false }
    var modelDescription: String? { bridge.modelDescription }
    /// Resident memory of this process, in MB.
    nonisolated static var memoryUsageMB: Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) } }
        return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
    }
}
