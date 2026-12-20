import SwiftUI

// MARK: - 资产模块（对照 PageAssets.java）
// 嵌入「统计」页的资产 tab：账户余额总览（现金/存款自动推导，理财/房产手工估值）+ 转账流水

struct AssetsView: View {
    @Environment(\.colorScheme) var cs
    var store: Store

    /// 房子总价标注（约215万）。仅展示标注，不计入净资产——净资产口径维持"资产−负债"，房产估值仍为0。
    let houseTotal = 2156350.0

    @State var accounts: [Acc] = []
    @State var transfers: [Rec] = []
    @State var totalTransfers = 0
    @State var totalAssets = 0.0
    @State var totalDebt = 0.0

    var assetAccounts: [Acc] { accounts.filter { $0.kind != "debt" } }
    var debtAccounts: [Acc] { accounts.filter { $0.kind == "debt" } }
    func isHouse(_ a: Acc) -> Bool { a.name.contains("房产") }

    // 弹窗状态
    @State var editAcc: Acc? = nil
    @State var editValueTxt = ""
    @State var flowsAcc: Acc? = nil
    @State var detailRec: Rec? = nil
    @State var delRec: Rec? = nil
    @State var showHouseDetail = false

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heroCard
            Text("资产")
                .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                .padding(.bottom, 4)
            ForEach(assetAccounts, id: \.id) { a in
                if isHouse(a) { houseCard(a) } else { accountCard(a) }
            }
            if !debtAccounts.isEmpty {
                Text("负债")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                    .padding(.top, 12).padding(.bottom, 4)
                houseDebtSummary
            }
            Text("转账明细")
                .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                .padding(.top, 16).padding(.bottom, 4)
            if transfers.isEmpty {
                Text("还没有转账记录。记一笔转账（如买理财、存孩子账户）会出现在这里，不计入收支。")
                    .font(.system(size: 12)).foregroundColor(p.sub2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            ForEach(transfers, id: \.id) { r in
                transferRow(r)
            }
            if totalTransfers > transfers.count {
                Text("还有 \(totalTransfers - transfers.count) 笔更早的转账未显示")
                    .font(.system(size: 11)).foregroundColor(p.sub2)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
        }
        .onAppear { reload() }
        .onChange(of: store.rev) { _ in reload() }
        // 手工估值弹窗
        .sheet(item: $editAcc, onDismiss: { reload() }) { a in
            editValueSheet(a)
        }
        // 账户流水明细
        .sheet(item: $flowsAcc, onDismiss: { reload() }) { a in
            FlowsSheet(store: store, acc: a)
        }
        // 房产负债明细
        .sheet(isPresented: $showHouseDetail) {
            HouseDetailSheet(store: store, houseTotal: houseTotal, totalDebt: totalDebt, debtAccounts: debtAccounts)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BlurBackdrop().ignoresSafeArea())
        }
        // 转账明细弹窗
        .sheet(item: $detailRec) { r in
            transferDetailSheet(r)
        }
        // 删除转账确认
        .alert(isPresented: Binding(get: { delRec != nil }, set: { if !$0 { delRec = nil } })) {
            if let r = delRec {
                let f = Db.shared.acc(r.accFrom), t = Db.shared.acc(r.accTo)
                return Alert(
                    title: Text("删除这笔转账？"),
                    message: Text("\(r.date) · \(f?.name ?? "?") → \(t?.name ?? "?") · \(fmt(r.amount))"),
                    primaryButton: .destructive(Text("删除")) {
                        Db.shared.delRec(r.id)
                        store.showToast("已删除转账")
                        reload()
                        store.refresh()
                    },
                    secondaryButton: .cancel(Text("取消"))
                )
            }
            return Alert(title: Text(""))
        }
    }

    // MARK: 总资产渐变卡

    var heroCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("净资产")
                .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
            Text(fmt(totalAssets - totalDebt))
                .font(.system(size: 30, weight: .bold)).foregroundColor(.white)
                .padding(.top, 6)
            Text("资产 \(fmt(totalAssets))  −  负债 \(fmt(totalDebt))")
                .font(.system(size: 11)).foregroundColor(Color.white.opacity(0.70))
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(LinearGradient(colors: [store.curColor, store.curColor2],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
            .cornerRadius(20))
        .padding(.bottom, 14)
    }

