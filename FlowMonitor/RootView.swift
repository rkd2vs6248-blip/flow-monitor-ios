import SwiftUI

// MARK: - 根视图

struct RootView: View {
    @EnvironmentObject var store: FlowStore

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            WebAppView()
                .ignoresSafeArea(.keyboard)
            FlowFloatView()
                .environmentObject(store)
        }
    }
}

// 悬浮条：只显示跳点 / 免流
struct FlowFloatView: View {
    @EnvironmentObject var store: FlowStore
    @State private var offset: CGSize = .zero
    @State private var base: CGSize = .zero
    @AppStorage("float.hidden") private var hidden = false
    @AppStorage("float.y") private var savedY: Double = -1
    @AppStorage("float.x") private var savedX: Double = -1

    var body: some View {
        if !hidden {
            HStack(spacing: 6) {
                Text("跳点:" + (store.jumpText))
                    .foregroundColor(.white)
                Text("免流:" + (store.freeText))
                    .foregroundColor(.white)
            }
            .font(.system(size: 12, weight: .regular, design: .monospaced))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.62))
            .cornerRadius(7)
            .offset(x: (savedX >= 0 ? CGFloat(savedX) : 0) + offset.width,
                    y: (savedY >= 0 ? CGFloat(savedY) : -58) + offset.height)
            .highPriorityGesture(
                // minimumDistance 保证轻触不会触发拖动，只有真正拖动才移动
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .onChanged { v in
                        offset = v.translation
                    }
                    .onEnded { v in
                        let moved = abs(v.translation.width) > 12 || abs(v.translation.height) > 12
                        if moved {
                            let nx = (savedX >= 0 ? CGFloat(savedX) : 0) + v.translation.width
                            let ny = (savedY >= 0 ? CGFloat(savedY) : -58) + v.translation.height
                            savedX = Double(nx)
                            savedY = Double(ny)
                        }
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            offset = .zero
                        }
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.easeOut(duration: 0.15)) { hidden = true }
            }
        }
    }
}
