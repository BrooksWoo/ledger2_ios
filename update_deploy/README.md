# 拾光记账 iOS 应用内更新部署说明

App 已内置「检查更新」功能（设置页 + 启动静默检查）。它从一个固定地址读取 `update.json`，
发现新版本就弹出提示，点「立即更新」会调起巨魔（TrollStore）自动下载 IPA 并覆盖安装，
bundle id 不变，账本数据保留。

## 一、要放两个文件到服务器

服务器是你的 Spring Boot（对外 `http://118.25.45.185:8083`），静态资源默认放在 jar 内的
`src/main/resources/static/` 目录，对外访问路径是根 `/`。

| 文件 | 放到服务器哪里 | 对外访问地址 |
|---|---|---|
| `update.json` | `static/update.json` | `http://118.25.45.185:8083/update.json` |
| `ShiguangLedger_unsigned.ipa` | `static/ShiguangLedger_unsigned.ipa` | `http://118.25.45.185:8083/ShiguangLedger_unsigned.ipa` |

> 如果你的服务器对外还有 `/ledger` 前缀（nginx 反代），那就在设置页「更新地址」里
> 手动填完整地址：`http://118.25.45.185:8083/ledger/update.json`，不用改代码。

## 二、放文件的两种方式（任选其一）

### 方式 A：重新打 jar（需重新部署一次）
把这两个文件放进 `ledger2_api/src/main/resources/static/`，
重新打包并部署 jar。**只需这一次**，以后更新只换文件、不用再动 jar（见下）。

### 方式 B：jar 外部静态目录（推荐，一次配置后不用重打包）
Spring Boot 支持从 jar 同级的 `static/` 目录读静态文件。在服务器上：
1. 在 jar 所在目录新建 `static/` 文件夹
2. 把这俩文件放进去
3. 在 `application.yml` 增加（如果方式 A 已打包可跳过）：
   ```yaml
   spring:
     web:
       resources:
         static-locations: classpath:/static/,file:./static/
   ```
   改完后重启一次服务。

## 三、以后每次发版（关键，只需 3 步）

1. Codemagic 重跑「拾光记账 - 未签名 IPA」，下载新的 `ShiguangLedger_unsigned.ipa`
2. 把新 IPA 覆盖上传到服务器的 `static/` 目录（同名替换）
3. 编辑服务器上的 `update.json`，把版本号改大：
   ```json
   {
     "version": "1.2",
     "build": 3,
     "ipa": "http://118.25.45.185:8083/ShiguangLedger_unsigned.ipa",
     "notes": "本次更新说明"
   }
   ```
   - `version`：比当前大即可（当前 1.0）。改 UI 用 1.1、1.2……只要比手机上那版大就会提示
   - `build`：整数，递增（当前 1 → 2 → 3）
   - `ipa`：IPA 的完整直链（一般固定不变）
   - `notes`：更新说明，会显示在弹窗里

手机上点「我的 → 检查更新」（或启动时自动提示）→「立即更新」→ 跳转到巨魔 → 点安装，几秒完成。

## 四、首次准备（手机端，仅一次）

1. 打开 TrollStore（巨魔）→ Settings → 打开 **URL Scheme Enabled**（不打开无法从 App 跳转安装）
2. 确认已装 Persistence Helper（选的「提示」App），防止重启后失效

## 五、版本号对照

| 版本 | build | 说明 |
|---|---|---|
| 1.0 | 1 | 当前已装版本（带图标、门禁、改密） |
| 1.1 | 2 | 加入应用内检查更新（本次） |

> 注意：App 里读的版本号来自 Xcode 工程的 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`。
> 本次已在工程里升到 1.1 / 2，与 `update.json` 对应。以后每次发版记得同步升这两处，
> 否则即使装了新版，App 仍显示旧版本号。
