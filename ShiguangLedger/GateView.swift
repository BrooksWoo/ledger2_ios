import SwiftUI

// MARK: - 启动门禁（对照 Android dialog_gate.xml）
// 打开 App 未配置服务器地址或未登录时强制全屏展示，蓝渐变铺满、看不到背后账本数据；
// 必须填地址 + 账号 + 密码登录/注册成功后才进入主界面。配置集中在门禁，设置页不再有输入项。

struct GateView: View {
    var store: Store
    @State private var base = SyncManager.configuredBase()
    @State private var user = SyncManager.username()
    @State private var pwd = SyncManager.savedPwd()   // 退出后回填上次的密码，无需重输
    @State private var tip = ""
    @State private var busy = false

    // 门禁卡片固定浅色底 + 深色字（不随系统深浅色变化，保证蓝底上清晰可读，对齐安卓）
    private let ink  = Color(hex: 0xFF2B2F38)
    private let ink2 = Color(hex: 0xFF5B606B)
    private let sub  = Color(hex: 0xFF8A92A3)
    private let soft = Color(hex: 0xFFF2F4F8)

    var body: some View {
        ZStack {
            // 全屏蓝渐变背景（对齐安卓 bg_gate.xml：#3B82F6 → #4A90E2 → #6AA9F0）
            LinearGradient(
                colors: [Color(hex: 0xFF3B82F6), Color(hex: 0xFF4A90E2), Color(hex: 0xFF6AA9F0)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Text("拾光记账")
                    .font(.system(size: 22, weight: .bold)).foregroundColor(ink)
                Text("首次使用需配置云同步，请填写服务器地址与账号后登录")
                    .font(.system(size: 12)).foregroundColor(ink2)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8).padding(.bottom, 20)

                fieldLabel("服务器地址")
                TextField("如 http://你的域名:端口", text: $base)
                    .font(.system(size: 14)).foregroundColor(ink)
                    .autocapitalization(.none).disableAutocorrection(true)
                    .padding(13)
                    .background(RoundedRectangle(cornerRadius: 10).fill(soft))
                    .padding(.top, 6)

                fieldLabel("账号").padding(.top, 14)
                TextField("用户名", text: $user)
                    .font(.system(size: 14)).foregroundColor(ink)
                    .autocapitalization(.none).disableAutocorrection(true)
                    .padding(13)
                    .background(RoundedRectangle(cornerRadius: 10).fill(soft))
                    .padding(.top, 6)

                fieldLabel("密码").padding(.top, 14)
                SecureField("密码（注册需至少 6 位）", text: $pwd)
                    .font(.system(size: 14)).foregroundColor(ink)
                    .padding(13)
                    .background(RoundedRectangle(cornerRadius: 10).fill(soft))
                    .padding(.top, 6)

                if !tip.isEmpty {
                    Text(tip)
                        .font(.system(size: 12)).foregroundColor(Color(hex: 0xFFE74C3C))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                }

                HStack(spacing: 10) {
                    Button {
                        Haptic.light(); auth(register: true)
                    } label: {
                        Text("注册新账号")
                            .font(.system(size: 13, weight: .bold)).foregroundColor(ink2)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Capsule().fill(soft))
                    }
                    Button {
                        Haptic.light(); auth(register: false)
                    } label: {
                        Text(busy ? "登录中…" : "登录并进入")
                            .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Capsule().fill(Color(hex: 0xFF4A90E2)))
                    }
                }
                .padding(.top, 22)

                Text("配置完成后本机数据将与云端安全同步")
                    .font(.system(size: 11)).foregroundColor(sub)
                    .padding(.top, 16)
            }
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color.white))
            .shadow(color: Color.black.opacity(0.16), radius: 14, y: 6)
            .padding(.horizontal, 24)
        }
    }

    private func fieldLabel(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 12, weight: .bold)).foregroundColor(ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func auth(register: Bool) {
        let b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if b.isEmpty { tip = "请先填写服务器地址"; return }
        let u = user.trimmingCharacters(in: .whitespaces)
        if u.isEmpty || pwd.isEmpty { tip = "请输入用户名和密码"; return }
        SyncManager.setBase(b)
        busy = true; tip = ""
        SyncManager.login(u, pwd, register: register) { r in
            busy = false
            if r.ok {
                UserDefaults.standard.removeObject(forKey: "userDidLogout")
                store.needGate = false
                store.refresh()
            } else {
                tip = r.msg.isEmpty ? "登录失败" : r.msg
            }
        }
    }
}
