import SwiftUI
import UIKit

// MARK: - 资产模块（对照 PageAssets.java v8.48）
// 全部数据驱动：账户按 group_code 分组（fund 资金 / fixed 固有资产 / debt 负债），
// 真实财产只汇总资金账户(in_summary=1)；固有资产单独展示不计入真实财产；
// 余额按 value_mode + ref_book_uids 推导（固定资产 ledger 模式 = 账本内售房款等 cash_internal 收入合计）。

enum AssetSheet: Identifiable {
    case addAccount
    case edit(Acc)
    case flows(Acc)
    case debt(Acc)
    case rename(Acc)
    case icon(Acc)
    case books(Acc)
    case del(Acc)
    case info(Acc)
    case hero([Acc], Double, Double)
    var id: String {
        switch self {
        case .addAccount: return "addAccount"
        case .hero: return "hero"
        case .edit(let a): return "edit-\(a.id)"
        case .flows(let a): return "flows-\(a.id)"
        case .debt(let a): return "debt-\(a.id)"
        case .rename(let a): return "rename-\(a.id)"
        case .icon(let a): return "icon-\(a.id)"
        case .books(let a): return "books-\(a.id)"
        case .del(let a): return "del-\(a.id)"
        case .info(let a): return "info-\(a.id)"
        }
    }
}

struct AssetsView: View {
    @Environment(\.colorScheme) var cs
    var store: Store

    @State var accounts: [Acc] = []
    @State var totalAssets = 0.0
    @State var totalDebt = 0.0
    @State var sumList: [Acc] = []
    @State var sheet: AssetSheet? = nil

