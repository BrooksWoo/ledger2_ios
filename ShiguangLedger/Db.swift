import Foundation
import SQLite3

// SQLITE_TRANSIENT 是 sqlite3.h 里的 C 宏 ((sqlite3_destructor_type)-1)，
// Swift 的 SQLite3 module 不会导入宏，需手动定义，否则 sqlite3_bind_text 编译不过。
let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// MARK: - 数据模型（对照 Android Db.java v6 / 云端 shiguang_ledger）
// 全部字段数据驱动：账本 kind、分类 stat_role、账户 group_code/value_mode/ref_book_uids 等。

struct Book: Identifiable {
    var id: Int64; var uid: String = ""; var name: String
    var icon: String = "📒"; var kind: String = "custom"      // daily / property / child / custom
    var theme: Int; var budget: Double; var sort: Int = 0
    var updatedAt: Int64 = 0; var deleted: Bool = false; var dirty: Bool = false
}
struct Rec: Identifiable {
    var id: Int64; var bookId: Int64; var type: String; var catId: String; var amount: Double
    var date: String; var note: String; var accFrom: Int64; var accTo: Int64
    var uid: String = ""; var updatedAt: Int64 = 0; var deleted: Bool = false; var dirty: Bool = false; var created: Int64 = 0
}
struct Cat {
    var id: String; var type: String; var name: String; var icon: String; var color: String
    var sort: Int; var common: Int = 1
    var statRole: String = "real"   // real / asset / loan / opening / internal / unknown
}
struct Acc: Identifiable {
    var id: Int64; var uid: String = ""; var name: String; var icon: String
    var groupCode: String = "fund"       // fund / fixed / debt
    var valueMode: String = "manual"     // ledger（按账本流水推导）/ manual（手工估值）
    var refBookUids: String = ""          // 逗号分隔的账本 uid（现金=日常+太原+北京）
    var value: Double; var showInAssets: Int = 1; var inSummary: Int = 0
    var refAssetUid: String = ""; var note: String = ""; var sort: Int = 0
    // --- 兼容旧页面代码的派生属性（不写死，全部从新字段推导） ---
    var kind: String { groupCode }                       // 旧 kind=debt 判断继续可用
    var refBookId: Int64 {                                // 旧单账本引用：取第一个账本 uid 对应的本地 id
        guard let u = refBookUids.split(separator: ",").first, !u.isEmpty else { return 0 }
        return Db.shared.idOfBook(uid: String(u))
    }
}

/// 该分类是否「非真实收支」——完全由分类的 stat_role 决定（对照 Android Db.isAssetMove）
func isAssetMove(_ r: Rec) -> Bool {
    return Db.shared.statRole(r.catId) != "real"
}

/// 现金内部调拨（如售房款/购入房产等 cash_internal 分类）：不计入现金余额与真实收支，仅作资产台账展示
func isCashInternal(_ r: Rec) -> Bool {
    return Db.shared.statRole(r.catId) == "cash_internal"
}

// MARK: - SQLite 数据层（v6：与云端 shiguang_ledger 一致）

final class Db {
    static let shared = Db()
    private var db: OpaquePointer?
    private let q = DispatchQueue(label: "shiguang.db")   // 串行化，防并发写坏

    private init() {
        open()
        createTables()
        migrateBackfill()
        seedIfEmpty()
    }
    deinit { sqlite3_close(db) }

    private func dbPath() -> String {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ledger.db").path
    }

    private func open() {
        if sqlite3_open(dbPath(), &db) != SQLITE_OK { NSLog("ledger: open db failed") }
        sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
    }

    // MARK: 基础执行

