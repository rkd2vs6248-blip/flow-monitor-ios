import SwiftUI

@main
struct FlowMonitorApp: App {
    @StateObject private var store = FlowStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(nil)
        }
    }
}
