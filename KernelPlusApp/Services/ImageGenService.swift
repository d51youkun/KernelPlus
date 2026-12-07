import Foundation
import UIKit
import CMirage

/// Image-generation model presets (stable-diffusion.cpp via the MirageC
/// shim). Single-file GGUF checkpoints, stored separately from chat models.
struct ImagePreset: Identifiable {
    var id: String { url }
    let name: String
    let url: String
    let note: String
    let steps: Int32
    let cfg: Float
    let size: Int32
    var fileName: String { URL(string: url)?.lastPathComponent ?? "model.gguf" }
    static let all: [ImagePreset] = [
        .init(name: "SDXS-512 高速 (Q8_0)", url: "https://huggingface.co/concedo/sdxs-512-tinySDdistilled-GGUF/resolve/main/sdxs-512-tinySDdistilled_Q8_0.gguf", note: "1ステップ生成・512px・約0.68GB・一番速い", steps: 1, cfg: 1.0, size: 512),
        .init(name: "SDXL-Turbo (Q8_0)", url: "https://huggingface.co/OlegSkutte/sdxl-turbo-GGUF/resolve/main/sd_xl_turbo_1.0.q8_0.gguf", note: "1024px・4ステップ・約4.1GB・高画質", steps: 4, cfg: 1.0, size: 1024),
    ]
}

private final class SDProgressBox: @unchecked Sendable {
    var handler: (Int32, Int32) -> Void = { _, _ in }
}

/// Downloads and runs image models. Chat (llama) and image (sd.cpp) models
/// are mutually exclusive in RAM: generating an image unloads the chat
/// model first, and the chat side reloads it on demand afterwards.
final class ImageGenService: NSObject, ObservableObject {
    static let shared = ImageGenService()
    @Published var isGenerating = false
    @Published var progressText = ""
    @Published var progressFraction: Double = 0
    @Published var resultImage: UIImage?
    @Published var errorText: String?
    @Published var downloadingName: String?
    @Published var downloadProgress: Double = 0
    @Published var localFiles: [String] = []

    static var modelsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ImageModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var session: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private final class PendingBox: @unchecked Sendable { var fileName = "" }
    private let pending = PendingBox()
    private let progressBox = SDProgressBox()

    override init() {
        super.init()
        refreshLocal()
    }

