# selene for iOS

> 泡泡视频 / selene 的 iOS 版：同一个自绘 SPA（`Selene/app.html`）+ 原生 WKWebView 桥。
> 未在真机 / 模拟器上编译过（没有 macOS 环境），按 Swift / WebKit API 写的「理论可用」版。

## 目录

```
selene-ios/
├── Selene.xcodeproj/project.pbxproj    最小 Xcode 工程（iOS 15+，SwiftUI）
└── Selene/
    ├── SeleneApp.swift                 @main App
    ├── AppModel.swift                  核心：WKWebView + 隐藏 WebView + JS 桥 + 下载/更新/后台音频
    ├── Views.swift                     SwiftUI 容器 + 验证页
    ├── Info.plist                      UIBackgroundModes=audio、ATS 放行
    ├── bridge_shim.js                  window.NA 的 WKWebView 版实现（postMessage 到原生）
    ├── app.html                        与 Android 同一份自绘界面（四源 / 播放器 / 字幕 / 音量超频…）
    └── extract_*.js                    与 Android 同一份页面抽取脚本
```

## 怎么跑

1. 用 Xcode 14 以上打开 `Selene.xcodeproj`（或新建一个 iOS App 工程，把 `Selene/` 下所有文件加进去，
   Info.plist 用里面的那份，Deployment Target 设 15.0+）。
2. 填上自己的 Development Team / Bundle Identifier（默认 `com.bluebubble.selene`）。
3. 运行。首次加载 `app.html`（打包在 Bundle 里）。

## 和 Android 的对应关系

| Android | iOS 实现 |
|---|---|
| `web.addJavascriptInterface(new AppBridge, "NA")` | `bridge_shim.js` + `WKScriptMessageHandler("na")`，`kvGet` 走预注入的 `window.__KV` 保持同步 |
| 隐藏 WebView 开 hanime1/18comic 页面 → evaluateJavascript 抽取 | `hmWeb` / `jmWeb`（WKWebView，桌面 UA）→ `evaluateJavaScript(extract_*.js)` 拿 JSON 字符串 |
| 隐藏 WebView 在 iwara / asmr 源里 fetch | `apiWeb.loadHTMLString(baseURL: 站点源)` → `callAsyncJavaScript` fetch（iOS 14+）→ `iwDone` |
| `onPageFinished / onReceivedError` | `WKNavigationDelegate`（`NavHook`） |
| 本地 KV | `UserDefaults` 里的 `selene_kv` 字典 |
| 前台 Service 后台播放 | `AVAudioSession` `.playback` + `Info.plist UIBackgroundModes=audio`（WebView 媒体在后台继续） |
| 下载 / 更新包 | `URLSession.downloadTask` 落到 `Documents/Downloads`，完成后弹分享面板（iOS 不能直接装 APK，所以 iOS 版的更新是「下载 + 分享」） |
| verify 页（Cloudflare） | SwiftUI 覆盖层里的验证 WKWebView，同样用桌面 UA，关掉后 `onVerify()` 强制刷新 |
| 云端更新清单 | 同 `update.json` 格式，`CFBundleVersion` 当 versionCode |

## 打 IPA（这台 Windows 机器上打不了，要用 macOS）

这台 Windows 没有 swiftc / xcodebuild，也没有 macOS 的 iOS SDK，所以真正的 `.ipa` 得在 mac 上出。
已经准备好了两种一键方式：

**A. GitHub Actions（不用自己有 Mac）**
1. 把 `selene-ios/` 整个推到 GitHub 仓库；
2. 进仓库 Actions → `build-ipa` → Run workflow（或打 `v*` tag 触发）；
3. 跑完在 Artifacts 下载 `selene-unsigned-ipa` → 里面是 `selene-unsigned.ipa`。

**B. 自己的 Mac**
```bash
cd selene-ios
bash scripts/build_ipa.sh
# 产出 selene-unsigned.ipa
```

**装到 iPhone**：未签名 IPA 需要 AltStore / Sideloadly / SideStore（用你的 Apple ID 重签，免费账号 7 天续签），
或在受支持的旧系统上用 TrollStore；或者直接在 Xcode 里选真机 Run（免费开发者账号即可）。

## 注意（理论版已知差异）

- 未编译验证；若 Xcode 报 Swift 小错误（例如 `callAsyncJavaScript` 签名差异），按提示改一下即可。
- iOS 不允许 App 自己安装更新包：点「下载更新」只会把文件下下来并弹出分享。
- WKWebView 没有 `onShowFileChooser` 概念：`<input type=file>` 选字幕由系统原生支持（iOS 14+）。
- 全屏播放走 WebKit 原生全屏（旋转/画中画由系统处理）。
- Cloudflare 验证：验证页和隐藏 WebView 共用 `websiteDataStore = .default()` 与同一个 UA。
