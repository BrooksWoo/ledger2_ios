import SwiftUI
import Combine

// MARK: - 全局状态（对照 Android Main.java：账本切换 / 页面切换 / 主题 / 刷新）

final class Store: ObservableObject {
    static let shared = Store()

    // 底部导航：0=时光 1=统计（设置页由时光页右上角 ⚙ 进入）
    @Published var page: Int = 0
    @Published var bookId: Int64
    @Published var rev = 0                 // 通用刷新信号
    @Published var showAdd = false         // 记账抽屉
    @Published var showDrawer = false      // 账本左抽屉
    @Published var showSettings = false    // 设置页（全屏）
    /// 编辑模式：非 nil 表示正在编辑这笔
    @Published var editing: Rec? = nil
    /// toast 文案
    @Published var toast: String? = nil

    private init() {
        let d = UserDefaults.standard
        let v = Int64(d.integer(forKey: "bookId"))
        bookId = v == 0 ? 1 : v

        // CI 截图模式：仅当启动参数含 -ciSnapshot 时生效，正常启动不受影响。
        // 用启动参数传账号密码，让云端模拟器自动登录拉取真实账本后截图。
        let args = CommandLine.arguments
        if args.contains("-ciSnapshot") {
            func arg(_ key: String) -> String? {
                guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
                return args[i + 1]
            }
            if let u = arg("-ciUser"), let p = arg("-ciPwd"), !u.isEmpty, !p.isEmpty {
                SyncManager.login(u, p, register: false) { [weak self] r in
                    if r.ok { self?.refresh() }
                }
            }
            // 指定初始页：0=时光 1=统计
            if let pg = arg("-ciPage"), let n = Int(pg), n == 0 || n == 1 { page = n }
        } else {
            // 已登录：静默同步；未登录且未主动登出过：用内置账号自动登录并拉取云端账本
            // （用户主动点过「退出登录」后不再自动登录，尊重其选择）
            if SyncManager.loggedIn() {
                SyncManager.auto { [weak self] in self?.refresh() }
            } else if !d.bool(forKey: "userDidLogout") {
                SyncManager.login("shiguang", "[REDACTED-PASSWORD]", register: false) { [weak self] r in
                    if r.ok { self?.refresh() }
                }
            }
        }
    }

    func setBookId(_ id: Int64) {
        bookId = id
        UserDefaults.standard.set(id, forKey: "bookId")
        refresh()
    }

    func refresh() { rev += 1 }

    // MARK: 主题（对照 curTheme/curColor/curColor2/applyAccent）

    func book() -> Book? { Db.shared.book(bookId) }
    var curTheme: Int { book()?.theme ?? 0 }
    var curColor: Color { Themes.color(curTheme) }
    var curColor2: Color { Themes.color2(curTheme) }

    // MARK: Toast（对照 Android Toast）

    func showToast(_ t: String) {
        toast = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.toast == t { self?.toast = nil }
        }
    }
}

// MARK: - App 入口

@main
struct ShiguangLedgerApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                // 状态栏浅色由各页头部自行处理；整体禁用多余 inset
                .accentColor(Themes.color(Store.shared.curTheme))
        }
    }
}
