# NewBot 手机端分发与更新方案

iPhone 的 [TestFlight 公开邀请](https://testflight.apple.com/join/cmEG8mfk)已通过外测审核。Android 已开放[官网下载](https://www.newbot.app/m/android/)，签名 APK 由 [GitHub Releases](https://github.com/zhukunpenglinyutong/newbot/releases) 提供。Mac 负责展示入口和配对。手机可以脱离 Mac 完成安装、检查和升级。实际构建和分发记录以[手机端交接表](mobile.md#交接表)为准。

## 用户会经历什么

| 场景 | iPhone | Android |
| --- | --- | --- |
| 首次安装 | 用相机扫 Mac 上的下载码，安装 Apple 的 TestFlight，回到邀请页，加入测试并安装 NewBot | 用相机扫下载码，在官网核对系统、架构、版本和大小，下载并打开 APK，按系统提示安装 |
| 第一次连 Mac | 在 NewBot 里打开「这台手机 → 连接电脑 → 扫描二维码」。用新的两分钟邀请配对，在 Mac 核对六码并选择授权 | 同左 |
| 日常更新 | TestFlight 通知或自动更新。也可在 TestFlight 中选 NewBot，点「更新」 | 第 30 号起默认自动检查。看到新版说明后点「立即更新」，按系统提示确认安装。也可在「设置 → NewBot → 更新记录」手动检查或关闭自动检查 |
| 更新后 | 正常原位升级重新打开原应用，沿用原有数据和配对。若授权已撤销，仍须重新配对 | 同左。签名冲突时保留旧版，先核对渠道 |

Mac 在「设备」左下保留单行「下载 App」入口。未配对时先展示下载页。选择手机系统后，只显示对应的下载码、简短安装提示和「已安装，去配对」。后续更新在手机上完成。配对页单独生成一次性邀请，邀请内容不经过下载站。

## 热更新的边界

| 改了什么 | 如何送达 | 生效时间 |
| --- | --- | --- |
| 邀请名额说明、下载地址、网页安装帮助 | 在自有服务器更新对应页面 | 下次打开或重新验证页面时 |
| App 内的更新说明、维护通知 | 如有需要，iOS 和 Android 共用只读的、版本化的纯文本清单，客户端只在内置位置展示 | 下次成功刷新后 |
| Flutter 页面、Dart 逻辑、原生插件、权限、存储迁移 | 从同一源码分别构建，iOS 发 TestFlight，Android 发新版签名 APK | 安装新构建、重新打开后 |
| Mac 能力变化 | Mac 独立发版，手机按现有协议和授权使用兼容能力 | 重新协商能力后 |

**首版只做内容刷新和整包更新。** Flutter 的 [Hot Reload](https://docs.flutter.dev/tools/hot-reload) 只用于调试。TestFlight 同样适用 [Apple 审核指南 2.2、2.5.2](https://developer.apple.com/app-store/review/guidelines/)，尤其要避免下载会引入或改变功能的代码。远端文本不能变成脚本、任意页面、深链、模型指令或权限开关。任何更新都不能自动扩大 Bot 范围或打开电脑执行。

如果确有大量紧急 Dart 修复，可以另行评估 [Shorebird](https://docs.shorebird.dev/code-push/faq/)。须先发布带对应运行时的基础包，再针对各平台、各基础版本分别构建和验证补丁。原生代码、原生插件变更和 Flutter 引擎升级仍需新包。引入前另审分发合规、补丁托管、故障回退和依赖成本。本期不接入。

## iPhone 通过 TestFlight 邀请

1. 确定长期维护的 Apple Developer 团队、App Store Connect 应用和 Bundle ID。当前 [Xcode 工程](../mobile/ios/Runner.xcodeproj/project.pbxproj) 使用开发标识。为 Runner 和 DecisionActivity 扩展分别配置分发签名，两者显示版本与构建号一致。使用正式归档，开发 IPA 和描述文件不对外分发。
2. 上传新构建并填写测试说明、反馈邮箱和审核信息。先建内部组验包，再建外部组。希望普通用户扫码参加时，采用**外部测试的公开邀请链接**。首个外测构建通过 Beta App Review 后开放，后续构建以 App Store Connect 的审核和分组可用状态为准。[Apple 外测流程](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
3. Mac 下载码默认指向 Apple 公开邀请。官网在 `/docs/start/#mobile` 提供「安装 TestFlight」和「加入测试」。前者打开 [Apple 的 TestFlight 下载页](https://apps.apple.com/app/testflight/id899247664)，后者使用 Apple 生成的真实邀请链接。网页不检测是否安装了 TestFlight。已安装者直接加入，未安装者获取后回到网页。公开链接可转发，若需限定名单，改用邮件邀请，页面只提示查看邀请邮件。
4. 每次发版把新构建分给相应测试组，在已加入的手机上确认可见。已加入者直接在 TestFlight 更新，或在其中为 NewBot 开启自动更新。手机「更新记录」提供指引，避免用统一版本清单推断每名测试者可见的构建。满员时停止拉新，已加入者仍可查看自己的可用构建。
5. 每个构建从上传起最多可测试 90 天。建议在剩 21 天和 7 天时提醒发布负责人检查替代构建。过期后旧版无法打开，恢复入口必须在 TestFlight 和网页上也能找到。此时请用户安装可用构建或等候新构建，不要求删除旧应用。[Apple 测试与更新说明](https://testflight.apple.com/)

## Android 通过 GitHub Releases 分发

**安装身份。** [Android 工程](../mobile/android/app/build.gradle.kts)从第 28 号起用 `app.newbot.mobile`，面向 Android 8.0 及以上的 ARM64 手机。旧开发版 `com.nengyongbot.dev.new_bot_mobile` 可并存，保留原数据。新应用需要重新配置和配对。后续使用同一应用 ID 和同一发行密钥，递增构建号。首次公开前将加密密钥库和口令分别离线备份并验证可恢复。[Android 更新规则](https://developer.android.com/google/play/app-updates)及[开发者验证](https://developer.android.com/developer-verification)

### 本机打包

在已配置 Flutter、Android SDK、Node 和发行签名的 Mac 上，从仓库根目录执行。示例仅在本机生成文件，复用已有输出目录会停止。

```sh
bash mobile/tool/release_android.sh 0.1.0 30 '默认自动检查更新，支持在应用内下载新版。' 'NewBot now checks for updates by default and lets you download new versions in the app.'
```

[打包脚本](../mobile/tool/release_android.sh)在临时目录构建当前工作区的手机源码，包含未提交改动。它从系统钥匙串读取口令，经管道交给 `apksigner`。脚本核对应用 ID、版本、权限、架构、签名证书和对齐。输出目录 `mobile/build/delivery/android-v0.1.0-b30/` 在 Git 忽略范围内，执行 `flutter clean` 前另存要保留的产物。

- `NewBot-0.1.0-30-arm64.apk` 是给测试者的签名包。
- `android.json` 是从该 APK 生成的官网候选清单，含实际大小和 SHA-256。仅在对应 APK 可下载并完成回读校验后启用。

### 对外开放

1. 先核对本机签名包和准备发布的源码提交一致，完成安装与覆盖测试。经发布授权后，在项目的 [GitHub Releases](https://github.com/zhukunpenglinyutong/newbot/releases) 创建独立预发布，标签 `android-v0.1.0-b30` 指向该提交，勾选 Pre-release，关闭 Latest。仅将上述 APK 拖入附件。公开仓库的预发布对任何人可见。不要把 APK 放入 Git，也不要触发桌面端的发版流程。
2. 从 GitHub 下载原文件核对 SHA-256，再将官网独立仓库的 `reader/android.json` 替换为同包清单。预览、部署并核实 `https://www.newbot.app/m/android/` 与 `/m/android/v1/latest.json`。网页从版本、构建号生成固定仓库的下载链接。Mac 默认生成指向官网页面的 Android 下载码，配置见[设备窗口](mobile.md#mac-设备窗口)。
3. 暂停时将官网清单改回 `{"schema":1,"channel":"android-direct","available":false}` 并重新部署。暂停不会撤掉已公开的 GitHub 附件，需要时单独撤下。恢复分发使用更高的构建号，保留原有应用和数据。

### 更新检查

- [AndroidUpdates](../mobile/lib/runtime/android_updates.dart) 仅读取 `https://www.newbot.app/m/android/v1/latest.json`，超时 10 秒，最多 16 KiB，拒绝重定向。只发 GET，网站可看到 IP 地址。不发送聊天、配对信息或设备标识符。
- 自动检查默认开启，保留用户明确关闭的选择。开启、启动或返回前台时触发，24 小时内至多自动请求一次，含失败和重启。发现新版时弹窗展示版本和更新说明。点「稍后再说」后同一构建不再自动弹窗，仍可在「更新记录」手动更新。
- `newbot/phone` 的 `androidBuild` 返回系统版本、ARM64 支持情况和数值构建号。用户点「立即更新」后，`installAndroidUpdate` 按版本和构建号从项目的 GitHub Releases 下载 APK，校验文件大小、SHA-256、包名、版本和签名。官网和 GitHub 可分别看到相应请求的 IP 地址。
- 校验通过后，Android 可能要求允许来自 NewBot 的安装请求（`REQUEST_INSTALL_PACKAGES`）。用户仍须在系统窗口确认安装。失败时可重试或通过 `openAndroidDownload` 打开固定的[官网下载页](https://www.newbot.app/m/android/)。旧版可直接覆盖，无需卸载。[Android 官网分发说明](https://developer.android.com/distribute/marketing-tools/alternative-distribution)
- 登录、配对和跨设备协议保持独立。iOS 使用 TestFlight 的更新机制。

## 发布顺序和故障恢复

- **公共检查**　保留[现有 CI](../.github/workflows/mobile.yml)的格式、分析、测试及包检查。手机独立发包，记录源码提交、平台构建号、兼容协议和数据迁移结果。签名及发布只在授权的发行环境执行，与桌面 `v版本号` 的流程隔离。
- **iOS**　[检查主程序与扩展](../mobile/tool/check_release.sh)，归档后经内部组、外部组分批放量。故障时停止有问题的测试构建，提供更高构建号的修复版。确认旧数据库能迁移，不能只依赖切回旧包。
- **Android**　先跑包内容检查，再用 [apksigner](https://developer.android.com/tools/apksigner) 的 `verify --verbose --print-certs` 验证最终 APK，核对预期签名证书、包名、构建号和 ABI。上传后从实际下载路径回读并比对产物摘要，真机覆盖安装通过后再原子切换清单。故障时设为不可用并撤下异常包，已升级用户等更高构建号的修复包。
- **Mac 兼容**　当前[手机请求](../mobile/lib/pairing/protocol.dart)提供协议 7 至 1，[握手结构](../shared/mobile.ts)未提供手机应用版本与分发渠道。Mac 不凭设备名判定更新。涉及协议时先交付兼容的 Mac，再分别推送手机包。只限制不兼容的操作，其他电脑和手机本地功能照常使用。详见[独立更新](mobile.md#独立更新)。

## 上线前验收

- iPhone 新用户未装和已装 TestFlight 两条路径，验证外测邀请、满员、过期、手动更新和自动更新。至少在一个真实外测账号上确认新构建可见。
- Android 核对首装、关闭自动检查、同一构建延后不重弹、手动更新、拒绝安装来源、下载中断后重试、同签名覆盖、签名或摘要不符、错误架构、版本相同、较旧清单、服务暂停和网络失败。安装中取消应能继续使用旧版。
- 两端从上一个真实发行构建原位升级，核对本地数据库、草稿、模型设置、配对、局域网和 Tailscale 独立授权、未完成任务收据。升级后不能新增权限或重复委托任务。
- 核对两个下载码可长期使用且不会发起配对。断开下载站后已装手机仍能配对和使用。手机端与旧 Mac、新 Mac 分别测试。公开前替换演示值，确认下载页、隐私说明、反馈入口和关闭分发的流程。
