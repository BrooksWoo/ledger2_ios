import SwiftUI

// MARK: - 根视图（对照 Android activity_main.xml：页面容器 + 底部导航 + 加号浮钮 + 抽屉/弹窗）

struct RootView: View {
    @Environment(\.colorScheme) var cs
    @ObservedObject var store = Store.shared

    var body: some View {
        let p = Palette(cs == .dark)
        return ZStack(alignment: .bottom) {
            p.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                // 页面容器
                ZStack {
                    if store.page == 0 { TimeView(store: store).id("t\(store.rev)") }
                    if store.page == 1 { StatView(store: store) }   // tab 状态保留，靠 onChange 刷新
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                NavBar(store: store, p: p)
            }
        }
        // 启动门禁：未配置地址/未登录时全屏覆盖，必须登录后才进主界面（无关闭入口，不可跳过）
        .fullScreenCover(isPresented: $store.needGate) {
            GateView(store: store)
        }
        // 记账抽屉
        .sheet(isPresented: $store.showAdd, onDismiss: { store.editing = nil }) {
            AddSheetView(store: store)
        }
        // 设置页（我的，全屏）
        .fullScreenCover(isPresented: $store.showSettings) {
            MeView(store: store)
        }
        // 账本左抽屉
        .overlay(
            BookDrawerView(store: store)
                .opacity(store.showDrawer ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: store.showDrawer)
                .allowsHitTesting(store.showDrawer)
        )
        // Toast
        .overlay(
            Group {
                if let t = store.toast { ToastOverlay(text: t) }
            },
            alignment: .center
        )
    }
}

// MARK: - 底部导航（对照 nav.xml：时光 / + / 统计；加号浮钮凸出导航栏）

struct NavBar: View {
    var store: Store
    var p: Palette

    var body: some View {
        ZStack(alignment: .bottom) {
            // 导航栏本体
            HStack(spacing: 0) {
                navCell(title: "时光", icon: "clock", sel: store.page == 0) {
                    Haptic.light(); store.page = 0; store.refresh()
                }
                Spacer(minLength: 0)
                navCell(title: "统计", icon: "chart.pie", sel: store.page == 1) {
                    Haptic.light(); store.page = 1; store.refresh()
                }
            }
            .frame(height: 62)
            .background(p.card)
            .overlay(Rectangle().fill(p.node).opacity(0.4).frame(height: 0.5), alignment: .top)

            // 加号浮按钮：中心对齐导航栏顶边，一半凸起
            Button {
                Haptic.medium()
                store.editing = nil
                store.showAdd = true
            } label: {
                ZStack {
                    LinearGradient(colors: [store.curColor, store.curColor2],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text("＋").font(.system(size: 26, weight: .medium)).foregroundColor(.white)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .shadow(color: Color.black.opacity(0.25), radius: 6, y: 3)
            .offset(y: -28)
        }
    }

    private func navCell(title: String, icon: String, sel: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundColor(sel ? store.curColor : p.sub)
                Text(title)
                    .font(.system(size: 10))
                    .foregroundColor(sel ? store.curColor : p.sub)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