    var fundAccounts: [Acc] { accounts.filter { $0.groupCode == "fund" && $0.showInAssets == 1 } }
    var fixedAccounts: [Acc] { accounts.filter { $0.groupCode == "fixed" && $0.showInAssets == 1 } }
    var debtAccounts: [Acc] { accounts.filter { $0.groupCode == "debt" } }

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heroCard
            addBtn
            if !fundAccounts.isEmpty {
                Text("账户")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                ForEach(fundAccounts, id: \.id) { a in accountCard(a) }
                Text("长按账户可设置它汇总哪些账本")
                    .font(.system(size: 10)).foregroundColor(p.sub2).padding(.top, 6)
            }
            if !fixedAccounts.isEmpty {
                Text("固有资产")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                    .padding(.top, 12).padding(.bottom, 4)
                ForEach(fixedAccounts, id: \.id) { a in fixedAssetCard(a) }
            }
            if !debtAccounts.isEmpty {
                Text("负债" + (totalDebt > 0.005 ? " · 共欠 " + fmt(totalDebt) : ""))
                    .font(.system(size: 13, weight: .bold)).foregroundColor(p.sub)
                    .padding(.top, 12).padding(.bottom, 4)
                ForEach(debtAccounts, id: \.id) { a in accountCard(a) }
            }
        }
        .onAppear { reload() }
        .onChange(of: store.rev) { _ in reload() }
        .sheet(item: $sheet, onDismiss: { reload() }) { s in sheetView(s) }
    }

    // MARK: 顶部：真实财产 = 资金账户(in_summary=1) 合计；净资产 = 真实财产 − 负债

    var heroCard: some View {
        let list = sumList
        let debt = totalDebt
        let total = totalAssets
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("真实财产").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                Button {
                    Haptic.light()
                    sheet = .hero(list, debt, total)
                } label: {
                    Text("i").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(0.20)))
                        .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 1))
                }
            }
            Text(fmt(total)).font(.system(size: 30, weight: .bold)).foregroundColor(.white).padding(.top, 6)
            if debt > 0.005 {
                Text("净资产 " + fmt(total - debt))
                    .font(.system(size: 12)).foregroundColor(Color.white.opacity(0.70)).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(LinearGradient(colors: [store.curColor, store.curColor2],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).cornerRadius(20))
        .padding(.bottom, 8)
        .padding(.top, 10)
    }

    var addBtn: some View {
        Button {
            Haptic.light()
            sheet = .addAccount
        } label: {
            Text("＋ 新增账户").font(.system(size: 13, weight: .bold)).foregroundColor(store.curColor)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
        }
        .padding(.bottom, 12)
    }

    // MARK: 资金/负债账户卡

    func accountCard(_ a: Acc) -> some View {
        let db = Db.shared
        let bal = db.accBalance(a)
        let debt = a.groupCode == "debt"
        let ledger = a.valueMode == "ledger" && !debt
        let sub: String
        if debt {
            sub = a.note.isEmpty ? "欠款 · 点击看明细" : a.note
        } else if ledger {
            sub = booksText(a)
        } else {
            sub = a.note.isEmpty ? "手工估值 · 点击调整" : a.note
        }
        let amtTxt: String
        let amtColor: Color
        if debt {
            let owe = abs(bal)
            amtTxt = owe <= 0.01 ? "已还清" : "欠款 " + fmt(owe)
            amtColor = owe <= 0.01 ? p.expense : p.income
        } else {
            amtTxt = fmt(bal)
            amtColor = p.ink
        }
        return HStack {
                IconDot(text: a.icon, bg: p.soft)
                HStack(spacing: 6) {
                    Text(a.name).font(.system(size: 15, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                    Button {
                        Haptic.light()
                        sheet = .info(a)
                    } label: {
                        Text("i").font(.system(size: 11, weight: .bold)).foregroundColor(store.curColor)
                            .frame(width: 17, height: 17)
                            .background(Circle().fill(p.soft))
                            .overlay(Circle().stroke(store.curColor, lineWidth: 1))
                    }
                }
                .padding(.leading, 12).padding(.trailing, 8)
                Spacer(minLength: 0)
                Text(amtTxt).font(.system(size: 16, weight: .bold)).foregroundColor(amtColor)
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.card)
                .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1))
        .contentShape(Rectangle())
        .onTapGesture {
            Haptic.light()
            if debt { sheet = .debt(a) }
            else if ledger { sheet = .flows(a) }
            else { sheet = .edit(a) }
        }
        .padding(.top, 8)
        .contextMenu {
            Button {
                sheet = .rename(a)
            } label: { Label("重命名账户", systemImage: "pencil") }
            Button {
                sheet = .icon(a)
            } label: { Label("更换图标", systemImage: "face.smiling") }
            Button {
                if a.valueMode == "ledger" { sheet = .books(a) } else { sheet = .edit(a) }
            } label: { Label(a.valueMode == "ledger" ? "配置汇总账本" : "调整金额/欠款", systemImage: "slider.horizontal.3") }
            Button {
                sheet = .del(a)
            } label: { Label("删除账户", systemImage: "trash") }
        }
    }

    // MARK: 固有资产卡（房产/车子等）：关联了账本则点开看逐笔明细，未关联则调整估值；不计入真实财产

    func fixedAssetCard(_ a: Acc) -> some View {
        let db = Db.shared
        let v = db.accBalance(a)
        let linked = !db.refBooks(a).isEmpty
        let txt = (v > 0.01 || linked) ? fmt(v) : "未估值"
        return HStack {
                IconDot(text: a.icon, bg: p.soft)
                HStack(spacing: 6) {
                    Text(a.name).font(.system(size: 15, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                    Button {
                        Haptic.light()
                        sheet = .info(a)
                    } label: {
                        Text("i").font(.system(size: 11, weight: .bold)).foregroundColor(store.curColor)
                            .frame(width: 17, height: 17)
                            .background(Circle().fill(p.soft))
                            .overlay(Circle().stroke(store.curColor, lineWidth: 1))
                    }
                }
                .padding(.leading, 12).padding(.trailing, 8)
                Spacer(minLength: 0)
                Text(txt).font(.system(size: 16, weight: .bold))
                    .foregroundColor(v > 0.01 ? p.ink : p.sub2)
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.card)
                .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1))
        .contentShape(Rectangle())
        .onTapGesture {
            Haptic.light()
            if linked { sheet = .flows(a) } else { sheet = .edit(a) }
        }
        .padding(.top, 8)
        .contextMenu {
            Button {
                sheet = .rename(a)
            } label: { Label("重命名账户", systemImage: "pencil") }
            Button {
                sheet = .icon(a)
            } label: { Label("更换图标", systemImage: "face.smiling") }
            Button {
                if a.valueMode == "ledger" { sheet = .books(a) } else { sheet = .edit(a) }
            } label: { Label(a.valueMode == "ledger" ? "配置汇总账本" : "调整金额/欠款", systemImage: "slider.horizontal.3") }
            Button {
                sheet = .del(a)
            } label: { Label("删除账户", systemImage: "trash") }
        }
    }

    /// 账户自动跟随哪些账本的说明文案
    private func booksText(_ a: Acc) -> String {
        let bs = Db.shared.refBooks(a)
        if bs.isEmpty { return "自动 · 未配置来源账本（长按设置）" }
        return "自动 · 汇总 " + bs.map { "「" + $0.name + "」" }.joined(separator: " + ")
    }

    func reload() {
        let db = Db.shared
        accounts = db.accounts()
        sumList = accounts.filter { $0.groupCode == "fund" && $0.inSummary == 1 && $0.showInAssets == 1 }
        totalAssets = sumList.reduce(0) { $0 + db.accBalance($1) }
        totalDebt = accounts.filter { $0.groupCode == "debt" }.reduce(0) { $0 + max(0, -db.accBalance($1)) }
    }

    // MARK: 弹窗路由

    @ViewBuilder
    func sheetView(_ s: AssetSheet) -> some View {
        switch s {
        case .edit(let a): EditValueSheet(store: store, acc: a, onOpenFlows: { sheet = .flows(a) })
        case .flows(let a): FlowsSheet(store: store, acc: a)
        case .debt(let a): DebtDetailSheet(store: store, acc: a)
        case .rename(let a): RenameAccountSheet(store: store, acc: a)
        case .icon(let a): PickIconSheet(store: store, acc: a)
        case .books(let a): PickBooksSheet(store: store, acc: a)
        case .del(let a): DelAccountSheet(store: store, acc: a)
        case .info(let a): AccountInfoSheet(store: store, acc: a)
        case .hero(let list, let debt, let total): HeroInfoSheet(store: store, list: list, debtTotal: debt, total: total)
        case .addAccount: AddAccountSheet(store: store)
        }
    }
}

