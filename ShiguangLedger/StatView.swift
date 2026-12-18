import SwiftUI

// MARK: - 统计页（对照 PageStat.java / page_stat.xml）
// 支出/收入分类 + 趋势 + 周期（周/月/年聚合）+ 资产

struct Agg {
    var key: String
    var label: String
    var count = 0
    var tf = 0
    var income = 0.0
    var outgo = 0.0
    var recs: [Rec] = []
}

struct StatView: View {
    @Environment(\.colorScheme) var cs
    var store: Store

    // tab：0 收支 1 趋势 2 周期 3 资产
    @State var type = "flow"
    // 周期导航基准日
    @State var viewDate = Date()
    // 周期粒度：0=周 1=月 2=年，默认月
    @State var pdim = 1
    // 周期聚合
    @State var aggs: [Agg] = []
    @State var selAgg: Agg? = nil
    @State var showAggDetail = false
    @State var showPeriodPick = false
    @State var pickYearIdx = 0
    @State var pickSubIdx = 0
    @State var pickYears: [Int] = []
    @State var periodProxy: ScrollViewProxy? = nil
    // 收支页：支出饼图
    @State var catNames: [String] = []
    @State var catVals: [Double] = []
    @State var catCols: [Color] = []
    @State var catIds: [String] = []
    @State var catTotal = 0.0
    // 收支页：收入饼图
    @State var inNames: [String] = []
    @State var inVals: [Double] = []
    @State var inCols: [Color] = []
    @State var inIds: [String] = []
    @State var inTotal = 0.0
    // 收支页：点排行条查看该分类当期明细
    @State var showCatDetail = false
    @State var catDetailAgg: Agg? = nil
    // 收支页：当前周期对比卡
    @State var cmpLabel = ""
    @State var cmpIn = 0.0
    @State var cmpOut = 0.0
    // 趋势数据
    @State var trendVals: [[Double]] = []   // [i][0]=income [i][1]=expense
    @State var trendLbls: [String] = []
    @State var emptyMsg = false

    var p: Palette { Palette(cs == .dark) }