    private func bookName(_ a: Acc) -> String {
        Db.shared.book(a.refBookId)?.name ?? "账本"
    }

    // MARK: 房产专项卡（房子为主体：标注总价 + 现欠，不计入净资产）

    func houseCard(_ a: Acc) -> some View {
        Button {
            Haptic.light(); showHouseDetail = true
        } label: {
            HStack {
                IconDot(text: a.icon, bg: p.soft)
                VStack(alignment: .leading, spacing: 3) {
                    Text(a.name).font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
                    Text("总价约215万 · 现欠 \(fmt(totalDebt))")
                        .font(.system(size: 11)).foregroundColor(p.sub2)
                    Text("点击查看房产负债明细").font(.system(size: 10)).foregroundColor(p.sub2)
                }
                .padding(.leading, 12).padding(.trailing, 8)
                Spacer(minLength: 0)
                Text("≈\(fmt(houseTotal))").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.card)
                .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1))
        }
        .padding(.top, 8)
    }

    // MARK: 买房负债汇总条（合并三个对象账户）

    var houseDebtSummary: some View {
        Button {
            Haptic.light(); showHouseDetail = true
        } label: {
            HStack {
                IconDot(text: "🏠", bg: p.soft)
                VStack(alignment: .leading, spacing: 3) {
                    Text("买房负债").font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
                    Text("欠父母+慧慧 · 点击查看还款明细")
                        .font(.system(size: 11)).foregroundColor(p.sub2)
                }
                .padding(.leading, 12).padding(.trailing, 8)
                Spacer(minLength: 0)
                Text(totalDebt <= 0.01 ? "已还清" : fmt(totalDebt))
                    .font(.system(size: 16, weight: .bold)).foregroundColor(p.income)
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.card)
                .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1))
        }
        .padding(.top, 8)
    }

    // MARK: 账户卡

    func accountCard(_ a: Acc) -> some View {
        let bal = Db.shared.accBalance(a)
        let debt = a.kind == "debt"
        let owe = abs(bal)
        let sub: String
        if debt {
            sub = "欠款 · 点击看还款明细"
        } else if a.kind == "book" {
            sub = "自动 · 跟随「\(bookName(a))」账本"
        } else if a.refBookId > 0 {
            sub = "估值 · 关联「\(bookName(a))」账本"
        } else {
            sub = "估值 · 点击调整"
        }
        let balText = debt ? (owe <= 0.01 ? "已还清" : "欠款 \(fmt(owe))") : fmt(bal)
        let balColor = debt ? (owe <= 0.01 ? p.expense : p.income) : p.ink
        return Button {
            Haptic.light()
            if a.kind == "manual" {
                editAcc = a
                editValueTxt = a.value > 0 ? String(a.value) : ""
            } else {
                flowsAcc = a
            }
        } label: {
            HStack {
                IconDot(text: a.icon, bg: p.soft)
                VStack(alignment: .leading, spacing: 3) {
                    Text(a.name).font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
                    Text(sub).font(.system(size: 11)).foregroundColor(p.sub2)
                }
                .padding(.leading, 12).padding(.trailing, 8)
                Spacer(minLength: 0)
                Text(balText).font(.system(size: 16, weight: .bold)).foregroundColor(balColor)
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.card)
                .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1))
        }
        .padding(.top, 8)
    }

    // MARK: 转账行

    func transferRow(_ r: Rec) -> some View {
        let f = Db.shared.acc(r.accFrom), t = Db.shared.acc(r.accTo)
        let sub = String(r.date.suffix(5)) + (r.note.isEmpty ? "" : " · " + r.note)
        return Button {
            Haptic.light()
            detailRec = r
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(f?.name ?? "?") → \(t?.name ?? "?")")
                        .font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                    Text(sub).font(.system(size: 11)).foregroundColor(p.sub)
                }
                Spacer(minLength: 0)
                Text(fmt(r.amount)).font(.system(size: 14, weight: .bold)).foregroundColor(p.ink2)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
        }
        .padding(.top, 6)
        .contextMenu {
            Button {
                delRec = r
            } label: {
                Label("删除转账", systemImage: "trash").foregroundColor(.red)
            }
        }
    }

    // MARK: 手工估值弹窗（输入新估值 + 关联账本 + 流水入口）

    func editValueSheet(_ a: Acc) -> some View {
        EditValueSheet(store: store, acc: a, initial: a.value > 0 ? String(a.value) : "",
                       onOpenFlows: { flowsAcc = a })
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(BlurBackdrop().ignoresSafeArea())
    }

    // MARK: 转账明细弹窗

    func transferDetailSheet(_ r: Rec) -> some View {
        let f = Db.shared.acc(r.accFrom), t = Db.shared.acc(r.accTo)
        return VStack(spacing: 0) {
            HStack {
                Text("转账明细").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
                Spacer()
                Button { detailRec = nil } label: {
                    Text("✕").font(.system(size: 15)).foregroundColor(p.sub).padding(8)
                }
            }
            Text("\(r.date) \(fmt(r.amount))")
                .font(.system(size: 13)).foregroundColor(p.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            HStack {
                Text("\(f?.icon ?? "") \(f?.name ?? "?")")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                Text("  →  ").font(.system(size: 16, weight: .bold)).foregroundColor(p.sub2)
                Text("\(t?.icon ?? "") \(t?.name ?? "?")")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.soft))
            .padding(.top, 14)
            if !r.note.isEmpty {
                Text("备注  " + r.note)
                    .font(.system(size: 12)).foregroundColor(p.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
            }
            Button { detailRec = nil } label: {
                Text("关闭")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }
            .padding(.top, 16)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 60)
    }

    func reload() {
        let db = Db.shared
        accounts = db.accounts()
        transfers = db.transfers(50)
        totalTransfers = db.transferCount()
        totalAssets = accounts.filter { $0.kind != "debt" }.reduce(0) { $0 + db.accBalance($1) }
        totalDebt = accounts.filter { $0.kind == "debt" }.reduce(0) { $0 + abs(db.accBalance($1)) }
    }
}

