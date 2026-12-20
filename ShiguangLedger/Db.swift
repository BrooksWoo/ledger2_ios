import Foundation
import SQLite3

// SQLITE_TRANSIENT 是 sqlite3.h 里的 C 宏 ((sqlite3_destructor_type)-1)，
// Swift 的 SQLite3 module 不会导入宏，需手动定义，否则 sqlite3_bind_text 编译不过。
let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// MARK: - 数据模型（对照 Android Db.java 内部类）

struct Book: Identifiable { var id: Int64; var name: String; var theme: Int; var budget: Double; var uid: String; var updatedAt: Int64; var deleted: Bool; var dirty: Bool }
struct Rec: Identifiable { var id: Int64; var bookId: Int64; var type: String; var catId: String; var amount: Double; var date: String; var note: String; var accFrom: Int64; var accTo: Int64
            var uid: String = ""; var updatedAt: Int64 = 0; var deleted: Bool = false; var dirty: Bool = false; var created: Int64 = 0 }
struct Cat { var id: String; var type: String; var name: String; var icon: String; var color: String; var sort: Int; var common: Int = 1 }
struct Acc: Identifiable { var id: Int64; var name: String; var icon: String; var kind: String; var refBookId: Int64; var value: Double; var sort: Int }

/// 资产腾挪：理财投入(sn05 支出)/理财赎回本金(in04 收入)/孩子存款(sn07 支出)。
/// 钱只是换个地方放，不算真实收支；利息收益(in03)仍算真实收入。
/// 仅用于收支统计展示过滤，不改任何账目数据（对照 Android Db.isAssetMove）。
func isAssetMove(_ r: Rec) -> Bool {
    return r.catId == "sn05" || r.catId == "in04" || r.catId == "sn07"
}

// MARK: - SQLite 数据层（表结构对照 Android v4：uid / updated_at / deleted / dirty 同步列）

final class Db {
    static let shared = Db()
    private var db: OpaquePointer?
    private let q = DispatchQueue(label: "shiguang.db")   // 串行化，防并发写坏

    private init() {
        open()
        createTables()
        migrateBackfill()
        seedCatsIfEmpty()
        seedAccountsIfEmpty()
    }
    deinit { sqlite3_close(db) }

    private func dbPath() -> String {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ledger.db").path
    }

