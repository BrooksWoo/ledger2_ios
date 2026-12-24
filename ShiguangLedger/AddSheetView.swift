import SwiftUI
import UniformTypeIdentifiers

// MARK: - 记账抽屉（对照 PageAdd.java / page_add.xml）
// 金额条 + 左侧可拖拽分类列表 + 右侧单手键盘；转账面板；编辑模式复用

struct AddSheetView: View {
    @Environment(\.colorScheme) var cs
    @Environment(\.presentationMode) var env
    var store: Store

    // 表单状态
    @State var type = "expense"
    @State var selCat: String? = nil
    @State var amount = ""
    @State var noteText = ""
    @State var date = Date()
    @State var trFrom: Acc? = nil
    @State var trTo: Acc? = nil
    @State var cats: [Cat] = []
    // 编辑模式
    @State var editingId: Int64? = nil
    @State var origType = ""
    @State var origCat: String? = nil
    @State var origNote = ""
    @State var origAmt = ""
    @State var origDate = ""
    // 弹窗
    @State var showNote = false
    @State var noteInput = ""
    @State var showDatePicker = false
    @State var pickFrom = false
    @State var showDiscardConfirm = false
    // 拖拽排序
    @State var draggingIdx: Int? = nil

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            // 拖拽把手
            RoundedRectangle(cornerRadius: 3).fill(p.node)
                .frame(width: 40, height: 4)
                .padding(.top, 10)
            // 标题行：记一笔/编辑账单 + ✕
            ZStack {
                Text(editingId == nil ? "记一笔" : "编辑账单")
                    .font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
                HStack {
                    Spacer()
                    Button {
                        Haptic.light(); requestClose()
                    } label: {
                        Text("✕").font(.system(size: 16)).foregroundColor(p.sub).padding(12)
                    }
                }
            }
            .padding(.top, 6).padding(.bottom, 6)