// MARK: - 估值编辑弹窗（对照 editValue + pickBook）

struct EditValueSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @State var value = ""
    @State var showPickBook = false
    @State var refBookId: Int64
    var onOpenFlows: () -> Void

    var p: Palette { Palette(cs == .dark) }

    init(store: Store, acc: Acc, initial: String, onOpenFlows: @escaping () -> Void) {
        self.store = store
        self.acc = acc
        _value = State(initialValue: initial)
        _refBookId = State(initialValue: acc.refBookId)
        self.onOpenFlows = onOpenFlows
    }

    private func bookName(_ id: Int64) -> String {
        id > 0 ? (Db.shared.book(id)?.name ?? "账本") : "未关联"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("调整「\(acc.name)」估值")
                .font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            Text("当前 \(fmt(acc.value))")
                .font(.system(size: 12)).foregroundColor(p.sub)
                .padding(.top, 4)
            TextField("输入\(acc.name)当前价值", text: $value)
                .keyboardType(.decimalPad)
                .font(.system(size: 15))
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.soft))
                .padding(.top, 14)
            // 关联账本：关联后可在明细中查看该账本流水
            Button {
                Haptic.light(); showPickBook = true
            } label: {
                HStack {
                    Text("账本明细来源  \(bookName(refBookId)) ▾")
                        .font(.system(size: 12))
                        .foregroundColor(refBookId > 0 ? store.curColor : p.sub2)
                    Spacer()
                }
                .padding(.top, 14)
            }
            Button {
                Haptic.light()
                if let v = Double(value) {
                    Db.shared.setAccountValue(acc.id, v)
                    store.showToast("已更新「\(acc.name)」估值")
                    store.refresh()
                } else {
                    store.showToast("请输入有效金额")
                }
            } label: {
                Text("保存估值")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }
            .padding(.top, 14)
            Button {
                onOpenFlows()
            } label: {
                Text("查看转账流水")
                    .font(.system(size: 13)).foregroundColor(p.sub2)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
            }
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.top, 80)
        .sheet(isPresented: $showPickBook) {
            PickBookSheet(store: store, acc: acc, refBookId: refBookId) { newId in
                refBookId = newId
            }
        }
    }
}

// MARK: - 关联账本弹窗（0=不关联）

