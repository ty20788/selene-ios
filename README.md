# selene for iOS

> 泡泡视频 / selene 的 iOS 版：和 Android 2.16 同一份自绘 SPA（`Selene/app.html`）+ 原生 WKWebView 桥。
> iOS 15.0+，SwiftUI + UIKit/WebKit，纯原生零第三方依赖。
>
> **当前状态**：2.16 (build 18) 已在 GitHub Actions `macos-latest` 编译通过；已发布 **unsigned 预览 IPA**：
> Release `ios-v2.16` / `selene-2.16.ipa`（503,014 字节）。App 内 `ios-update.json` 和 `altstore.json` 都指向它。
> **已签名 IPA 还没产出**：仓库里没有 Apple Developer 证书 / provisioning profile（Actions secrets 为空），
> 需要按下面「签名」一节填好 5 个 secrets，再跑 `ios-signed-release`，它会自动替换同一 Release 的 IPA 以及
> `ios-update.json` / `altstore.json` / `ios/manifest.plist`。签名前的预览包只能用 AltStore / SideStore /
> Sideloadly / Xcode 重签安装。

## 目录

```
selene-ios/
├── Selene.xcodeproj/project.pbxproj        最小 Xcode 工程（iOS 15+，SwiftUI）
├── Selene/
│   ├── SeleneApp.swift                     @main App
│   ├── AppModel.swift                      WKWebView + JS 桥 + 隐藏 WebView + 本机媒体代理 + 本地库 + 更新
│   ├── Views.swift                         SwiftUI 容器 + 验证/站点登录 WKWebView 覆盖层
│   ├── Info.plist                          2.16 (build 18)、后台音频、ATS、本地网络
│   ├── bridge_shim.js                      window.NA 的 WKWebView 版（postMessage → 原生）
│   ├── app.html                            Android 2.16 同一份页面
│   ├── Assets.xcassets/AppIcon.appiconset  1024 图标
│   └── extract_*.js                        与 Android 同一份页面抽取脚本
├── ios/icon.png                            AltStore 源用的图标
├── ios-update.json                         iOS 更新清单（App 启动检查，raw main）
├── altstore.json                           AltStore 源（侧载用户自动更新）
├── .github/workflows/ios-ipa.yml           未签名 IPA 构建（编译验证 / Artifacts）
├── .github/workflows/ios-signed.yml        签名 IPA + GitHub Release + 自动更新清单（需 Apple secrets）
├── scripts/build_ipa.sh                    本机未签名 IPA
└── ios/manifest.plist                      签名工作流生成的 OTA 清单（Ad Hoc / Enterprise 用）
```

## 2.16 iOS 功能

和 Android 2.16 是同一份 app.html，因此功能同步：

| 功能 | iOS 实现 |
|---|---|
| 视频 / 漫画 / ASMR / 本地库 UI | 同一份 app.html（`loadFileURL` 打包在 Bundle） |
| 内嵌隐藏 WebView 抓 hanime1 / 18comic / iwara / asmr.one（API 走 `callAsyncJavaScript` fetch） | `hmWeb` / `jmWeb` / `apiWeb` + `extract_*.js` |
| 辅助站自动补全（页面里 `NA.auxHttp`） | `AppModel.auxHttp` → URLSession，白名单 + JSON/base64 回传 `__NA.onAux` |
| 辅助站音频 / m3u8 需要 Referer、Range | `LocalMediaServer`（Network.framework `NWListener`）在 `127.0.0.1` 起媒体代理：`/m?u=`、`/stream.m3u8?u=`（m3u8 URI 重写）、`/local?u=`；`NA.mediaUrl` 在 shim 里拼本地代理 URL |
| 本地库选文件夹 + 音频/字幕 + 自定义排序 | `UIDocumentPickerViewController` 选文件夹 → 递归扫描音频/字幕（时长走 AVURLAsset）→ 存 security-scoped bookmark → 文件用 `ioslocal://<folderID>/<base64url(rel)>` 当 token；`NA.pickLocalFolder` / `__NA.onLocalFolder` |
| 本地音频流式播放 + Range | `/local` 代理读文件并转发 Range；`NA.localMediaUrl` 拼 URL |
| 本地字幕读取（页面同步调 `NA.readLocalBase64`） | shim 用同步 XHR 读 `/local?u=` 拿原始字节再 base64 |
| 播放进度记忆（amPos / amLast） | 和 Android 同一份 JS；本地文件冷启动由 bookmark 重建 `/local` URL |
| 站内登录 | `NA.siteLogin` → SwiftUI LoginView 覆盖层 WKWebView；完成后 `__NA.onSiteLogin`；cookie 计数注入 `window.__COOKIE_INFO` |
| 云同步（GitHub） | `NA.syncHttp` → URLSession + Bearer token → `__NA.onSync` |
| 后台音频 | `AVAudioSession.playback` + `UIBackgroundModes=audio` |
| 检查更新 | 启动后自动请求 `ios-update.json`（也可在 我的 → 检查更新）；`NA.downloadApk` 在 iOS 变成：App Store/TestFlight/`itms-services` 链接直接打开，`.ipa` 下载后分享到 AltStore/文件；`ipaUrl`/`otaManifestUrl`/`appStoreUrl`/`testFlightUrl` 优先级处理 |
| 站点验证（Cloudflare） | 同原来的 VerifyView 覆盖层 |

> iOS 上没有"系统返回键"；手势返回交给 WKWebView 的 `allowsBackForwardNavigationGestures`（SPA 的 hash 历史），页面内 `goBackView` 正常。