// MARK: - 真实财产明细弹窗

struct HeroInfoSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var list: [Acc]
    var debtTotal: Double
    var total: Double
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("真实财产明细").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            ForEach(list, id: \.id) { a in
                Text("\(a.icon)  \(a.name)    \(fmt(Db.shared.accBalance(a)))")
                    .font(.system(size: 13)).foregroundColor(p.ink).padding(.top, 9)
            }
            if debtTotal > 0.005 {
                Text("负债合计    −" + fmt(debtTotal))
                    .font(.system(size: 13, weight: .bold)).foregroundColor(p.expense).padding(.top, 12)
            }
            Text("净资产    " + fmt(total - debtTotal))
                .font(.system(size: 15, weight: .bold)).foregroundColor(store.curColor).padding(.top, 12)
            Button { env.wrappedValue.dismiss() } label: {
                Text("知道了").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 20).fill(store.curColor))
            }.padding(.top, 16)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
    }
}

// MARK: - 账户说明弹窗

struct AccountInfoSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(acc.name).font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            Text(acc.note.isEmpty ? "暂无说明" : acc.note)
                .font(.system(size: 13)).foregroundColor(p.sub).padding(.top, 12)
                .fixedSize(horizontal: false, vertical: true)
            Button { env.wrappedValue.dismiss() } label: {
                Text("知道了").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 20).fill(store.curColor))
            }.padding(.top, 16)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 100)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
    }
}

// MARK: - 重命名账户

