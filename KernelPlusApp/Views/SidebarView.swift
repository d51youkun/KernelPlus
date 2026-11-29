import SwiftUI
struct SidebarView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Binding var showModels: Bool
    @Binding var showSettings: Bool
    var body: some View {
        List {
            ForEach(vm.groupedByDate, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1) { conv in
                        Button { vm.select(conv) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(conv.title).lineLimit(1).foregroundStyle(.primary)
                                Text(conv.updatedAt, style: .date).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(vm.selectedId == conv.id ? Color.accentColor.opacity(0.15) : nil)
                        .swipeActions { Button(role: .destructive) { vm.deleteConversation(conv) } label: { Label("削除", systemImage: "trash") } }
                    }
                }
            }
        }
        .navigationTitle("KernelPlus")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { vm.newConversation() } label: { Image(systemName: "square.and.pencil") }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { showModels = true } label: { Label("モデル", systemImage: "cube.box") }
                Spacer()
                Button { showSettings = true } label: { Label("設定", systemImage: "gearshape") }
            }
        }
    }
}