    @discardableResult
    func exec(_ sql: String, _ args: [Any] = []) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            NSLog("ledger: prepare failed: \(sql) err=\(String(cString: sqlite3_errmsg(db)))")
            return false
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, args)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    func query(_ sql: String, _ args: [Any] = []) -> [[Any?]] {
        var out: [[Any?]] = []
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            NSLog("ledger: prepare failed: \(sql) err=\(String(cString: sqlite3_errmsg(db)))")
            return out
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, args)
        while sqlite3_step(stmt) == SQLITE_ROW {
            let n = sqlite3_column_count(stmt)
            var row: [Any?] = []
            for i in 0..<n {
                switch sqlite3_column_type(stmt, i) {
                case SQLITE_TEXT: row.append(String(cString: sqlite3_column_text(stmt, i)))
                case SQLITE_INTEGER: row.append(sqlite3_column_int64(stmt, i))
                case SQLITE_FLOAT: row.append(sqlite3_column_double(stmt, i))
                default: row.append(nil)
                }
            }
            out.append(row)
        }
        return out
    }

    private func bind(_ stmt: OpaquePointer?, _ args: [Any]) {
        for (i, a) in args.enumerated() {
            let idx = Int32(i + 1)
            if a is NSNull { sqlite3_bind_null(stmt, idx) }
            else if let s = a as? String { sqlite3_bind_text(stmt, idx, s, -1, SQLITE_TRANSIENT) }
            else if let d = a as? Double { sqlite3_bind_double(stmt, idx, d) }
            else if let n = a as? NSNumber { sqlite3_bind_double(stmt, idx, n.doubleValue) }
            else if let n = a as? Int { sqlite3_bind_int64(stmt, idx, Int64(n)) }
            else if let n = a as? Int64 { sqlite3_bind_int64(stmt, idx, n) }
            else if let n = a as? Int32 { sqlite3_bind_int64(stmt, idx, Int64(n)) }
            else if let n = a as? Bool { sqlite3_bind_int64(stmt, idx, n ? 1 : 0) }
            else { sqlite3_bind_text(stmt, idx, "\(a)", -1, SQLITE_TRANSIENT) }
        }
    }

    func lastId() -> Int64 { sqlite3_last_insert_rowid(db) }
    static func newUid() -> String { UUID().uuidString.lowercased() }
    static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    static func s(_ row: [Any?], _ i: Int) -> String { (row[i] as? String) ?? "" }
    static func l(_ row: [Any?], _ i: Int) -> Int64 {
        if let v = row[i] as? Int64 { return v }
        if let v = row[i] as? Double { return Int64(v) }
        return 0
    }
    static func d(_ row: [Any?], _ i: Int) -> Double {
        if let v = row[i] as? Double { return v }
        if let v = row[i] as? Int64 { return Double(v) }
        return 0
    }
    private func s(_ row: [Any?], _ i: Int) -> String { Db.s(row, i) }
    private func l(_ row: [Any?], _ i: Int) -> Int64 { Db.l(row, i) }
    private func d(_ row: [Any?], _ i: Int) -> Double { Db.d(row, i) }

    private func hasColumn(_ table: String, _ col: String) -> Bool {
        query("PRAGMA table_info(\(table))").contains { ($0[1] as? String) == col }
    }

    // MARK: 建表（v6：与 Android onCreate / 云端 shiguang_ledger 完全一致）

    private func createTables() {
        exec("""
        CREATE TABLE IF NOT EXISTS BillsBook(id INTEGER PRIMARY KEY AUTOINCREMENT, uid TEXT DEFAULT '', name TEXT, icon TEXT DEFAULT '📒',
        kind TEXT DEFAULT 'custom', theme INTEGER DEFAULT 0, budget REAL DEFAULT 0, sort INTEGER DEFAULT 0, updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS BillsBookItem(id INTEGER PRIMARY KEY AUTOINCREMENT, bookId INTEGER, type TEXT, catId TEXT, amount REAL, date TEXT, note TEXT, created INTEGER, accFrom INTEGER DEFAULT 0, accTo INTEGER DEFAULT 0,
        uid TEXT DEFAULT '', updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS Category(id TEXT PRIMARY KEY, type TEXT, name TEXT, icon TEXT, color TEXT, sort INTEGER DEFAULT 0, common INTEGER DEFAULT 1, stat_role TEXT DEFAULT 'real',
        uid TEXT DEFAULT '', updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS Accounts(id INTEGER PRIMARY KEY AUTOINCREMENT, uid TEXT DEFAULT '', name TEXT, icon TEXT,
        group_code TEXT DEFAULT 'fund', value_mode TEXT DEFAULT 'manual', ref_book_uids TEXT DEFAULT '', value REAL DEFAULT 0,
        show_in_assets INTEGER DEFAULT 1, in_summary INTEGER DEFAULT 0, ref_asset_uid TEXT DEFAULT '', note TEXT DEFAULT '', sort INTEGER DEFAULT 0,
        updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        exec("CREATE TABLE IF NOT EXISTS book_category_budget(bookId INTEGER, catId TEXT, amount REAL, PRIMARY KEY(bookId,catId))")
        exec("CREATE TABLE IF NOT EXISTS BillsUserInfo(id INTEGER PRIMARY KEY CHECK(id=1), name TEXT)")
        exec("CREATE TABLE IF NOT EXISTS Flash(msg TEXT, time INTEGER)")
        exec("CREATE INDEX IF NOT EXISTS idx_bb_uid ON BillsBook(uid)")
        exec("CREATE INDEX IF NOT EXISTS idx_bi_uid ON BillsBookItem(uid)")
        exec("CREATE INDEX IF NOT EXISTS idx_acc_uid ON Accounts(uid)")
    }

    /// v5→v6 迁移：旧库整体换成新模型；本地只是缓存，登录后由云同步灌入真实数据（对照 Android onUpgrade a<6）
    private func migrateBackfill() {
        let accOld = hasColumn("Accounts", "group_code") == false && hasColumn("Accounts", "kind")
        let catOld = hasColumn("Category", "stat_role") == false
        if accOld || catOld {
            for t in ["BillsBook", "BillsBookItem", "Category", "Accounts", "book_category_budget", "BillsUserInfo", "Flash"] {
                exec("DROP TABLE IF EXISTS \(t)")
            }
            createTables()
            invalidateRoles()
        }
        if query("SELECT id FROM BillsUserInfo WHERE id=1").isEmpty {
            exec("INSERT INTO BillsUserInfo(id,name) VALUES(1,'拾光用户')")
        }
    }

    /// 全新安装/迁移后的默认脚手架（uid 与服务端注册默认值一致，dirty=0，首次同步由服务端数据覆盖）
    private func seedIfEmpty() {
        if query("SELECT id FROM BillsBook LIMIT 1").isEmpty {
            exec("INSERT INTO BillsBook(uid,name,icon,kind,theme,sort,dirty) VALUES('bk_default','日常账本','📒','daily',0,0,0)")
        }
        if query("SELECT id FROM Accounts LIMIT 1").isEmpty {
            exec("INSERT INTO Accounts(uid,name,icon,group_code,value_mode,ref_book_uids,value,show_in_assets,in_summary,sort,dirty) VALUES('acc_default','现金','💵','fund','ledger','bk_default',0,1,1,0,0)")
        }
        if query("SELECT id FROM Category LIMIT 1").isEmpty {
            seedCats("expense", ["三餐外卖|🍜|#ff8a5b","零食水果|🍎|#f7b731","交通|🚌|#5b8cff","购物|🛍️|#ff6b9d","居住|🏠|#8a6bff",
                                 "娱乐|🎮|#f7b731","医疗|💊|#26c6da","教育|📚|#3aa76d","人情|🎁|#e17055","通讯|📱|#54a0ff","其他|📦|#a4b0be"])
            seedCats("income", ["工资|💰|#12b886","奖金|🏆|#f7b731","理财|📈|#5b8cff","兼职|💼|#8a6bff",
                                "红包|🧧|#ff6b6b","报销|🧾|#26c6da","其他|📦|#a4b0be"])
        }
        loadRoles()
    }
    private func seedCats(_ type: String, _ arr: [String]) {
        for (i, item) in arr.enumerated() {
            let p = item.components(separatedBy: "|")
            let id = "\(type.prefix(1))d\(i + 1)"
            exec("INSERT OR IGNORE INTO Category(id,type,name,icon,color,sort,common,stat_role,uid,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,?,0,0,0)",
                 [id, type, p[0], p.count > 1 ? p[1] : "", p.count > 2 ? p[2] : "#cccccc", i, 1, "real", id])
        }
    }

    // MARK: 统计角色缓存（isAssetMove / statRole 用）

    private var roles: [String: String]? = nil
    private func loadRoles() {
        var m: [String: String] = [:]
        for r in query("SELECT id,stat_role FROM Category") { m[s(r, 0)] = s(r, 1).isEmpty ? "real" : s(r, 1) }
        roles = m
    }
    func invalidateRoles() { roles = nil }
    func repairData() { if roles == nil { loadRoles() } }
    func statRole(_ catId: String) -> String {
        if roles == nil { loadRoles() }
        return roles?[catId] ?? "real"
    }

    // MARK: 更新并打脏标

    private func touch(_ table: String, _ id: Int64, _ sets: [String: Any]) {
        var s2 = sets
        s2["updated_at"] = Db.now()
        s2["dirty"] = 1
        let keys = s2.keys.map { "\($0)=?" }.joined(separator: ",")
        var args: [Any] = s2.values.map { $0 }
        args.append(id)
        exec("UPDATE \(table) SET \(keys) WHERE id=?", args)
    }
    private func touchCat(_ id: String, _ sets: [String: Any]) {
        var s2 = sets
        s2["updated_at"] = Db.now()
        s2["dirty"] = 1
        let keys = s2.keys.map { "\($0)=?" }.joined(separator: ",")
        var args: [Any] = s2.values.map { $0 }
        args.append(id)
        exec("UPDATE Category SET \(keys) WHERE id=?", args)
    }

    // MARK: 账本

    func books() -> [Book] {
        query("SELECT id,uid,name,icon,kind,theme,budget,sort FROM BillsBook WHERE deleted=0 ORDER BY sort,id").map {
            Book(id: l($0, 0), uid: s($0, 1), name: s($0, 2), icon: s($0, 3), kind: s($0, 4),
                 theme: Int(l($0, 5)), budget: d($0, 6), sort: Int(l($0, 7)))
        }
    }
    func book(_ id: Int64) -> Book? { books().first { $0.id == id } }
    func idOfBook(uid: String) -> Int64 { books().first { $0.uid == uid }?.id ?? 0 }
    /// 主账本：kind=daily，其次第一本
    func mainBook() -> Book? { books().first { $0.kind == "daily" } ?? books().first }
    @discardableResult
    func addBook(_ name: String, _ theme: Int) -> Int64 {
        exec("INSERT INTO BillsBook(name,theme,uid,updated_at,dirty) VALUES(?,?,?,?,1)", [name, theme, Db.newUid(), Db.now()])
        return lastId()
    }
    func delBook(_ id: Int64) {
        let t = Db.now()
        exec("UPDATE BillsBook SET deleted=1,dirty=1,updated_at=? WHERE id=?", [t, id])
        exec("UPDATE BillsBookItem SET deleted=1,dirty=1,updated_at=? WHERE bookId=?", [t, id])
        exec("DELETE FROM book_category_budget WHERE bookId=?", [id])
    }
    func setBookTheme(_ id: Int64, _ theme: Int) { touch("BillsBook", id, ["theme": theme]) }
    func setBudget(_ id: Int64, _ amt: Double) { touch("BillsBook", id, ["budget": amt]) }
    func renameBook(_ id: Int64, _ n: String) { touch("BillsBook", id, ["name": n]) }
    func renameCat(_ id: String, _ n: String) { touchCat(id, ["name": n]) }

    // MARK: 账户（全部数据驱动，不按名字猜）

    func accounts() -> [Acc] {
        query("SELECT id,uid,name,icon,group_code,value_mode,ref_book_uids,value,show_in_assets,in_summary,ref_asset_uid,note,sort FROM Accounts WHERE deleted=0 ORDER BY sort,id").map {
            Acc(id: l($0, 0), uid: s($0, 1), name: s($0, 2), icon: s($0, 3),
                groupCode: s($0, 4).isEmpty ? "fund" : s($0, 4),
                valueMode: s($0, 5).isEmpty ? "manual" : s($0, 5),
                refBookUids: s($0, 6), value: d($0, 7),
                showInAssets: Int(l($0, 8)), inSummary: Int(l($0, 9)),
                refAssetUid: s($0, 10), note: s($0, 11), sort: Int(l($0, 12)))
        }
    }
    func acc(_ id: Int64) -> Acc? { accounts().first { $0.id == id } }
    func accByUid(_ uid: String) -> Acc? { accounts().first { $0.uid == uid } }
    /// 展示用资金账户：group=fund 且 show_in_assets=1
    func visibleAccounts() -> [Acc] { accounts().filter { $0.showInAssets == 1 && $0.groupCode == "fund" } }
    func accountsByGroup(_ group: String) -> [Acc] { accounts().filter { $0.groupCode == group } }
    func setAccountValue(_ id: Int64, _ v: Double) { touch("Accounts", id, ["value": v]) }
    func renameAccount(_ id: Int64, _ name: String) { touch("Accounts", id, ["name": name]) }
    func setAccountIcon(_ id: Int64, _ icon: String) { touch("Accounts", id, ["icon": icon]) }
    func delAccount(_ id: Int64) { touch("Accounts", id, ["deleted": 1]) }
    /// 账户是否被流水或转账引用
    func accountRefCount(_ id: Int64) -> Int {
        Int(query("SELECT COUNT(*) FROM BillsBookItem WHERE deleted=0 AND (accFrom=? OR accTo=?)", [id, id]).first?.first as? Int64 ?? 0)
    }
    /// 新增账户：按 group_code 落到资金/固有资产/负债组，dirty=1 随同步上云
    @discardableResult
    func addAccount(_ name: String, _ icon: String, _ group: String, _ mode: String, _ refBookUids: String,
                    _ value: Double, _ showInAssets: Int, _ inSummary: Int, _ note: String) -> Int64 {
        let maxSort = Int(query("SELECT COALESCE(MAX(sort),0) FROM Accounts WHERE group_code=? AND deleted=0", [group]).first?.first as? Int64 ?? 0)
        let uid = "acc_" + String(Db.newUid().prefix(12))
        exec("INSERT INTO Accounts(uid,name,icon,group_code,value_mode,ref_book_uids,value,show_in_assets,in_summary,ref_asset_uid,note,sort,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,0,1)",
             [uid, name.isEmpty ? "新账户" : name, icon.isEmpty ? "💵" : icon, group, mode, refBookUids, value, showInAssets, inSummary, "", note, maxSort + 1, Db.now()])
        return lastId()
    }
    func setAccountBooks(_ accId: Int64, _ uids: [String]) {
        let v = uids.filter { !$0.isEmpty }.joined(separator: ",")
        touch("Accounts", accId, ["ref_book_uids": v])
    }
    func setAccountBook(_ accId: Int64, _ bookId: Int64) {   // 兼容旧调用：单选账本
        let uid = bookId > 0 ? (book(bookId)?.uid ?? "") : ""
        setAccountBooks(accId, uid.isEmpty ? [] : [uid])
    }
    /// 该账户汇总了哪些账本
    func refBooks(_ a: Acc) -> [Book] {
        guard !a.refBookUids.isEmpty else { return [] }
        let refs = "," + a.refBookUids + ","
        return books().filter { !$0.uid.isEmpty && refs.contains(",\($0.uid),") }
    }
    /// 主账本的汇总账户：fund + in_summary=1 + 汇总了该账本
    func summaryAccount(_ bk: Book?) -> Acc? {
        guard let bk = bk, !bk.uid.isEmpty else { return nil }
        let key = ",\(bk.uid),"
        return accounts().first { $0.groupCode == "fund" && $0.inSummary == 1 && ("," + $0.refBookUids + ",").contains(key) }
    }

    /// 账本净流水（收入-支出，不含转账；剔除 cash_internal 内部调拨）
    func bookNet(_ bookId: Int64) -> Double {
        var sum = 0.0
        for r in query("SELECT type,amount,catId FROM BillsBookItem WHERE bookId=? AND type!='transfer' AND deleted=0", [bookId]) {
            if statRole(s(r, 2)) == "cash_internal" { continue }
            sum += (s(r, 0) == "income") ? d(r, 1) : -d(r, 1)
        }
        return sum
    }
    /// 账本内「内部往来性质」的收入合计（stat_role=cash_internal，如售房款；不含借款等 loan）——固定资产「已变现所得」口径
    func bookProceeds(_ bookId: Int64) -> Double {
        var sum = 0.0
        for r in query("SELECT amount,catId FROM BillsBookItem WHERE bookId=? AND type='income' AND deleted=0", [bookId]) {
            if statRole(s(r, 1)) == "cash_internal" { sum += d(r, 0) }
        }
        return sum
    }
    /// 账户余额：ledger 模式 = 所汇总账本净流水之和（固定资产 = 关联账本的售房款等 cash_internal 收入合计，即卖出所得）；
    /// manual 模式 = 手工估值；再加转账净流入
    func accBalance(_ a: Acc) -> Double {
        var base = 0.0
        if a.valueMode == "manual" {
            base = a.value
        } else {
            let fixed = a.groupCode == "fixed"
            for b in refBooks(a) { base += fixed ? bookProceeds(b.id) : bookNet(b.id) }
        }
        return base + transferNet(a.id)
    }
    /// 转账净流入（转入-转出）
    func transferNet(_ accId: Int64) -> Double {
        var sum = 0.0
        for r in query("SELECT accFrom,accTo,amount FROM BillsBookItem WHERE type='transfer' AND deleted=0") {
            if l(r, 1) == accId { sum += d(r, 2) }
            if l(r, 0) == accId { sum -= d(r, 2) }
        }
        return sum
    }
    /// 某账户的借还流水（通过 accFrom/accTo 关联到债主账户），从近到远
    func debtFlows(_ accId: Int64) -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE deleted=0 AND type!='transfer' AND (accFrom=? OR accTo=?) ORDER BY date DESC,id DESC", [accId, accId]).map(rec)
    }

    // MARK: 转账与流水

    @discardableResult
    func addTransfer(_ from: Int64, _ to: Int64, _ amt: Double, _ date: String, _ note: String) -> Int64 {
        exec("INSERT INTO BillsBookItem(bookId,type,catId,amount,date,note,created,accFrom,accTo,uid,updated_at,deleted,dirty) VALUES(0,'transfer','',?,?,?,?,?,?,?,?,0,1)",
             [amt, date, note, Db.now(), from, to, Db.newUid(), Db.now()])
        return lastId()
    }
    private func rec(_ r: [Any?]) -> Rec {
        Rec(id: l(r, 0), bookId: l(r, 1), type: s(r, 2), catId: s(r, 3), amount: d(r, 4), date: s(r, 5),
            note: s(r, 6), accFrom: l(r, 7), accTo: l(r, 8))
    }
    func transfers(_ limit: Int) -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE type='transfer' AND deleted=0 ORDER BY date DESC,id DESC LIMIT \(limit)").map(rec)
    }
    func transfersOf(_ accId: Int64, _ limit: Int) -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE type='transfer' AND deleted=0 AND (accFrom=? OR accTo=?) ORDER BY date DESC,id DESC LIMIT \(limit)", [accId, accId]).map(rec)
    }
    func transferCount() -> Int {
        Int(query("SELECT COUNT(*) FROM BillsBookItem WHERE type='transfer' AND deleted=0").first?.first as? Int64 ?? 0)
    }

    // MARK: 账目

    func records(_ bookId: Int64) -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE bookId=? AND deleted=0 ORDER BY date DESC,id DESC", [bookId]).map(rec)
    }
    func allRecords() -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE deleted=0 ORDER BY date DESC,id DESC").map(rec)
    }
    /// 全部流水按时间从早到晚（账面资金汇总用）
    func allRecordsAsc() -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE deleted=0 ORDER BY date ASC,id ASC").map(rec)
    }
    @discardableResult
    func addRec(_ r: Rec) -> Int64 {
        exec("INSERT INTO BillsBookItem(bookId,type,catId,amount,date,note,created,accFrom,accTo,uid,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,?,?,?,0,1)",
             [r.bookId, r.type, r.catId, r.amount, r.date, r.note, Db.now(), r.accFrom, r.accTo, Db.newUid(), Db.now()])
        return lastId()
    }
    func updRec(_ r: Rec) {
        touch("BillsBookItem", r.id, ["type": r.type, "catId": r.catId, "amount": r.amount, "date": r.date, "note": r.note])
    }
    func delRec(_ id: Int64) { touch("BillsBookItem", id, ["deleted": 1]) }
    func clearAll() {
        exec("DELETE FROM BillsBookItem")
        exec("DELETE FROM book_category_budget")
        exec("DELETE FROM Category")
        exec("DELETE FROM BillsBook")
        exec("DELETE FROM Accounts")
        seedIfEmpty()
    }

    // MARK: 分类

    func cats(_ type: String) -> [Cat] {
        query("SELECT id,name,icon,color,sort,common,stat_role FROM Category WHERE type=? AND deleted=0 ORDER BY sort,id", [type]).map {
            Cat(id: s($0, 0), type: type, name: s($0, 1), icon: s($0, 2), color: s($0, 3),
                sort: Int(l($0, 4)), common: Int(l($0, 5)), statRole: s($0, 6).isEmpty ? "real" : s($0, 6))
        }
    }
    func cat(_ type: String, _ id: String) -> Cat {
        if let c = cats(type).first(where: { $0.id == id }) { return c }
        return Cat(id: id, type: type, name: "未分类", icon: "❓", color: "#cccccc", sort: 0, common: 1, statRole: "real")
    }
    func setCatCommon(_ id: String, _ on: Bool) { touchCat(id, ["common": on ? 1 : 0]) }
    func setCatSort(_ id: String, _ sort: Int) { touchCat(id, ["sort": sort]) }
    func saveCatOrder(_ type: String, _ ids: [String]) {
        for (i, id) in ids.enumerated() { touchCat(id, ["sort": i]) }
    }
    func addCat(_ type: String, _ name: String) -> String {
        let icons = ["🍽️","☕","🚕","🛒","🎬","💊","📖","🎁","✈️","🐾","🎧","🏋️"]
        let id = "c\(Int(Date().timeIntervalSince1970 * 1000))"
        let icon = icons.randomElement()!
        let color = String(format: "#%06X", Int.random(in: 0...0xFFFFFF))
        exec("INSERT OR REPLACE INTO Category(id,type,name,icon,color,sort,common,stat_role,uid,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,?,?,0,1)",
             [id, type, name, icon, color, maxSort(type) + 1, 1, "real", id, Db.now()])
        return id
    }
    private func maxSort(_ type: String) -> Int {
        Int(l(query("SELECT COALESCE(MAX(sort),-1) FROM Category WHERE type=? AND deleted=0", [type]).first ?? [0], 0))
    }
    func delCat(_ id: String) { touchCat(id, ["deleted": 1]) }
    func catCount(_ type: String) -> Int {
        Int(query("SELECT COUNT(*) FROM Category WHERE type=? AND deleted=0", [type]).first?.first as? Int64 ?? 0)
    }

    // MARK: 用户

    func userName() -> String {
        let r = query("SELECT name FROM BillsUserInfo WHERE id=1")
        return r.first.flatMap { $0[0] as? String } ?? "拾光用户"
    }
    func setUserName(_ n: String) { exec("UPDATE BillsUserInfo SET name=? WHERE id=1", [n]) }
}

// 给 SyncManager 的行提取器开放静态入口（历史兼容，实际已在 Db 内定义）
