import SwiftUI
/// ChatGPT-for-iPad style sidebar: prominent New Chat button, temporary
/// chat, full-text search, pinned + date-grouped conversation list with
/// pin/archive/rename, models/settings at the bottom.
struct SidebarView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Binding var showModels: Bool
    @Binding var showSettings: Bool
    @Binding var showImageGen: Bool
    @State private var query = ""
    @State private var showArchived = false
    @State private var renaming: Conversation?
    @State private var renameText = ""

    private var groups: [(String, [Conversation])] {
        let base = vm.displayGroups(showArchived: showArchived)
        guard !query.isEmpty else { return base }
        // Full-text search: title OR any message body.
        return base.compactMap { label, convs in
            let f = convs.filter { c in
                c.title.localizedCaseInsensitiveContains(query) ||
                c.messages.contains { $0.content.localizedCaseInsensitiveContains(query) }
            }
            return f.isEmpty ? nil : (label, f)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Button { vm.newConversation() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.pencil")
                        Text("新しいチャット")
                        Spacer()
                    }
                    .font(.body.weight(.medium))
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .liquidGlass(cornerRadius: 10, interactive: true)
                }
                .buttonStyle(.plain)
                Button { vm.newTemporaryConversation() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "hourglass")
                        Text("一時チャット")
                        Spacer()
                        Text("保存しない").font(.caption).foregroundStyle(.secondary)
                    }
                    .font(.body)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                Button { showImageGen = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "photo.badge.plus")
                        Text("画像生成")
                        Spacer()
                    }
                    .font(.body)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("チャットを検索", text: $query)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .liquidGlass(cornerRadius: 10)
            }
            .padding(12)

            List {
                ForEach(groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { conv in
                            Button { vm.select(conv) } label: {
                                HStack(spacing: 6) {
                                    if vm.isTransient(conv) { Image(systemName: "hourglass").font(.caption).foregroundStyle(.orange) }
                                    if vm.isArchived(conv) { Image(systemName: "archivebox").font(.caption).foregroundStyle(.secondary) }
                                    Text(conv.title).lineLimit(1).foregroundStyle(.primary)
                                }
                            }
                            .listRowBackground(vm.selectedId == conv.id ? Color.primary.opacity(0.10) : Color.clear)
                            .swipeActions {
                                Button(role: .destructive) { vm.deleteConversation(conv) } label: { Label("削除", systemImage: "trash") }
                                Button { vm.togglePin(conv) } label: { Label(vm.isPinned(conv) ? "ピン解除" : "ピン留め", systemImage: "pin") }
                                    .tint(.orange)
                            }
                            .contextMenu {
                                Button { vm.togglePin(conv) } label: { Label(vm.isPinned(conv) ? "ピンを外す" : "ピン留め", systemImage: vm.isPinned(conv) ? "pin.slash" : "pin") }
                                Button { renameText = conv.title; renaming = conv } label: { Label("名前を変更", systemImage: "pencil") }
                                Button { vm.toggleArchive(conv) } label: { Label(vm.isArchived(conv) ? "アーカイブを解除" : "アーカイブ", systemImage: "archivebox") }
                                Button(role: .destructive) { vm.deleteConversation(conv) } label: { Label("削除", systemImage: "trash") }
                            }
                        }
                    }
                }
                Section {
                    Toggle("アーカイブを表示", isOn: $showArchived)
                        .font(.subheadline)
                }
            }
            .listStyle(.plain)

            Divider()
            HStack(spacing: 8) {
                Button { showModels = true } label: {
                    HStack { Image(systemName: "cube.box"); Text("モデル管理") }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .liquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                Spacer()
                Button { showSettings = true } label: {
                    HStack { Image(systemName: "gearshape"); Text("設定") }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .liquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
        .alert("名前を変更", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("タイトル", text: $renameText)
            Button("キャンセル", role: .cancel) { renaming = nil }
            Button("保存") { if let c = renaming { vm.renameConversation(c, to: renameText) }; renaming = nil }
        }
    }
}