    private let tabNames = ["收支", "趋势", "周期", "资产"]
    private let tabTypes = ["flow", "trend", "period", "asset"]

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            if type == "period" {
                periodArea
            } else {
                ScrollView(showsIndicators: false) {
                    if type == "asset" {
                        AssetsView(store: store).padding(16).padding(.top, 12)
                    } else if type == "trend" {
                        trendCard.padding(16).padding(.top, 12)
                    } else {
                        flowBody.padding(16).padding(.top, 12)
                    }
                }
            }
        }
        .background(p.bg)
        .onAppear { reload() }
        .onChange(of: store.rev) { _ in reload() }
        .sheet(isPresented: $showPeriodPick) { periodPickSheet }
        .sheet(isPresented: $showAggDetail) { aggDetailSheet }
        .sheet(isPresented: $showCatDetail) { catDetailSheet }
    }

    // MARK: 头部（s_header）

    var header: some View {
        VStack(spacing: 0) {
            HStack {
                Text("统计分析")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
            }
            if type == "flow" || type == "trend" {
                // 周期导航（‹ › 按当前粒度 周/月/年 移动）
                HStack(spacing: 0) {
                    Button {
                        Haptic.light()
                        shiftPeriod(-1); reload()
                    } label: {
                        Text("‹").font(.system(size: 16)).foregroundColor(.white)
                            .frame(width: 44, height: 38).whitePill(h: 0, v: 0)
                    }
                    Spacer()
                    Text(curPeriodLabel())
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        .frame(minWidth: 120)
                    Spacer()
                    Button {
                        Haptic.light()
                        shiftPeriod(1); reload()
                    } label: {
                        Text("›").font(.system(size: 16)).foregroundColor(.white)
                            .frame(width: 44, height: 38).whitePill(h: 0, v: 0)
                    }
                }
                .padding(.top, 12)
            }
            if type == "flow" || type == "trend" || type == "period" {
                // 周/月/年子切换 + 📅 定位
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Button {
                            Haptic.light()
                            if pdim != i { pdim = i; reload() }
                        } label: {
                            Text(["周", "月", "年"][i])
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(i == pdim ? .white : Color.white.opacity(0.70))
                                .padding(.horizontal, 18).padding(.vertical, 6)
                                .background(Capsule().fill(i == pdim ? Color.white.opacity(0.33) : Color.clear))
                        }
                    }
                    Button {
                        Haptic.light(); showPeriodPick = true
                    } label: {
                        Text("📅").font(.system(size: 15)).whitePill(h: 13, v: 6)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, topSafeInset() + 10)
        .padding(.bottom, 16)
        .background(HeaderGradient(store: store))
        .clipShape(BottomRounded(r: 20))
    }

    var monthLabel: String {
        let c = Calendar.current
        return "\(c.component(.year, from: viewDate))年\(c.component(.month, from: viewDate))月"
    }

    var ym: String {
        String(format: "%04d-%02d",
               Calendar.current.component(.year, from: viewDate),
               Calendar.current.component(.month, from: viewDate))
    }

    /// 当前 viewDate 所在的周期 key（周=周一日期，月=yyyy-MM，年=yyyy）
    func curPeriodKey() -> String {
        switch pdim {
        case 0: return DUtil.df.string(from: DUtil.weekStart(DUtil.df.string(from: viewDate)))
        case 1: return ym
        default: return String(Calendar.current.component(.year, from: viewDate))
        }
    }

    /// 当前周期可读标题（收支对比卡 / 周期导航共用）
    func curPeriodLabel() -> String {
        let key = curPeriodKey()
        if pdim == 0 {
            return "\(Calendar.current.component(.year, from: viewDate))年 第\(DUtil.weekOfYear(key))周"
        }
        return periodLabel(key)
    }

    /// 按当前粒度前后移动一个周期
    func shiftPeriod(_ dir: Int) {
        let unit: Calendar.Component = pdim == 0 ? .weekOfYear : (pdim == 1 ? .month : .year)
        viewDate = Calendar.current.date(byAdding: unit, value: dir, to: viewDate) ?? viewDate
    }

    // MARK: 4 tab 胶囊条

    var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { i in
                Button {
                    Haptic.light()
                    type = tabTypes[i]
                    reload()
                } label: {
                    Text(tabNames[i])
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(tabTypes[i] == type ? store.curColor : p.sub)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 20)
                            .fill(tabTypes[i] == type ? store.curColor.opacity(0.13) : Color.clear))
                }
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16).fill(p.soft))
        .padding(.horizontal, 16).padding(.top, 10)
    }

    // MARK: 收支 tab（当前周期收支对比卡 + 支出/收入两个饼图）

    var flowBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            compareCard.padding(.bottom, 12)
            pieCard(title: "支出", names: catNames, vals: catVals, cols: catCols, ids: catIds, kind: "expense", total: catTotal)
                .padding(.bottom, 12)
            pieCard(title: "收入", names: inNames, vals: inVals, cols: inCols, ids: inIds, kind: "income", total: inTotal)
        }
    }

    /// 当前周期收支对比卡：收入/支出/结余 + 两条对比条（对照 Android addCompareCard）
    var compareCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(cmpLabel + " 收支对比")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(p.ink)
            HStack(spacing: 0) {
                cmpCol("收入", cmpIn, p.income, big: false)
                cmpCol("支出", cmpOut, p.expense, big: false)
                cmpCol("结余", cmpIn - cmpOut, (cmpIn - cmpOut) >= 0 ? p.income : p.expense, big: true)
            }
            .padding(.top, 10)
            if max(cmpIn, cmpOut) > 0 {
                cmpBar("收入", cmpIn, max(cmpIn, cmpOut), p.income)
                cmpBar("支出", cmpOut, max(cmpIn, cmpOut), p.expense)
            }
        }
        .cardBg(p)
    }

    private func cmpCol(_ lab: String, _ v: Double, _ c: Color, big: Bool) -> some View {
        VStack(spacing: 2) {
            Text(lab).font(.system(size: 11)).foregroundColor(p.sub)
            Text(money(v))
                .font(.system(size: big ? 16 : 14, weight: .bold))
                .foregroundColor(c)
        }
        .frame(maxWidth: .infinity)
    }

    private func cmpBar(_ lab: String, _ v: Double, _ mx: Double, _ c: Color) -> some View {
        HStack(spacing: 0) {
            Text(lab).font(.system(size: 11)).foregroundColor(p.sub).frame(width: 30, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.node).frame(height: 10)
                    Capsule().fill(c).frame(width: max(4, g.size.width * CGFloat(v / mx)), height: 10)
                }
            }
            .frame(height: 10)
            Text(money(v)).font(.system(size: 11)).foregroundColor(p.sub).padding(.leading, 8)
        }
        .padding(.top, 7)
    }

    /// 单个饼图卡（图例 + 排行条），空数据给占位。点排行条弹该分类当期明细
    func pieCard(title: String, names: [String], vals: [Double], cols: [Color], ids: [String], kind: String, total: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if names.isEmpty {
                Text("本\(pdim == 0 ? "周" : pdim == 1 ? "月" : "年")暂无\(title)记录\n点上方 ‹ › 切换周期，或点「＋」记一笔")
                    .font(.system(size: 13)).foregroundColor(p.sub)
                    .multilineTextAlignment(.center).lineSpacing(6)
                    .frame(maxWidth: .infinity).padding(.vertical, 44)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title + "合计  " + fmt(total))
                        .font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
                    PieView(names: names, vals: vals, cols: cols, total: total,
                            holeColor: p.card, inkColor: p.ink, subColor: p.sub)
                        .frame(height: 190).padding(.top, 4)
                }
                .cardBg(p).padding(.bottom, 12)

                VStack(alignment: .leading, spacing: 7) {
                    ForEach(0..<names.count, id: \.self) { i in
                        HStack(spacing: 4) {
                            Circle().fill(cols[i]).frame(width: 8, height: 8)
                            Text("  \(names[i])  \(total > 0 ? Int((vals[i] / total * 100).rounded()) : 0)%")
                                .font(.system(size: 11)).foregroundColor(p.sub)
                            Spacer()
                        }
                        HStack(spacing: 0) {
                            Text(names[i]).font(.system(size: 12)).foregroundColor(p.sub)
                                .frame(width: 58, alignment: .leading)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(p.node).frame(height: 8)
                                    Capsule().fill(cols[i])
                                        .frame(width: max(4, g.size.width * pieRatio(vals, i)), height: 8)
                                }
                            }
                            .frame(height: 8)
                            Text(fmt(vals[i])).font(.system(size: 11)).foregroundColor(p.sub)
                                .padding(.leading, 8)
                        }
                        .padding(.top, 4)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptic.light()
                            if ids.indices.contains(i) { openCatDetail(ids[i], names[i], kind) }
                        }
                    }
                }
                .cardBg(p)
            }
        }
    }

    private func pieRatio(_ vals: [Double], _ i: Int) -> Double {
        guard let mx = vals.first, mx > 0 else { return 0.02 }
        return max(0.02, vals[i] / mx)
    }

    // MARK: 趋势 tab（近 6 个月收支柱状图）

    var trendCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("近 6 个月收支趋势")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(p.ink)
            TrendChartView(vals: trendVals, lbls: trendLbls,
                           income: p.income, expense: p.expense, sub: p.sub)
                .frame(height: 180)
                .padding(.top, 8)
            HStack(spacing: 14) {
                legendDot("收入", p.income)
                legendDot("支出", p.expense)
            }
            .padding(.top, 8)
        }
        .cardBg(p)
    }

    private func legendDot(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t).font(.system(size: 11)).foregroundColor(p.sub)
        }
    }

    // MARK: 周期 tab（汇总卡 + 聚合列表）

    var periodArea: some View {
        VStack(spacing: 0) {
            // 汇总卡：首个可见周期的收支（简化：固定显示第一个周期，对照滚动跟随）
            aggStatCard
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(aggs.enumerated()), id: \.element.key) { _, g in
                            aggRow(g).id("k_\(g.key)")
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 80)
                }
                .onAppear { periodProxy = proxy }
            }
        }
    }

    @State var statAgg: Agg? = nil

    var aggStatCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(statAgg?.label ?? "该周期")支出")
                    .font(.system(size: 11)).foregroundColor(p.sub)
                Text(fmt(statAgg?.outgo ?? 0))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor((statAgg?.outgo ?? 0) > 0 ? p.expense : p.sub)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(statAgg?.label ?? "该周期")收入")
                    .font(.system(size: 11)).foregroundColor(p.sub)
                Text(fmt(statAgg?.income ?? 0))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor((statAgg?.income ?? 0) > 0 ? p.income : p.sub)
            }
        }
        .cardBg(p, radius: 16)
        .padding(14)
    }

    /// 周期聚合行：图标 + 周期名 + 笔数 + 支/收双金额，点行弹明细
    func aggRow(_ g: Agg) -> some View {
        let icon = pdim == 0 ? "🗓" : pdim == 1 ? "📅" : "📆"
        var sub = "\(g.count) 笔"
        if g.tf > 0 { sub += " · 转账 \(g.tf)" }
        return Button {
            Haptic.light()
            statAgg = g
            showAggDetail = true
        } label: {
            HStack(spacing: 0) {
                Text(icon)
                    .font(.system(size: 17))
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(p.dark ? 0.10 : 0.07)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(g.label).font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                    Text(sub).font(.system(size: 10)).foregroundColor(p.sub)
                }
                .padding(.leading, 11).padding(.trailing, 8)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 4) {
                        Text("支").font(.system(size: 10)).foregroundColor(p.sub)
                        Text(fmt(g.outgo)).font(.system(size: 14, weight: .bold))
                            .foregroundColor(g.outgo > 0 ? p.expense : p.sub)
                    }
                    HStack(spacing: 4) {
                        Text("收").font(.system(size: 10)).foregroundColor(p.sub)
                        Text(fmt(g.income)).font(.system(size: 14, weight: .bold))
                            .foregroundColor(g.income > 0 ? p.income : p.sub)
                    }
                }
            }
            .padding(.vertical, 10)
        }
    }

    // MARK: 周期明细弹窗（该周期全部账单，长按单笔编辑）

    var aggDetailSheet: some View {
        Group {
            if let g = statAgg {
                VStack(spacing: 0) {
                    HStack {
                        Text("\(g.label) · \(g.count) 笔")
                            .font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
                        Spacer()
                        Button { showAggDetail = false } label: {
                            Text("✕").font(.system(size: 15)).foregroundColor(p.sub).padding(8)
                        }
                    }
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(Array(g.recs.enumerated()), id: \.element.id) { _, r in
                                detailRow(r)
                                if r.id != g.recs.last?.id {
                                    Rectangle().fill(p.node.opacity(0.25)).frame(height: 0.5)
                                        .padding(.horizontal, 10)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 420)
                    .padding(.top, 8)
                }
                .padding(22)
                .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
                .padding(.horizontal, 20)
                .padding(.top, 60)
            }
        }
    }

    /// 点收支排行条：筛出该分类在当前周期的全部账单（对照 Android showCatDetail）
    func openCatDetail(_ catId: String, _ catName: String, _ kind: String) {
        let key = curPeriodKey()
        let hits = Db.shared.records(store.bookId).filter {
            $0.type == kind && $0.catId == catId && periodKey($0.date) == key
        }
        guard !hits.isEmpty else { return }
        let sum = hits.reduce(0) { $0 + $1.amount }
        var g = Agg(key: key, label: catName + " · 本" + (pdim == 0 ? "周" : pdim == 1 ? "月" : "年") + " 共" + fmt(sum))
        g.count = hits.count
        g.recs = hits
        catDetailAgg = g
        showCatDetail = true
    }

    /// 分类明细弹窗：复用周期明细样式，长按单笔可编辑
    var catDetailSheet: some View {
        Group {
            if let g = catDetailAgg {
                VStack(spacing: 0) {
                    HStack {
                        Text("\(g.label) · \(g.count) 笔")
                            .font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
                        Spacer()
                        Button { showCatDetail = false } label: {
                            Text("✕").font(.system(size: 15)).foregroundColor(p.sub).padding(8)
                        }
                    }
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(Array(g.recs.enumerated()), id: \.element.id) { _, r in
                                detailRow(r)
                                if r.id != g.recs.last?.id {
                                    Rectangle().fill(p.node.opacity(0.25)).frame(height: 0.5)
                                        .padding(.horizontal, 10)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 420)
                    .padding(.top, 8)
                }
                .padding(22)
                .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
                .padding(.horizontal, 20)
                .padding(.top, 60)
            }
        }
    }

    func detailRow(_ r: Rec) -> some View {
        let inc = r.type == "income"
        let tf = r.type == "transfer"
        let nm: String
        if tf {
            let f = Db.shared.acc(r.accFrom), t = Db.shared.acc(r.accTo)
            nm = "🔄 \(f?.name ?? "?") → \(t?.name ?? "?")"
        } else {
            let c = Db.shared.cat(r.type, r.catId)
            nm = (c.icon.isEmpty ? "" : c.icon + " ") + c.name
        }
        let dt = DUtil.dfMini.string(from: DUtil.parse(r.date))
        let amtColor = tf ? p.sub2 : (inc ? p.income : p.expense)
        return HStack(spacing: 0) {
            Text(dt)
                .font(.system(size: 11)).foregroundColor(p.sub2)
                .frame(width: 42, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(nm).font(.system(size: 13, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                if !r.note.isEmpty {
                    Text(r.note).font(.system(size: 10)).foregroundColor(p.sub).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text(fmt(r.amount))
                .font(.system(size: 14, weight: .bold)).foregroundColor(amtColor)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .contextMenu {
            if !tf {
                Button {
                    showAggDetail = false
                    showCatDetail = false
                    store.editing = r
                    store.showAdd = true
                } label: { Label("编辑账单", systemImage: "pencil") }
            }
        }
    }

    // MARK: 周期时间选择弹窗（年+周 / 年+月 / 年）

    var periodPickSheet: some View {
        let empty = aggs.isEmpty
        let pickSubItems: [String] = {
            if pdim == 1 { return (1...12).map { "\($0)月" } }
            if pdim == 0 { return (1...53).map { "第\($0)周" } }
            return ["—"]
        }()
        return DialogCard(store: store, title: "选择" + (pdim == 0 ? "周" : pdim == 1 ? "月" : "年")) {
            if empty {
                Text("当前账本还没有账单").font(.system(size: 13)).foregroundColor(p.sub).padding(.top, 14)
            } else {
                HStack(spacing: 0) {
                    WheelPicker(items: pickYears.map { "\($0)年" }, index: $pickYearIdx)
                        .frame(maxWidth: .infinity)
                    if pdim == 1 || pdim == 0 {
                        WheelPicker(items: pickSubItems, index: $pickSubIdx)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 150)
                .padding(.top, 12)
            }
            HStack(spacing: 10) {
                Button { showPeriodPick = false } label: { SoftPill(p: p, title: "取消", color: p.ink) }
                Button {
                    Haptic.light()
                    showPeriodPick = false
                    if !empty { locatePeriod() }
                } label: { GradientPill(store: store, title: "定位") }
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BlurBackdrop().ignoresSafeArea())
        .onAppear {
            if pickYears.isEmpty { buildPickYears() }
        }
    }

    private func buildPickYears() {
        let all = Db.shared.records(store.bookId)
        var ys = Set<Int>()
        for r in all { if let y = Int(r.date.prefix(4)) { ys.insert(y) } }
        if ys.isEmpty { ys.insert(Calendar.current.component(.year, from: Date())) }
        pickYears = ys.sorted()
        let cur = Calendar.current.component(.year, from: Date())
        pickYearIdx = max(0, pickYears.firstIndex(of: max(pickYears[0], min(cur, pickYears.last!))) ?? 0)
    }

    private func locatePeriod() {
        let y = pickYears.indices.contains(pickYearIdx) ? pickYears[pickYearIdx] : pickYears.first ?? 2026
        var key = ""
        if pdim == 1 { key = String(format: "%04d-%02d", y, pickSubIdx + 1) }
        else if pdim == 0 {
            // 该年第 N 周的周一（用 yearForWeekOfYear 保证跨年周的正确性）
            var cal = Calendar(identifier: .gregorian)
            cal.firstWeekday = 2
            var comps = DateComponents()
            comps.yearForWeekOfYear = y
            comps.weekOfYear = pickSubIdx + 1
            comps.weekday = 2
            if let d = cal.date(from: comps) {
                key = DUtil.df.string(from: d)
            }
        } else { key = "\(y)" }
        if aggs.first(where: { $0.key == key }) != nil {
            periodProxy?.scrollTo("k_\(key)", anchor: .top)
        } else {
            store.showToast(pdim == 0 ? "该周没有账单" : pdim == 1 ? "该月没有账单" : "该年没有账单")
        }
    }

    // MARK: 数据装载

    func reload() {
        if type == "period" { reloadPeriod(); return }
        if type == "asset" { return }   // AssetsView 自行装载
        let db = Db.shared
        let list = db.records(store.bookId)

        if type == "trend" { loadTrend(list); return }

        // 收支总览：当前周期（周/月/年）+ 真实口径（过滤理财腾挪）
        let key = curPeriodKey()
        cmpLabel = curPeriodLabel()

        var pin = 0.0, pout = 0.0
        var incMap: [String: Double] = [:]
        var outMap: [String: Double] = [:]
        for r in list where !isAssetMove(r) && periodKey(r.date) == key {
            if r.type == "income" {
                pin += r.amount
                incMap[r.catId, default: 0] += r.amount
            } else if r.type == "expense" {
                pout += r.amount
                outMap[r.catId, default: 0] += r.amount
            }
        }
        cmpIn = pin; cmpOut = pout

        let incSorted = incMap.sorted { $0.value > $1.value }
        inIds = incSorted.map { $0.key }
        inNames = incSorted.map { db.cat("income", $0.key).name }
        inVals = incSorted.map { $0.value }
        inCols = incSorted.map { Color(androidAA: db.cat("income", $0.key).color) }
        inTotal = inVals.reduce(0, +)

        let outSorted = outMap.sorted { $0.value > $1.value }
        catIds = outSorted.map { $0.key }
        catNames = outSorted.map { db.cat("expense", $0.key).name }
        catVals = outSorted.map { $0.value }
        catCols = outSorted.map { Color(androidAA: db.cat("expense", $0.key).color) }
        catTotal = catVals.reduce(0, +)
    }

    private func loadTrend(_ all: [Rec]) {
        var vals: [[Double]] = []
        var lbls: [String] = []
        let cal = Calendar.current
        var c = viewDate
        c = cal.date(byAdding: .month, value: -5, to: c) ?? c
        for _ in 0..<6 {
            let ymS = String(format: "%04d-%02d", cal.component(.year, from: c), cal.component(.month, from: c))
            lbls.append("\(cal.component(.month, from: c))月")
            var income = 0.0, expense = 0.0
            for r in all where r.date.hasPrefix(ymS) && !isAssetMove(r) {
                if r.type == "income" { income += r.amount }
                else if r.type == "expense" { expense += r.amount }
            }
            vals.append([income, expense])
            c = cal.date(byAdding: .month, value: 1, to: c) ?? c
        }
        trendVals = vals
        trendLbls = lbls
        emptyMsg = false
    }

    func reloadPeriod() {
        let all = Db.shared.records(store.bookId)
        var arr: [Agg] = []
        var cur: Agg? = nil
        var lastKey: String? = nil
        for r in all {
            let k = periodKey(r.date)
            if k != lastKey {
                lastKey = k
                cur = Agg(key: k, label: periodLabel(k))
                arr.append(cur!)
            }
            cur!.recs.append(r)
            if r.type == "transfer" { cur!.tf += 1; continue }
            cur!.count += 1
            if isAssetMove(r) { continue }   // 理财投入/赎回本金不计入真实收支
            if r.type == "income" { cur!.income += r.amount } else { cur!.outgo += r.amount }
        }
        aggs = arr
        statAgg = arr.first
        buildPickYears()
    }

    /// 周期分组键：周=周一日期，月=yyyy-MM，年=yyyy
    func periodKey(_ date: String) -> String {
        switch pdim {
        case 0: return DUtil.df.string(from: DUtil.weekStart(date))
        case 1: return String(date.prefix(7))
        default: return String(date.prefix(4))
        }
    }

    /// 周期标记文案
    func periodLabel(_ key: String) -> String {
        switch pdim {
        case 0:
            let s = DUtil.parse(key)
            let wn = DUtil.weekOfYear(key)
            let e = Calendar.current.date(byAdding: .day, value: 6, to: s) ?? s
            return "第\(wn)周（\(DUtil.dfMini.string(from: s)) ~ \(DUtil.dfMini.string(from: e))）"
        case 1:
            let y = key.prefix(4), m = key.suffix(2)
            return "\(y)年\(Int(m) ?? 0)月"
        default: return key + "年"
        }
    }
}

// MARK: - 饼图（对照 Android PieView：环形 + 中心合计）

struct PieView: View {
    var names: [String]
    var vals: [Double]
    var cols: [Color]
    var total: Double
    var holeColor: Color
    var inkColor: Color
    var subColor: Color

    var body: some View {
        GeometryReader { g in
            let cx = g.size.width / 2, cy = g.size.height / 2
            let r = min(g.size.width, g.size.height) / 2 - 6
            let ir = r * 0.62
            ZStack {
                ForEach(Array(names.enumerated()), id: \.offset) { i, _ in
                    let start = startAngle(i)
                    let sweep = sweepAngle(i)
                    Path { path in
                        path.move(to: CGPoint(x: cx, y: cy))
                        path.addArc(center: CGPoint(x: cx, y: cy), radius: r,
                                    startAngle: start, endAngle: Angle(degrees: start.degrees + sweep.degrees),
                                    clockwise: false)
                        path.closeSubpath()
                    }
                    .fill(cols[i])
                }
                Circle().fill(holeColor).frame(width: ir * 2, height: ir * 2)
                VStack(spacing: 2) {
                    Text(fmt(total))
                        .font(.system(size: 15, weight: .bold)).foregroundColor(inkColor)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("合计")
                        .font(.system(size: 11)).foregroundColor(subColor)
                }
            }
        }
    }

    private func startAngle(_ i: Int) -> Angle {
        var a = -90.0
        for j in 0..<i { a += sweepDeg(j) }
        return Angle(degrees: a)
    }
    private func sweepAngle(_ i: Int) -> Angle {
        Angle(degrees: sweepDeg(i))
    }
    private func sweepDeg(_ i: Int) -> Double {
        guard total > 0 else { return 0 }
        return vals[i] / total * 360
    }
}

// MARK: - 趋势柱状图（对照 Android TrendView：双柱 + 顶部数值 + 月份标签）

struct TrendChartView: View {
    var vals: [[Double]]
    var lbls: [String]
    var income: Color
    var expense: Color
    var sub: Color

    var body: some View {
        GeometryReader { g in
            let mx = max(1.0, vals.map { max($0[0], $0[1]) }.max() ?? 1)
            let n = max(1, vals.count)
            let w = g.size.width / CGFloat(n)
            let base = g.size.height - 22
            let maxH = base - 10
            ZStack(alignment: .topLeading) {
                ForEach(0..<vals.count, id: \.self) { i in
                    let x0 = CGFloat(i) * w + w * 0.30
                    let h1 = max(2, CGFloat(vals[i][0] / mx) * maxH)
                    let h2 = max(2, CGFloat(vals[i][1] / mx) * maxH)
                    VStack(alignment: .center, spacing: 0) {
                        if vals[i][0] > 0 {
                            Text(String(Int(vals[i][0].rounded())))
                                .font(.system(size: 8)).foregroundColor(income)
                                .frame(width: 18)
                        }
                        RoundedRectangle(cornerRadius: 3).fill(income)
                            .frame(width: 7, height: h1)
                            .offset(y: 0)
                    }
                    .position(x: x0 + 3.5, y: base - h1 / 2 - (vals[i][0] > 0 ? 7 : 0))
                    VStack(alignment: .center, spacing: 0) {
                        if vals[i][1] > 0 {
                            Text(String(Int(vals[i][1].rounded())))
                                .font(.system(size: 8)).foregroundColor(expense)
                                .frame(width: 18)
                        }
                        RoundedRectangle(cornerRadius: 3).fill(expense)
                            .frame(width: 7, height: h2)
                    }
                    .position(x: x0 + 13.5, y: base - h2 / 2 - (vals[i][1] > 0 ? 7 : 0))
                    Text(lbls[i])
                        .font(.system(size: 10)).foregroundColor(sub)
                        .position(x: CGFloat(i) * w + w / 2, y: g.size.height - 6)
                }
            }
        }
    }
}
