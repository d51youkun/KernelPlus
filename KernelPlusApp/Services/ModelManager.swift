import Foundation
/// Downloads GGUF files from Hugging Face / direct URLs, with progress.
@MainActor
final class ModelManager: NSObject, ObservableObject {
    static let shared = ModelManager()
    @Published var models: [ModelEntry] = []
    @Published var downloadingName: String?
    @Published var downloadProgress: Double = 0
    @Published var downloadError: String?
    private var session: URLSession?
    private var pendingName = ""
    private var pendingSource = ""
    private var completion: ((Result<ModelEntry, Error>) -> Void)?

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
    func download(from urlString: String) {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespaces)), urlString.lowercased().contains(".gguf") else {
            downloadError = "GGUFファイルのURLを入力してください"; return
        }
        downloadError = nil; downloadProgress = 0
        pendingName = url.deletingPathExtension().lastPathComponent
        pendingSource = urlString
        downloadingName = pendingName
        let config = URLSessionConfiguration.default
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        session?.downloadTask(with: url).resume()
    }
    func cancelDownload() { session?.invalidateAndCancel(); session = nil; downloadingName = nil }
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
        Task { @MainActor in
            let fileName = (self.pendingSource as NSString).lastPathComponent.isEmpty ? "model.gguf" : URL(string: self.pendingSource)?.lastPathComponent ?? "model.gguf"
            let dest = Self.modelsDirectory.appendingPathComponent(fileName)
            do {
                if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
                try FileManager.default.moveItem(at: location, to: dest)
                let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                let entry = ModelEntry(name: self.pendingName, fileName: fileName, sizeBytes: Int64(size), sourceURL: self.pendingSource)
                self.models.append(entry); self.saveIndex()
            } catch { self.downloadError = error.localizedDescription }
            self.downloadingName = nil; self.session = nil
        }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { Task { @MainActor in self.downloadError = error.localizedDescription; self.downloadingName = nil } }
    }
}