struct RenameAccountSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @State var name = ""
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("重命名账户").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            Text("新名称会同步到所有设备和云端").font(.system(size: 11)).foregroundColor(p.sub2).padding(.top, 4)
            TextField("账户名称", text: $name)
                .font(.system(size: 15)).padding(14)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.soft)).padding(.top, 14)
            Button {
                Haptic.light()
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if n.isEmpty { store.showToast("名称不能为空"); return }
                Db.shared.renameAccount(acc.id, n)
                env.wrappedValue.dismiss()
                store.showToast("已改名为「" + n + "」")
                store.refresh()
                SyncManager.auto()
            } label: {
                Text("保存").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }.padding(.top, 14)
        }
        .padding(22).background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 120)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
        .onAppear { name = acc.name }
    }
}

// MARK: - 更换账户图标

struct PickIconSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }
    private let icons = ["💵","💰","🏦","💳","🪙","🧧","🏠","🏡","🚗","🏢","🤝","👪","🧒","👶","📈","🎁","🛒","✈️","🐾","📦"]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("为「" + acc.name + "」选图标").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<5, id: \.self) { c in
                            let idx = r * 5 + c
                            Button {
                                Haptic.light()
                                Db.shared.setAccountIcon(acc.id, icons[idx])
                                env.wrappedValue.dismiss()
                                store.showToast("已更换图标")
                                store.refresh()
                                SyncManager.auto()
                            } label: {
                                Text(icons[idx]).font(.system(size: 24))
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                            }
                        }
                    }
                }
            }
            .padding(.top, 10)
        }
        .padding(22).background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 100)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
    }
}

// MARK: - 删除账户确认

struct DelAccountSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }
    var body: some View {
        let refs = Db.shared.accountRefCount(acc.id)
        let tip = refs > 0
            ? "该账户有 \(refs) 笔关联流水/转账。删除后账户会从资产页消失，但流水仍保留。"
            : "删除后该账户会从资产页消失，可随时在云端恢复。"
        return VStack(alignment: .leading, spacing: 0) {
            Text("删除「" + acc.name + "」？").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            Text(tip).font(.system(size: 11)).foregroundColor(p.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            HStack(spacing: 10) {
                Button { env.wrappedValue.dismiss() } label: {
                    Text("取消").font(.system(size: 14, weight: .bold)).foregroundColor(p.ink)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 22).fill(p.soft))
                }
                Button {
                    Haptic.light()
                    Db.shared.delAccount(acc.id)
                    env.wrappedValue.dismiss()
                    store.showToast("已删除「" + acc.name + "」")
                    store.refresh()
                    SyncManager.auto()
                } label: {
                    Text("删除").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 22).fill(Color(hex: 0xFFE0554E)))
                }
            }
            .padding(.top, 16)
        }
        .padding(22).background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 130)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
    }
}

// MARK: - 手工账户（估值/欠款）：输入新金额

struct EditValueSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    var onOpenFlows: () -> Void = {}
    @State var value = ""
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        let debt = acc.groupCode == "debt"
        return VStack(alignment: .leading, spacing: 0) {
            Text(debt ? "调整「" + acc.name + "」欠款" : "调整「" + acc.name + "」估值")
                .font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            Text("当前 " + fmt(abs(acc.value))).font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 4)
            TextField(debt ? "输入当前还欠多少" : "输入当前价值", text: $value)
                .keyboardType(.decimalPad)
                .font(.system(size: 15)).padding(14)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.soft)).padding(.top, 14)
            Button {
                Haptic.light()
                let clean = value.replacingOccurrences(of: ",", with: "")
                if let v = Double(clean) {
                    Db.shared.setAccountValue(acc.id, debt ? -abs(v) : abs(v))
                    env.wrappedValue.dismiss()
                    store.showToast("已更新「" + acc.name + "」")
                    store.refresh()
                    SyncManager.auto()
                } else { store.showToast("请输入有效金额") }
            } label: {
                Text("保存").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }.padding(.top, 14)
            if !debt {
                Button {
                    env.wrappedValue.dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onOpenFlows() }
                } label: {
                    Text("查看明细").font(.system(size: 13)).foregroundColor(p.sub2)
                        .frame(maxWidth: .infinity).padding(.top, 14)
                }
            }
        }
        .padding(22).background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 120)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
        .onAppear { value = acc.value != 0 ? String(abs(acc.value)) : "" }
    }
}

