import SwiftUI
import UniformTypeIdentifiers

// MARK: - 设置页（对照 PageMe.java / page_me.xml，由时光页右上角 ⚙ 进入）

struct MeView: View {
    @Environment(\.colorScheme) var cs
    @Environment(\.presentationMode) var env
    var store: Store

    @State var name = "拾光用户"
    @State var days = 0
    @State var recs = 0
    @State var bal = 0.0
    @State var budgetTxt = "未设置"
    @State var budgetProgress: Double = -1     // -1 = 未设置（隐藏进度条）
    @State var budgetInput = ""
    @State var books: [Book] = []
    @State var cats: [Cat] = []
    @State var catType = "expense"
    @State var sortMode = false
    @State var draggingIdx: Int? = nil
    // 云同步（配置集中在启动门禁，设置页只读状态）
    @State var loggedIn = false
    @State var syncInfo = ""
    @State var syncing = false
    // 修改云端密码
    @State var showChangePwd = false
    @State var chgOld = ""
    @State var chgNew = ""
    @State var chgConfirm = ""
    @State var chgBusy = false
    // 应用内自更新
    @State var updateInfo: UpdateManager.VersionInfo? = nil
    @State var updateMsg = ""
    @State var checkingUpdate = false
    @State var showUpdate = false
    @State var showUpdateUrl = false
    @State var updateUrlInput = ""
    // 弹窗
    @State var shareItems: [Any]? = nil
    @State var showClearConfirm = false
    @State var showAbout = false
    @State var renameTarget: RenameTarget? = nil
    @State var renameText = ""
    @State var delBook: Book? = nil

