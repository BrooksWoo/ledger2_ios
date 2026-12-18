import Foundation
import UIKit

// MARK: - 应用内自更新（巨魔 URL Scheme 覆盖安装）
// 版本信息从一个可配置的 update.json 拉取，发现新版后调起 TrollStore 的 URL Scheme，
// 由巨魔自己下载 IPA 并安装（bundle id 不变，账本数据保留）。
// 地址全部由用户配置或从服务器地址推导，代码不内置任何域名。

final class UpdateManager {
    struct VersionInfo: Decodable {
        let version: String
        let build: Int
        let ipa: String
        let notes: String?
    }

    struct CheckResult {
        let ok: Bool
        let hasUpdate: Bool
        let info: VersionInfo?
        let msg: String
    }

    private static let ud = UserDefaults(suiteName: "sync") ?? UserDefaults.standard
    private static let URL_KEY = "updateUrl"
    private static let LAST_CHECK_KEY = "lastUpdateCheck"

    // 更新地址：用户可配置；留空则从云同步地址推导（<host>/ledger/update.json）
    static func configuredURL() -> String { ud.string(forKey: URL_KEY) ?? "" }

    static func setURL(_ s: String) {
        let v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { ud.removeObject(forKey: URL_KEY) }
        else { ud.set(v, forKey: URL_KEY) }
    }

    private static func normalize(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { return "" }
        if !v.hasPrefix("http://") && !v.hasPrefix("https://") { v = "http://" + v }
        if v.hasSuffix("/") { v = String(v.dropLast()) }
        return v
    }

    /// 实际请求的版本文件地址
    static func resolvedURL() -> String {
        let custom = normalize(configuredURL())
        if !custom.isEmpty { return custom }
        let base = SyncManager.BASE  // http://host:port/ledger/api
        if base.isEmpty { return "" }
        var root = base
        if root.hasSuffix("/ledger/api") { root = String(root.dropLast("/ledger/api".count)) }
        // 优先试根目录 /update.json（Spring Boot static 默认路径）
        // 若服务器把静态文件放在 /ledger/ 下，可在设置页手动填完整地址覆盖
        return root + "/update.json"
    }

    static var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
    }

    static var appBuild: Int {
        let s = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
        return Int(s) ?? 1
    }

    /// 版本比较：a > b 返回 1，相等 0，小于 -1
    static func compare(_ a: String, _ b: String) -> Int {
        let aa = a.split(separator: ".").map { Int($0) ?? 0 }
        let bb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(aa.count, bb.count) {
            let x = i < aa.count ? aa[i] : 0
            let y = i < bb.count ? bb[i] : 0
            if x != y { return x > y ? 1 : -1 }
        }
        return 0
    }

    // MARK: 检查版本

    static func check(cb: @escaping (CheckResult) -> Void) {
        let url = resolvedURL()
        guard !url.isEmpty else {
            cb(CheckResult(ok: false, hasUpdate: false, info: nil, msg: "未配置服务器地址或更新地址"))
            return
        }
        guard let u = URL(string: url) else {
            cb(CheckResult(ok: false, hasUpdate: false, info: nil, msg: "更新地址无效"))
            return
        }
        ud.set(Date().timeIntervalSince1970, forKey: LAST_CHECK_KEY)
        var req = URLRequest(url: u, timeoutInterval: 20)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { data, resp, err in
            if let err = err {
                DispatchQueue.main.async { cb(CheckResult(ok: false, hasUpdate: false, info: nil, msg: err.localizedDescription)) }
                return
            }
            guard let http = resp as? HTTPURLResponse, http.statusCode < 400 else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async { cb(CheckResult(ok: false, hasUpdate: false, info: nil, msg: "HTTP \(code)")) }
                return
            }
            guard let data = data, let info = try? JSONDecoder().decode(VersionInfo.self, from: data) else {
                DispatchQueue.main.async { cb(CheckResult(ok: false, hasUpdate: false, info: nil, msg: "版本文件解析失败")) }
                return
            }
            let cmp = compare(info.version, appVersion)
            let has = cmp > 0 || (cmp == 0 && info.build > appBuild)
            let msg = has ? "发现新版本 v\(info.version)" : "已是最新版本 v\(appVersion)"
            DispatchQueue.main.async { cb(CheckResult(ok: true, hasUpdate: has, info: info, msg: msg)) }
        }.resume()
    }

    /// 启动静默检查：6 小时内只请求一次，有新版通过 toast 轻提示（不打扰）
    static func autoCheckIfNeeded(toast: @escaping (String) -> Void) {
        guard SyncManager.hasBase() && SyncManager.loggedIn() else { return }
        let last = ud.double(forKey: LAST_CHECK_KEY)
        let now = Date().timeIntervalSince1970
        if last > 0 && now - last < 6 * 3600 { return }
        check { r in
            if r.ok && r.hasUpdate, let info = r.info {
                toast("发现新版本 v\(info.version)，去「我的」里更新")
            }
        }
    }

    // MARK: 调起巨魔安装

    /// 把 IPA 直链交给 TrollStore，由它下载并覆盖安装。返回是否成功调起。
    static func install(_ info: VersionInfo, cb: @escaping (Bool, String) -> Void) {
        let raw = info.ipa.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            cb(false, "IPA 地址无效")
            return
        }
        // 巨魔注册了两个 scheme，优先 apple-magnifier（新版），回退 trollstore
        let candidates = ["apple-magnifier://install?url=" + encoded, "trollstore://install?url=" + encoded]
        for s in candidates {
            guard let u = URL(string: s) else { continue }
            if UIApplication.shared.canOpenURL(u) {
                UIApplication.shared.open(u, options: [:]) { ok in
                    DispatchQueue.main.async {
                        cb(ok, ok ? "已跳转巨魔，等待安装完成" : "跳转失败，请确认巨魔已开启 URL Scheme")
                    }
                }
                return
            }
        }
        cb(false, "未检测到巨魔，请先安装 TrollStore 并在设置里开启 URL Scheme")
    }
}
