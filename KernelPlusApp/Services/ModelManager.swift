import Foundation
import UIKit
/// Downloads GGUF files from Hugging Face / direct URLs, with progress.
@MainActor
final class ModelManager: NSObject, ObservableObject {
    static let shared = ModelManager()
    @Published var models: [ModelEntry] = []
    @Published var downloadingName: String?
    @Published var downloadProgress: Double = 0
    @Published var downloadError: String?
    private var session: URLSession?
    private var downloadBgTask: UIBackgroundTaskIdentifier = .invalid

    /// Keeps a model download going for a while after the user
    /// switches apps (iOS grants a limited window; best-effort).
    private func beginDownloadBackgroundTask() {
        guard downloadBgTask == .invalid else { return }
        downloadBgTask = UIApplication.shared.beginBackgroundTask(withName: "KernelPlus model download") { [weak self] in
            Task { @MainActor [weak self] in self?.endDownloadBackgroundTask() }
        }
    }
    private func endDownloadBackgroundTask() {
        if downloadBgTask != .invalid {
            UIApplication.shared.endBackgroundTask(downloadBgTask)
            downloadBgTask = .invalid
        }
    }
    /// Pending-download info shared with the URLSession delegate. The
    /// delegate runs off the main actor and must read these synchronously,
    /// so they live in a lock-free box written before the task starts
    /// (single download at a time, so no concurrent writes).
    private final class PendingBox: @unchecked Sendable { var name = ""; var source = "" }
    private let pending = PendingBox()

    nonisolated static var modelsDirectory: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private override init() { super.init(); restoreIndex() }
    func scan() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.modelsDirectory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var found: [ModelEntry] = []
        for f in files where f.pathExtension.lowercased() == "gguf" {
            let size = (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if let existing = models.first(where: { $0.fileName == f.lastPathComponent }) {
                var e = existing; e.sizeBytes = Int64(size); found.append(e)
            } else {
                found.append(ModelEntry(name: f.deletingPathExtension().lastPathComponent, fileName: f.lastPathComponent, sizeBytes: Int64(size)))
            }
        }
        models = found.sorted { $0.addedAt < $1.addedAt }
        saveIndex()
    }
    func delete(_ entry: ModelEntry) {
        try? FileManager.default.removeItem(at: entry.fileURL)
        models.removeAll { $0.id == entry.id }; saveIndex()
    }
    /// Changes only the display name; the file on disk keeps its name.
    func rename(_ entry: ModelEntry, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = models.firstIndex(where: { $0.id == entry.id }) else { return }
        models[i].name = trimmed
        saveIndex()
    }
    func download(from urlString: String) {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespaces)), urlString.lowercased().contains(".gguf") else {
            downloadError = "GGUFファイルのURLを入力してください"; return
        }
        downloadError = nil; downloadProgress = 0
        pending.name = url.deletingPathExtension().lastPathComponent
        pending.source = urlString
        downloadingName = pending.name
        beginDownloadBackgroundTask()
        let config = URLSessionConfiguration.default
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        session?.downloadTask(with: url).resume()
    }
    func cancelDownload() { session?.invalidateAndCancel(); session = nil; downloadingName = nil; endDownloadBackgroundTask() }
    /// Imports a GGUF file picked by the user (Files app / shared storage)
    /// by copying it into the Models directory.
    func importModel(from url: URL) {
        downloadError = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fileName = url.lastPathComponent
        guard fileName.lowercased().hasSuffix(".gguf") else { downloadError = "GGUFファイルを選んでください"; return }
        let dest = Self.modelsDirectory.appendingPathComponent(fileName)
        do {
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.copyItem(at: url, to: dest)
            let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if !models.contains(where: { $0.fileName == fileName }) {
                models.append(ModelEntry(name: url.deletingPathExtension().lastPathComponent, fileName: fileName, sizeBytes: Int64(size), sourceURL: "import"))
            }
            saveIndex(); scan()
        } catch { downloadError = error.localizedDescription }
    }
    private func saveIndex() {
        if let data = try? JSONEncoder().encode(models) { UserDefaults.standard.set(data, forKey: "kp.modelIndex") }
    }
    func restoreIndex() {
        if let data = UserDefaults.standard.data(forKey: "kp.modelIndex"), let saved = try? JSONDecoder().decode([ModelEntry].self, from: data) { models = saved }
        scan()
    }
}
extension ModelManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let p = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0
        Task { @MainActor in self.downloadProgress = p }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // CRITICAL: the temp file at `location` is deleted as soon as this
        // delegate method returns, so the move MUST happen synchronously
        // here. Deferring it into a Task (the old code) raced the deletion
        // and downloads failed at 99-100% with "couldn't be moved".
        let source = pending.source
        let name = pending.name
        let fileName = URL(string: source)?.lastPathComponent ?? "model.gguf"
        let dest = Self.modelsDirectory.appendingPathComponent(fileName)
        var newEntry: ModelEntry?
        var moveError: Error?
        do {
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.moveItem(at: location, to: dest)
            let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            newEntry = ModelEntry(name: name, fileName: fileName, sizeBytes: Int64(size), sourceURL: source)
        } catch { moveError = error }
        let entry = newEntry, failure = moveError
        Task { @MainActor in
            if let entry { self.models.append(entry); self.saveIndex() }
            if let failure { self.downloadError = failure.localizedDescription }
            self.downloadingName = nil; self.session = nil
            self.endDownloadBackgroundTask()
        }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { Task { @MainActor in self.downloadError = error.localizedDescription; self.downloadingName = nil; self.endDownloadBackgroundTask() } }
    }
}