// MARK: - 配置自动账户汇总哪些账本（多选）

struct PickBooksSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @State var sel: [String] = []
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        let db = Db.shared
        let books = db.books()
        return VStack(alignment: .leading, spacing: 0) {
            Text("「" + acc.name + "」汇总哪些账本").font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
            Text("勾选的账本的收入−支出会合并成这个账户的余额；不计入的账本不勾")
                .font(.system(size: 11)).foregroundColor(p.sub).padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(books, id: \.id) { b in
                        let on = sel.contains(b.uid)
                        Button {
                            Haptic.light()
                            if on { sel.removeAll { $0 == b.uid } } else { sel.append(b.uid) }
                        } label: {
                            Text((on ? "✅ " : "⬜ ") + b.icon + " " + b.name + "（" + fmt(db.bookNet(b.id)) + "）")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(on ? store.curColor : p.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 12)
                        }
                    }
                }
            }
            .frame(maxHeight: 320)
            Button {
                Haptic.light()
                let ordered = books.map { $0.uid }.filter { sel.contains($0) }
                db.setAccountBooks(acc.id, ordered)
                env.wrappedValue.dismiss()
                store.showToast("已更新「" + acc.name + "」汇总账本")
                store.refresh()
                SyncManager.auto()
            } label: {
                Text("保存").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }.padding(.top, 14)
        }
        .padding(22).background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
        .onAppear { sel = db.refBooks(acc).map { $0.uid } }
    }
}

// MARK: - 新增账户（对照 showAddAccount）

struct AddAccountSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    @State var name = ""
    @State var group = 0
    @State var mode = 0
    @State var selBooks: [String] = []
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }

    private let groupNames = ["资金账户", "固有资产", "负债"]
    private let modeNames = ["自动汇总账本", "手工填金额"]

    var body: some View {
        let db = Db.shared
        let books = db.books()
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text("新增账户").font(.system(size: 18, weight: .bold)).foregroundColor(p.ink)
                secGap("① 账户名称")
                TextField("请输入账户名", text: $name)
                    .font(.system(size: 15)).padding(14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(p.soft))
                secGap("② 账户分组")
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        chip(groupNames[i], i == group) { group = i }
                    }
                }
                secGap("③ 余额怎么算")
                HStack(spacing: 6) {
                    ForEach(0..<2, id: \.self) { i in
                        let enabled = group == 0
                        Button {
                            if enabled { mode = i }
                        } label: {
                            Text(modeNames[i])
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(enabled && i == mode ? .white : p.sub)
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 18)
                                    .fill(enabled && i == mode ? store.curColor : p.soft))
                        }
                        .disabled(!enabled)
                    }
                }
                if group == 0 && mode == 0 {
                    secGap("④ 勾选要汇总的账本")
                    ForEach(books, id: \.id) { b in
                        let on = selBooks.contains(b.uid)
                        Button {
                            Haptic.light()
                            if on { selBooks.removeAll { $0 == b.uid } } else { selBooks.append(b.uid) }
                        } label: {
                            Text((on ? "☑  " : "☐  ") + b.icon + " " + b.name + "（" + fmt(db.bookNet(b.id)) + "）")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(on ? store.curColor : p.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(11)
                                .background(RoundedRectangle(cornerRadius: 10).fill(p.soft))
                        }
                        .padding(.top, 6)
                    }
                    Text("勾选的账本收入−支出会合并成这个账户的余额；不选则为 0")
                        .font(.system(size: 10)).foregroundColor(p.sub2).padding(.top, 8)
                }
                Button {
                    Haptic.light()
                    let nm = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if nm.isEmpty { store.showToast("请输入账户名称"); return }
                    let grp = ["fund", "fixed", "debt"][group]
                    let md = group == 0 ? (mode == 0 ? "ledger" : "manual") : "manual"
                    let icon = group == 0 ? "💵" : (group == 1 ? "🏠" : "🤝")
                    let summary = (group == 0 && md == "ledger") ? 1 : 0
                    var refs = ""
                    if md == "ledger" {
                        refs = books.map { $0.uid }.filter { selBooks.contains($0) }.joined(separator: ",")
                    }
                    Db.shared.addAccount(nm, icon, grp, md, refs, 0, 1, summary, "")
                    env.wrappedValue.dismiss()
                    store.showToast("已创建「" + nm + "」")
                    store.refresh()
                    SyncManager.auto()
                } label: {
                    Text("创建账户").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
                }.padding(.top, 18)
            }
            .padding(20)
            .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
            .padding(.horizontal, 20).padding(.top, 50)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
    }

    private func secGap(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .bold)).foregroundColor(p.ink)
            .padding(.top, 16).padding(.bottom, 4)
    }
    private func chip(_ t: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button {
            Haptic.light(); act()
        } label: {
            Text(t).font(.system(size: 12, weight: .bold))
                .foregroundColor(on ? .white : p.sub)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 18).fill(on ? store.curColor : p.soft))
        }
    }
}

