import SwiftUI

// MARK: - 根视图：与网页版完全一致（内嵌网页 + 原生接口转发）

struct RootView: View {
    @EnvironmentObject var store: FlowStore

    var body: some View {
        WebAppView()
            .ignoresSafeArea(.keyboard)
    }
}