## 签名（必须有 Apple 开发者证书）

**iOS 和 Android 不一样：装到真机 / 上架 / 自动更新都必须用 Apple 签发的证书 + Provisioning Profile，不能像 APK 那样随便自签。**
当前 GitHub 仓库里没有 Apple 证书（`actions/secrets` 为空），所以这里没办法直接产出可安装的**已签名 IPA** —— 需要主人提供下面 5 个 Apple 开发者信息，填进仓库 Secrets 后跑 `ios-signed-release` 即可。

### 需要准备的 Apple 资产

1. Apple Developer Program 账号（个人 $99/年；Ad Hoc 最多 100 台 UDID，Enterprise $299/年）
2. 在 developer.apple.com 创建 App ID：`com.bluebubble.selene`（或你自己的 Bundle ID）
3. 创建 Distribution 证书（Apple Distribution / iPhone Distribution），从钥匙串导出 `.p12` 并设密码
4. 按分发方式创建一个 Provisioning Profile：
   - **Ad Hoc**（推荐给自用 + 朋友设备 OTA 更新；要把设备 UDID 加进 profile）
   - 或 **App Store**（长期推送更新，需要过审；TestFlight 用 App Store profile）
   - 或 **Enterprise**（$299/年，内部大规模 OTA）
5. 记下 Team ID 和 Provisioning Profile 的准确名字

### 填到仓库 Secrets（Settings → Secrets and variables → Actions）

| Secret | 内容 |
|---|---|
| `IOS_CERT_P12_BASE64` | `.p12` 的 base64（`base64 -w0 cert.p12` 或 PowerShell `[Convert]::ToBase64String([IO.File]::ReadAllBytes(...))`） |
| `IOS_CERT_PASSWORD` | `.p12` 密码 |
| `IOS_PROFILE_BASE64` | `.mobileprovision` 的 base64 |
| `IOS_TEAM_ID` | Apple Team ID（10 位） |
| `IOS_PROFILE_SPECIFIER` | Profile 名字（精确匹配） |
| `IOS_BUNDLE_ID`（可选 secret） | 默认 `com.bluebubble.selene` |
| `APPSTORE_API_KEY_ID` / `APPSTORE_ISSUER_ID` / `APPSTORE_API_KEY_BASE64`（可选） | 只在 `export_method=app-store` 时自动上传 App Store Connect 用（App Store Connect API Key `.p8`） |

### 发一个签名版本

Actions → `ios-signed-release` → Run workflow：

- `version`: 例如 `2.16`
- `build`: 整数，必须比旧版大，例如 `18`
- `export_method`: `ad-hoc` / `app-store` / `enterprise` / `development`
- `notes`: 更新说明
- `appstore_url`: 可空；有 App Store 页面就填，App 检查更新会直接跳商店
- `testflight_url`: 可空；TestFlight 邀请链接

工作流会：

1. 导入证书 / profile，`xcodebuild archive` + `-exportArchive` 产出签名 IPA（失败会明确报哪一步，不会假装成功）；
2. 建 Release `ios-v<version>` 并上传 `selene-<version>.ipa`；
3. 自动写：
   - `ios-update.json`：App 启动检查更新（`ipaUrl` / `otaManifestUrl` / `appStoreUrl` / `testFlightUrl` 按优先级）
   - `altstore.json`：AltStore 源，侧载用户加一次源以后自动收到新版本
   - `ios/manifest.plist`：`ad-hoc` / `enterprise` 时的 OTA manifest（`itms-services`）
4. 当 `export_method=app-store` 且提供了 App Store Connect API 密钥时，自动上传构建到 App Store Connect（之后在 App Store Connect 提审 / TestFlight 分发）。

这样就可以持续推送更新了：

- **App Store**：用户在 App Store 自动更新；App 内「检查更新」跳商店页
- **TestFlight**：测试者通过 TestFlight 自动更新（清单里的 `testFlightUrl`）
- **Ad Hoc / Enterprise**：App 启动检查 `ios-update.json` → 弹更新 → 原生打开 `itms-services://...` 直接 OTA 装签名 IPA（设备 UDID 必须在 profile 里）
- **AltStore / SideStore**：加 `altstore.json` 源自动更新（AltStore 用你的 Apple ID 重签）

### 不签名 / 本机调试

- 没有证书也可以先试编译：`ios-ipa.yml`（workflow_dispatch）会产 Artifact `selene-unsigned-ipa`；本机 Mac 上跑 `bash scripts/build_ipa.sh`。未签名 IPA 只能 AltStore/Sideloadly/SideStore 用 Apple ID 重签，或者 Xcode 选真机 Run（免费账号 7 天）。
- Xcode 自动签名：打开 `Selene.xcodeproj`，Signing & Capabilities 选你的 Team，Bundle ID 改成你自己的。

## 注意 / 已知差异

- Windows 上没有 macOS / Xcode，本工程是在 GitHub Actions `macos-latest` 上编译验证的（见 Actions → build-ipa）。
- WKWebView 不允许页面直接读 App 沙盒外文件；本地库用 security-scoped bookmark + `127.0.0.1` 代理解决，首次选文件夹会弹系统授权。
- 远程音频经 `/m` 代理整段下载后响应（Range 会转给上游）；特别大的音频建议只用 Range 请求。本地文件按 64KB 分块流式返回。
- iOS 没有「系统返回键」，手势返回走 WKWebView 历史。
- 移除正在播放的本地专辑会停掉音频并清 `amLast`（与 Android 同逻辑）。
