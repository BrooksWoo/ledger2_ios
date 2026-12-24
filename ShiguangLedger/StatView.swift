import SwiftUI
import UIKit

// MARK: - 统计页（对照 PageStat.java v8.48 / page_stat.xml）
// 只有两个 Tab：账户（嵌入 AssetsView） / 汇总（账面资金口径：按年卡片 + Top10 分类并排；按月列表）。
// 全部由数据库流水实时生成，不写死任何账本/分类/年份/金额。

struct Agg: Identifiable {
    let id = UUID()
    var key: String
    var label: String
    var count = 0
    var income = 0.0
    var outgo = 0.0
    var recs: [Rec] = []
}

struct StatView: View {
    @Environment(\.colorScheme) var cs
    var store: Store

    // tab：asset 账户 / period 汇总
    @State var type = "asset"
    // 汇总维度：0=按月 1=按年（默认按年，记住上次选择）
    @State var pdim = 1
    @State var aggs: [Agg] = []
    @State var detail: Agg? = nil

    var p: Palette { Palette(cs == .dark) }

    private let tabNames = ["账户", "汇总"]
    private let tabTypes = ["asset", "period"]

    init(store: Store) {
        self.store = store
        let d = UserDefaults.standard
        if d.object(forKey: "statYear") != nil {
            _pdim = State(initialValue: d.bool(forKey: "statYear") ? 1 : 0)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            if type == "period" && pdim == 0 {
                monthArea
            } else {
                ScrollView(showsIndicators: false) {
                    if type == "asset" {
                        AssetsView(store: store).padding(.horizontal, 16).padding(.top, 12)
                    } else {
                        yearArea.padding(.horizontal, 16).padding(.top, 12)
                    }
                }
            }
        }
        .background(p.bg)
        .onAppear { reload() }
        .onChange(of: store.rev) { _ in reload() }
        .sheet(item: $detail) { g in DetailSheet(store: store, agg: g) }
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
            if type == "period" {
                // 年在前、月在后（对照 s_dimrow：s_d0=年，s_d1=月）
                HStack(spacing: 12) {
                    dimTab("年", 1)
                    dimTab("月", 0)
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

    private func dimTab(_ title: String, _ v: Int) -> some View {
        Button {
            Haptic.light()
            if pdim != v {
                pdim = v
                UserDefaults.standard.set(v == 1, forKey: "statYear")
                reload()
            }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(pdim == v ? .white : Color.white.opacity(0.70))
                .padding(.horizontal, 26).padding(.vertical, 6)
                .background(Capsule().fill(pdim == v ? store.curColor.opacity(0.45) : Color.clear))
        }
    }

    // MARK: 2 tab 胶囊条（账户 / 汇总）

    var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(0..<2, id: \.self) { i in
                Button {
                    Haptic.light()
                    type = tabTypes[i]
                    reload()
                } label: {
                    Text(tabNames[i])
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(tabTypes[i] == type ? store.curColor : p.sub)
                        .frame(minWidth: 62)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Capsule().fill(tabTypes[i] == type ? store.curColor.opacity(0.14) : Color.clear))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.soft))
        .padding(.horizontal, 16).padding(.top, 10)
    }

    // MARK: 账面资金流水（汇总账户所辖现金账本的全部资金进出，剔内部转账与现金内部调拨）

    func cashRecords() -> [Rec] {
        let db = Db.shared
        let bk = db.book(store.bookId)
        let sumAcc = (bk?.kind == "daily") ? db.summaryAccount(bk) : nil
        var ids = Set<Int64>()
        if let sa = sumAcc {
            for b in db.refBooks(sa) { ids.insert(b.id) }
        } else {
            for b in db.books() { ids.insert(b.id) }
        }
        var out: [Rec] = []
        for r in db.allRecordsAsc() {
            if !ids.contains(r.bookId) || isCashInternal(r) || r.type == "transfer" { continue }
            if r.date.count < 4 { continue }
            out.append(r)
        }
        return out
    }

    // MARK: 汇总 · 按年（账面资金逐年合计，每年下面列当年收入/支出 Top10 分类）

    var yearArea: some View {
        let all = cashRecords()
        var years: [String] = []
        var byY: [String: [Rec]] = [:]
        for r in all {
            let y = String(r.date.prefix(4))
            if byY[y] == nil { byY[y] = []; years.append(y) }
            byY[y]!.append(r)
        }
        var tin = 0.0, tout = 0.0
        for r in all {
            if r.type == "income" { tin += r.amount } else if r.type == "expense" { tout += r.amount }
        }
        return VStack(spacing: 0) {
            if all.isEmpty {
                Text("暂无可统计的现金流水")
                    .font(.system(size: 12)).foregroundColor(p.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardBg(p)
                    .padding(.bottom, 12)
            } else {
                // 全部年合计卡
                VStack(alignment: .leading, spacing: 0) {
                    Text("账面资金 · 全部年合计")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
                    HStack(spacing: 0) {
                        sumCol("收入", fmt(tin), p.income, 13)
                        sumCol("支出", fmt(tout), p.expense, 13)
                        sumCol("结余", fmt(tin - tout), tin - tout >= 0 ? p.income : p.expense, 15)
                    }
                    .padding(.top, 10)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBg(p)
                .padding(.bottom, 12)

                ForEach(years.sorted(by: >), id: \.self) { y in
                    let rs = byY[y] ?? []
                    var yin = 0.0, yout = 0.0
                    for r in rs {
                        if r.type == "income" { yin += r.amount } else if r.type == "expense" { yout += r.amount }
                    }
                    let net = yin - yout
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            Haptic.light()
                            var g = Agg(key: y, label: y + " 年 · 账面明细")
                            g.count = rs.count
                            g.recs = rs
                            detail = g
                        } label: {
                            HStack(spacing: 0) {
                                Text(y + "年")
                                    .font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                                Spacer(minLength: 6)
                                Text("收 " + wan2(yin) + " · 支 " + wan2(yout) + " · 结余 " + (net >= 0 ? "+" : "−") + wan2(net))
                                    .font(.system(size: 11)).foregroundColor(p.sub)
                            }
                        }
                        catTopPair(rs)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardBg(p)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func sumCol(_ lab: String, _ val: String, _ color: Color, _ size: CGFloat) -> some View {
        VStack(spacing: 3) {
            Text(lab).font(.system(size: 10)).foregroundColor(p.sub)
            Text(val).font(.system(size: size, weight: .bold)).foregroundColor(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private func wan2(_ x: Double) -> String {
        return String(format: "%.2f万", abs(x) / 10000)
    }

    /// 每年卡片：支出 / 收入 Top10 分类左右并排，紧凑显示，点行看该分类明细
    private func catTopPair(_ recs: [Rec]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            catTopCol(recs, "expense")
            catTopCol(recs, "income")
        }
        .padding(.top, 6)
    }

    /// 半宽列：某方向分类 Top10，分类名 + 金额
    private func catTopCol(_ recs: [Rec], _ kind: String) -> some View {
        let db = Db.shared
        var byCat: [String: [Rec]] = [:]
        var sum: [String: Double] = [:]
        var order: [String] = []
        for r in recs {
            if r.catId.isEmpty || r.type != kind { continue }
            if byCat[r.catId] == nil { byCat[r.catId] = []; sum[r.catId] = 0; order.append(r.catId) }
            byCat[r.catId]!.append(r)
            sum[r.catId, default: 0] += r.amount
        }
        let exp = kind == "expense"
        let color = exp ? p.expense : p.income
        let ids = order.sorted { (sum[$0] ?? 0) > (sum[$1] ?? 0) }
        let n = min(10, ids.count)
        return VStack(alignment: .leading, spacing: 0) {
            Text((exp ? "支出" : "收入") + (n > 0 ? " Top\(n)" : ""))
                .font(.system(size: 11, weight: .bold)).foregroundColor(p.sub)
                .padding(.top, 2).padding(.bottom, 4)
            ForEach(Array(ids.prefix(n)), id: \.self) { cid in
                let c = db.cat(kind, cid)
                let nm = c.name.isEmpty ? "未分类" : c.name
                let rs = byCat[cid] ?? []
                Button {
                    Haptic.light()
                    var g = Agg(key: cid, label: nm)
                    g.count = rs.count
                    g.recs = rs
                    detail = g
                } label: {
                    HStack(spacing: 4) {
                        Text(nm).font(.system(size: 11)).foregroundColor(p.ink).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(money(sum[cid] ?? 0))
                            .font(.system(size: 10, weight: .bold)).foregroundColor(color).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 汇总 · 按月（固定合计卡 + 列表）

    var monthArea: some View {
        let list = aggs
        var tin = 0.0, tout = 0.0
        for g in list { tin += g.income; tout += g.outgo }
        let net = tin - tout
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("账面资金 · 全部月合计")
                    .font(.system(size: 12, weight: .bold)).foregroundColor(p.ink)
                HStack(spacing: 0) {
                    sumCol("收入", fmt(tin), p.income, 14)
                    sumCol("支出", fmt(tout), p.expense, 14)
                    sumCol("结余", fmt(net), net >= 0 ? p.income : p.expense, 14)
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBg(p)
            .padding(.horizontal, 14).padding(.top, 12)
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(list) { g in
                        Button {
                            Haptic.light()
                            detail = g
                        } label: {
                            aggRow(g)
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 20)
            }
        }
    }

    func aggRow(_ g: Agg) -> some View {
        let net = g.income - g.outgo
        return HStack(spacing: 0) {
            Text("📅")
                .font(.system(size: 17))
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(p.dark ? 0.10 : 0.07)))
            VStack(alignment: .leading, spacing: 3) {
                Text(g.label).font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                Text("结余 " + (net >= 0 ? "+" : "−") + fmt(abs(net)))
                    .font(.system(size: 10)).foregroundColor(p.sub)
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

    // MARK: 数据装载

    func reload() {
        if type == "period" && pdim == 0 {
            var arr: [Agg] = []
            var cur: Agg? = nil
            var lastKey = ""
            for r in cashRecords() {
                if r.date.count < 7 { continue }
                let k = String(r.date.prefix(7))
                if k != lastKey {
                    lastKey = k
                    let y = String(k.prefix(4))
                    let m = Int(k.suffix(2)) ?? 0
                    cur = Agg(key: k, label: "\(y)年\(m)月")
                    arr.append(cur!)
                }
                cur!.recs.append(r)
                cur!.count += 1
                if r.type == "income" { cur!.income += r.amount }
                else if r.type == "expense" { cur!.outgo += r.amount }
            }
            aggs = arr
        }
    }
}

// MARK: - 明细弹窗（对照 dialog_detail.xml / PageStat.showDetail）
// 固定大小：宽 = 屏宽 − 16，高 = 0.76 × 屏高；紧凑单行（点备注展开 8 行），长按单笔编辑。

struct DetailSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var agg: Agg
    @State var expandedId: Int64? = nil
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        let screenW = UIScreen.main.bounds.width
        let screenH = UIScreen.main.bounds.height
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("≡")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(store.curColor.opacity(0.75)))
                Text("\(agg.label) · \(agg.count) 笔")
                    .font(.system(size: 14.5, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                Spacer(minLength: 4)
                Button { env.wrappedValue.dismiss() } label: {
                    Text("✕").font(.system(size: 14)).foregroundColor(p.sub2)
                        .frame(width: 34, height: 34)
                }
            }
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(agg.recs.enumerated()), id: \.element.id) { _, r in
                        detailRow(r)
                        Rectangle().fill(Color.black.opacity(p.dark ? 0.14 : 0.06)).frame(height: 0.5)
                            .padding(.horizontal, 3)
                    }
                }
            }
            .padding(.top, 4)
            Text("长按单笔可编辑")
                .font(.system(size: 10)).foregroundColor(p.sub2)
                .frame(maxWidth: .infinity).padding(.top, 6)
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.top, 12).padding(.bottom, 10)
        .frame(width: screenW - 16, height: screenH * 0.76, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24).fill(p.card))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BlurBackdrop().ignoresSafeArea())
    }

    private func detailRow(_ r: Rec) -> some View {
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
        let dt = fullDate(r.date)
        let amtColor = tf ? p.sub2 : (inc ? p.income : p.expense)
        let expanded = expandedId == r.id
        return HStack(spacing: 0) {
            Text(dt)
                .font(.system(size: 10)).foregroundColor(p.sub2)
                .frame(width: 54, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(nm).font(.system(size: 12.5, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                if !r.note.isEmpty {
                    Text(r.note).font(.system(size: 10)).foregroundColor(p.sub)
                        .lineLimit(expanded ? 8 : 1)
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 4)
            Text(fmt(r.amount))
                .font(.system(size: 13.5, weight: .bold)).foregroundColor(amtColor).lineLimit(1)
                .padding(.leading, 8).padding(.trailing, 2)
        }
        .padding(.leading, 3).padding(.trailing, 4).padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            if r.note.isEmpty { return }
            expandedId = expanded ? nil : r.id
        }
        .contextMenu {
            Button {
                env.wrappedValue.dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    store.editing = r
                    store.showAdd = true
                }
            } label: { Label("编辑账单", systemImage: "pencil") }
        }
    }

    /// yyyy-M-d（对照 Android SimpleDateFormat("yyyy-M-d")）
    private func fullDate(_ s: String) -> String {
        let parts = s.split(separator: "-")
        if parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) {
            return "\(y)-\(m)-\(d)"
        }
        return s
    }
}