// MARK: - 账户流水明细（对照 showFlows：按账本分段 + 转账段）

struct FlowsSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        let db = Db.shared
        let refs = db.refBooks(acc)
        let ts = db.transfersOf(acc.id, 120)
        let isFixed = acc.groupCode == "fixed"
        let valWord = isFixed ? "估值" : "余额"
        let extraTxt = (!isFixed && !acc.note.isEmpty) ? "（" + acc.note + "）" : ""
        var src = ""
        if refs.count == 1 { src = " · 来自「" + refs[0].name + "」" }
        else if refs.count > 1 { src = " · 按账本分开：" + refs.map { "「" + $0.name + "」" }.joined(separator: "、") }
        let screenH = UIScreen.main.bounds.height
        var total = ts.count
        for b in refs { total += db.records(b.id).count }
        let maxH: CGFloat? = total > 8 ? screenH * 0.74 : nil
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(acc.icon) \(acc.name)").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            Text(valWord + " " + fmt(db.accBalance(acc)) + extraTxt + src)
                .font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)
            if total == 0 {
                Text(refs.isEmpty ? "还没有可显示的明细\n可在资产页长按账户设置汇总账本" : "该账本还没有流水记录")
                    .font(.system(size: 12)).foregroundColor(p.sub2)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                    .padding(.top, 16).padding(.bottom, 4)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(refs, id: \.id) { b in
                            let part = db.records(b.id)
                            if !part.isEmpty {
                                Text((b.icon.isEmpty ? "" : b.icon + " ") + b.name)
                                    .font(.system(size: 12, weight: .bold)).foregroundColor(p.sub)
                                    .padding(.top, 10).padding(.bottom, 4)
                                ForEach(part.prefix(120), id: \.id) { r in flowRow(r) }
                            }
                        }
                        if !ts.isEmpty {
                            Text("转账")
                                .font(.system(size: 12, weight: .bold)).foregroundColor(p.sub)
                                .padding(.top, 10).padding(.bottom, 4)
                            ForEach(ts, id: \.id) { r in flowRow(r) }
                        }
                    }
                }
                .padding(.top, 10)
            }
            Button { env.wrappedValue.dismiss() } label: {
                Text("关闭").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }.padding(.top, 12)
        }
        .padding(22).background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 20).padding(.top, 50)
        .frame(maxHeight: maxH, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
    }

    private func flowRow(_ r: Rec) -> some View {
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
        if tf { amt = (tfToMe ? "+" : "-") + fmt(r.amount); amtColor = tfToMe ? p.income : p.expense }
        else if inc { amt = "+" + fmt(r.amount); amtColor = p.income }
        else { amt = "-" + fmt(r.amount); amtColor = p.expense }
        return HStack(spacing: 0) {
            Text(r.date).font(.system(size: 10)).foregroundColor(p.sub2)
                .frame(width: 68, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(nm).font(.system(size: 12, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                if !r.note.isEmpty { Text(r.note).font(.system(size: 10)).foregroundColor(p.sub).lineLimit(1) }
            }
            Spacer(minLength: 6)
            Text(amt).font(.system(size: 12, weight: .bold)).foregroundColor(amtColor)
        }
        .padding(.leading, 12).padding(.trailing, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(p.soft))
        .padding(.top, 6)
        .contextMenu {
            if !tf {
                Button {
                    env.wrappedValue.dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        store.editing = r
                        store.showAdd = true
                    }
                } label: { Label("编辑账单", systemImage: "pencil") }
            }
        }
    }
}

