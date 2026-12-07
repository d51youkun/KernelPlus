import SwiftUI
import UniformTypeIdentifiers
struct ModelManagerView: View {
    @EnvironmentObject var vm: ChatViewModel
    @ObservedObject private var manager = ModelManager.shared
    @State private var urlText = ""
    @State private var renaming: ModelEntry?
    @State private var renameText = ""
    @State private var showImporter = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if let name = manager.downloadingName {
                    Section("ダウンロード中: \(name)") {
                        ProgressView(value: manager.downloadProgress) { Text("\(Int(manager.downloadProgress * 100))%") }
                        Button("キャンセル", role: .destructive) { manager.cancelDownload() }
                    }
                }
                if let err = manager.downloadError {
                    Section { Text(err).foregroundStyle(.red).font(.footnote) }
                }
                Section("URLからダウンロード") {
                    TextField("https://…/model.gguf", text: $urlText).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("ダウンロード") { manager.download(from: urlText); urlText = "" }.disabled(urlText.isEmpty || manager.downloadingName != nil)
                }
                Section("ファイルから追加") {
                    Button { showImporter = true } label: {
                        Label("GGUFファイルをインポート", systemImage: "square.and.arrow.down")
                    }
                    Text("「ファイル」アプリや共有ストレージにある .gguf を取り込めます").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(PresetCategory.allCases, id: \.self) { category in
                    Section(category.title) {
                        ForEach(PresetModel.inCategory(category)) { preset in
                            Button { manager.download(from: preset.url) } label: {
                                VStack(alignment: .leading) { Text(preset.name).foregroundStyle(.primary); Text(preset.note).font(.caption).foregroundStyle(.secondary) }
                            }.disabled(manager.downloadingName != nil)
                        }
                    }
                }
                Section("ダウンロード済み") {
                    if manager.models.isEmpty { Text("まだモデルがありません").foregroundStyle(.secondary) }
                    ForEach(manager.models) { model in
                        HStack {
                            VStack(alignment: .leading) { Text(model.name); Text(model.sizeText).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if vm.settings.activeModelId == model.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { vm.settings.activeModelId = model.id; vm.saveSettings() }
                        .swipeActions { Button(role: .destructive) { manager.delete(model) } label: { Label("削除", systemImage: "trash") } }
                        .contextMenu {
                            Button { renameText = model.name; renaming = model } label: { Label("名前を変更", systemImage: "pencil") }
                            Button(role: .destructive) { manager.delete(model) } label: { Label("削除", systemImage: "trash") }
                        }
                    }
                }
            }
            .alert("モデルの名前を変更", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("モデル名", text: $renameText)
                Button("キャンセル", role: .cancel) { renaming = nil }
                Button("変更") { if let target = renaming { manager.rename(target, to: renameText) }; renaming = nil }
            }
            .navigationTitle("モデル管理")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } } }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [UTType(filenameExtension: "gguf") ?? .data],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    manager.importModel(from: url)
                } else if case .failure(let error) = result {
                    manager.downloadError = error.localizedDescription
                }
            }
        }
    }
}
