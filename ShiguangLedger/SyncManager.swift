import Foundation

// MARK: - 云同步（对照 Android SyncManager.java / 云端 shiguang_ledger）
// 离线优先 + 全量双向 LWW：推送本地 dirty 行（引用列换成 uid）-> 服务端按 updated_at 合并 -> 拉回全量应用。
// 后端地址不写死：用户在「我的 → 云同步 → 服务器地址」配置，存本地 UserDefaults。

final class SyncManager {
    private static let BASE_KEY = "serverBase"
    static var BASE: String {
        get {
            let s = (ud.string(forKey: BASE_KEY) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var v = s.hasSuffix("/") ? String(s.dropLast()) : s
            if !v.isEmpty, !v.hasSuffix("/ledger/api") {
                if !v.hasPrefix("http://") && !v.hasPrefix("https://") { v = "http://" + v }
                v += "/ledger/api"
            }
            return v
        }
    }
    static func configuredBase() -> String { ud.string(forKey: BASE_KEY) ?? "" }
    static func setBase(_ s: String) {
        let v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { ud.removeObject(forKey: BASE_KEY) } else { ud.set(v, forKey: BASE_KEY) }
    }
    static func hasBase() -> Bool { !BASE.isEmpty }
    static let TIMEOUT: TimeInterval = 30

    private static let ud = UserDefaults(suiteName: "sync") ?? UserDefaults.standard

    static func loggedIn() -> Bool { (ud.string(forKey: "token") ?? "").isEmpty == false }
    static func username() -> String { ud.string(forKey: "username") ?? "" }
    static func savedPwd() -> String { ud.string(forKey: "password") ?? "" }
    static func lastSync() -> Int64 { Int64(ud.double(forKey: "lastSync")) }

    struct Result { let ok: Bool; let msg: String }

    // MARK: 认证

    static func login(_ user: String, _ pwd: String, register: Bool, cb: @escaping (Result) -> Void) {
        guard !BASE.isEmpty else {
            DispatchQueue.main.async { cb(Result(ok: false, msg: "请先在「我的 → 云同步」配置服务器地址")) }
            return
        }
        let body: [String: Any] = ["username": user, "password": pwd]
        post(BASE + (register ? "/register" : "/login"), body, token: nil) { ok, json, err in
            DispatchQueue.main.async {
                if ok, let json = json, let data = json["data"] as? [String: Any], let token = data["token"] as? String {
                    ud.set(token, forKey: "token")
                    ud.set(user, forKey: "username")
                    ud.set(pwd, forKey: "password")
                    sync { r in cb(r) }
                } else {
                    cb(Result(ok: false, msg: (json?["msg"] as? String) ?? err ?? "登录失败"))
                }
            }
        }
    }

    static func logout() {
        ud.removeObject(forKey: "token")
        ud.removeObject(forKey: "lastSync")
    }

    static func changePwd(_ oldPwd: String, _ newPwd: String, cb: @escaping (Result) -> Void) {
        guard hasBase() else { DispatchQueue.main.async { cb(Result(ok: false, msg: "未配置服务器地址")) }; return }
        let body: [String: Any] = ["username": username(), "old_password": oldPwd, "new_password": newPwd]
        post(BASE + "/change-password", body, token: ud.string(forKey: "token")) { ok, json, err in
            DispatchQueue.main.async {
                if ok, let json = json, json["ok"] as? Bool == true,
                   let data = json["data"] as? [String: Any], let token = data["token"] as? String {
                    ud.set(token, forKey: "token")
                    ud.set(newPwd, forKey: "password")
                    cb(Result(ok: true, msg: "密码已修改"))
                } else {
                    cb(Result(ok: false, msg: (json?["msg"] as? String) ?? err ?? "修改失败"))
                }
            }
        }
    }

    static func remoteWipe(_ cb: @escaping (Result) -> Void) {
        let token = ud.string(forKey: "token") ?? ""
        if token.isEmpty { cb(Result(ok: true, msg: "未登录，跳过")); return }
        request(method: "DELETE", url: BASE + "/remote", body: nil, token: token) { ok, json, err in
            DispatchQueue.main.async {
                cb(Result(ok: ok && ((json?["ok"] as? Bool) ?? false),
                          msg: (json?["msg"] as? String) ?? err ?? ""))
            }
        }
    }

    // MARK: 自动/手动同步入口

    static func auto(after: (() -> Void)? = nil) {
        guard loggedIn(), hasBase() else { return }
        sync { _ in after?() }
    }
    static func manual(_ cb: @escaping (Result) -> Void) {
        guard hasBase() else { cb(Result(ok: false, msg: "请先配置服务器地址")); return }
        guard loggedIn() else { cb(Result(ok: false, msg: "请先登录")); return }
        sync { r in DispatchQueue.main.async { cb(r) } }
    }

    // MARK: 同步核心

    private static func sync(_ cb: @escaping (Result) -> Void) {
        let db = Db.shared
        let token = ud.string(forKey: "token") ?? ""
        let body: [String: Any] = [
            "books": pushBooks(db), "cats": pushCats(db),
            "records": pushRecords(db), "accounts": pushAccounts(db)
        ]
        post(BASE + "/sync", body, token: token) { ok, json, err in
            guard ok, let json = json, (json["ok"] as? Bool) == true,
                  let data = json["data"] as? [String: Any] else {
                DispatchQueue.main.async {
                    cb(Result(ok: false, msg: "同步失败：" + ((json?["msg"] as? String) ?? err ?? "网络错误")))
                }
                return
            }
            let bookMap = applyBooks(db, data["books"] as? [[String: Any]])
            applyCats(db, data["cats"] as? [[String: Any]])
            let accMap = applyAccounts(db, data["accounts"] as? [[String: Any]], bookMap)
            _ = applyRecords(db, data["records"] as? [[String: Any]], bookMap, accMap)
            db.invalidateRoles()

            // 推送过的行清 dirty
            db.exec("UPDATE BillsBook SET dirty=0 WHERE dirty=1")
            db.exec("UPDATE Category SET dirty=0 WHERE dirty=1")
            db.exec("UPDATE BillsBookItem SET dirty=0 WHERE dirty=1")
            db.exec("UPDATE Accounts SET dirty=0 WHERE dirty=1")

            ud.set(Date().timeIntervalSince1970 * 1000, forKey: "lastSync")
            let total = (data["records"] as? [[String: Any]])?.count ?? 0
            DispatchQueue.main.async { cb(Result(ok: true, msg: "同步完成 · 云端 \(total) 笔")) }
        }
    }

    // MARK: 组装推送（新库字段）

    private static func pushBooks(_ db: Db) -> [[String: Any]] {
        db.query("SELECT uid,name,icon,kind,theme,budget,sort,deleted,updated_at FROM BillsBook WHERE dirty=1").map {
            ["uid": Db.s($0, 0), "name": Db.s($0, 1),
             "icon": Db.s($0, 2).isEmpty ? "📒" : Db.s($0, 2),
             "kind": Db.s($0, 3).isEmpty ? "custom" : Db.s($0, 3),
             "theme": Int(Db.l($0, 4)), "budget": Db.d($0, 5), "sort": Int(Db.l($0, 6)),
             "deleted": Int(Db.l($0, 7)), "updated_at": Db.l($0, 8)]
        }
    }
    private static func pushCats(_ db: Db) -> [[String: Any]] {
        db.query("SELECT uid,type,name,icon,sort,deleted,updated_at,color,common,stat_role FROM Category WHERE dirty=1").map {
            ["uid": Db.s($0, 0), "type": Db.s($0, 1), "name": Db.s($0, 2), "icon": Db.s($0, 3),
             "sort": Int(Db.l($0, 4)), "deleted": Int(Db.l($0, 5)), "updated_at": Db.l($0, 6),
             "color": Db.s($0, 7).isEmpty ? "#a4b0be" : Db.s($0, 7), "common": Int(Db.l($0, 8)),
             "stat_role": Db.s($0, 9).isEmpty ? "real" : Db.s($0, 9)]
        }
    }
    private static func pushRecords(_ db: Db) -> [[String: Any]] {
        let bu = uidOf(db, "BillsBook", "id")
        let au = uidOf(db, "Accounts", "id")
        return db.query("SELECT uid,bookId,type,catId,amount,date,note,accFrom,accTo,deleted,created,updated_at FROM BillsBookItem WHERE dirty=1").map {
            ["uid": Db.s($0, 0), "book_uid": bu[Db.l($0, 1)] ?? "",
             "type": Db.s($0, 2), "cat_uid": Db.s($0, 3),
             "amount": Db.d($0, 4), "date": Db.s($0, 5), "note": Db.s($0, 6),
             "acc_from": au[Db.l($0, 7)] ?? NSNull(), "acc_to": au[Db.l($0, 8)] ?? NSNull(),
             "deleted": Int(Db.l($0, 9)), "client_created": Db.l($0, 10), "updated_at": Db.l($0, 11)]
        }
    }
    private static func pushAccounts(_ db: Db) -> [[String: Any]] {
        db.query("SELECT uid,name,icon,group_code,value_mode,ref_book_uids,value,show_in_assets,in_summary,ref_asset_uid,note,sort,deleted,updated_at FROM Accounts WHERE dirty=1").map {
            ["uid": Db.s($0, 0), "name": Db.s($0, 1), "icon": Db.s($0, 2),
             "group_code": Db.s($0, 3).isEmpty ? "fund" : Db.s($0, 3),
             "value_mode": Db.s($0, 4).isEmpty ? "manual" : Db.s($0, 4),
             "ref_book_uids": Db.s($0, 5).isEmpty ? (NSNull() as Any) : (Db.s($0, 5) as Any),
             "value": Db.d($0, 6), "show_in_assets": Int(Db.l($0, 7)), "in_summary": Int(Db.l($0, 8)),
             "ref_asset_uid": Db.s($0, 9).isEmpty ? (NSNull() as Any) : (Db.s($0, 9) as Any),
             "note": Db.s($0, 10), "sort": Int(Db.l($0, 11)),
             "deleted": Int(Db.l($0, 12)), "updated_at": Db.l($0, 13)]
        }
    }
    private static func uidOf(_ db: Db, _ table: String, _ pkCol: String) -> [Int64: String] {
        var m: [Int64: String] = [:]
        for r in db.query("SELECT \(pkCol),uid FROM \(table) WHERE uid!=''") { m[Db.l(r, 0)] = Db.s(r, 1) }
        return m
    }

    // MARK: 应用服务端数据（LWW）+ 清理云端已不存在的干净行

    private static func applyBooks(_ db: Db, _ arr: [[String: Any]]?) -> [String: Int64] {
        guard let arr = arr else { return [:] }
        let local = uidToId(db, "BillsBook")
        var srv = Set<String>()
        for o in arr {
            guard let uid = o["uid"] as? String, let upd = (o["updated_at"] as? NSNumber)?.int64Value,
                  let name = o["name"] as? String else { continue }
            srv.insert(uid)
            let del = Int((o["deleted"] as? NSNumber)?.int64Value ?? 0)
            let icon = (o["icon"] as? String) ?? "📒"
            let kind = (o["kind"] as? String) ?? "custom"
            let theme = Int((o["theme"] as? NSNumber)?.int64Value ?? 0)
            let budget = (o["budget"] as? NSNumber)?.doubleValue ?? 0
            let sort = Int((o["sort"] as? NSNumber)?.int64Value ?? 0)
            if local[uid] != nil {
                if upd > rowUpd(db, "BillsBook", uid) {
                    db.exec("UPDATE BillsBook SET name=?,icon=?,kind=?,theme=?,budget=?,sort=?,deleted=?,updated_at=? WHERE uid=?",
                            [name, icon, kind, theme, budget, sort, del, upd, uid])
                }
            } else {
                db.exec("INSERT INTO BillsBook(name,icon,kind,theme,budget,sort,deleted,updated_at,uid,dirty) VALUES(?,?,?,?,?,?,?,?,?,0)",
                        [name, icon, kind, theme, budget, sort, del, upd, uid])
            }
        }
        pruneClean(db, "BillsBook", srv)
        return uidToId(db, "BillsBook")
    }

    private static func applyCats(_ db: Db, _ arr: [[String: Any]]?) {
        guard let arr = arr else { return }
        var srv = Set<String>()
        for o in arr {
            guard let uid = o["uid"] as? String, let upd = (o["updated_at"] as? NSNumber)?.int64Value,
                  let type = o["type"] as? String, let name = o["name"] as? String else { continue }
            srv.insert(uid)
            let icon = (o["icon"] as? String) ?? ""
            let color = (o["color"] as? String) ?? "#cccccc"
            let sort = Int((o["sort"] as? NSNumber)?.int64Value ?? 0)
            let del = Int((o["deleted"] as? NSNumber)?.int64Value ?? 0)
            let common = Int((o["common"] as? NSNumber)?.int64Value ?? 1)
            let role = (o["stat_role"] as? String) ?? "real"
            let su = rowUpd(db, "Category", uid)
            if su >= 0 {
                if upd > su {
                    db.exec("UPDATE Category SET type=?,name=?,icon=?,color=?,sort=?,common=?,stat_role=?,deleted=?,updated_at=? WHERE uid=?",
                            [type, name, icon, color, sort, common, role, del, upd, uid])
                }
            } else if !type.isEmpty {
                db.exec("INSERT INTO Category(id,type,name,icon,color,sort,common,stat_role,uid,updated_at,deleted,dirty) VALUES(?,?,?,?,?,?,?,?,?,?,?,0)",
                        [uid, type, name, icon, color, sort, common, role, uid, upd, del])
            }
        }
        pruneClean(db, "Category", srv)
    }

    private static func applyAccounts(_ db: Db, _ arr: [[String: Any]]?, _ bookMap: [String: Int64]) -> [String: Int64] {
        guard let arr = arr else { return uidToId(db, "Accounts") }
        var srv = Set<String>()
        for o in arr {
            guard let uid = o["uid"] as? String, let upd = (o["updated_at"] as? NSNumber)?.int64Value,
                  let name = o["name"] as? String else { continue }
            srv.insert(uid)
            let icon = (o["icon"] as? String) ?? ""
            let group = (o["group_code"] as? String) ?? "fund"
            let mode = (o["value_mode"] as? String) ?? "manual"
            let refUids = (o["ref_book_uids"] as? String) ?? ""
            let value = (o["value"] as? NSNumber)?.doubleValue ?? 0
            let show = Int((o["show_in_assets"] as? NSNumber)?.int64Value ?? 1)
            let inSum = Int((o["in_summary"] as? NSNumber)?.int64Value ?? 0)
            let refAsset = (o["ref_asset_uid"] as? String) ?? ""
            let note = (o["note"] as? String) ?? ""
            let sort = Int((o["sort"] as? NSNumber)?.int64Value ?? 0)
            let del = Int((o["deleted"] as? NSNumber)?.int64Value ?? 0)
            let su = rowUpd(db, "Accounts", uid)
            if su >= 0 {
                if upd > su {
                    db.exec("UPDATE Accounts SET name=?,icon=?,group_code=?,value_mode=?,ref_book_uids=?,value=?,show_in_assets=?,in_summary=?,ref_asset_uid=?,note=?,sort=?,deleted=?,updated_at=? WHERE uid=?",
                            [name, icon, group, mode, refUids, value, show, inSum, refAsset, note, sort, del, upd, uid])
                }
            } else {
                db.exec("INSERT INTO Accounts(name,icon,group_code,value_mode,ref_book_uids,value,show_in_assets,in_summary,ref_asset_uid,note,sort,deleted,updated_at,uid,dirty) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,0)",
                        [name, icon, group, mode, refUids, value, show, inSum, refAsset, note, sort, del, upd, uid])
            }
        }
        pruneClean(db, "Accounts", srv)
        return uidToId(db, "Accounts")
    }

    private static func applyRecords(_ db: Db, _ arr: [[String: Any]]?, _ bookMap: [String: Int64], _ accMap: [String: Int64]) -> Int {
        guard let arr = arr else { return 0 }
        var n = 0
        var srv = Set<String>()
        for o in arr {
            guard let uid = o["uid"] as? String, let upd = (o["updated_at"] as? NSNumber)?.int64Value,
                  let type = o["type"] as? String, let date = o["date"] as? String,
                  let amount = (o["amount"] as? NSNumber)?.doubleValue else { continue }
            srv.insert(uid)
            let bu = (o["book_uid"] as? String) ?? ""
            let bookId = bookMap[bu] ?? 0
            let catUid = (o["cat_uid"] as? String) ?? ""
            let note = (o["note"] as? String) ?? ""
            let accFrom = accId(accMap, o["acc_from"] as? String)
            let accTo = accId(accMap, o["acc_to"] as? String)
            let del = Int((o["deleted"] as? NSNumber)?.int64Value ?? 0)
            let su = rowUpd(db, "BillsBookItem", uid)
            if su >= 0 {
                if upd > su {
                    db.exec("UPDATE BillsBookItem SET bookId=?,type=?,catId=?,amount=?,date=?,note=?,accFrom=?,accTo=?,deleted=?,updated_at=? WHERE uid=?",
                            [bookId, type, catUid, amount, date, note, accFrom, accTo, del, upd, uid])
                    n += 1
                }
            } else {
                let created = (o["client_created"] as? NSNumber)?.int64Value ?? 0
                db.exec("INSERT INTO BillsBookItem(bookId,type,catId,amount,date,note,accFrom,accTo,deleted,updated_at,uid,dirty,created) VALUES(?,?,?,?,?,?,?,?,?,?,?,0,?)",
                        [bookId, type, catUid, amount, date, note, accFrom, accTo, del, upd, uid, created])
                n += 1
            }
        }
        pruneClean(db, "BillsBookItem", srv)
        return n
    }

    /// 清理本地脚手架/云端已不存在的干净行（dirty=0 且 uid 不在服务端全量里）
    private static func pruneClean(_ db: Db, _ table: String, _ srv: Set<String>) {
        var del: [Int64] = []
        for r in db.query("SELECT id,uid FROM \(table) WHERE dirty=0") {
            let u = Db.s(r, 1)
            if u.isEmpty || !srv.contains(u) { del.append(Db.l(r, 0)) }
        }
        for id in del { db.exec("DELETE FROM \(table) WHERE id=? AND dirty=0", [id]) }
    }

    private static func accId(_ m: [String: Int64], _ uid: String?) -> Int64 {
        guard let uid = uid, !uid.isEmpty, let id = m[uid] else { return 0 }
        return id
    }
    private static func rowUpd(_ db: Db, _ table: String, _ uid: String) -> Int64 {
        let r = db.query("SELECT updated_at FROM \(table) WHERE uid=?", [uid])
        return r.first.flatMap { Db.l($0, 0) } ?? -1
    }
    private static func uidToId(_ db: Db, _ table: String) -> [String: Int64] {
        var m: [String: Int64] = [:]
        for r in db.query("SELECT id,uid FROM \(table) WHERE uid!=''") { m[Db.s(r, 1)] = Db.l(r, 0) }
        return m
    }

    // MARK: HTTP

    private static func post(_ url: String, _ body: [String: Any], token: String?,
                             cb: @escaping (Bool, [String: Any]?, String?) -> Void) {
        request(method: "POST", url: url, body: body, token: token, cb: cb)
    }
    private static func request(method: String, url: String, body: [String: Any]?, token: String?,
                                cb: @escaping (Bool, [String: Any]?, String?) -> Void) {
        guard let u = URL(string: url) else { cb(false, nil, "URL 无效"); return }
        var req = URLRequest(url: u, timeoutInterval: TIMEOUT)
        req.httpMethod = method
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let token = token, !token.isEmpty { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body = body {
            guard let data = try? JSONSerialization.data(withJSONObject: body, options: []) else {
                cb(false, nil, "请求体序列化失败"); return
            }
            req.httpBody = data
        }
        URLSession.shared.dataTask(with: req) { data, resp, err in
            if let err = err { cb(false, nil, err.localizedDescription); return }
            guard let http = resp as? HTTPURLResponse else { cb(false, nil, "无响应"); return }
            let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if raw.isEmpty { cb(http.statusCode < 400, nil, "HTTP \(http.statusCode) 空响应"); return }
            guard let json = (try? JSONSerialization.jsonObject(with: data!, options: [])) as? [String: Any] else {
                cb(false, nil, "响应解析失败"); return
            }
            cb(http.statusCode < 400, json, nil)
        }.resume()
    }
}
