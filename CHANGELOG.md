# Changelog

本文件记录 **NewBot UGOS**（绿联 NAS 原生 UPK 应用）的版本变更，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## 版本号规则

应用版本号由 **三段版本号 + 构建号** 组成（如 `1.0.4.0002`）：

- **三段版本号**（`x.y.z`）**跟随上游 NewBot**（[zhukunpenglinyutong/newbot](https://github.com/zhukunpenglinyutong/newbot)）发布的版本号，便于与上游同步。上游升到 `1.0.5` 时，本应用的三段版本号随之变成 `1.0.5`。
- **构建号**（第 4 段，4 位）表示本仓库在同一个三段版本号下的第几次构建。本仓库的本地改动（UGOS 移植、启动修复、打包脚本等）只递增构建号，不再单独提升三段版本号。

因此同一个上游版本下可能出现 `1.0.4.0001`、`1.0.4.0002`、`1.0.4.0003` 等多个构建，它们对应上游 `1.0.4` 之上的不同本地修订。

> 桌面版 NewBot 的功能演进见 [thinkcodee/new-bot](https://github.com/thinkcodee/new-bot)（同步上游）与 [zhukunpenglinyutong/new-bot](https://github.com/zhukunpenglinyutong/new-bot)（原始仓库）。

## [1.0.6.0048] - 2027-01-02

### 同步

- **核对上游 `zhukunpenglinyutong/newbot`**（最新发布仍是 v1.0.5，main 停在 `ca5990f`，`codex/mobile-app` 分支落后 main 56 个提交、无新内容）。逐文件比对上游 v1.0.5 的 1285 个文件与本仓库：1268 个共有文件里只有 21 个内容不同，全部是 UGOS 适配（`main.tsx` 的 `VITE_UGNAS` 分支、`SettingsDialog` 的 NAS 页签、`biome.json` 的 override、`package.json` 的 `@ugreen-nas/core` 等），**上游功能没有遗漏**。
- **补齐同步时漏掉的上游文件**：
  - `docs/architecture.md`、`docs/conventions.md`、`docs/glossary.md`、`docs/performance.md`、`docs/mobile-distribution.md`、`docs/mobile-experience-plan.md`（上游的架构与编码规范文档，`conventions.test.ts` 的注释引用了它们）；
  - `docs/mobile.md` 更新到上游 1.0.5 的 1061 行版本（原为 45 行的旧稿）；
  - `.reports/` 下的桌面性能基线与代码质量评审记录，以及 `build/tray-win.png`；
  - `THIRD_PARTY_NOTICES.md` 补上上游新增的 **Android 原生库声明**（CameraX、ZXing Core、Kotlin coroutines）——本仓库包含 Flutter 手机端源码 `mobile/`，该声明适用。

## [1.0.6.0047] - 2027-01-02

### 修复

- **连接器添加 MCP 服务器报「无法保护或读取 MCP 配置」**：上游的 `mcpProtection` 会检查 `safeStorage.getSelectedStorageBackend()`，判断用的存储后端是不是明文的 `basic_text`；UGOS 后端把 `electron` 换成自己的兼容层，而这个兼容层的 `safeStorage` 没有这个方法，于是直接抛错，连接器完全不可用。现在补上该方法（UGOS 用应用私有密钥，不属于明文后端），MCP 配置能正常保存，并且密钥仍然加密落盘（文件里是 `encryptedMcp`，明文令牌不落盘）。
- **技能（Skill）点了没反应**：桌面版用系统的文件选择框挑技能文件夹，NAS 上没有这个对话框，上游的 `pickSkill` 只能取消。现在改为：
  - 后端在已授权目录里查找带 `SKILL.md` 的文件夹，前端弹出一个选择列表让用户挑；
  - 用户选中的路径交给后端记录，后端的文件对话框读走它，效果与用户在对话框里选了一次相同；
  - 提交的路径仍限制在已授权目录或应用数据目录内，越权路径返回 400。

### 测试

- 新增 `ugnas/backend/electron-shim.test.ts`（2 项），确认 `safeStorage` 的加密后端与加解密可用。
- `smoke-test.py` 增加连接器与技能两组用例：MCP 服务器可添加、可读回、配置已加密落盘；技能可从已授权目录列出、路径可提交、越权路径被拒，共 49 项全过。

## [1.0.6.0046] - 2027-01-02

### 修复

- **真机上授权目录仍然选不中**：绿联把授权目录做成软链 `shared/volume2/data/app/NewBot -> /volume2/data/app/NewBot`，链接目标是应用沙箱里的真实路径，与 `shared/` 自己的路径前缀完全不同。原来的安全校验比较 `realpath` 前缀，于是把**合法的授权目录误判成越权**，「设为工作空间」和手动填写都返回 `Not an authorized folder`。
  - 改成以「实际授权目录清单」为白名单：软链按链接目标、真实目录按自身比较，同时接受它下面的子目录；`shared/` 与应用数据目录之外的路径仍然拒绝。
  - 真机自检脚本改为动态解析 chunk 文件名（不再写死），避免每次构建都误判。

### 测试

- `smoke-test.py` 增加软链授权目录的场景（本地目录当链接目标），并覆盖「按相对路径选」「手动填软链目标绝对路径」「越权相对/绝对/未授权卷均被拒」，共 41 项全过。

## [1.0.6.0045] - 2027-01-02

### 修复

- **工作空间没法自动设置、授权目录显示成看不懂的名字**：绿联官方文档说授权目录会「软链」到应用安装目录的 `shared/` 下，但这台 NAS 实际是 **bind mount 的真实目录**，且保留了授权时的原路径层级（授权 `/volume2/data/app/NewBot` 后，`shared/` 下是 `volume2/data/app/NewBot`）。原先只按 `shared/` 的一层目录名列举，于是列表里只有 `volume2` 这种内部名，而且要手工点选、没有输入框。
  - 后端改为递归列举 `shared/` 下的授权目录（最多三层），只列最深的叶子目录，并同时给出**可读名称**与**真实绝对路径**；软链和真实目录两种挂载方式都支持。
  - 新增「手动指定目录」输入框：可以直接粘贴上面列出的路径，或它下面的子目录；应用仍只接受已授权目录范围内（`shared/` 或应用数据目录内）的路径，越权路径返回 400。
  - 「当前工作空间」改为读取配置里保存的路径，改完不用重启也能立刻看到新路径（实际生效仍需重启应用）。

### 说明

- 绿联应用中心里的授权入口名称各版本略有差异，本版文案按你截图里的「应用配置 → 可访问文件夹」来写。

## [1.0.6.0044] - 2027-01-02

### 修复

- **设置页标签被挤成竖排**：「数据」页把 NAS 的完整路径放在右侧控件栏（`/var/packages/com.personal.thinkcodee.newbot/data/data`），宽度超过了可用空间，左栏被压到只剩一个字宽，于是「数据目录」四个字竖着排成一行、整张卡片高度失控。
  - 布局组件 `SettingsRow` 加固：左栏 `flex-1` + `min-w-0`（可伸展、可收缩），右栏 `shrink` + `min-w-0`（自己收缩），整行 `flex-wrap`（放不下就换行而不是挤压标签）。
  - 路径改到左栏说明区显示（与上游桌面版一致），并加 `break-all` 正常折行；「NAS 与浏览器访问」页的工作空间路径、挂载根目录、访问口令说明同样处理。
  - 顺带修掉「备份与导出」「访问口令」两行把整段说明放右栏的同类隐患。

### 测试

- 新增 `src/settings/SettingsSection.test.tsx`（2 项）：断言造成竖排的那几条 CSS 约定（`flex-1` / `min-w-0` / `shrink` / `flex-wrap`）。jsdom 不做布局，所以断言的是类名契约；已双向验证——换成旧布局时测试会失败。
- 本地无头浏览器以 1180×820 桌面尺寸实测「数据」页与「NAS 与浏览器访问」页：所有标签均为单行（高 21-23px），长路径在左栏正常折行，竖排嫌疑元素为空。

## [1.0.6.0043] - 2027-01-02

### 修复

- **设置 → 数据 页出现红色 `getDataDir / getBackup is not available on UGOS`**：桌面版的数据目录迁移、自动备份与导出导入依赖 Electron 原生文件对话框，UGOS 没有装配这些 handler；而 UGOS bridge 的 Proxy 会把任何属性映射成 REST 调用，于是页面一打开就显示 404 报错，还留着点了必然失败的「打开 / 更改 / 导出 / 导入」按钮。
  - 数据目录在 NAS 上由**绿联应用中心分配并管理**（形如 `/volumeX/@appdata/<app_id>/data`），无需也不能在应用内更改。现在 UGOS 用专属的「数据」设置页只读展示真实数据目录与当前工作空间，并说明备份/迁移请走应用中心，不再显示无效按钮和报错。
  - 真正可配置的是**工作空间目录**：页面新增「去设置工作空间」直接跳到「NAS 与浏览器访问」页；需先在「应用中心 → 应用设置 → 目录授权」授权文件夹，再在设置页选一个作为工作空间，重启应用后生效。
  - `/api/ugnas/info` 增加 `dataDir` 字段；UGOS bridge 对 `getDataDir`、`getBackup` 给出本地降级实现，避免其它调用点再触发 404。

### 测试

- 新增 `src/ugnas/UgnasDataSettings.test.tsx`（2 项），`ugnasBridge.test.ts` 增加降级调用测试（共 4 项），`smoke-test.py` 增加 `dataDir` 校验（共 35 项）。
- 本地无头浏览器以 1280×900 桌面尺寸实测设置 → 数据：显示真实数据目录与工作空间路径、无 `not available on UGOS`、无「打开 / 更改」按钮，仅有「复制」和「去设置工作空间」。

## [1.0.6.0042] - 2027-01-01

### 修复

- **绿联 NAS 桌面原生窗口打开后一片空白**：上游 1.0.5 的 `App.tsx` 会读 `bridge.mobileAccess`（可选数据属性）来决定是否渲染新的设备管理入口；UGOS 的 bridge 用 Proxy 把任意属性都映射成 REST 方法，于是这个属性变成一个函数，`DeviceEntry` 被渲染，而它的 `bridge.subscribe` 并不存在，`useSubscription` 在渲染期抛 `TypeError: e is not a function`，React 卸载整棵树导致白屏。现在把 `mobileAccess` 在 UGOS bridge 上显式置为 `undefined`，符合「UGOS 有自己的手机端 UI、不用上游 WebSocket 配对通道」的设计。
- 入口补一层 `error` 兜底：渲染期异常时显示可读的应用名与错误原因，不再直接白屏。

### 测试

- 新增 `src/ugnas/ugnasBridge.test.ts`（3 项）。其中数据属性清单由 `AppBridge` 的类型计算得出并用 `satisfies` 约束：上游以后新增可选对象字段时，编译期就会提醒 UGOS 侧补上对应处理，避免同类白屏回归。
- 本地用无头浏览器以 1280×900 桌面尺寸复现并复验：修复前 `#root` 为空且抛出渲染异常，修复后桌面主界面完整渲染（侧栏、聊天、设置弹窗），无 JS 异常；手机尺寸分支保持正常。

## [1.0.6.0041] - 2027-01-01

### 修复

- **手机端一进聊天就报「Could not read the chat: expected number, received null」**：上游 1.0.5 的聊天分页 `historyPage(botId, before?)` 等接口带可选参数，Electron IPC 用结构化克隆能保留 `undefined`；UGOS 原生窗口走 REST，`JSON.stringify` 把参数数组里的 `undefined` 写成 `null`，后端 `z.number().int().positive().optional()` 不接受 null，首次读取聊天即失败。协议改为用 `$undefined` 标记可选参数，后端还原成 `undefined`；对象里本就会被 JSON 省略的 `undefined` 属性行为不变，真正的 `null` 仍按 null 传给需要它的接口（如可空的模型选择）。
- 同类可选参数一并覆盖，例如 `panel(botId, scope?)`；新增的 bridge 方法自动走同一条编码路径。

### 测试

- 新增 `src/ugnas/ugnasWire.test.ts`（5 项），覆盖可选参数、null、对象属性与附件字节的编码。
- `ugnas/scripts/smoke-test.py` 新增「可选参数按 Electron IPC 语义还原」分组（4 项），验证省略、显式参数与真正的 null 三种情形。

## [1.0.6.0040] - 2027-01-01

### 变更

- **同步上游 NewBot 1.0.5 的设备体系**：引入新的 `src/devices/`（设备管理、邀请与配对向导）、`src/guide/`、`shared/mobile*.ts`、移动端协议文档以及上游的顶层检查与文案；移除上游已删除的 `electron/devices.ts`、`electron/lanServer.ts`、`electron/pairing.ts`、`shared/devices.ts` 等旧实现。
- UGOS 仍走自己的 REST + SSE 协议（`shared/ugnasProtocol.ts`、`src/ugnas/ugnasWire.ts`），不依赖上游新增的 WebSocket 配对与 Flutter 手机 App 通道，因此 NAS 原生窗口的登录与鉴权行为不变。
- 恢复并适配手机端 UI（`src/PhoneApp.tsx`、`src/sidebar/PhoneBotList.tsx` 及所需的 `src/remote/*` 视图组件）到 1.0.5 的接口，手机端「模型服务」设置入口与桌面端设置里的「NAS 与浏览器访问」页重新接回。
- `VITE_UGNAS` 前端入口分支、`biome.json` 的 UGOS 覆盖规则、隐私与安全文档链接均按上游 1.0.5 的检查要求补齐。

### 修复

- **后端打包失败**：上游 1.0.5 把资料库预览改成 Electron 内本地打开，从 `electron/libraryResponses.ts` 删掉了 `libraryFileResponse`；UGOS 手机端仍通过 `/api/library/<path>` 取文件，打包时报 `MISSING_EXPORT`。该函数改为由 `ugnas/backend/libraryResponse.ts` 自行提供，不再改动或依赖上游文件。
- 资料库文件响应沿用原有的沙箱 CSP 与「只能在电脑上打开」提示，避免迁移后放宽文件预览权限。

## [1.0.6.0039] - 2027-01-01

### 修复

- **移动端配置模型服务报「Too small」**：手机端的欢迎引导在保存后去列模型服务可用模型，用的是「刚保存的账号」里已选的对话模型；没有默认模型的服务（DeepSeek 以外的所有厂商）此时对话模型还空着，传过去的账号 id 是空串，校验直接失败。引导页已移除，这条路径随之消失。
- 账号 id 校验失败时改为显示应用自己的提示，不再直接抛出 zod 的英文原文。

### 变更

- **不再拦在欢迎引导前**：打开应用直接进主界面。模型服务在应用内配置 —— 桌面端没有连上模型时会直接打开「设置 → 模型服务」，手机端在机器人列表右上角有设置按钮，列表上方也会提示还没有模型服务。助手团队随时可以从侧边栏添加，不必先走一遍引导。

## [1.0.6.0038] - 2027-01-01

### 新增

- `ugnas/scripts/gateway-probe.mjs`：实机自检脚本，在 NAS 上验证用户实际会走的路 —— 经网关免口令、模型服务能存能读能删（凭证加密的整条链路）。

### 文档

- 说明访问口令的作用范围：只保护浏览器直连的端口；经 UGOS 网关打开的桌面原生窗口、手机原生窗口由系统登录态鉴权。

## [1.0.6.0037] - 2027-01-01

### 修复

- **模型服务保存失败**：在 PC 浏览器、移动端和原生窗口里配置模型服务都报「Could not safely save model.bin，原文件已保留」。原因是 UGOS 的 `safeStorage` 兼容层把加密结果先转成 base64 字符串、再交给 `Buffer.concat`，后者只接受 Buffer，抛出的 `ERR_INVALID_ARG_TYPE` 被统一转成了这句提示。现在加密结果按字节拼装，保存与读回都正常。
- **原生窗口反复要求访问口令**：UGOS 网关在当前固件上不会把用户信息注入应用（转发时会剥掉 `Ugreen-Ttk`，也不会补 `Ugreen-User-ID`），所以请求无法被识别为已鉴权，原生窗口每次打开都要再输一次口令。改为按入口区分：**经 UGOS 网关的入口（桌面原生窗口、手机原生窗口、经网关的浏览器）由系统登录态鉴权，免口令**；只有面向局域网的浏览器直连端口才需要访问口令。

### 变更

- UGOS Core SDK 的接入校验从打包产物改为测源码（`src/ugnas/ugosSdk.test.ts`），不再依赖打包器把代码分到哪个 chunk。
- 冒烟测试接入 GitHub Actions，覆盖网关免口令与直连要口令这两条路径。

## [1.0.6.0036] - 2027-01-01

### 修复

- `ugnas/scripts/upk_install.sh` 改用 python3 合并 `config.json`：应用自带的 node 链接的是 glibc，在 alpine 容器里跑不起来，脚本会停在写版本之前。

## [1.0.6.0035] - 2027-01-01

### 新增

- `ugnas/scripts/upk_extract.py`：解包绿联 UPK（`UGREEN-PKG-FORMAT`：外层 gzip→tar，内层 XZ→tar），可先确认包里是什么再安装。
- `ugnas/scripts/upk_install.sh`：在容器里把 UPK 装进 `@appstore` —— 替换 `bin/` 与 `www/`，保留 UGOS 生成的符号链接（`cache`/`data`/`log`）与 `init.d`、`server.d`，并把 `config.json` 的版本更新为包里带的那一个。应用中心只接受应用 ID 安装，本地包走这条路。

## [1.0.6.0034] - 2027-01-01

### 修复

- 修复在 **UGOS 手机端原生窗口**打开应用时只显示「请先在电脑浏览器打开…完成模型服务配置与欢迎引导」的引导页、无法在手机上直接使用的问题。此前手机端走 `PhoneApp` 分支，而该分支没有模型配置与引导能力，只要尚未完成过引导就只能跳去桌面浏览器。
  - 新增 `src/ugnas/UgnasMobileSetup.tsx`：手机端原生窗口内的三步引导 —— 连接模型服务（填 API Key、选对话模型）、给主助手起名并告知称呼、挑选团队（也可跳过）。
  - 引导完成后把新助手写回侧边栏（`saveSidebar`），桌面端随即可见，两端共用同一份数据。
  - 浏览器直连（手机或其它设备访问 web 端口）走同一条路径，同样能在手机浏览器里完成配置，不必再开电脑。

### 变更

- README 改为上游约定的文件名（`README.md` 为英文、`README.zh-CN.md` 为中文），并补齐许可文件链接，修复仓库检查项。
- `src/ugnas/UgnasWebSettings.tsx` 的初始读取改用 `useReadOnMount`，`isPhoneLayout` 不再对外导出。

## [1.0.6.0033] - 2027-01-01

### 修复

- **安全修复**：浏览器直连端口对外监听时，之前会信任请求里的 `Ugreen-User-ID` / `Ugreen-Ttk` 头，任何人都能伪造它们绕过访问口令。现在只信任**来自回环地址**（127.0.0.1，即 UGOS 网关与应用同机）的请求头；web 端口上的伪造头一律无效，仍需口令登录。

## [1.0.6.0031] - 2027-01-01

### 修复

- 修复在 UGOS 桌面原生窗口打开时提示「NewBot 读取数据失败：Unauthorized」：系统网关只有在请求携带第三方令牌（`Ugreen-Ttk` 头）时才会校验并向后端注入用户信息，此前前端没有取令牌，导致所有 `/api/call/*` 请求被拒（401）。
  - 前端接入 [UGOS Core JS-SDK](https://www.npmjs.com/package/@ugreen-nas/core)：在宿主环境（`window.isClient`）下调用 `getThirdToken` 能力获取令牌，并随每个 API 请求发送；
  - 事件流（SSE）改为 `fetch` 流式读取，以便同样携带令牌头（`EventSource` 不支持自定义请求头）；
  - 令牌获取带 3 秒超时，宿主无响应时快速失败，不拖慢页面加载。
- 修正原生窗口的判定：不能依赖 `window.CloudWindow_`（SDK 在没有宿主时也会自己创建一个实例），改为依据宿主注入的 `window.isClient`，浏览器直连不会再被误判为原生窗口。

### 新增

- `ugnas/scripts/verify-sdk.mjs`：验证 SDK 接入（原生窗口能取到令牌、浏览器直连不取令牌），已接入 CI 构建流程。

## [1.0.6.0029] - 2027-01-01

### 修复

- 修复在 UGOS 桌面原生窗口打开时提示「NewBot 读取数据失败：Unauthorized」：系统网关只有在请求携带第三方令牌（`Ugreen-Ttk` 头）时才会校验并向后端注入用户信息，此前前端没有取令牌，导致所有 `/api/call/*` 请求被拒（401）。
  - 前端接入 [UGOS Core JS-SDK](https://www.npmjs.com/package/@ugreen-nas/core)：在宿主环境（`window.CloudWindow_` 存在）下调用 `getThirdToken` 能力获取令牌，并随每个 API 请求发送；
  - 事件流（SSE）改为 `fetch` 流式读取，以便同样携带令牌头（`EventSource` 不支持自定义请求头）；
  - 内置窗口与浏览器直连的区分改为以宿主注入的 `CloudWindow_` 为准，不再依赖 User-Agent 猜测。

## [1.0.6.0025] - 2027-01-01

### 变更

- **Web 浏览器访问改为默认关闭**：应用启动后不再监听浏览器直连端口，只有用户在「设置 → Web 浏览器访问」里打开开关才会开启；关闭后端口立即释放。该入口完全由应用自身管理，不依赖应用中心的参数。
- 「服务端口」可在设置页直接填写并应用：留空表示用系统自动分配的端口，填写 1-65535 则使用自定义端口（避免与其它服务冲突）；端口被占用时会给出提示而不是静默失败。开关与端口改动**立即生效，无需重启应用**。
- 移除应用中心的「开启 Web 浏览器访问」「Web 浏览器端口」两个安装参数，改由应用内设置统一管理。

## [1.0.6.0021] - 2027-01-01

### 新增

- 桌面端改为 **UGOS 原生窗口**打开（`open_type: inner`），不再跳浏览器；原生窗口由系统网关鉴权，**免访问口令**。
- 新增 **Web 浏览器访问**第二入口：手机或局域网其它设备可在浏览器直接打开（显示 IP、端口与访问地址，一键复制）。
- 设置 → **Web 浏览器访问**页面：查看/复制访问地址与局域网 IP、查看当前端口、查看已授权挂载目录、切换工作空间目录。
- 工作空间目录可改选为用户已授权的挂载目录（个人文件夹/共享文件夹），机器人直接在该目录读写；配置保存在 `ugnas-settings.json`，重启后生效。
- 应用设置新增 **Web 浏览器端口**（自定义端口，防与其它服务冲突）与 **开启 Web 浏览器访问**开关。

### 修复

- 修复浏览器登录后提示「无法连接应用服务」：原同源校验把 `Origin`（带协议与端口）与 Host 头做全字符串比较，而 UGOS 网关用 nginx `$host` 重写了 Host（不带端口），导致登录 POST 一律 403 `Same-origin only`。现改为只比较主机名（忽略协议与端口），跨主机请求仍会被拒绝。
- 移动端布局判定改为实时计算，窗口缩放或横竖屏切换后立即生效。

## [1.0.6.0014] - 2026-12-31

### 修复

- 修复应用安装后仍然无法启动的问题（`Cannot find module '.../bin/server.mjs'`）。应用启动后工作目录会被设为安装目录下的 `data` 子目录，`start_cmd` 中的相对路径按工作目录解析，导致 node 在 `data/bin/` 下找不到后端脚本。现改为使用 `/var/packages/{app_id}` 绝对路径。

### 变更

- 应用元信息中的「开发者」改为原作者 **Zhu Kunpeng**，「官网」链接指向原项目仓库 <https://github.com/zhukunpenglinyutong/newbot>（原先把 GitHub 地址直接写在「开发者」字段里）。
- 版本号规则调整：三段版本号跟随上游 NewBot 发布版本，本仓库的本地改动只递增第 4 段构建号（如 `1.0.4.0003`）。

## [1.0.4.0001] - 2026-12-31

### 修复

- 修复应用安装后无法启动的问题（systemd `203/EXEC`）：`start_cmd` 由 `#!/bin/sh` 包装脚本改为直接执行随包携带的 Node ELF 二进制。UGOS 应用沙箱默认只读映射 `/lib`、`/sys`、`/dev`，未声明 `SYSTEM.EXEC_SYSTEM_COMMAND` 时 `/bin/sh` 不可见，导致启动命令根本无法执行。
- 构建时使用 `patchelf` 将 amd64 Node 的 ELF 解释器从 `/lib64/ld-linux-x86-64.so.2` 调整到沙箱可见的 `/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2`（arm64 官方二进制原生为 `/lib/ld-linux-aarch64.so.1`，无需修改）。

## [1.0.4.0000] - 2026-12-31

### 新增

- 首个可安装版本：提供 amd64 / arm64 双架构 UPK 安装包。
- 同源 HTTP/SSE 后端，复用 NewBot 的 handlers / harness / store，`/api/call/*` 提供全量 AppBridge RPC，`/api/events` 提供事件推送。
- PC 端完整版界面与手机端精简版界面自动切换，支持局域网与 UGREENlink 远程访问。
- 可选「访问口令」保护：登录后换取 HttpOnly 会话 Cookie（有效期 7 天）。
- GitHub Actions 自动构建双架构 UPK、源码压缩包与 SHA-256 校验文件，并发布 GitHub Release；Release 说明由 `CHANGELOG.md` 自动生成。

### 已知限制

- `open_type: tab` 模式下无法使用 UGOS 桌面 JS-SDK 鉴权，访问口令由应用自行实现。
- 原生文件选择对话框、桌面通知与自动更新在 NAS 上不可用，升级由绿联应用中心管理。