            VStack(spacing: 0) {
                // 日期
                Button {
                    Haptic.light(); showDatePicker = true
                } label: {
                    Text(dateLabel)
                        .font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12).padding(.bottom, 10)
                }
                // 金额条（主题渐变，右对齐）
                ZStack {
                    LinearGradient(colors: [store.curColor, store.curColor2],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(amount.isEmpty ? "0.00" : amount)
                        .font(.system(size: amount.isEmpty ? 22 : 30, weight: .bold))
                        .foregroundColor(.white.opacity(amount.isEmpty ? 0.5 : 1))
                }
                .frame(height: 62)
                .cornerRadius(14)
                .padding(.horizontal, 12)
                // 备注条
                Button {
                    Haptic.light()
                    noteInput = noteText
                    showNote = true
                } label: {
                    HStack {
                        Text("📝").font(.system(size: 14))
                        Text(noteText.isEmpty ? "添加备注…" : noteText)
                            .font(.system(size: 14))
                            .foregroundColor(noteText.isEmpty ? p.sub : p.ink)
                            .lineLimit(1)
                        Spacer()
                        Text("›").font(.system(size: 20)).foregroundColor(p.sub)
                    }
                    .padding(11)
                    .noteBg(p)
                }
                .padding(.horizontal, 12).padding(.top, 4)

                // 工作区：左分类/转账面板(3) + 右键盘(7)，与 Android 权重一致
                GeometryReader { g in
                    HStack(alignment: .top, spacing: 10) {
                        Group {
                            if type == "transfer" {
                                transferPanel
                            } else {
                                catList
                            }
                        }
                        .frame(width: (g.size.width - 10) * 0.36)
                        keypad
                            .frame(width: (g.size.width - 10) * 0.64)
                    }
                }
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
                .frame(height: 300)
            }
        }
        .background(p.card)
        .onAppear { setup() }
        .alert(isPresented: $showDiscardConfirm) {
            Alert(title: Text("放弃填写的内容？"),
                  message: Text("关闭后本次输入不会保存。"),
                  primaryButton: .destructive(Text("放弃")) {
                      discard(); env.wrappedValue.dismiss()
                  },
                  secondaryButton: .cancel(Text("继续填写")))
        }
        .sheet(isPresented: $showNote) { noteSheet }
        .sheet(isPresented: $showDatePicker) { datePickerSheet }
    }

    var dateLabel: String {
        let c = Calendar.current
        return "\(c.component(.year, from: date))年\(c.component(.month, from: date))月\(c.component(.day, from: date))日"
    }

    // MARK: 分类列表（点击选中，右侧拖拽把手排序）

    var catList: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 2) {
                ForEach(Array(cats.enumerated()), id: \.element.id) { i, c in
                    catRow(i, c)
                        .onDrag {
                            Haptic.light()
                            draggingIdx = i
                            return NSItemProvider(object: c.id as NSString)
                        }
                        .onDrop(of: [UTType.text], delegate: CatDrop(add: self, index: i))
                }
            }
            .padding(.vertical, 2)
        }
    }

    func catRow(_ i: Int, _ c: Cat) -> some View {
        let on = c.id == selCat
        return Button {
            Haptic.light(); selCat = c.id
        } label: {
            HStack(spacing: 4) {
                Text(c.icon)
                    .font(.system(size: 13))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color(androidAA: c.color).opacity(on ? 0.85 : 0.13)))
                Text(c.name)
                    .font(.system(size: 13, weight: on ? .bold : .regular))
                    .foregroundColor(on ? store.curColor : p.ink2)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text("⠿")
                    .font(.system(size: 11))
                    .foregroundColor(p.sub2.opacity(0.6))
                    .padding(.trailing, 2)
            }
            .padding(.horizontal, 4).padding(.vertical, 5)
            .opacity(draggingIdx == i ? 0.4 : 1)
        }
    }

    struct CatDrop: DropDelegate {
        var add: AddSheetView
        var index: Int

        func dropEntered(info: DropInfo) {
            guard let from = add.draggingIdx, from != index,
                  add.cats.indices.contains(from) else { return }
            Haptic.light()
            let moving = add.cats.remove(at: from)
            add.cats.insert(moving, at: index)
            add.draggingIdx = index
        }
        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .move)
        }
        func performDrop(info: DropInfo) -> Bool {
            add.finishDrag()
            return true
        }
        func dropExited(info: DropInfo) {}
    }

    func finishDrag() {
        guard let _ = draggingIdx else { return }
        draggingIdx = nil
        let ids = cats.map { $0.id }
        Db.shared.saveCatOrder(type, ids)
        store.showToast("分类顺序已保存")
    }

    // MARK: 转账面板（转出/转入账户选择）

    var transferPanel: some View {
        VStack(spacing: 8) {
            Button {
                Haptic.light(); pickFrom = true; showFromPicker = true
            } label: {
                HStack {
                    Text("转出").font(.system(size: 13)).foregroundColor(p.sub)
                    Text(trFrom.map { "\($0.icon) \($0.name)" } ?? "选择账户")
                        .font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
                        .padding(.leading, 12)
                    Spacer()
                    Text("›").font(.system(size: 20)).foregroundColor(p.sub)
                }
                .padding(.horizontal, 14)
                .frame(height: 56)
                .noteBg(p)
            }
            Button {
                Haptic.light(); pickFrom = false; showFromPicker = true
            } label: {
                HStack {
                    Text("转入").font(.system(size: 13)).foregroundColor(p.sub)
                    Text(trTo.map { "\($0.icon) \($0.name)" } ?? "选择账户")
                        .font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
                        .padding(.leading, 12)
                    Spacer()
                    Text("›").font(.system(size: 20)).foregroundColor(p.sub)
                }
                .padding(.horizontal, 14)
                .frame(height: 56)
                .noteBg(p)
            }
            Text("转账只挪动资金位置，不计入收支结余")
                .font(.system(size: 11)).foregroundColor(p.sub2)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .sheet(isPresented: $showFromPicker) { accountPicker }
    }

    @State var showFromPicker = false

    var accountPicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(pickFrom ? "从哪个账户转出？" : "转入哪个账户？")
                .font(.system(size: 15, weight: .bold)).foregroundColor(p.ink)
            ForEach(Db.shared.visibleAccounts()) { a in
                Button {
                    Haptic.light()
                    if pickFrom { trFrom = a } else { trTo = a }
                    showFromPicker = false
                } label: {
                    HStack {
                        Text(a.icon).font(.system(size: 17))
                        Text(a.name).font(.system(size: 14)).foregroundColor(p.ink)
                            .padding(.leading, 12)
                        Spacer()
                        Text(fmt(Db.shared.accBalance(a)))
                            .font(.system(size: 12)).foregroundColor(p.sub)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                    .padding(.top, 8)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 60)
    }

    // MARK: 键盘（3 列数字 + 3D 支出/收入/转账 + 完成行）

    var keypad: some View {
        VStack(spacing: 3) {
            let keys = [["7", "8", "9"], ["4", "5", "6"], ["1", "2", "3"], [".", "0", "del"]]
            ForEach(0..<4, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(keys[r], id: \.self) { k in
                        keyBtn(k)
                    }
                }
                .frame(height: 44)
            }
            // 3D 悬浮 支出/收入/转账
            HStack(spacing: 6) {
                floatBtn("🧾 支出", sel: type == "expense", style: .exp) { switchType("expense") }
                floatBtn("💰 收入", sel: type == "income", style: .inc) { switchType("income") }
                floatBtn("🔄 转账", sel: type == "transfer", style: .glass) { switchType("transfer") }
            }
            .frame(height: 46)
            // 完成行
            HStack(spacing: 4) {
                if editingId != nil {
                    Button {
                        Haptic.medium(); deleteEditing()
                    } label: {
                        Text("删除这笔")
                            .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xFFE0554E)))
                    }
                }
                Button {
                    Haptic.medium(); save()
                } label: {
                    Text(editingId == nil ? "完成" : "保存")
                        .font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 6).fill(store.curColor))
                }
            }
            .frame(height: 44)
            .padding(.top, 4)
        }
    }

    func keyBtn(_ k: String) -> some View {
        Button {
            Haptic.light(); tapKey(k)
        } label: {
            Text(k == "del" ? "⌫" : k)
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(k == "del" ? p.sub : p.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(k == "del" ? p.soft : p.card)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(p.dark ? Color.white.opacity(0.13) : Color.black.opacity(0.07), lineWidth: 1)))
        }
    }

    enum FloatStyle { case exp, inc, glass }

    /// 3D 悬浮按钮：选中态绿/红浮起高亮，未选中态灰；转账独立风格
    func floatBtn(_ title: String, sel: Bool, style: FloatStyle, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: style == .glass ? 20 : 14)
        return Button(action: { Haptic.light(); action() }) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(sel ? .white : p.ink2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    ZStack {
                        // 底部厚度层
                        RoundedRectangle(cornerRadius: style == .glass ? 20 : 14)
                            .fill(sel ? (style == .inc ? Color(hex: 0xFFB8322B) : Color(hex: 0xFF0B7D5B))
                                    : (p.dark ? Color(hex: 0xFF1C2028) : Color(hex: 0xFFD3D8E0)))
                            .offset(y: 3)
                        // 主体渐变
                        LinearGradient(colors: sel
                            ? (style == .inc
                                ? [Color(hex: 0xFFFF9089), Color(hex: 0xFFF45B52), Color(hex: 0xFFD93E36)]
                                : style == .exp
                                    ? [Color(hex: 0xFF4FD6A6), Color(hex: 0xFF1FB888), Color(hex: 0xFF0E9A70)]
                                    : [Color(hex: 0xFF69E0AE), Color(hex: 0xFF3FC98D), Color(hex: 0xFF22A872)])
                            : [p.dark ? Color(hex: 0xFF2C313C) : Color.white,
                               p.dark ? Color(hex: 0xFF232830) : Color(hex: 0xFFEDF0F5)],
                                       startPoint: .top, endPoint: .bottom)
                        shape.fill(Color.clear)
                    }
                    .clipShape(shape)
                    .overlay(shape.stroke(Color.white.opacity(sel ? 0.4 : 0.2), lineWidth: 1))
                    .shadow(color: .black.opacity(sel ? 0.18 : 0.08), radius: 3, y: 2)
                )
        }
    }

    // MARK: 备注弹窗 / 日期弹窗

    var noteSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("备注").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            TextField("写点什么…", text: $noteInput)
                .font(.system(size: 15))
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                .padding(.top, 14)
            HStack(spacing: 10) {
                Button { showNote = false } label: { SoftPill(p: p, title: "取消", color: p.ink) }
                Button {
                    noteText = noteInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    showNote = false
                } label: { GradientPill(store: store, title: "确定") }
            }
            .padding(.top, 16)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
    }

    var datePickerSheet: some View {
        VStack(spacing: 0) {
            DatePicker("日期", selection: $date)
                .datePickerStyle(.wheel)
                .labelsHidden()
            Button {
                Haptic.light(); showDatePicker = false
            } label: {
                Text("确定")
                    .font(.system(size: 15, weight: .bold)).foregroundColor(store.curColor)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 30).padding(.bottom, 30)
    }

    // MARK: 逻辑（对照 PageAdd）

    private func setup() {
        if let r = store.editing {
            // 编辑模式：预填已有数据
            editingId = r.id
            type = r.type
            selCat = r.catId
            noteText = r.note
            var a = String(r.amount)
            if a.hasSuffix(".0") { a = String(a.dropLast(2)) }
            amount = a
            let ps = r.date.split(separator: "-").map { Int($0) ?? 1 }
            var comps = DateComponents()
            comps.year = ps.count > 0 ? ps[0] : 2026
            comps.month = ps.count > 1 ? ps[1] : 1
            comps.day = ps.count > 2 ? ps[2] : 1
            date = Calendar.current.date(from: comps) ?? Date()
            origType = type; origCat = selCat; origNote = noteText; origAmt = amount
            origDate = DUtil.df.string(from: date)
        } else {
            editingId = nil
            type = "expense"; selCat = nil; amount = ""; date = Date()
            trFrom = nil; trTo = nil
            noteText = ""
        }
        fillCats()
    }

    private func fillCats() {
        // 记账页只显示「常用」分类，其余在设置页分类池中备选（对齐 Android PageAdd.fillCats）
        cats = Db.shared.cats(type).filter { $0.common == 1 }
    }

    private func switchType(_ t: String) {
        if type == t { return }
        type = t
        selCat = nil
        fillCats()
    }

    private func tapKey(_ k: String) {
        if k == "del" {
            if !amount.isEmpty { amount.removeLast() }
        } else if k == "." {
            if !amount.contains(".") {
                amount += amount.isEmpty ? "0." : "."
            }
        } else {
            if let dot = amount.firstIndex(of: "."),
               amount[amount.index(after: dot)...].count >= 2 {
                store.showToast("最多两位小数"); return
            }
            if amount == "0" { amount = "" }
            amount += k
        }
    }

    private var hasUnsaved: Bool {
        if editingId != nil {
            return type != origType || selCat != origCat || amount != origAmt
                || noteText != origNote || DUtil.df.string(from: date) != origDate
        }
        if type == "transfer" {
            return !amount.isEmpty || trFrom != nil || trTo != nil || !noteText.isEmpty
        }
        return !amount.isEmpty || !noteText.isEmpty || selCat != nil
    }

    private func requestClose() {
        if hasUnsaved { showDiscardConfirm = true } else { env.wrappedValue.dismiss() }
    }

    private func discard() {
        editingId = nil
        type = "expense"; selCat = nil; amount = ""; noteText = ""
    }

    private func save() {
        let amt = Double(amount) ?? 0
        if amt <= 0 { store.showToast("请输入金额"); return }
        let db = Db.shared
        let dateS = DUtil.df.string(from: date)
        if type == "transfer" {
            guard let f = trFrom, let t = trTo else {
                store.showToast("请选择转出和转入账户"); return
            }
            if f.id == t.id {
                store.showToast("转出和转入不能是同一账户"); return
            }
            if editingId != nil { db.delRec(editingId!); editingId = nil }
            db.addTransfer(f.id, t.id, amt, dateS, noteText)
            store.showToast("转账成功 ✅")
            store.refresh()
            env.wrappedValue.dismiss()
            return
        }
        guard let cat = selCat else { store.showToast("请选一个分类"); return }
        if let eid = editingId {
            var r = db.records(store.bookId).first { $0.id == eid } ?? Rec(id: eid, bookId: store.bookId, type: type, catId: cat, amount: amt, date: dateS, note: noteText, accFrom: 0, accTo: 0)
            r.type = type; r.catId = cat; r.amount = amt; r.date = dateS; r.note = noteText
            db.updRec(r)
            store.showToast("已更新 ✅")
            editingId = nil
            store.refresh()
            env.wrappedValue.dismiss()
            return
        }
        let r = Rec(id: 0, bookId: store.bookId, type: type, catId: cat, amount: amt, date: dateS, note: noteText, accFrom: 0, accTo: 0)
        _ = db.addRec(r)
        store.showToast("记账成功 ✅")
        store.refresh()
        store.page = 0
        env.wrappedValue.dismiss()
    }

    private func deleteEditing() {
        guard let eid = editingId else { return }
        Db.shared.delRec(eid)
        editingId = nil
        store.showToast("已删除")
        store.refresh()
        env.wrappedValue.dismiss()
    }
}
