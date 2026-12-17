# 拾光记账 iOS（原生 SwiftUI，最低支持 iOS 14）

1:1 复刻 Android 端的原生 iOS 版本（统计/时光口径已同步到 Android v6.7）。零第三方依赖，
SwiftUI + SQLite3（系统库）+ URLSession，与 Android 端共用同一后端同步协议。

## 统计口径：真实收支（与 Android v6.5+ 一致）

- 理财投入（sn05 支出）/ 理财赎回本金（in04 收入）属「资产腾挪」，钱只是换个地方放，
  不算真实收支；利息收益（in03）仍算真实收入。统一由 `Db.swift` 的 `isAssetMove(_:)` 判定，
  只在收支统计展示层过滤，**不改任何账目数据**。
- 时光轴顶部：本年收支（主体）+ 本月收支（次要）+ 累计结余（右下角，全部流水/现金对账口径，不受过滤影响）。
- 统计页 4 tab：收支 / 趋势 / 周期 / 资产。收支页 = 当前周期收支对比卡（周/月/年切换，跟随 ‹ › 与粒度条）
  + 支出饼图 + 收入饼图，均为真实口径。

## 工程结构

```
ledger2_ios/
├── ShiguangLedger.xcodeproj/          # 手写 Xcode 工程（双击即可打开）
└── ShiguangLedger/
    ├── Info.plist                     # 含 ATS 明文 HTTP 白名单（对应 Android usesCleartextTraffic）
    ├── Pal.swift                      # 调色板/主题色/金额格式化/日期工具/触感（对照 Pal.java + Main.java）
    ├── Db.swift                       # SQLite 数据层，表结构与 Android v4 完全一致
    │                                  #   BillsBook / BillsBookItem / Category / Accounts
    │                                  #   + uid / updated_at / deleted / dirty 同步列
    ├── SyncManager.swift              # 云同步：全量推 dirty -> 服务端 LWW -> 拉回全量应用
    │                                  #   端点 http://[REDACTED-HOST]:8083/ledger/api（与 Android 一致）
    ├── Store.swift                    # 全局状态 + @main 入口（账本切换/页面切换/主题/Toast）
    ├── Common.swift                   # 公共组件：胶囊/卡片/毛玻璃/轮选器/分享面板
    ├── RootView.swift                 # 底部导航（时光/统计 + 中央＋浮钮）+ 抽屉/Toast 挂载
    ├── TimeView.swift                 # 时光页：渐变头 + 本年/本月/累计统计 + 中轴日时间轴 + 定位日期
    ├── StatView.swift                 # 统计页：收支/趋势/周期/资产 4 tab + 两饼图/柱状图
    ├── AssetsView.swift               # 资产：总览卡 + 账户卡（流水明细/估值/关联账本）+ 转账明细
    ├── MeView.swift                   # 设置页：个人中心/预算/账本管理/分类管理/云同步/数据管理
    ├── AddSheetView.swift             # 记账抽屉：金额条 + 分类列表(拖拽排序) + 单手键盘 + 转账
    └── BookDrawerView.swift           # 账本左抽屉：切换/新建/重命名/删除
```

## 在 Mac 上构建运行（Windows 无法编译 iOS，需 Mac + Xcode）

1. 把 `ledger2_ios/` 整个目录拷到 Mac（AirDrop / 网盘均可）。
2. 安装 Xcode 14 或 15（App Store 免费）。
3. 双击 `ShiguangLedger.xcodeproj` 打开。
4. 选择 iPhone 模拟器（建议 iPhone SE / 15，iOS 17 模拟器向下兼容 iOS 14 目标），
   `Cmd + R` 直接运行。
5. 真机调试：Xcode → Signing & Capabilities 填入自己的 Apple ID Team（免费账号即可），
   iPhone 打开开发者模式后 `Cmd + R` 安装。

## 与 Android 端的对应关系

| Android | iOS | 说明 |
|---|---|---|
| Main.java / activity_main.xml | Store.swift + RootView.swift | 底部三 tab + ＋浮钮 |
| PageTime.java | TimeView.swift | 时光轴 + 顶部统计头 |
| PageStat.java | StatView.swift | 4 tab + 两饼图/TrendView（SwiftUI Path 重绘） |
| PageAssets.java | AssetsView.swift | 资产 tab 内容 |
| PageMe.java | MeView.swift | 设置页（⚙ 进入） |
| PageAdd.java | AddSheetView.swift | 记账抽屉（编辑复用同一抽屉） |
| BookDrawer.java | BookDrawerView.swift | 账本左抽屉 |
| Db.java (v4) | Db.swift | 同一表结构、同一预置分类/账户种子 |
| SyncManager.java | SyncManager.swift | 同一 LWW 协议、同一 BASE URL |
| Pal.java | Pal.swift | 收入红 / 支出绿，深浅色跟随系统 |

## 与 Android 的少量平台性差异（不影响功能）

- 长按操作在 iOS 上以「上下文菜单（长按弹出）」实现，与 Android 长按语义一致。
- 分类拖拽排序使用系统拖放手势（按住行拖动），松手即保存顺序。
- 记账抽屉支持下拉关闭；有未保存内容时点 ✕ 会弹「放弃确认」
  （iOS 14 无法拦截下滑手势，若直接下滑关闭则视为放弃）。
- CSV 导出走系统分享面板（可存文件/发微信），文件为 UTF-8 BOM。
- 云同步服务端为 HTTP 明文，Info.plist 已放行 ATS（NSAllowsArbitraryLoads），
  后续若上 HTTPS 可移除该配置。

## 测试要点（Mac 上验证）

1. 新增支出/收入/转账 → 时光轴即时出现，配色：收入红、支出绿、转账蓝点中性色。
2. 统计 5 tab 切换；周期 tab 周/月/年聚合行双金额；点行弹明细，长按单笔编辑。
3. 资产：点 book 类账户看流水明细；点理财/房产调估值、关联账本。
4. 设置：登录（同 Android 账号）→ 立即同步 → 双端数据互通；
   注册新账号、退出登录、清空数据（云端一并清）。
5. 账本抽屉：切换/新建/重命名/删除；主题色 6 选 1，全局换肤。
