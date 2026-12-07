import SwiftUI
import Photos

struct ImageGenView: View {
    @ObservedObject private var service = ImageGenService.shared
    @State private var prompt = ""
    @State private var selectedFile: String?
    @State private var savedMessage = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if service.downloadingName != nil {
                    Section("ダウンロード中") {
                        ProgressView(value: service.downloadProgress) { Text("\(Int(service.downloadProgress * 100))%") }
                        Button("キャンセル", role: .destructive) { service.cancelDownload() }
                    }
                }
                Section("画像モデル") {
                    ForEach(ImagePreset.all) { preset in
                        if service.localFiles.contains(preset.fileName) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(preset.name)
                                    Text(preset.note).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedFile == preset.fileName {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { selectedFile = preset.fileName }
                            .swipeActions {
                                Button(role: .destructive) {
                                    service.delete(fileName: preset.fileName)
                                    if selectedFile == preset.fileName { selectedFile = nil }
                                } label: { Label("削除", systemImage: "trash") }
                            }
                        } else {
                            Button { service.download(preset) } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(preset.name).foregroundStyle(.primary)
                                        Text(preset.note).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if service.downloadingName == preset.fileName {
                                        Text("\(Int(service.downloadProgress * 100))%").foregroundStyle(.secondary)
                                    } else {
                                        Text("ダウンロード").foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(service.downloadingName != nil)
                        }
                    }
                }
                if let err = service.errorText {
                    Section { Text(err).foregroundStyle(.red).font(.footnote) }
                }
                Section("生成") {
                    TextField("作りたい画像の説明（英語がおすすめ）", text: $prompt, axis: .vertical)
                        .lineLimit(2...4)
                    Button {
                        if let f = selectedFile, let p = ImagePreset.all.first(where: { $0.fileName == f }) {
                            savedMessage = ""
                            service.generate(prompt: prompt, preset: p)
                        }
                    } label: {
                        HStack { Image(systemName: "wand.and.stars"); Text("画像を生成") }
                    }
                    .disabled(prompt.isEmpty || selectedFile == nil || service.isGenerating)
                    if service.isGenerating {
                        ProgressView(value: service.progressFraction) { Text(service.progressText) }
                    }
                }
                if let img = service.resultImage {
                    Section("結果") {
                        Image(uiImage: img).resizable().scaledToFit()
                        Button("写真に保存") { save(img) }
                        if !savedMessage.isEmpty {
                            Text(savedMessage).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Text("画像モデルはチャット用モデルとは別に読み込みます。生成前にチャットのモデルは自動で降ろされ、チャットに戻ると自動で読み直します。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("画像生成")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
            }
            .onAppear { selectFirstAvailable() }
            .onChange(of: service.localFiles) { _ in selectFirstAvailable() }
        }
    }

    private func selectFirstAvailable() {
        if selectedFile == nil || !(selectedFile.map { service.localFiles.contains($0) } ?? false) {
            selectedFile = ImagePreset.all.first(where: { service.localFiles.contains($0.fileName) })?.fileName
        }
    }

    private func save(_ image: UIImage) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        } completionHandler: { ok, _ in
            DispatchQueue.main.async { savedMessage = ok ? "写真に保存しました" : "保存に失敗しました（写真へのアクセス許可を確認してください）" }
        }
    }
}