    private func open() {
        if sqlite3_open(dbPath(), &db) != SQLITE_OK {
            NSLog("ledger: open db failed")
        }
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

    /// 查询：每行为 [Any?]（String / Int64 / Double）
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

    private func s(_ row: [Any?], _ i: Int) -> String { (row[i] as? String) ?? "" }
    private func l(_ row: [Any?], _ i: Int) -> Int64 {
        if let v = row[i] as? Int64 { return v }
        if let v = row[i] as? Double { return Int64(v) }
        return 0
    }
    private func d(_ row: [Any?], _ i: Int) -> Double {
        if let v = row[i] as? Double { return v }
        if let v = row[i] as? Int64 { return Double(v) }
        return 0
    }

    // MARK: 建表（与 Android onCreate 完全一致）

    private func createTables() {
        exec("""
        CREATE TABLE IF NOT EXISTS BillsBook(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, theme INTEGER DEFAULT 0, budget REAL DEFAULT 0,
        uid TEXT DEFAULT '', updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS BillsBookItem(id INTEGER PRIMARY KEY AUTOINCREMENT, bookId INTEGER, type TEXT, catId TEXT, amount REAL, date TEXT, note TEXT, created INTEGER, accFrom INTEGER DEFAULT 0, accTo INTEGER DEFAULT 0,
        uid TEXT DEFAULT '', updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        exec("""
        CREATE TABLE IF NOT EXISTS Category(id TEXT PRIMARY KEY, type TEXT, name TEXT, icon TEXT, color TEXT, sort INTEGER DEFAULT 0, common INTEGER DEFAULT 1,
        uid TEXT DEFAULT '', updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        exec("CREATE TABLE IF NOT EXISTS book_category_budget(bookId INTEGER, catId TEXT, amount REAL, PRIMARY KEY(bookId,catId))")
        exec("CREATE TABLE IF NOT EXISTS BillsUserInfo(id INTEGER PRIMARY KEY CHECK(id=1), name TEXT)")
        exec("CREATE TABLE IF NOT EXISTS Flash(msg TEXT, time INTEGER)")
        exec("""
        CREATE TABLE IF NOT EXISTS Accounts(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, icon TEXT, kind TEXT, refBookId INTEGER DEFAULT 0, value REAL DEFAULT 0, sort INTEGER DEFAULT 0,
        uid TEXT DEFAULT '', updated_at INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0, dirty INTEGER DEFAULT 0)
        """)
        if query("SELECT id FROM BillsBook LIMIT 1").isEmpty {
            exec("INSERT INTO BillsBook(name,theme) VALUES('日常账本',0)")
        }
        if query("SELECT id FROM BillsUserInfo WHERE id=1").isEmpty {
            exec("INSERT INTO BillsUserInfo(id,name) VALUES(1,'拾光用户')")
        }
        exec("CREATE INDEX IF NOT EXISTS idx_bb_uid ON BillsBook(uid)")
        exec("CREATE INDEX IF NOT EXISTS idx_bi_uid ON BillsBookItem(uid)")
        exec("CREATE INDEX IF NOT EXISTS idx_acc_uid ON Accounts(uid)")
    }

    private func hasColumn(_ table: String, _ col: String) -> Bool {
        query("PRAGMA table_info(\(table))").contains { ($0[1] as? String) == col }
    }

    /// 同步列回填（存量数据 uid 用可读前缀+本地 id，幂等）
    private func migrateBackfill() {
        // v5：常用分类池（对照 Android onUpgrade a<5）。老库补列，默认全部进常用。
        if !hasColumn("Category", "common") {
            exec("ALTER TABLE Category ADD COLUMN common INTEGER DEFAULT 1")
        }
        exec("UPDATE BillsBook SET uid='b'||id WHERE uid=''")
        exec("UPDATE BillsBookItem SET uid='r'||id WHERE uid=''")
        exec("UPDATE Accounts SET uid='a'||id WHERE uid=''")
        exec("UPDATE Category SET uid=id WHERE uid=''")
        // 全部标脏（iOS 首次接入云同步，存量数据从未上过云）
        exec("UPDATE BillsBook SET dirty=1 WHERE dirty=1 AND updated_at=0")
        exec("UPDATE BillsBookItem SET dirty=1 WHERE dirty=1 AND updated_at=0")
        exec("UPDATE Category SET dirty=1 WHERE dirty=1 AND updated_at=0")
        exec("UPDATE Accounts SET dirty=1 WHERE dirty=1 AND updated_at=0")
    }

    // MARK: 更新并打脏标

    private func touch(_ table: String, _ id: Int64, _ sets: [String: Any]) {
        var sets2 = sets
        sets2["updated_at"] = Db.now()
        sets2["dirty"] = 1
        let keys = sets2.keys.map { "\($0)=?" }.joined(separator: ",")
        var args: [Any] = sets2.values.map { $0 }
        args.append(id)
        exec("UPDATE \(table) SET \(keys) WHERE id=?", args)
    }
    private func touchCat(_ id: String, _ sets: [String: Any]) {
        var sets2 = sets
        sets2["updated_at"] = Db.now()
        sets2["dirty"] = 1
        let keys = sets2.keys.map { "\($0)=?" }.joined(separator: ",")
        var args: [Any] = sets2.values.map { $0 }
        args.append(id)
        exec("UPDATE Category SET \(keys) WHERE id=?", args)
    }

    // MARK: 预置分类（与 Android 完全一致）

    private let EXP_SEED = ["餐饮|🍜|#ff8a5b","交通|🚌|#5b8cff","购物|🛍️|#ff6b9d","居住|🏠|#8a6bff",
                            "娱乐|🎮|#f7b731","医疗|💊|#26c6da","教育|📚|#3aa76d","人情|🎁|#e17055",
                            "通讯|📱|#54a0ff","旅行|✈️|#00b894","宠物|🐾|#fdcb6e","其他|📦|#a4b0be"]
    private let INC_SEED = ["工资|💰|#12b886","奖金|🏆|#f7b731","理财|📈|#5b8cff","兼职|💼|#8a6bff",
                            "红包|🧧|#ff6b6b","报销|🧾|#26c6da","退款|↩️|#00b894","其他|📦|#a4b0be"]

    func seedCatsIfEmpty() {
        if catCount("expense") == 0 { seedCats("expense", EXP_SEED) }
        if catCount("income") == 0 { seedCats("income", INC_SEED) }
    }
    private func seedCats(_ type: String, _ arr: [String]) {
        for (i, item) in arr.enumerated() {
            let p = item.components(separatedBy: "|")
            let id = "\(type.prefix(1))\(i + 1)"
            exec("INSERT OR REPLACE INTO Category(id,type,name,icon,color,sort,common,uid,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,0,0,0)",
                 [id, type, p[0], p.count > 1 ? p[1] : "", p.count > 2 ? p[2] : "#cccccc", i, 1, id])
        }
    }

    /// 账户为空时按现有账本推导初始账户（幂等，启动时调用）
    func seedAccountsIfEmpty() {
        if accCount() > 0 { return }
        let bs = books()
        let mainId = bs.isEmpty ? 1 : bs[0].id
        _ = insAcc("现金", "💵", "book", mainId, 0, 0)
        for b in bs where b.name.contains("存款") {
            _ = insAcc(b.name, "🏦", "book", b.id, 0, Int(accCount()) + 1)
        }
        _ = insAcc("理财", "📈", "manual", 0, 0, 90)
        _ = insAcc("房产", "🏠", "manual", 0, 0, 91)
    }
    private func insAcc(_ name: String, _ icon: String, _ kind: String, _ refBookId: Int64, _ value: Double, _ sort: Int) -> Int64 {
        exec("INSERT INTO Accounts(name,icon,kind,refBookId,value,sort,uid,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,0,1)",
             [name, icon, kind, refBookId, value, sort, Db.newUid(), Db.now()])
        return lastId()
    }
    private func accCount() -> Int {
        Int(query("SELECT COUNT(*) FROM Accounts").first?.first as? Int64 ?? 0)
    }

    // MARK: 资产账户

    func accounts() -> [Acc] {
        query("SELECT id,name,icon,kind,refBookId,value FROM Accounts WHERE deleted=0 ORDER BY sort,id").map {
            Acc(id: l($0, 0), name: s($0, 1), icon: s($0, 2), kind: s($0, 3), refBookId: l($0, 4), value: d($0, 5), sort: 0)
        }
    }
    func acc(_ id: Int64) -> Acc? { accounts().first { $0.id == id } }
    func setAccountValue(_ id: Int64, _ v: Double) { touch("Accounts", id, ["value": v]) }
    func setAccountBook(_ accId: Int64, _ bookId: Int64) { touch("Accounts", accId, ["refBookId": bookId]) }

    /// 账本净流水（收入-支出，不含转账）
    func bookNet(_ bookId: Int64) -> Double {
        var sum = 0.0
        for r in query("SELECT type,amount FROM BillsBookItem WHERE bookId=? AND type!='transfer' AND deleted=0", [bookId]) {
            sum += (s(r, 0) == "income") ? d(r, 1) : -d(r, 1)
        }
        return sum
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
    /// 账户余额 = 手工初值/账本净流水 + 转账净流入
    func accBalance(_ a: Acc) -> Double {
        return (a.kind == "book" ? bookNet(a.refBookId) : a.value) + transferNet(a.id)
    }

    /// 记一笔转账：bookId=0 全局记录，catId 置空，方向记在 accFrom/accTo
    @discardableResult
    func addTransfer(_ from: Int64, _ to: Int64, _ amt: Double, _ date: String, _ note: String) -> Int64 {
        exec("INSERT INTO BillsBookItem(bookId,type,catId,amount,date,note,created,accFrom,accTo,uid,updated_at,deleted,dirty) VALUES(0,'transfer','',?,?,?,?,?,?,?,? ,0,1)",
             [amt, date, note, Db.now(), from, to, Db.newUid(), Db.now()])
        return lastId()
    }
    private func rec(_ r: [Any?]) -> Rec {
        Rec(id: l(r, 0), bookId: l(r, 1), type: s(r, 2), catId: s(r, 3), amount: d(r, 4), date: s(r, 5),
            note: s(r, 6), accFrom: l(r, 7), accTo: l(r, 8))
    }
    /// 最近转账（跨账本全局）
    func transfers(_ limit: Int) -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE type='transfer' AND deleted=0 ORDER BY date DESC,id DESC LIMIT \(limit)").map(rec)
    }
    /// 某账户相关的转账明细（转入+转出，从近到远）
    func transfersOf(_ accId: Int64, _ limit: Int) -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE type='transfer' AND deleted=0 AND (accFrom=? OR accTo=?) ORDER BY date DESC,id DESC LIMIT \(limit)", [accId, accId]).map(rec)
    }
    /// 全部转账数（超过 limit 时资产页提示"还有更多"）
    func transferCount() -> Int {
        Int(query("SELECT COUNT(*) FROM BillsBookItem WHERE type='transfer' AND deleted=0").first?.first as? Int64 ?? 0)
    }

    // MARK: 账本

    func books() -> [Book] {
        query("SELECT id,name,theme,budget FROM BillsBook WHERE deleted=0 ORDER BY id").map {
            Book(id: l($0, 0), name: s($0, 1), theme: Int(l($0, 2)), budget: d($0, 3), uid: "", updatedAt: 0, deleted: false, dirty: false)
        }
    }
    func book(_ id: Int64) -> Book? { books().first { $0.id == id } }
    @discardableResult
    func addBook(_ name: String, _ theme: Int) -> Int64 {
        exec("INSERT INTO BillsBook(name,theme,uid,updated_at,deleted,dirty) VALUES(?,?,?,? ,0,1)", [name, theme, Db.newUid(), Db.now()])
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

    // MARK: 账目

    func records(_ bookId: Int64) -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE bookId=? AND deleted=0 ORDER BY date DESC,id DESC", [bookId]).map(rec)
    }
    /// 全部账本记录（供同步与统计复用）
    func allRecords() -> [Rec] {
        query("SELECT id,bookId,type,catId,amount,date,note,accFrom,accTo FROM BillsBookItem WHERE deleted=0 ORDER BY date DESC,id DESC").map(rec)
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
        exec("INSERT INTO BillsBook(name,theme) VALUES('日常账本',0)")
    }

    // MARK: 分类

    func cats(_ type: String) -> [Cat] {
        query("SELECT id,name,icon,color,sort,common FROM Category WHERE type=? AND deleted=0 ORDER BY sort,id", [type]).map {
            Cat(id: s($0, 0), type: type, name: s($0, 1), icon: s($0, 2), color: s($0, 3),
                sort: Int(l($0, 4)), common: Int(l($0, 5)))
        }
    }
    func cat(_ type: String, _ id: String) -> Cat {
        if let c = cats(type).first(where: { $0.id == id }) { return c }
        return Cat(id: id, type: type, name: "未分类", icon: "❓", color: "#cccccc", sort: 0, common: 1)
    }
    /// 常用分类开关：1=进记账页，0=仅存分类池备选（对照 Android setCatCommon）
    func setCatCommon(_ id: String, _ on: Bool) { touchCat(id, ["common": on ? 1 : 0]) }
    func setCatSort(_ id: String, _ sort: Int) { touchCat(id, ["sort": sort]) }
    /// 保存分类拖拽排序：ids 为该类型下的全部分类 id，按新顺序
    func saveCatOrder(_ type: String, _ ids: [String]) {
        for (i, id) in ids.enumerated() { touchCat(id, ["sort": i]) }
    }
    func addCat(_ type: String, _ name: String) -> String {
        let icons = ["🍽️","☕","🚕","🛒","🎬","💊","📖","🎁","✈️","🐾","🎧","🏋️"]
        let id = "c\(Int(Date().timeIntervalSince1970 * 1000))"
        let icon = icons.randomElement()!
        let color = String(format: "#%06X", Int.random(in: 0...0xFFFFFF))
        exec("INSERT OR REPLACE INTO Category(id,type,name,icon,color,sort,common,uid,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,?,0,1)",
             [id, type, name, icon, color, maxSort(type) + 1, 1, id, Db.now()])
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
