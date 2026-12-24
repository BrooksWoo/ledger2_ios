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
    /// 启动门禁：未配置服务器地址或未登录时为 true，强制全屏配置后才能进主界面
    @Published var needGate = false

    private init() {
        let d = UserDefaults.standard
        // 记住账本 uid（不再写死 id=1）；兼容旧版只存了 id 的情况
        if let uid = d.string(forKey: "bookUid"), !uid.isEmpty, let b = Db.shared.books().first(where: { $0.uid == uid }) {
            bookId = b.id
        } else {
            bookId = Db.shared.mainBook()?.id ?? 0
        }

        // CI 截图模式：仅当启动参数含 -ciSnapshot 时生效，正常启动不受影响。
        // 用启动参数传账号密码，让云端模拟器自动登录拉取真实账本后截图。
        let args = CommandLine.arguments
        if args.contains("-ciSnapshot") {
            needGate = false   // 截图模式不弹门禁，避免遮住要截的页面
            func arg(_ key: String) -> String? {
                guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
                return args[i + 1]
            }
            if let b = arg("-ciBase"), !b.isEmpty { SyncManager.setBase(b) }
            if let u = arg("-ciUser"), let p = arg("-ciPwd"), !u.isEmpty, !p.isEmpty {
                SyncManager.login(u, p, register: false) { [weak self] r in
                    if r.ok { self?.refresh() }
                }
            }
            // 指定初始页：0=时光 1=统计
            if let pg = arg("-ciPage"), let n = Int(pg), n == 0 || n == 1 { page = n }
        } else {
            // 启动门禁：没有服务器地址或没有登录态 → 强制全屏门禁，用户必须配置并登录。
            // 地址/账密全部由用户在门禁填写，代码不内置任何账号或地址。
            needGate = !SyncManager.hasBase() || !SyncManager.loggedIn()
            if !needGate {
                SyncManager.auto { [weak self] in self?.refresh() }
                // 启动静默检查更新（6 小时内一次，有新版才 toast 提示）
                UpdateManager.autoCheckIfNeeded { [weak self] msg in self?.showToast(msg) }
            }
        }
    }

    func setBookId(_ id: Int64) {
        bookId = id
        if let uid = Db.shared.book(id)?.uid {
            UserDefaults.standard.set(uid, forKey: "bookUid")
        }
        refresh()
    }
    /// 是否日常主账本（kind=daily，数据驱动）
    func isMainBook() -> Bool { book()?.kind == "daily" }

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