struct PickBookSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    var refBookId: Int64
    var done: (Int64) -> Void

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("关联「\(acc.name)」的明细来源")
                .font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
            Text("选择后点账户卡可查看该账本的流水明细")
                .font(.system(size: 11)).foregroundColor(p.sub)
                .padding(.top, 4)
            Button {
                Haptic.light()
                Db.shared.setAccountBook(acc.id, 0)
                store.showToast("已取消关联")
                store.refresh()
                done(0)
            } label: {
                Text("🚫 不关联")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(refBookId == 0 ? store.curColor : p.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            }
            ForEach(Db.shared.books(), id: \.id) { b in
                Button {
                    Haptic.light()
                    Db.shared.setAccountBook(acc.id, b.id)
                    store.showToast("已关联「\(b.name)」账本")
                    store.refresh()
                    done(b.id)
                } label: {
                    Text("📘 \(b.name)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(b.id == refBookId ? store.curColor : p.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                }
            }
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
    }
}

// MARK: - 账户流水明细（对照 showFlows：关联账本流水 + 相关转账，合并按日期从近到远）

struct FlowsSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc

    @State var flows: [Rec] = []
    @State var detailRec: Rec? = nil

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        let db = Db.shared
        let src = acc.kind == "book" ? "跟随「\(Db.shared.book(acc.refBookId)?.name ?? "账本")」账本流水"
            : (acc.refBookId > 0 ? "关联「\(Db.shared.book(acc.refBookId)?.name ?? "账本")」账本" : "未关联账本")
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(acc.icon) \(acc.name)")
                .font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            Text("余额 \(fmt(db.accBalance(acc))) · \(src) · 转账 \(db.transfersOf(acc.id, 100).count) 笔")
                .font(.system(size: 12)).foregroundColor(p.sub)
                .padding(.top, 4)
            if flows.isEmpty {
                Text(acc.refBookId > 0 ? "该账本还没有流水记录" : "未关联账本，还没有可显示的明细\n理财/房产可在估值弹窗中关联账本")
                    .font(.system(size: 12)).foregroundColor(p.sub2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(flows, id: \.id) { r in
                            flowRow(r)
                        }
                    }
                    if flows.count > 100 {
                        Text("仅显示最近 100 笔，更早的请在对应账本查看")
                            .font(.system(size: 10)).foregroundColor(p.sub2)
                            .padding(.top, 6)
                    }
                }
                .padding(.top, 10)
            }
            Button {
                store.refresh()
                dismiss()
            } label: {
                Text("关闭")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }
            .padding(.top, 12)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 20).padding(.top, 50)
        .onAppear { reload() }
        .sheet(item: $detailRec) { r in TransferDetailInline(store: store, rec: r) }
    }

    @Environment(\.presentationMode) var dismissEnv
    private func dismiss() { dismissEnv.wrappedValue.dismiss() }

    func reload() {
        let db = Db.shared
        let recs = acc.refBookId > 0 ? db.records(acc.refBookId) : []
        var all = recs + db.transfersOf(acc.id, 100)
        all.sort { x, y in
            if x.date != y.date { return x.date > y.date }
            return x.id > y.id
        }
        flows = all
    }

    func flowRow(_ r: Rec) -> some View {
        let tf = r.type == "transfer"
        let inc = r.type == "income"
        let tfToMe = tf && r.accTo == acc.id
        let nm: String
        if tf {
            let f = Db.shared.acc(r.accFrom), t = Db.shared.acc(r.accTo)
            nm = "🔄 \(f?.name ?? "?") → \(t?.name ?? "?")"
        } else {
            let c = Db.shared.cat(r.type, r.catId)
            nm = (c.icon.isEmpty ? "" : c.icon + " ") + c.name
        }
        let amt: String
        let amtColor: Color
        if tf {
            amt = (tfToMe ? "+" : "-") + fmt(r.amount)
            amtColor = tfToMe ? p.income : p.expense
        } else if inc {
            amt = "+" + fmt(r.amount)
            amtColor = p.income
        } else {
            amt = "-" + fmt(r.amount)
            amtColor = p.expense
        }
        return Button {
            if tf { detailRec = r }
        } label: {
            HStack {
                Text(String(r.date.suffix(5)))
                    .font(.system(size: 11)).foregroundColor(p.sub2)
                    .frame(width: 42, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nm).font(.system(size: 12, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                    if !r.note.isEmpty {
                        Text(r.note).font(.system(size: 10)).foregroundColor(p.sub).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                Text(amt).font(.system(size: 12, weight: .bold)).foregroundColor(amtColor)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(p.soft))
        }
        .contextMenu {
            if !tf {
                Button {
                    store.editing = r
                    store.showAdd = true
                } label: { Label("编辑账单", systemImage: "pencil") }
            }
        }
    }
}

/// 流水内的转账详情（复用简化版）
struct TransferDetailInline: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var rec: Rec
    var p: Palette { Palette(cs == .dark) }
    @Environment(\.presentationMode) var env

    var body: some View {
        let f = Db.shared.acc(rec.accFrom), t = Db.shared.acc(rec.accTo)
        return VStack(spacing: 0) {
            Text("转账明细").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(rec.date) \(fmt(rec.amount))")
                .font(.system(size: 13)).foregroundColor(p.sub)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            HStack {
                Text("\(f?.icon ?? "") \(f?.name ?? "?")").font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                Text("  →  ").font(.system(size: 16, weight: .bold)).foregroundColor(p.sub2)
                Text("\(t?.icon ?? "") \(t?.name ?? "?")").font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.soft))
            .padding(.top, 14)
            if !rec.note.isEmpty {
                Text("备注  " + rec.note).font(.system(size: 12)).foregroundColor(p.sub)
                    .padding(.top, 10).frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { env.wrappedValue.dismiss() } label: {
                Text("关闭").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }
            .padding(.top, 16)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 60)
    }
}

// MARK: - 房产负债明细弹窗（以房子为主体：总价/已还/现欠 + 还款流水）

struct HouseDetailSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var houseTotal: Double
    var totalDebt: Double
    var debtAccounts: [Acc]

    var p: Palette { Palette(cs == .dark) }

    /// 还款流水：所有 debt 账户的转入（accTo=debt）按日期倒序
    private var repayFlows: [(date: String, name: String, note: String, amount: Double)] {
        let db = Db.shared
        let names = Dictionary(uniqueKeysWithValues: debtAccounts.map { ($0.id, $0.name) })
        var out: [(String, String, String, Double)] = []
        for a in debtAccounts {
            for r in db.transfersOf(a.id, 200) where r.accTo == a.id {
                out.append((r.date, names[a.id] ?? "负债", r.note, r.amount))
            }
        }
        out.sort { $0.0 > $1.0 }
        return out.map { (date: $0.0, name: $0.1, note: $0.2, amount: $0.3) }
    }

    private var origBorrow: Double { debtAccounts.reduce(0) { $0 + abs($1.value) } }
    private var repaid: Double {
        let db = Db.shared
        return debtAccounts.reduce(0) { s, a in
            let bal = db.accBalance(a)
            return s + max(0, bal - min(0, a.value))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("🏠 北京房产").font(.system(size: 17, weight: .bold)).foregroundColor(p.ink)
            Text("房子总价约 \(fmt(houseTotal))（标注，不计入净资产）")
                .font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 4)

            VStack(alignment: .leading, spacing: 6) {
                Text("初始借款  \(fmt(origBorrow))").font(.system(size: 12)).foregroundColor(p.ink2)
                Text("累计还款  \(fmt(repaid))").font(.system(size: 12)).foregroundColor(p.expense)
                Text("现欠  \(fmt(totalDebt))").font(.system(size: 15, weight: .bold)).foregroundColor(p.income)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
            .padding(.top, 12)

            Text("还款明细").font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                .padding(.top, 14).padding(.bottom, 4)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
                    if repayFlows.isEmpty {
                        Text("暂无还款记录").font(.system(size: 12)).foregroundColor(p.sub2)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    ForEach(repayFlows, id: \.date) { f in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("还给 \(f.name)\(f.note.isEmpty ? "" : " · \(f.note)")")
                                    .font(.system(size: 12, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                                Text(f.date).font(.system(size: 10)).foregroundColor(p.sub2)
                            }
                            Spacer(minLength: 6)
                            Text(fmt(f.amount)).font(.system(size: 13, weight: .bold)).foregroundColor(p.expense)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(p.soft))
                    }
                }
            }

            Button {
                store.refresh()
            } label: {
                Text("关闭").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }
            .padding(.top, 12)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.top, 80)
    }
}