    func refreshLocal() {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Self.modelsDirectory.path)) ?? []
        localFiles = files.filter { $0.hasSuffix(".gguf") || $0.hasSuffix(".safetensors") }.sorted()
    }

    /// Same download shape as ModelManager (which works on device):
    /// a fresh session per download, delegate callbacks on the main
    /// queue, and the finished file moved synchronously.
    func download(_ preset: ImagePreset) {
        guard downloadingName == nil, let url = URL(string: preset.url) else { return }
        errorText = nil
        pending.fileName = preset.fileName
        downloadingName = preset.fileName
        downloadProgress = 0
        let config = URLSessionConfiguration.default
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        downloadTask = session?.downloadTask(with: url)
        downloadTask?.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        session?.invalidateAndCancel()
        session = nil
        downloadingName = nil
    }

    func delete(fileName: String) {
        try? FileManager.default.removeItem(at: Self.modelsDirectory.appendingPathComponent(fileName))
        refreshLocal()
    }

    /// View-facing wrapper: mirrors the outcome into the published
    /// state used by ImageGenView.
    @MainActor func generate(prompt: String, preset: ImagePreset, baseImage: UIImage? = nil, strength: Float = 0.65) {
        errorText = nil
        resultImage = nil
        generateImage(prompt: prompt, preset: preset, baseImage: baseImage, strength: strength) { [weak self] _, error in
            if let error { self?.errorText = error }
        }
    }

    /// Completion-based generation shared by the image screen and the
    /// chat screen. The completion always fires on the main queue.
    /// Chat and image models are mutually exclusive in RAM, so the
    /// chat model is unloaded first.
    @MainActor func generateImage(prompt: String, preset: ImagePreset, baseImage: UIImage? = nil, strength: Float = 0.65, completion: @escaping (UIImage?, String?) -> Void) {
        guard !isGenerating else { completion(nil, "生成中です"); return }
        guard localFiles.contains(preset.fileName) else { completion(nil, "先にモデルをダウンロードしてください"); return }
        if LlamaService.shared.isGenerating { completion(nil, "チャットの生成が終わってから使ってください"); return }
        isGenerating = true
        progressFraction = 0
        progressText = "モデルを読み込み中…"
        LlamaService.shared.unload()
        let modelPath = Self.modelsDirectory.appendingPathComponent(preset.fileName).path
        let box = progressBox
        box.handler = { [weak self] step, total in
            DispatchQueue.main.async {
                self?.progressFraction = Double(step) / Double(max(total, 1))
                self?.progressText = "生成中 \(step)/\(total) ステップ"
            }
        }
        mirage_set_progress_callback({ step, total, _, userData in
            guard let userData else { return }
            Unmanaged<SDProgressBox>.fromOpaque(UnsafeRawPointer(userData)).takeUnretainedValue().handler(step, total)
        }, Unmanaged.passUnretained(box).toOpaque())
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Self.runGeneration(modelPath: modelPath, prompt: prompt, preset: preset, baseImage: baseImage, strength: strength)
            mirage_set_progress_callback(nil, nil)
            DispatchQueue.main.async {
                self?.isGenerating = false
                if let image = outcome.image { self?.resultImage = image }
                completion(outcome.image, outcome.error)
            }
        }
    }

    /// Convert a picked photo into tightly packed RGB8 at the model's
    /// generation size (aspect-fill center crop, orientation normalized).
    private static func rgbData(from image: UIImage, size: Int) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let normalized = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let cg = normalized.cgImage else { return nil }
        var data = Data(count: size * size * 3)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 3, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            let scale = max(CGFloat(size) / CGFloat(cg.width), CGFloat(size) / CGFloat(cg.height))
            let w = CGFloat(cg.width) * scale, h = CGFloat(cg.height) * scale
            ctx.draw(cg, in: CGRect(x: (CGFloat(size) - w) / 2, y: (CGFloat(size) - h) / 2, width: w, height: h))
            return true
        }
        return ok ? data : nil
    }

    private static func runGeneration(modelPath: String, prompt: String, preset: ImagePreset, baseImage: UIImage?, strength: Float) -> (image: UIImage?, error: String?) {
        let baseRGB = baseImage.flatMap { rgbData(from: $0, size: Int(preset.size)) }
        if baseImage != nil && baseRGB == nil { return (nil, "元画像の変換に失敗しました") }
        var outcome: (image: UIImage?, error: String?) = (nil, nil)
        modelPath.withCString { cPath in
            prompt.withCString { cPrompt in
                var paths = mirage_model_paths()
                paths.diffusion_model_path = cPath
                guard let ctx = mirage_ctx_create(&paths) else {
                    outcome = (nil, String(cString: mirage_last_error()))
                    return
                }
                defer { mirage_ctx_free(ctx) }
                var params = mirage_gen_params()
                params.prompt = cPrompt
                params.width = preset.size
                params.height = preset.size
                params.steps = preset.steps
                params.cfg_scale = preset.cfg
                params.seed = -1
                params.batch_size = 1
                if let rgb = baseRGB {
                    rgb.withUnsafeBytes { raw in
                        params.init_image_pixels = raw.baseAddress?.assumingMemoryBound(to: UInt8.self)
                        params.init_image_width = preset.size
                        params.init_image_height = preset.size
                        params.strength = strength
                        outcome = invokeGenerate(ctx: ctx, params: &params)
                    }
                } else {
                    outcome = invokeGenerate(ctx: ctx, params: &params)
                }
            }
        }
        return outcome
    }

    private static func invokeGenerate(ctx: OpaquePointer, params: UnsafePointer<mirage_gen_params>) -> (image: UIImage?, error: String?) {
        guard let result = mirage_generate(ctx, params) else {
            return (nil, String(cString: mirage_last_error()))
        }
        defer { mirage_free_image(result) }
        let w = Int(result.pointee.width)
        let h = Int(result.pointee.height)
        let ch = Int(result.pointee.channels)
        guard w > 0, h > 0, ch == 4, let pixels = result.pointee.pixels else {
            return (nil, "画像データが不正でした")
        }
        let data = Data(bytes: pixels, count: w * h * ch)
        guard let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: w * ch, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false,
                               intent: .defaultIntent) else {
            return (nil, "画像の変換に失敗しました")
        }
        return (UIImage(cgImage: cg), nil)
    }
}

extension ImageGenService: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Move synchronously: the temp file is deleted when this returns.
        let dest = Self.modelsDirectory.appendingPathComponent(pending.fileName)
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.moveItem(at: location, to: dest)
        DispatchQueue.main.async {
            self.downloadingName = nil
            self.downloadTask = nil
            self.session = nil
            self.refreshLocal()
        }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let f = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async { self.downloadProgress = f }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, (error as NSError).code != NSURLErrorCancelled else { return }
        DispatchQueue.main.async {
            self.downloadingName = nil
            self.downloadTask = nil
            self.session = nil
            self.errorText = error.localizedDescription
        }
    }
}