    struct RenameTarget: Identifiable { let id = UUID(); var kind: String; var id1: Int64; var id2: String; var cur: String }

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            // 顶栏：‹ 返回 + 设置
            HStack(spacing: 10) {
                Button {
                    Haptic.light(); env.wrappedValue.dismiss()
                } label: {
                    Text("‹ 返回")
                        .font(.system(size: 14, weight: .bold)).foregroundColor(p.sub)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                }
                Text("设置")
                    .font(.system(size: 17, weight: .bold)).foregroundColor(p.ink)
                Spacer()
            }
            .padding(14).padding(.leading, 4)
            .background(p.card.shadow(color: .black.opacity(0.08), radius: 1.5, y: 1))

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    profileCard
                    budgetCard
                    bookCard
                    catCard
                    syncCard
                    updateCard
                    dataCard
                }
                .padding(16)
                .padding(.bottom, 30)
            }
        }
        .background(p.bg.ignoresSafeArea())
        .onAppear { reload() }
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) {
            if let items = shareItems { ShareSheet(items: items) }
        }
        .sheet(isPresented: $showChangePwd) { changePwdSheet }
        .sheet(isPresented: $showUpdate) { updateSheet }
        .sheet(isPresented: $showUpdateUrl) { updateUrlSheet }
        .alert(isPresented: $showClearConfirm) {
            Alert(title: Text("清空所有数据"),
                  message: Text("确定清空所有账本、账单和预算？\n此操作不可恢复，建议先导出 CSV 备份。\n已登录云同步时云端数据也会一并清空。"),
                  primaryButton: .destructive(Text("清空")) {
                      Db.shared.clearAll()
                      store.setBookId(1)
                      reload(); store.refresh()
                      store.showToast("已清空")
                      if SyncManager.loggedIn() {
                          SyncManager.remoteWipe { _ in }
                      }
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
        .alert(isPresented: Binding(get: { showAbout }, set: { showAbout = $0 })) {
            Alert(title: Text("关于 拾光记账"),
                  message: Text("版本：iOS v1.5\n\n· 原生 SwiftUI + SQLite 实现，零第三方依赖\n· 数据驱动：账本/分类/账户/统计口径全部来自数据，不写死\n· 与 Android 版同款数据结构，可云同步互通\n· 深色模式跟随系统设置\n· 数据存储于应用沙盒，重要账单请定期导出 CSV"),
                  dismissButton: .default(Text("好的")))
        }
        .alert(isPresented: Binding(get: { delBook != nil }, set: { if !$0 { delBook = nil } })) {
            if let b = delBook {
                return Alert(title: Text("删除该账本及全部账单？"),
                             message: Text("「\(b.name)」下的账单将一并删除（软删，云同步后两端同步消失）。"),
                             primaryButton: .destructive(Text("删除")) {
                                 Db.shared.delBook(b.id)
                                 if store.bookId == b.id, let first = Db.shared.books().first {
                                     store.setBookId(first.id)
                                 }
                                 reload(); store.refresh()
                             },
                             secondaryButton: .cancel(Text("取消")))
            }
            return Alert(title: Text(""))
        }
        // 重命名弹窗
        .sheet(item: $renameTarget) { t in
            renameSheet(t)
        }
    }

    // MARK: 个人中心卡

    var profileCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("👤 个人中心").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            Text(name).font(.system(size: 15, weight: .bold)).foregroundColor(p.ink).padding(.top, 10)
            Text("本地 SQLite 存储 · 数据存于本机").font(.system(size: 11)).foregroundColor(p.sub)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("记账天数").font(.system(size: 10)).foregroundColor(p.sub)
                    Text("\(days)").font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text("记账笔数").font(.system(size: 10)).foregroundColor(p.sub)
                    Text("\(recs)").font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text("累计结余").font(.system(size: 10)).foregroundColor(p.sub)
                    Text(money(bal)).font(.system(size: 14, weight: .bold))
                        .foregroundColor(bal >= 0 ? p.ink : p.expense)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 12)
            Text("深色模式：跟随系统（可在系统设置中切换夜间模式）")
                .font(.system(size: 10)).foregroundColor(p.sub2).padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBg(p)
    }

    // MARK: 预算卡

    var budgetCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("🎯 本月预算").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            Text(budgetTxt).font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 8)
            if budgetProgress >= 0 {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(p.soft).frame(height: 9)
                        Capsule()
                            .fill(budgetProgress > 1 ? p.expense : store.curColor)
                            .frame(width: max(2, g.size.width * CGFloat(min(budgetProgress, 1))), height: 9)
                    }
                }
                .frame(height: 9).padding(.top, 8)
            }
            HStack {
                TextField("月总预算金额", text: $budgetInput)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 13))
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                Button {
                    Haptic.light(); saveBudget()
                } label: {
                    Text("保存")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Capsule().fill(store.curColor))
                }
                .padding(.leading, 8)
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBg(p)
    }

    // MARK: 账本管理卡

    var bookCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("账本管理").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            ForEach(books, id: \.id) { b in
                HStack {
                    IconDot(text: "🎨", size: 30, bg: Themes.color(b.theme).opacity(0.13))
                    Button {
                        Haptic.light()
                        store.setBookId(b.id)
                        reload(); store.refresh()
                        store.showToast("已切换账本")
                    } label: {
                        Text(b.name + (b.id == store.bookId ? "  · 当前" : ""))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(b.id == store.bookId ? store.curColor : p.ink)
                    }
                    Spacer()
                    if books.count > 1 {
                        Button {
                            Haptic.light(); delBook = b
                        } label: {
                            Text("删除").font(.system(size: 12)).foregroundColor(p.expense)
                                .padding(6)
                        }
                    }
                }
                .padding(.vertical, 4)
                .contextMenu {
                    Button {
                        renameTarget = RenameTarget(kind: "book", id1: b.id, id2: "", cur: b.name)
                        renameText = b.name
                    } label: { Label("重命名", systemImage: "pencil") }
                }
            }
            HStack {
                TextField("新账本名称", text: $newBookName)
                    .font(.system(size: 13))
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                Button {
                    Haptic.light(); addBook()
                } label: {
                    Text("添加")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Capsule().fill(store.curColor))
                }
                .padding(.leading, 8)
            }
            .padding(.top, 8)
            Text("账本主题色").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
                .padding(.top, 14)
            HStack(spacing: 10) {
                ForEach(0..<Themes.c.count, id: \.self) { i in
                    Button {
                        Haptic.light()
                        Db.shared.setBookTheme(store.bookId, i)
                        store.objectWillChange.send()
                        reload()
                        store.showToast("主题已更换： " + Themes.n[i])
                    } label: {
                        Circle()
                            .fill(Themes.color(i))
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(i == store.curTheme ? p.ink : Color.clear, lineWidth: 3))
                    }
                }
                Spacer()
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBg(p)
    }

    @State var newBookName = ""

    // MARK: 分类管理卡

    var catCard: some View {
        let commons = cats.filter { $0.common == 1 }
        let pool = cats.filter { $0.common == 0 }
        let maxCommon = commons.map { $0.sort }.max() ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            Text("分类管理").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            HStack(spacing: 4) {
                ForEach(["expense", "income"], id: \.self) { t in
                    Button {
                        Haptic.light(); catType = t; sortMode = false; reload()
                    } label: {
                        Text(t == "expense" ? "支出分类" : "收入分类")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(catType == t ? store.curColor : p.sub)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12)
                                .fill(catType == t ? store.curColor.opacity(0.10) : p.soft))
                    }
                }
            }
            .padding(.top, 8)

            // 我的常用：标题行 + 排序按钮
            HStack {
                Text(sortMode ? "我的常用 · 拖动胶囊换位" : "我的常用 · 点胶囊移出")
                    .font(.system(size: 12, weight: .bold)).foregroundColor(p.ink)
                Spacer()
                Button {
                    Haptic.light()
                    if sortMode { finishCatDrag() }
                    sortMode.toggle()
                } label: {
                    Text(sortMode ? "✓ 完成" : "⇅ 排序")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(sortMode ? .white : p.sub)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(sortMode ? store.curColor : p.soft))
                }
            }
            .padding(.top, 12)
            chipWrap(commons, inCommon: true, maxCommon: maxCommon)
                .padding(.top, 4)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))

            // 分类池
            Text("分类池 · 点胶囊加入常用")
                .font(.system(size: 12, weight: .bold)).foregroundColor(p.sub)
                .padding(.top, 12)
            chipWrap(pool, inCommon: false, maxCommon: maxCommon)
                .padding(.top, 4)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))

            HStack {
                TextField("新分类名称（加入常用）", text: $newCatName)
                    .font(.system(size: 13))
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                Button {
                    Haptic.light(); addCat()
                } label: {
                    Text("添加")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Capsule().fill(store.curColor))
                }
                .padding(.leading, 8)
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBg(p)
    }

    /// 胶囊自动换行容器（iOS14 用 View 组合 + LazyVGrid 自适应列宽模拟 FlowLayout）
    private func chipWrap(_ list: [Cat], inCommon: Bool, maxCommon: Int) -> some View {
        Group {
            if list.isEmpty {
                Text("空 · 从另一侧点击胶囊即可调整")
                    .font(.system(size: 11)).foregroundColor(p.sub)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 160), spacing: 8)],
                          alignment: .leading, spacing: 8) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, c in
                        catChip(c, idx: idx, inCommon: inCommon, maxCommon: maxCommon)
                    }
                }
                .padding(10)
            }
        }
    }

    private func catChip(_ c: Cat, idx: Int, inCommon: Bool, maxCommon: Int) -> some View {
        let active = inCommon
        let dragging = sortMode && draggingIdx == idx
        return HStack(spacing: 4) {
            Text(c.icon).font(.system(size: 14))
            Text(c.name).font(.system(size: 12, weight: active ? .bold : .regular)).lineLimit(1)
            if sortMode && inCommon {
                Text("⠿").font(.system(size: 10)).foregroundColor(p.sub2)
            }
        }
        .foregroundColor(active ? p.ink : p.sub)
        .padding(.horizontal, 13).padding(.vertical, 8)
        .background(Capsule().fill(active ? store.curColor.opacity(0.16) : p.card))
        .overlay(Capsule().stroke(active ? store.curColor.opacity(0.35) : p.node, lineWidth: 0.6))
        .opacity(dragging ? 0.35 : 1)
        .contentShape(Capsule())
        .onTapGesture {
            if sortMode { return }
            Haptic.light()
            if inCommon {
                Db.shared.setCatCommon(c.id, false)
                reload(); store.showToast("「\(c.name)」已移到分类池")
            } else {
                Db.shared.setCatCommon(c.id, true)
                Db.shared.setCatSort(c.id, maxCommon + 1)
                reload(); store.showToast("「\(c.name)」已加入常用")
            }
        }
        .contextMenu {
            Button {
                renameTarget = RenameTarget(kind: "cat", id1: 0, id2: c.id, cur: c.name)
                renameText = c.name
            } label: { Label("重命名", systemImage: "pencil") }
            if !isBuiltin(c.id) {
                Button {
                    Db.shared.delCat(c.id)
                    reload(); store.showToast("分类已删除")
                } label: { Label("删除", systemImage: "trash") }
            }
        }
        .onDrag {
            if inCommon && sortMode { draggingIdx = idx }
            return NSItemProvider(object: ("cat:" + c.id) as NSString)
        }
        .onDrop(of: [UTType.text], delegate: CatChipDrop(me: self, index: idx, enabled: inCommon && sortMode))
    }

    /// 常用区拖拽换位落点代理
    struct CatChipDrop: DropDelegate {
        var me: MeView
        var index: Int
        var enabled: Bool
        func dropEntered(info: DropInfo) {
            guard enabled, let from = me.draggingIdx, from != index else { return }
            let commons = me.cats.filter { $0.common == 1 }
            guard commons.indices.contains(from), commons.indices.contains(index) else { return }
            Haptic.light()
            var arr = commons
            let moving = arr.remove(at: from)
            arr.insert(moving, at: index)
            let pool = me.cats.filter { $0.common == 0 }
            me.cats = arr + pool
            me.draggingIdx = index
        }
        func dropUpdated(info: DropInfo) -> DropProposal? {
            enabled ? DropProposal(operation: .move) : DropProposal(operation: .forbidden)
        }
        func performDrop(info: DropInfo) -> Bool { if enabled { me.finishCatDrag() }; return true }
        func dropExited(info: DropInfo) {}
    }

    func finishCatDrag() {
        guard draggingIdx != nil else { return }
        draggingIdx = nil
        let ids = cats.filter { $0.common == 1 }.map { $0.id }
        Db.shared.saveCatOrder(catType, ids)
        if SyncManager.loggedIn() { SyncManager.manual { _ in } }
        reload()
        store.showToast("分类顺序已保存")
    }

    @State var newCatName = ""

    /// 预置分类 id 形如 e1 / i8，不可删除
    private func isBuiltin(_ id: String) -> Bool {
        if id.count == 2, let f = id.first, (f == "e" || f == "i"),
           Int(String(id.dropFirst())) != nil { return true }
        return false
    }

    // MARK: 云同步卡

    var syncCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("云同步").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            // 配置集中在启动门禁，设置页只显示登录状态 + 立即同步 + 退出（对齐安卓 PageMe）
            if loggedIn {
                Text(syncInfo).font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 8)
            } else {
                Text("未登录 · 下次启动需配置云同步").font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 8)
            }
            HStack(spacing: 10) {
                Button {
                    Haptic.light()
                    syncing = true
                    SyncManager.manual { r in
                        syncing = false
                        store.showToast(r.msg)
                        if r.ok { store.refresh(); reload() }
                    }
                } label: {
                    Text(syncing ? "⟳ 同步中…" : "⟳ 立即同步")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(store.curColor))
                }
                Button {
                    Haptic.light()
                    SyncManager.logout()
                    loggedIn = false
                    store.showToast("已退出登录")
                    reload()
                    // 退出即回启动门禁，重新配置地址与账密
                    store.showSettings = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { store.needGate = true }
                } label: {
                    Text("退出登录")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(p.soft))
                }
            }
            .padding(.top, 10)
            // 修改密码入口
            Button {
                Haptic.light(); chgOld = ""; chgNew = ""; chgConfirm = ""; showChangePwd = true
            } label: {
                Text("修改密码")
                    .font(.system(size: 12)).foregroundColor(store.curColor)
            }
            .padding(.top, 10)
            Text("离线优先：断网照常记账，联网后自动同步。同一账号多设备共用一份账本。")
                .font(.system(size: 11)).foregroundColor(p.sub).padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBg(p)
    }

    // MARK: 检查更新卡

    var updateCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("检查更新").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            Text("当前版本 v\(UpdateManager.appVersion) (\(UpdateManager.appBuild)) · 巨魔安装可一键覆盖升级")
                .font(.system(size: 11)).foregroundColor(p.sub).padding(.top, 8)
            HStack(spacing: 10) {
                Button {
                    Haptic.light(); doCheckUpdate()
                } label: {
                    Text(checkingUpdate ? "⟳ 检查中…" : "检查更新")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(store.curColor))
                }
                .disabled(checkingUpdate)
                Button {
                    Haptic.light(); updateUrlInput = UpdateManager.configuredURL(); showUpdateUrl = true
                } label: {
                    Text("更新地址")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(p.soft))
                }
            }
            .padding(.top, 10)
            Text("首次使用需在 TrollStore 设置里开启 URL Scheme，之后点更新即可覆盖安装，账本数据保留。")
                .font(.system(size: 11)).foregroundColor(p.sub2).padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBg(p)
    }

    private func doCheckUpdate() {
        checkingUpdate = true
        UpdateManager.check { r in
            checkingUpdate = false
            updateMsg = r.msg
            if r.ok && r.hasUpdate { updateInfo = r.info; showUpdate = true }
            else { store.showToast(r.msg) }
        }
    }

    // MARK: 修改密码弹层
    var changePwdSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("修改密码").font(.system(size: 17, weight: .bold)).foregroundColor(p.ink)
            Text("修改后其他设备的登录态会失效，需用新密码重新登录。")
                .font(.system(size: 11)).foregroundColor(p.sub).padding(.top, 6)
            SecureField("当前密码", text: $chgOld)
                .font(.system(size: 14)).padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft)).padding(.top, 16)
            SecureField("新密码（至少 6 位）", text: $chgNew)
                .font(.system(size: 14)).padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft)).padding(.top, 10)
            SecureField("确认新密码", text: $chgConfirm)
                .font(.system(size: 14)).padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft)).padding(.top, 10)
            HStack(spacing: 10) {
                Button { Haptic.light(); showChangePwd = false } label: {
                    Text("取消").font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(p.soft))
                }
                Button {
                    Haptic.light(); doChangePwd()
                } label: {
                    Text(chgBusy ? "修改中…" : "确认修改")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(store.curColor))
                }
                .disabled(chgBusy)
            }
            .padding(.top, 18)
        }
        .padding(20)
        .background(p.card)
    }

    // MARK: 更新提示弹层
    var updateSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("发现新版本").font(.system(size: 17, weight: .bold)).foregroundColor(p.ink)
            Text("v\(updateInfo?.version ?? "")  ·  当前 v\(UpdateManager.appVersion)")
                .font(.system(size: 13)).foregroundColor(store.curColor).padding(.top, 8)
            if let notes = updateInfo?.notes, !notes.isEmpty {
                Text(notes).font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 10)
            }
            Text("点「立即更新」会跳转到 TrollStore（巨魔）自动下载并安装，账本数据保留。请先在巨魔设置里开启 URL Scheme。")
                .font(.system(size: 11)).foregroundColor(p.sub2).padding(.top, 12)
            HStack(spacing: 10) {
                Button { Haptic.light(); showUpdate = false } label: {
                    Text("稍后").font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(p.soft))
                }
                Button { Haptic.light(); doInstallUpdate() } label: {
                    Text("立即更新").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(store.curColor))
                }
            }
            .padding(.top, 18)
        }
        .padding(20)
        .background(p.card)
    }

    private func doInstallUpdate() {
        guard let info = updateInfo else { return }
        UpdateManager.install(info) { ok, msg in
            store.showToast(msg)
            if ok { showUpdate = false }
        }
    }

    // MARK: 更新地址设置弹层
    var updateUrlSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("更新地址").font(.system(size: 17, weight: .bold)).foregroundColor(p.ink)
            Text("填写 update.json 的完整地址（留空则自动用云同步地址推导：<服务器>/ledger/update.json）")
                .font(.system(size: 11)).foregroundColor(p.sub).padding(.top, 6)
            TextField("https://example.com/ledger/update.json", text: $updateUrlInput)
                .font(.system(size: 13)).padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft)).padding(.top, 14)
            Text("当前生效：" + UpdateManager.resolvedURL())
                .font(.system(size: 10)).foregroundColor(p.sub2).padding(.top, 8)
            HStack(spacing: 10) {
                Button { Haptic.light(); showUpdateUrl = false } label: {
                    Text("取消").font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(p.soft))
                }
                Button {
                    Haptic.light()
                    UpdateManager.setURL(updateUrlInput)
                    store.showToast("更新地址已保存")
                    showUpdateUrl = false
                } label: {
                    Text("保存").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(store.curColor))
                }
            }
            .padding(.top, 18)
        }
        .padding(20)
        .background(p.card)
    }

    private func doChangePwd() {
        if chgOld.isEmpty { store.showToast("请输入当前密码"); return }
        if chgNew.count < 6 { store.showToast("新密码至少 6 位"); return }
        if chgNew != chgConfirm { store.showToast("两次输入的新密码不一致"); return }
        chgBusy = true
        SyncManager.changePwd(chgOld, chgNew) { r in
            chgBusy = false
            store.showToast(r.msg)
            if r.ok { showChangePwd = false; chgOld = ""; chgNew = ""; chgConfirm = ""; reload() }
        }
    }

    // MARK: 数据管理卡

    var dataCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("数据管理").font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            Button {
                Haptic.light(); exportCsv()
            } label: {
                Text("📤 导出账单 CSV")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(store.curColor)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
            }
            .padding(.top, 10)
            Button {
                Haptic.light(); showClearConfirm = true
            } label: {
                Text("🗑 清空所有数据")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(p.expense)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.expense.opacity(0.10)))
            }
            .padding(.top, 20)
            Button {
                showAbout = true
            } label: {
                Text("拾光记账 iOS v1.0 · 原生 SQLite 存储\n与 Android 版数据结构一致，支持云同步互通 · 点按查看关于")
                    .font(.system(size: 11)).foregroundColor(p.sub)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(8)
            }
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBg(p)
    }

    // MARK: 重命名弹窗

    func renameSheet(_ t: RenameTarget) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("重命名").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            TextField("名称", text: $renameText)
                .font(.system(size: 15))
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                .padding(.top, 16)
            HStack(spacing: 10) {
                Button { renameTarget = nil } label: { SoftPill(p: p, title: "取消", color: p.ink) }
                Button {
                    Haptic.light()
                    let n = renameText.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty {
                        if t.kind == "book" {
                            Db.shared.renameBook(t.id1, n)
                            store.showToast("已重命名")
                        } else {
                            Db.shared.renameCat(t.id2, n)
                            store.showToast("已重命名")
                        }
                        reload(); store.refresh()
                    }
                    renameTarget = nil
                } label: {
                    Text("保存")
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(store.curColor))
                }
            }
            .padding(.top, 18)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
    }

    // MARK: 数据装载

    func reload() {
        let db = Db.shared
        name = db.userName()
        loggedIn = SyncManager.loggedIn()
        syncInfo = loggedIn
            ? "账号 \(SyncManager.username()) · 上次同步 \(syncWhen())" : ""
        let all = db.records(store.bookId)
        let set = Set(all.map { $0.date })
        days = set.count
        recs = all.count
        bal = all.reduce(0) { $0 + ($1.type == "income" ? $1.amount : -$1.amount) }
        // 预算
        let b = db.book(store.bookId)
        let now = DUtil.nowYM()
        let spent = all.filter { $0.type == "expense" && $0.date.hasPrefix(now) }.reduce(0) { $0 + $1.amount }
        let total = b?.budget ?? 0
        if total > 0 {
            let pct = min(100, Int((spent / total * 100).rounded()))
            budgetTxt = "\(money(spent)) / \(money(total)) · 已用 \(pct)%"
            budgetProgress = spent / total
            budgetInput = total == total.rounded() ? String(Int64(total)) : String(total)
        } else {
            budgetTxt = "未设置"
            budgetProgress = -1
            budgetInput = ""
        }
        books = db.books()
        cats = db.cats(catType)
    }

    private func syncWhen() -> String {
        let t = SyncManager.lastSync()
        if t == 0 { return "从未同步" }
        let d = Date(timeIntervalSince1970: Double(t) / 1000)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        f.locale = Locale(identifier: "zh_CN")
        return f.string(from: d)
    }

    // MARK: 操作（登录/配置已移入启动门禁 GateView）

    private func saveBudget() {
        let v = Double(budgetInput) ?? 0
        Db.shared.setBudget(store.bookId, v)
        store.showToast(v > 0 ? "预算已保存" : "预算已清除")
        reload()
    }

    private func addBook() {
        let n = newBookName.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { store.showToast("请输入名称"); return }
        let id = Db.shared.addBook(n, books.count % Themes.c.count)
        newBookName = ""
        store.setBookId(id)
        reload(); store.refresh()
        store.showToast("账本已创建")
    }

    private func addCat() {
        let n = newCatName.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { store.showToast("请输入名称"); return }
        _ = Db.shared.addCat(catType, n)
        newCatName = ""
        reload()
        store.showToast("分类已添加")
    }

    /// 导出 CSV（BOM + 日期/类型/分类/金额/备注，从远到近）
    private func exportCsv() {
        let db = Db.shared
        var all = db.records(store.bookId)
        all.sort { $0.date < $1.date }
        var sb = "\u{FEFF}日期,类型,分类,金额,备注\n"
        for r in all {
            let c = db.cat(r.type, r.catId)
            let tp = r.type == "income" ? "收入" : "支出"
            let note = r.note.replacingOccurrences(of: "\"", with: "\"\"")
            sb += "\(r.date),\(tp),\(c.name),\(r.amount),\"\(note)\"\n"
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("拾光记账_\(DUtil.nowYM()).csv")
        do {
            try sb.data(using: .utf8)?.write(to: url)
            shareItems = [url]
        } catch {
            store.showToast("导出失败")
        }
    }
}
