import SwiftUI
struct ModelManagerView: View {
    @EnvironmentObject var vm: ChatViewModel
    @ObservedObject private var manager = ModelManager.shared
    @State private var urlText = ""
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
                Section("おすすめ（Hugging Face）") {
                    ForEach(PresetModel.all) { preset in
                        Button { manager.download(from: preset.url) } label: {
                            VStack(alignment: .leading) { Text(preset.name).foregroundStyle(.primary); Text(preset.note).font(.caption).foregroundStyle(.secondary) }
                        }.disabled(manager.downloadingName != nil)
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
                    }
                }
            }
            .navigationTitle("モデル管理")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } } }
        }
    }
}
