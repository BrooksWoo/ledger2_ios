import SwiftUI

// MARK: - 账本左侧抽屉（对照 BookDrawer.java / drawer_book.xml）
// 账本切换 + 新建账本；长按管理（重命名/删除）

struct BookDrawerView: View {
    @Environment(\.colorScheme) var cs
    var store: Store

    @State var books: [Book] = []
    @State var showNew = false
    @State var newName = ""
    @State var newTheme = 0
    @State var manage: Book? = nil
    @State var renameBook: Book? = nil
    @State var renameText = ""
    @State var delBook: Book? = nil

    var p: Palette { Palette(cs == .dark) }

    var body: some View {
        ZStack(alignment: .leading) {
            // 遮罩
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { close() }
            // 左滑面板
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("切换账本")
                                .font(.system(size: 17, weight: .bold)).foregroundColor(p.ink)
                            Text("共 \(books.count) 本 · 点按切换，长按管理")
                                .font(.system(size: 11)).foregroundColor(p.sub)
                        }
                        Spacer()
                        Button {
                            Haptic.light(); close()
                        } label: {
                            Text("✕").font(.system(size: 15)).foregroundColor(p.sub)
                                .padding(10)
                                .background(Circle().fill(p.soft))
                        }
                    }
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(books, id: \.id) { b in
                                bookCard(b)
                            }
                        }
                        .padding(.vertical, 10)
                    }
                    Button {
                        Haptic.light()
                        newName = ""
                        newTheme = store.curTheme
                        showNew = true
                    } label: {
                        Text("＋ 新建账本")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(store.curColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 22).fill(p.soft))
                    }
                    .padding(.vertical, 12)
                }
                .padding(16)
                .frame(maxWidth: 320)
                .frame(maxHeight: .infinity)
                .background(p.card)
                .transition(.move(edge: .leading))
            }
        }
        .onAppear { reload() }
        // 自动登录/同步到账后刷新账本列表（对齐登录即有数据的预期）
        .onChange(of: store.rev) { _ in reload() }
        // 新建账本
        .sheet(isPresented: $showNew) { newBookSheet }
        // 账本管理
        .sheet(item: $manage) { b in manageSheet(b) }
        // 重命名
        .sheet(isPresented: Binding(get: { renameBook != nil }, set: { if !$0 { renameBook = nil } })) {
            if let b = renameBook { renameSheet(b) }
        }
        // 删除确认
        .alert(isPresented: Binding(get: { delBook != nil }, set: { if !$0 { delBook = nil } })) {
            if let b = delBook {
                return Alert(title: Text("删除「\(b.name)」？"),
                             message: Text("该账本下的 \(Db.shared.records(b.id).count) 笔记录将一并删除，无法恢复。"),
                             primaryButton: .destructive(Text("确认删除")) {
                                 Db.shared.delBook(b.id)
                                 if b.id == store.bookId {
                                     let rest = books.filter { $0.id != b.id }
                                     if let first = rest.first { store.setBookId(first.id) }
                                 }
                                 store.refresh()
                                 reload()
                                 store.showToast("已删除「\(b.name)」")
                             },
                             secondaryButton: .cancel(Text("取消")))
            }
            return Alert(title: Text(""))
        }
    }

    private func close() {
        withAnimation(.easeInOut(duration: 0.2)) { store.showDrawer = false }
    }
    private func reload() {
        books = Db.shared.books()
    }

    // MARK: 账本卡片

    func bookCard(_ b: Book) -> some View {
        let cur = b.id == store.bookId
        let c = Themes.color(b.theme), c2 = Themes.color2(b.theme)
        let n = Db.shared.records(b.id).count
        return Button {
            Haptic.light()
            if b.id != store.bookId {
                store.setBookId(b.id)
                store.showToast("已切换到「\(b.name)」")
            }
            close()
        } label: {
            HStack(spacing: 10) {
                Text(b.name.isEmpty ? "📖" : String(b.name.prefix(1)))
                    .font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(LinearGradient(colors: [c, c2],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.name).font(.system(size: 15, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                    Text("\(n) 笔记录").font(.system(size: 11)).foregroundColor(p.sub)
                }
                Spacer(minLength: 0)
                Text(cur ? "✓" : "›")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(cur ? c : p.sub2)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 18)
                .fill(cur ? p.card : (p.dark ? Color(hex: 0xFF262B35) : p.soft))
                .overlay(RoundedRectangle(cornerRadius: 18)
                    .stroke(cur ? c : Color.clear, lineWidth: 2)))
        }
        .contextMenu {
            Button {
                manage = b
            } label: { Label("管理账本", systemImage: "slider.horizontal.3") }
            Button {
                renameBook = b
                renameText = b.name
            } label: { Label("重命名账本", systemImage: "pencil") }
            if books.count > 1 {
                Button {
                    delBook = b
                } label: {
                    Label("删除账本", systemImage: "trash").foregroundColor(.red)
                }
            }
        }
    }

    // MARK: 新建账本弹窗（毛玻璃卡片 + 名称 + 主题色选择）

    var newBookSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("新建账本")
                .font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            TextField("先给账本起个名字吧", text: $newName)
                .font(.system(size: 15))
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                .padding(.top, 14)
            Text("选择主题色")
                .font(.system(size: 12)).foregroundColor(p.sub)
                .padding(.top, 14)
            HStack(spacing: 13) {
                ForEach(0..<Themes.c.count, id: \.self) { i in
                    Button {
                        Haptic.light(); newTheme = i
                    } label: {
                        Circle()
                            .fill(Themes.color(i))
                            .frame(width: 32, height: 32)
                            .overlay(Text(newTheme == i ? "✓" : "")
                                .font(.system(size: 13)).foregroundColor(.white))
                            .overlay(Circle().stroke(newTheme == i ? p.ink : Color.clear, lineWidth: 2))
                    }
                }
                Spacer()
            }
            .padding(.top, 8)
            HStack(spacing: 10) {
                Button { showNew = false } label: { SoftPill(p: p, title: "取消", color: p.ink) }
                Button {
                    Haptic.light()
                    let n = newName.trimmingCharacters(in: .whitespaces)
                    if n.isEmpty { store.showToast("先给账本起个名字吧"); return }
                    let id = Db.shared.addBook(n, newTheme)
                    store.setBookId(id)
                    store.refresh()
                    reload()
                    showNew = false
                    store.showToast("已创建并切换到「\(n)」")
                } label: { GradientPill(store: store, title: "创建") }
            }
            .padding(.top, 18)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
    }

    // MARK: 账本管理弹窗（圆标头部 + 重命名/删除并排）

    func manageSheet(_ b: Book) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(b.name.isEmpty ? "📖" : String(b.name.prefix(1)))
                    .font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(LinearGradient(colors: [Themes.color(b.theme), Themes.color2(b.theme)],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.name).font(.system(size: 16, weight: .bold)).foregroundColor(p.ink).lineLimit(1)
                    Text("\(Db.shared.records(b.id).count) 笔记录").font(.system(size: 12)).foregroundColor(p.sub)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Button {
                    manage = nil
                    renameBook = b
                    renameText = b.name
                } label: { SoftPill(p: p, title: "重命名账本", color: p.ink) }
                Button {
                    manage = nil
                    delBook = b
                } label: { RedPill(title: "删除账本") }
            }
            .padding(.top, 22)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 26).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
    }

    func renameSheet(_ b: Book) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("重命名账本").font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            TextField("账本名称", text: $renameText)
                .font(.system(size: 15))
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.soft))
                .padding(.top, 16)
            HStack(spacing: 10) {
                Button { renameBook = nil } label: { SoftPill(p: p, title: "取消", color: p.ink) }
                Button {
                    Haptic.light()
                    let n = renameText.trimmingCharacters(in: .whitespaces)
                    if n.isEmpty { store.showToast("名字不能为空"); return }
                    Db.shared.renameBook(b.id, n)
                    if b.id == store.bookId { store.refresh() }
                    reload()
                    renameBook = nil
                    store.showToast("已重命名")
                } label: {
                    Text("保存")
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Capsule().fill(LinearGradient(colors: [store.curColor, store.curColor2],
                                                                  startPoint: .topLeading, endPoint: .bottomTrailing)))
                }
            }
            .padding(.top, 20)
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
        .padding(.horizontal, 24).padding(.top, 80)
    }
}