// MARK: - 负债逐笔明细弹窗（对照 showDebtDetail）
// 借了谁/何时/多少、还了多少、还欠多少 —— 全部来自流水的债主标记(accFrom/accTo)。

struct DebtDetailSheet: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var acc: Acc
    @Environment(\.presentationMode) var env
    var p: Palette { Palette(cs == .dark) }

    private var flows: [Rec] { Db.shared.debtFlows(acc.id) }
    private var borrow: Double {
        flows.filter { $0.accFrom == acc.id && $0.type == "income" }.reduce(0) { $0 + $1.amount }
    }
    private var repay: Double {
        flows.filter { $0.accTo == acc.id && $0.type == "expense" }.reduce(0) { $0 + $1.amount }
    }
    private var owe: Double { abs(Db.shared.accBalance(acc)) }

    var body: some View {
        let fs = flows
        let net = borrow - repay
        let gap = owe - net
        let screenH = UIScreen.main.bounds.height
        let maxH: CGFloat? = fs.count > 8 ? screenH * 0.74 : nil
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(acc.icon) \(acc.name)").font(.system(size: 17, weight: .bold)).foregroundColor(p.ink)
            Text("当前欠款 \(fmt(owe))  ·  \(fs.count) 笔明细")
                .font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text("累计借入  +" + fmt(borrow)).font(.system(size: 13, weight: .bold)).foregroundColor(p.income)
                Text("累计已还  −" + fmt(repay)).font(.system(size: 13, weight: .bold)).foregroundColor(p.expense)
                Text("＝ 逐笔净欠  " + fmt(net)).font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
                if abs(gap) > 0.005 {
                    Text((gap > 0 ? "另有历史借款  +" : "另有历史还款  −") + fmt(abs(gap)) + " 未逐笔记录")
                        .font(.system(size: 11)).foregroundColor(p.sub2)
                }
                Text("＝ 当前欠款  " + fmt(owe)).font(.system(size: 13, weight: .bold)).foregroundColor(p.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(p.soft)).padding(.top, 10)

            if fs.isEmpty {
                Text("还没有逐笔借还记录").font(.system(size: 12)).foregroundColor(p.sub2)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(fs, id: \.id) { r in debtRow(r) }
                    }
                }.padding(.top, 10)
            }
            Button { env.wrappedValue.dismiss() } label: {
                Text("关闭").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22).fill(store.curColor))
            }.padding(.top, 12)
        }
        .padding(22).background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 20).padding(.top, 50)
        .frame(maxHeight: maxH, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BlurBackdrop().ignoresSafeArea())
    }

    private func debtRow(_ r: Rec) -> some View {
        let isBorrow = r.accFrom == acc.id && r.type == "income"
        let c = Db.shared.cat(r.type, r.catId)
        let nm = c.name.isEmpty ? (isBorrow ? "借入款" : "还款") : c.name
        return HStack(spacing: 0) {
            Text(r.date).font(.system(size: 10)).foregroundColor(p.sub2).frame(width: 78, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(nm).font(.system(size: 12, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                if !r.note.isEmpty { Text(r.note).font(.system(size: 10)).foregroundColor(p.sub).lineLimit(2) }
            }
            Spacer(minLength: 6)
            Text((isBorrow ? "+" : "−") + fmt(r.amount))
                .font(.system(size: 13, weight: .bold)).foregroundColor(isBorrow ? p.income : p.expense)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(p.soft))
        .contentShape(Rectangle())
        .onTapGesture {
            env.wrappedValue.dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                store.editing = r
                store.showAdd = true
            }
        }
    }
}
