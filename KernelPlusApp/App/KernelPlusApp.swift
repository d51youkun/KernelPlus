import SwiftUI
@main
struct KernelPlusApp: App {
    @StateObject private var vm = ChatViewModel()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(vm) }
    }
}
