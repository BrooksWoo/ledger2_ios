import SwiftUI
import UIKit

// MARK: - 调色板环境便捷取用

extension View {
    /// 在 body 中用 `var p: Palette { p(self) }` 不便，改用以下属性包装器思路：
    /// 各视图统一声明 `@Environment(\.colorScheme) var cs` 后用 `Palette(cs == .dark)`
}

/// 渐变头部（对照各页 t_header / s_header：主题色 TL_BR 渐变，底部圆角 20）
struct HeaderGradient: View {
    var store: Store
    var body: some View {
        LinearGradient(colors: [store.curColor, store.curColor2],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// 头部白色半透明胶囊（bg_pill_white：#33FFFFFF 圆角 20）
struct WhitePill: ViewModifier {
    var hPad: CGFloat = 13
    var vPad: CGFloat = 6
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, hPad)
            .padding(.vertical, vPad)
            .background(Color.white.opacity(0.20))
            .cornerRadius(20)
    }
}
extension View { func whitePill(h: CGFloat = 13, v: CGFloat = 6) -> some View { modifier(WhitePill(hPad: h, vPad: v)) } }

/// 卡片（bg_card：card 底、圆角 16）
struct CardBg: ViewModifier {
    var p: Palette
    var radius: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(15)
            .background(RoundedRectangle(cornerRadius: radius).fill(p.card))
    }
}
extension View { func cardBg(_ p: Palette, radius: CGFloat = 16) -> some View { modifier(CardBg(p: p, radius: radius)) } }

/// 软底（bg_soft：soft 底、圆角 12）
struct SoftBg: ViewModifier {
    var p: Palette
    var radius: CGFloat = 12
    var color: Color?
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(color ?? p.soft))
    }
}
extension View { func softBg(_ p: Palette, radius: CGFloat = 12, color: Color? = nil) -> some View { modifier(SoftBg(p: p, radius: radius, color: color)) } }

/// 备注输入条（bg_note：card 底 + node 描边、圆角 10）
struct NoteBg: ViewModifier {
    var p: Palette
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 10).fill(p.card).overlay(
                RoundedRectangle(cornerRadius: 10).stroke(p.node, lineWidth: 1)))
    }
}
extension View { func noteBg(_ p: Palette) -> some View { modifier(NoteBg(p: p)) } }

/// 主题色渐变胶囊按钮（底部弹窗主按钮 / 定位按钮）
struct GradientPill: View {
    var store: Store
    var title: String
    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                LinearGradient(colors: [store.curColor, store.curColor2],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .cornerRadius(22))
    }
}

/// 灰底胶囊按钮（对照 btn() 的 soft 版）
struct SoftPill: View {
    var p: Palette
    var title: String
    var color: Color
    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 22).fill(p.soft))
    }
}

/// 3D 红色删除按钮（bg_btn_red3d 简化版：红底圆角 22）
struct RedPill: View {
    var title: String
    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(hex: 0xFFE0554E)))
    }
}

// MARK: - 毛玻璃卡片（对照 bg_glass_card：玻璃渐变 + 26 圆角 + 描边）

struct BlurBackdrop: UIViewRepresentable {
    var style: UIBlurEffect.Style = .systemThinMaterial
    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: style))
    }
    func updateUIView(_ v: UIVisualEffectView, context: Context) {}
}

struct GlassCardBg: ViewModifier {
    var p: Palette
    func body(content: Content) -> some View {
        content
            .padding(22)
            .background(
                ZStack {
                    BlurBackdrop()
                    LinearGradient(colors: [Color.white.opacity(p.dark ? 0.06 : 0.86),
                                            Color.white.opacity(p.dark ? 0.03 : 0.80)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    RoundedRectangle(cornerRadius: 26)
                        .stroke(Color.white.opacity(0.55), lineWidth: 1)
                }
                .cornerRadius(26))
    }
}
extension View { func glassCard(_ p: Palette) -> some View { modifier(GlassCardBg(p: p)) } }

/// 弹窗卡片骨架：标题 + 内容 + 按钮（置于 .sheet 中展示）
struct DialogCard<Content: View>: View {
    @Environment(\.colorScheme) var cs
    var store: Store
    var title: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        let p = Palette(cs == .dark)
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 16, weight: .bold)).foregroundColor(p.ink)
            content()
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(p.card))
    }
}

// MARK: - Toast（对照 Android Toast）

struct ToastOverlay: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .transition(.opacity)
    }
}

// MARK: - 分享面板（CSV 导出）

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - 轮式选择器（对照 Android NumberPicker）

struct WheelPicker: UIViewRepresentable {
    var items: [String]
    @Binding var index: Int
    func makeCoordinator() -> Coord { Coord(self) }
    func makeUIView(context: Context) -> UIPickerView {
        let v = UIPickerView()
        v.dataSource = context.coordinator
        v.delegate = context.coordinator
        return v
    }
    func updateUIView(_ v: UIPickerView, context: Context) {
        context.coordinator.parent = self
        if v.numberOfRows(inComponent: 0) != items.count {
            v.reloadAllComponents()
        }
        if index < items.count, v.selectedRow(inComponent: 0) != index {
            v.selectRow(index, inComponent: 0, animated: false)
        }
    }
    final class Coord: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var parent: WheelPicker
        init(_ p: WheelPicker) { parent = p }
        func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            max(1, parent.items.count)
        }
        func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
            parent.items.indices.contains(row) ? parent.items[row] : ""
        }
        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            parent.index = row
        }
    }
}

// MARK: - 头部统计小字（白 70%）

func w7(_ cs: Bool) -> Color { Color.white.opacity(cs ? 0.70 : 0.70) }

// MARK: - 通用行结构

struct IconDot: View {
    var text: String
    var size: CGFloat = 42
    var bg: Color
    var body: some View {
        Text(text)
            .font(.system(size: size * 0.45))
            .frame(width: size, height: size)
            .background(Circle().fill(bg))
    }
}
