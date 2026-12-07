import SwiftUI
struct ContentView: View {
    @EnvironmentObject var vm: ChatViewModel
    @State private var showModels = false
    @State private var showSettings = false
    @State private var showImageGen = false
    var body: some View {
        NavigationSplitView {
            SidebarView(showModels: $showModels, showSettings: $showSettings, showImageGen: $showImageGen)
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
        } detail: {
            ChatView()
        }
        .sheet(isPresented: $showModels) { ModelManagerView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showImageGen) { ImageGenView() }
    }
}
