import SwiftUI

// MARK: - 统一调色板（对照 Android Pal.java，跟随系统深浅色）

struct Palette {
    let dark: Bool
    let bg, card, soft, ink, ink2, sub, sub2, node, income, expense: Color

    init(_ dark: Bool) {
        self.dark = dark
        if dark {
            bg     = Color(hex: 0xFF12141A)
            card   = Color(hex: 0xFF1C2028)
            soft   = Color(hex: 0xFF262B35)
            ink    = Color(hex: 0xFFE8EAF0)
            ink2   = Color(hex: 0xFFC3C9D4)
            sub    = Color(hex: 0xFF98A0B0)
            sub2   = Color(hex: 0xFF6E7686)
            node   = Color(hex: 0xFF3A4150)
            income = Color(hex: 0xFFFF7368)   // 收入=红
            expense = Color(hex: 0xFF3AD29A)   // 支出=绿
        } else {
            bg     = Color(hex: 0xFFEEF1F6)
            card   = Color(hex: 0xFFFFFFFF)
            soft   = Color(hex: 0xFFF2F4F8)
            ink    = Color(hex: 0xFF2B2F38)
            ink2   = Color(hex: 0xFF5B606B)
            sub    = Color(hex: 0xFF8A92A3)
            sub2   = Color(hex: 0xFFB0B6C0)
            node   = Color(hex: 0xFFD8DCE5)
            income = Color(hex: 0xFFEF4E45)
            expense = Color(hex: 0xFF12A87A)
        }
    }
}

// MARK: - 账本主题色（对照 Db.THEME_C / THEME_C2 / THEME_N）

enum Themes {
    static let c: [UInt32]  = [0xFF4A90E2, 0xFF7B68EE, 0xFF2FB37A, 0xFFF0645E, 0xFFF5A623, 0xFF455A64]
    static let c2: [UInt32] = [0xFF6AA9F0, 0xFF9D8BF5, 0xFF5FD3A0, 0xFFF5908B, 0xFFF7C162, 0xFF6B808B]
    static let n  = ["天空蓝", "优雅紫", "清新绿", "活力红", "暖阳橙", "石墨灰"]
    static func color(_ i: Int) -> Color { Color(hex: c[i]) }
    static func color2(_ i: Int) -> Color { Color(hex: c2[i]) }
}

// MARK: - Color hex 解析

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0)
    }
    init(hexStr: String) {
        var s = hexStr.replacingOccurrences(of: "#", with: "")
        if s.count == 6 { s = "FF" + s }
        var v: UInt64 = 0xCCCCCC
        if s.count >= 8, let x = UInt64(s.prefix(8), radix: 16) { v = x }
        // Android 颜色串为 #AARRGGBB 或 #RRGGBB，取低 6 位 RGB
        self.init(hex: UInt32(truncatingIfNeeded: v & 0xFFFFFF))
    }
    /// Android 风格 #AARRGGBB -> 前景 alpha
    init(androidAA: String, defaultAlpha: Double = 1.0) {
        var s = androidAA.replacingOccurrences(of: "#", with: "")
        var alpha = defaultAlpha
        if s.count == 8 {
            if let a8 = Int(s.prefix(2), radix: 16) { alpha = Double(a8) / 255.0 }
            s = String(s.suffix(6))
        }
        let rgb: UInt64 = UInt64(s, radix: 16) ?? 0xCCCCCC
        self.init(red: Double((rgb >> 16) & 0xFF) / 255.0,
                  green: Double((rgb >> 8) & 0xFF) / 255.0,
                  blue: Double(rgb & 0xFF) / 255.0,
                  opacity: alpha)
    }
}

// MARK: - 金额格式化（对照 Main.money / Main.fmt）

/// 给数字字符串整数部分加千分符（如 1234567.89 -> 1,234,567.89），不依赖 locale
private func groupDigits(_ s: String) -> String {
    var out = ""
    var cnt = 0
    for ch in s.reversed() {
        if ch == "." { out.insert(ch, at: out.startIndex); cnt = 0; continue }
        if cnt == 3 { out.insert(",", at: out.startIndex); cnt = 0 }
        out.insert(ch, at: out.startIndex)
        cnt += 1
    }
    return out
}

func money(_ n: Double) -> String {
    let r = Int64(n.rounded())
    return (r < 0 ? "-" : "") + "¥" + groupDigits(String(abs(r)))
}

func fmt(_ n: Double) -> String {
    return (n < 0 ? "-" : "") + "¥" + groupDigits(String(format: "%.2f", abs(n)))
}

// MARK: - 日期工具

enum DUtil {
    static let df: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "zh_CN")
        return f
    }()
    static let dfDay: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M月d日 EEE"; f.locale = Locale(identifier: "zh_CN")
        return f
    }()
    static let dfFull: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy年M月d日"; f.locale = Locale(identifier: "zh_CN")
        return f
    }()
    static let dfMini: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M.d"; f.locale = Locale(identifier: "zh_CN")
        return f
    }()

    static func nowYM() -> String {
        let c = Calendar(identifier: .gregorian)
        return String(format: "%04d-%02d", c.component(.year, from: Date()), c.component(.month, from: Date()))
    }
    static func parse(_ s: String) -> Date {
        return df.date(from: s) ?? Date()
    }
    static func today() -> String { df.string(from: Date()) }
    /// 某日期所在周的周一（yyyy-MM-dd）
    static func weekStart(_ date: String) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        let d = parse(date)
        let dow = c.component(.weekday, from: d) // Sun=1..Sat=7
        let back = (dow + 5) % 7
        return c.date(byAdding: .day, value: -back, to: d) ?? d
    }
    static func maxDays(_ y: Int, _ m: Int) -> Int {
        var comps = DateComponents(); comps.year = y; comps.month = m; comps.day = 1
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let d = cal.date(from: comps) ?? Date()
        return cal.range(of: .day, in: .month, for: d)?.count ?? 30
    }
    /// 年内第几周（与 Android Calendar.WEEK_OF_YEAR 一致，周一起始）
    static func weekOfYear(_ date: String) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        return cal.component(.weekOfYear, from: parse(date))
    }
}

// MARK: - 触感反馈

import UIKit

enum Haptic {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}
