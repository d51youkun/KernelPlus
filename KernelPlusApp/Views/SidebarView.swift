import SwiftUI
/// ChatGPT-for-iPad style sidebar: prominent New Chat button, search,
/// flat conversation list grouped by date, models/settings at the bottom.
struct SidebarView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Binding var showModels: Bool
    @Binding var showSettings: Bool
    @State private var query = ""

    private var groups: [(String, [Conversation])] {
        guard !query.isEmpty else { return vm.groupedByDate }
        return vm.groupedByDate.compactMap { label, convs in
            let f = convs.filter { $0.title.localizedCaseInsensitiveContains(query) }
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
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("チャットを検索", text: $query)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(12)

            List {
                ForEach(groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { conv in
                            Button { vm.select(conv) } label: {
                                Text(conv.title).lineLimit(1).foregroundStyle(.primary)
                            }
                            .listRowBackground(vm.selectedId == conv.id ? Color.primary.opacity(0.10) : Color.clear)
                            .swipeActions { Button(role: .destructive) { vm.deleteConversation(conv) } label: { Label("削除", systemImage: "trash") } }
                        }
                    }
                }
            }
            .listStyle(.plain)

            Divider()
            HStack(spacing: 8) {
                Button { showModels = true } label: {
                    HStack { Image(systemName: "cube.box"); Text("モデル管理") }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                Spacer()
                Button { showSettings = true } label: {
                    HStack { Image(systemName: "gearshape"); Text("設定") }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
    }
}
