import SwiftUI
import UIKit

// MARK: - 时光页（对照 PageTime.java / page_time.xml）
// 日维度中轴线时间轴，全量流水从近到远，定位今天；周/月/年聚合在「统计」页

enum TlItem: Identifiable {
    case marker(String)   // 日期标记
    case rec(Rec)         // 账单/转账
    var id: String {
        switch self {
        case .marker(let d): return "m_\(d)"
        case .rec(let r): return "r_\(r.id)"
        }
    }
}

struct TimeView: View {
    @Environment(\.colorScheme) var cs
    var store: Store

    @State var items: [TlItem] = []
    @State var empty = false
    // 头部统计：本年(主体) + 本月(次要) + 累计结余(右下角)
    @State var balTxt = "¥0.00"     // 累计结余（全部流水口径，对账用）
    @State var yInTxt = "¥0"        // 本年收入
    @State var yOutTxt = "¥0"       // 本年支出
    @State var yNetTxt = "¥0"       // 本年结余
    @State var inTxt = "¥0"         // 本月收入
    @State var outTxt = "¥0"        // 本月支出
    @State var netTxt = "¥0"        // 本月结余
    @State var statsTxt = ""
    @State var cmpTxt: String? = nil
    // 定位
    @State var todayId: String? = nil
    @State var pillKey = ""              // 顶部胶囊当前显示的日期 key（yyyy-MM-dd）
    @State var showDatePick = false
    @State var pickDate = Date()
    @State var pickMin = Date()
    @State var pickMax = Date()
    @State var proxyHolder: ScrollViewProxy? = nil
    @State var bookName = "账本"

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            header
            datePillRow
            if empty {
                Spacer()
                Text("这里还没有账单\n点下方「＋」记一笔")
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .padding(.top, 40)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { it in
                                rowView(it)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 80)
                    }
                    .onAppear {
                        proxyHolder = proxy
                        if let t = todayId { proxy.scrollTo(t, anchor: .top) }
                    }
                }
            }
        }
        .background(p.bg)
        .onAppear { reload() }
        // 自动登录同步到账后刷新时光轴
        .onChange(of: store.rev) { _ in reload() }
        .sheet(isPresented: $showDatePick) { datePickSheet }
    }

    // MARK: 头部（t_header：渐变 + 底部圆角 20 + 原首页统计）

    var header: some View {
        ZStack(alignment: .top) {
            HeaderGradient(store: store)
            VStack(alignment: .leading, spacing: 0) {
                // 顶行：标题 / 账本 ▾ / ⚙
                HStack(spacing: 8) {
                    Text("时光轴")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Spacer(minLength: 8)
                    Button {
                        Haptic.light(); store.showDrawer = true
                    } label: {
                        Text("\(bookName) ▾")
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .whitePill(h: 14, v: 7)
                    }
                    Button {
                        Haptic.light(); store.showSettings = true
                    } label: {
                        Text("⚙")
                            .font(.system(size: 18))
                            .foregroundColor(.white)
                            .whitePill(h: 12, v: 5)
                    }
                }
                // 本年（主体）：收入 / 支出 / 结余
                Text("本年收支")
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.70))
                    .padding(.top, 12)
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本年收入").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                        Text(yInTxt).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本年支出").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                        Text(yOutTxt).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("本年结余").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                        Text(yNetTxt).font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.top, 2)
                // 本月（次要）：收入 / 支出 / 结余
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本月收入").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                        Text(inTxt).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本月支出").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                        Text(outTxt).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("本月结余").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                        Text(netTxt).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.top, 10)
                // 日均/笔数/月均
                Text(statsTxt)
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.70))
                    .padding(.top, 10)
                if let c = cmpTxt {
                    Text(c)
                        .font(.system(size: 11))
                        .foregroundColor(.white)
                        .padding(.top, 4)
                }
                // 累计结余（右下角，全部流水口径）
                HStack {
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("累计结余").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                        Text(balTxt).font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                    }
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 18)
            .padding(.top, topSafeInset() + 10)
            .padding(.bottom, 16)
        }
        .frame(alignment: .top)
        .background(HeaderGradient(store: store))
        .clipShape(BottomRounded(r: 20))
    }

    /// 顶部日期胶囊显示的日期：优先用当前定位到的日期，否则今天
    var pillDateLabel: String {
        let key = pillKey.isEmpty ? DUtil.today() : pillKey
        return DUtil.dfFull.string(from: DUtil.parse(key))
    }

    var datePillRow: some View {
        HStack {
            Button {
                Haptic.light()
                if empty { store.showToast("当前账本还没有账单"); return }
                pickDate = DUtil.parse(pillKey.isEmpty ? DUtil.today() : pillKey)
                showDatePick = true
            } label: {
                Text(pillDateLabel)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(p.ink2)
                    .padding(.horizontal, 13).padding(.vertical, 8)
                    .background(Capsule().fill(p.dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.bottom, 4).padding(.top, 4)
    }

    // MARK: 时间轴行

    @ViewBuilder
    func rowView(_ it: TlItem) -> some View {
        switch it {
        case .marker(let date):
            markerRow(date).id(it.id)
        case .rec(let r):
            axisRow(r).id(it.id)
        }
    }

    /// 日期标记行：小胶囊骑在中轴线上，今天用主题色高亮
    func markerRow(_ key: String) -> some View {
        let cur = key == DUtil.today()
        let label = cur ? DUtil.dfDay.string(from: DUtil.parse(key)) + " · 今天"
                        : DUtil.dfDay.string(from: DUtil.parse(key))
        return HStack(spacing: 0) {
            Spacer(minLength: 0)
            // 竖线撑满整行高度，与相邻账单行无缝接成一根连续中轴线（对齐安卓）
            ZStack {
                Rectangle().fill(p.node).frame(width: 2, maxHeight: .infinity)
                Text(label)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(cur ? .white : p.ink2)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(cur ? store.curColor : (p.dark ? Color(hex: 0xFF262B35) : p.soft)))
            }
            .frame(width: 170, maxHeight: .infinity)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    /// 中轴线账单行：收入固定在左侧，支出固定在右侧，转账用 🔄 中性色
    func axisRow(_ r: Rec) -> some View {
        let tf = r.type == "transfer"
        let inc = r.type == "income"
        let goLeft = inc && !tf

        let name: String
        if tf {
            let f = Db.shared.acc(r.accFrom), t = Db.shared.acc(r.accTo)
            name = "🔄 \(f?.name ?? "?") → \(t?.name ?? "?")"
        } else {
            let c = Db.shared.cat(r.type, r.catId)
            name = (c.icon.isEmpty ? "" : c.icon + " ") + c.name
        }
        let amtColor = tf ? p.ink2 : (inc ? p.income : p.expense)
        let dotColor = tf ? Color(hex: 0xFF7B8CFF) : (inc ? p.income : p.expense)

        let content = VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(p.ink)
                .lineLimit(1)
            if !r.note.isEmpty {
                Text(r.note).font(.system(size: 10)).foregroundColor(p.sub).lineLimit(1)
            }
            Text(fmt(r.amount))
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(amtColor)
        }

        return HStack(alignment: .center, spacing: 0) {
            // 左半：收入
            Group {
                if goLeft { content }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .padding(.leading, 4).padding(.trailing, 10)
            .padding(.vertical, 10)
            // 中轴：竖线撑满整行，与相邻行无缝接成一根连续中轴线（对齐安卓）
            ZStack {
                Rectangle().fill(p.node).frame(width: 2, maxHeight: .infinity)
                Circle().fill(dotColor).frame(width: 12, height: 12)
            }
            .frame(width: 34, maxHeight: .infinity)
            // 右半：支出与转账
            Group {
                if !goLeft { content }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, 10).padding(.trailing, 4)
            .padding(.vertical, 10)
        }
        .contextMenu {
            if tf {
                Button(action: { store.showToast("转账请在「统计 → 资产」中管理") }) {
                    Text("转账请在「统计 → 资产」中管理")
                }
            } else {
                Button(action: { openEdit(r) }) {
                    Label("编辑账单", systemImage: "pencil")
                }
            }
        }
    }

    func openEdit(_ r: Rec) {
        store.editing = r
        store.showAdd = true
    }

    // MARK: 数据装载（对照 refresh / refreshSummary / buildTimeline）

    func reload() {
        let db = Db.shared
        let bk = db.book(store.bookId)
        bookName = (bk?.name ?? "账本")
        let all = db.records(store.bookId)

        // 累计结余：全部流水口径（现金余额，对账用），不受资产腾挪过滤影响
        var bal = 0.0
        for r in all { bal += r.type == "income" ? r.amount : -r.amount }
        balTxt = fmt(bal)
        // 本年 / 本月收支：过滤资产腾挪（理财投入/赎回本金），利息收益仍算收入
        let now = DUtil.nowYM()
        let year = String(now.prefix(4))
        var yi = 0.0, yo = 0.0, mi = 0.0, mo = 0.0
        var cnt = 0
        var months = Set<String>()
        for r in all {
            if isAssetMove(r) { continue }
            if r.type == "expense" { months.insert(String(r.date.prefix(7))) }
            let inYear = r.date.hasPrefix(year), inMonth = r.date.hasPrefix(now)
            if inYear {
                if r.type == "income" { yi += r.amount } else if r.type == "expense" { yo += r.amount }
            }
            if inMonth {
                cnt += 1
                if r.type == "income" { mi += r.amount } else if r.type == "expense" { mo += r.amount }
            }
        }
        yInTxt = money(yi); yOutTxt = money(yo); yNetTxt = money(yi - yo)
        inTxt = money(mi); outTxt = money(mo); netTxt = money(mi - mo)
        let day = Calendar.current.component(.day, from: Date())
        let avg = mo > 0 ? money(mo / Double(max(1, day))) : "--"
        let monavg = months.isEmpty ? "--" : money(mo / Double(max(1, months.count)))
        statsTxt = "日均支出 \(avg)  ·  本月记账 \(cnt) 笔  ·  月均支出 \(monavg)"
        // 支出较上月对比（同样过滤资产腾挪）
        let pd = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        let pym = String(format: "%04d-%02d",
                         Calendar.current.component(.year, from: pd),
                         Calendar.current.component(.month, from: pd))
        var pmo = 0.0
        for r in all where r.type == "expense" && !isAssetMove(r) && r.date.hasPrefix(pym) { pmo += r.amount }
        if mo > 0 && pmo > 0 {
            let d0 = mo - pmo
            cmpTxt = "支出较上月" + (d0 > 0 ? " ↑ 多花 " : " ↓ 少花 ") + money(abs(d0))
        } else { cmpTxt = nil }

        empty = all.isEmpty

        // 时间轴 = 账本流水 + 全局转账（转账展示但不进收支统计）
        var tl = all
        tl.append(contentsOf: db.transfers(500))
        tl.sort { a, b in
            if a.date != b.date { return a.date > b.date }
            return a.id > b.id
        }

        var arr: [TlItem] = []
        var last: String? = nil
        let today = DUtil.today()
        todayId = nil
        for r in tl {
            if r.date != last {
                last = r.date
                if todayId == nil && r.date <= today { todayId = "m_\(r.date)" }
                arr.append(.marker(r.date))
            }
            arr.append(.rec(r))
        }
        items = arr
        if let t = todayId, t.hasPrefix("m_") {
            pillKey = String(t.dropFirst(2))
        } else {
            pillKey = DUtil.today()
        }

        // 定位选择器的范围：数据最早年到今天
        if let first = all.map({ $0.date }).min(), let y = Int(first.prefix(4)) {
            var comps = DateComponents(); comps.year = y; comps.month = 1; comps.day = 1
            pickMin = Calendar.current.date(from: comps) ?? Date.distantPast
            pickMax = Date()
            pickDate = min(Date(), max(pickMin, Date()))
        }
    }

    /// 找离目标日期最近的有账单日期（先找不晚于目标的，再找晚于目标的），返回 marker id
    func nearestMarkerId(_ date: Date) -> String? {
        let key = DUtil.df.string(from: date)
        let dates = items.compactMap { it -> String? in
            if case .marker(let d) = it { return d }
            return nil
        }
        if dates.contains(key) { return "m_\(key)" }
        let before = dates.filter { $0 <= key }.max()   // 不晚于目标的最近一天
        let after = dates.filter { $0 > key }.min()     // 晚于目标的最近一天
        let pick = before ?? after ?? dates.first
        guard let p = pick else { return nil }
        return "m_\(p)"
    }

    // MARK: 定位日期弹窗（毛玻璃卡片 + 年月日轮选）

    var datePickSheet: some View {
        DialogCard(store: store, title: "选择日期") {
            DatePicker("日期", selection: $pickDate, in: pickMin...pickMax)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .padding(.top, 12)
            HStack(spacing: 10) {
                Button {
                    showDatePick = false
                } label: { SoftPill(p: p, title: "取消", color: p.ink) }
                Button {
                    Haptic.light()
                    showDatePick = false
                    let key = DUtil.df.string(from: pickDate)
                    // 就近定位：所选日无账单时，显示最近有账单的那天
                    guard let targetId = nearestMarkerId(pickDate) else {
                        store.showToast("当前账本还没有账单")
                        return
                    }
                    let landedKey = String(targetId.dropFirst(2))
                    pillKey = landedKey
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        proxyHolder?.scrollTo(targetId, anchor: .top)
                    }
                    if landedKey != key {
                        store.showToast("\(DUtil.dfDay.string(from: DUtil.parse(key)))没有账单，已定位到 \(DUtil.dfDay.string(from: DUtil.parse(landedKey)))")
                    }
                } label: { GradientPill(store: store, title: "定位") }
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BlurBackdrop().ignoresSafeArea().onTapGesture {})
    }
}

/// 底部圆角（对照 GradientDrawable cornerRadii：上 0 下 20）
struct BottomRounded: Shape {
    var r: CGFloat
    func path(in rect: CGRect) -> Path {
        let p = UIBezierPath(roundedRect: rect,
                             byRoundingCorners: [.bottomLeft, .bottomRight],
                             cornerRadii: CGSize(width: r, height: r))
        return Path(p.cgPath)
    }
}

/// 顶部安全区高度
func topSafeInset() -> CGFloat {
    var inset: CGFloat = 20
    if #available(iOS 13.0, *) {
        for scene in UIApplication.shared.connectedScenes {
            if let ws = scene as? UIWindowScene, let w = ws.windows.first(where: { $0.isKeyWindow }) {
                inset = w.safeAreaInsets.top
            }
        }
    }
    return inset
}
