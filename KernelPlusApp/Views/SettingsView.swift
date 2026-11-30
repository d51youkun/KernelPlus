import SwiftUI
struct SettingsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var memory = MemoryStore.shared
    @State private var newMemory = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("AIの名前", text: $vm.settings.aiName)
                } header: { Text("AI") } footer: {
                    Text("アシスタントの表示名です。会話画面と書き出しに使われます。")
                }
                Section {
                    Toggle("開発者モード", isOn: $vm.settings.devMode)
                    Toggle("JavaScriptを自動実行", isOn: $vm.settings.autoRunJS)
                } header: { Text("コード生成") } footer: {
                    Text("全モデルに、直接回答する開発者向けの指示（断らない・コード優先・Web検索結果を活用）を自動で追加します。検閲なしモデルで特に効きます。")
                }
                Section {
                    Toggle("メモリを使う", isOn: $vm.settings.useMemory)
                    ForEach(memory.items, id: \.self) { item in Text(item).font(.subheadline) }
                        .onDelete { memory.remove(at: $0) }
                    HStack {
                        TextField("覚えさせたいことを入力", text: $newMemory)
                        Button("追加") { memory.add(newMemory); newMemory = "" }
                            .disabled(newMemory.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: { Text("メモリ") } footer: {
                    Text("保存した事実は全ての会話の応答に反映されます。チャットで「覚えて：〜」と送っても保存できます。")
                }
                Section {
                    Toggle("Web検索を使う", isOn: $vm.settings.webSearch)
                } header: { Text("Web検索") } footer: {
                    Text("送信時にDuckDuckGoで検索し、結果を応答の参考情報として渡します（通信が必要です）。")
                }
                Section("生成パラメーター") {
                    slider("Temperature", value: $vm.settings.params.temperature, range: 0...2, step: 0.05)
                    slider("Top P", value: $vm.settings.params.topP, range: 0...1, step: 0.01)
                    Stepper("Top K: \(vm.settings.params.topK)", value: $vm.settings.params.topK, in: 1...100)
                    Stepper("コンテキスト: \(vm.settings.params.contextSize)", value: $vm.settings.params.contextSize, in: 512...16384, step: 512)
                    Stepper("最大トークン: \(vm.settings.params.maxTokens)", value: $vm.settings.params.maxTokens, in: 64...4096, step: 64)
                }
                Section("既定のシステムプロンプト") {
                    TextEditor(text: $vm.settings.defaultSystemPrompt).frame(minHeight: 80)
                }
                Section { Text("パラメーターは次回モデル読み込み時から反映されます").font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("設定")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { vm.saveSettings(); dismiss() } } }
        }
    }
    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(label); Spacer(); Text(String(format: "%.2f", value.wrappedValue)).foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: step)
        }
    }
}
struct ConversationSettingsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("この会話のシステムプロンプト") {
                    if let conv = vm.selected {
                        TextEditor(text: Binding(get: { conv.systemPrompt }, set: { v in vm.updateSelected { $0.systemPrompt = v } })).frame(minHeight: 120)
                    }
                }
                Section("この会話のモデル") {
                    if let conv = vm.selected {
                        Picker("モデル", selection: Binding(get: { conv.modelId }, set: { id in vm.updateSelected { $0.modelId = id } })) {
                            Text("既定のモデル").tag(UUID?.none)
                            ForEach(vm.modelManager.models) { m in Text(m.name).tag(Optional(m.id)) }
                        }
                    }
                }
            }
            .navigationTitle("会話の設定")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } } }
        }
    }
}
