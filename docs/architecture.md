# 桌面架构与发版

各层职责和依赖方向见[目录](../AGENTS.md#目录)，引入新技术前先看[依赖](../AGENTS.md#依赖)。接入手机前先看[交接表](mobile.md#交接表)，核对连接能力和授权。

## 启动

一个应用目录同时只让一个实例打开。装好的应用和开发的应用各有各的 profile，Electron 的单实例锁看不见对方；再开一个会直接提示并退出（`electron/homeLock.ts`），否则后开的会把前一个正在跑的任务当成中断，结论也交不回来。

从 Nengyong Bot 升级时，`electron/prepareHome.ts` 在打开数据库和启动例行任务前处理迁移。默认应用目录从 `~/.nengyongbot` 迁到 `~/.new-bot`，校验后原目录留在 `~/.new-bot.before-upgrade`。用户通过环境变量指定的应用目录和移到外部的数据目录在原位升级。新旧应用目录都有数据时由用户选择，不合并。

迁移后 `~/.nengyongbot` 是一个标记文件，防止 beta.1–8 误建空库。只有 `electron/upgradeRecord.ts` 识别的内容才表示已迁移。产品名去掉空格后沿用原标记、应用目录、Electron profile 和加密身份。macOS 自 `1.0.4` 起打包为 `NewBot.app`，主程序和显示名都用 `NewBot`（`APP_NAME`）。应用内更新可能保留 `New Bot.app` 的旧路径。手动安装时，`electron/previousInstallation.ts` 识别同一安装目录中的旧应用，用户明确同意后重新核对再移到废纸篓。Dock 由用户管理。

## 技术选型

| 用途 | 选型 |
| --- | --- |
| 桌面壳 | Electron：主进程 + preload |
| 界面 | React + TypeScript |
| 构建 | Vite：渲染进程 `vite.config.ts`，主进程 `vite.electron.config.ts` |
| 样式 | Tailwind CSS，token 在 `src/index.css` 的 `@theme` |
| 动画 | motion |
| 模型 | Vercel AI SDK（`ai`）：Chat Completions 用 `@ai-sdk/openai-compatible`，DeepSeek 单独用 `@ai-sdk/deepseek` 回传 `reasoning_content`。Responses 用 `@ai-sdk/openai`，Messages 用 `@ai-sdk/anthropic`，各自处理流式事件和多步工具调用 |
| MCP | `@ai-sdk/mcp`：连本机（stdio）与远程（HTTP）的 MCP 服务，工具直接交给 AI SDK |
| 存储 | SQLite：Node 内置的 `node:sqlite`，不加原生依赖 |
| 边界解析 | zod |
| 定时 | croner：解析 5 段 cron、按 IANA 时区算下次运行（含夏令时），平台没有 |
| Markdown | react-markdown + remark-gfm + remark-cjk-friendly（CommonMark 的强调规则遇到中文标点会失效，`**「词」**后` 不加粗） |
| 自动更新 | electron-updater：从 GitHub Releases 下载新版本、退出时安装（Electron 自带的 autoUpdater 不支持 NSIS 安装包和 Linux） |
| 格式与 lint | Biome |
| 测试 | Vitest + Testing Library（jsdom） |

版本以 `package.json` 为准。换掉或新增其中一项，先过「依赖」一节。

## 边界与错误

- **外部数据进门时用 zod 解析一次，进门后信任类型。** 门有五扇：IPC 入参、工具入参、localStorage、数据库与磁盘上的 JSON、网络响应。

  ```ts
  // Bad
  const raw = JSON.parse(text) as Partial<HarnessState>

  // Good
  const state = HarnessState.parse(JSON.parse(text))
  ```

- **出错就在源头 `throw new Error('用户看得懂的原因')`。** 只在边界接：IPC handler、工具执行器、界面事件处理。工具失败一律 throw，不返回 `{ error }`。
- **不吞错误。** 空 `catch` 要有一行注释说明为什么可以忽略。渲染进程的错误要显示给用户，不能只进 console。不写 `console.log`（Biome 会拦）。
- **安全线只进不退：**
  - 窗口保持 `contextIsolation` + `sandbox`；preload 每条 IPC 消息暴露一个方法，不暴露 `ipcRenderer`。
  - 渲染进程、模型输出、网页内容都当不可信输入。
  - 渲染进程递进来的路径（附件协议、打开资料库文件）出不了资料库，用 `workspace.resolve`；`fetch_url` 进不了内网；Markdown 不渲染原始 HTML 和远程图片（资料库里的图片走附件协议显示）。Bot 的文件工具、命令工具（`run_command`，任务里用 shell 执行命令，工作目录是资料库）、coding agent 和 MCP 服务是用户给的本机能力，能读写资料库之外，不受这一条约束。
  - API Key 只进系统钥匙串，不回传渲染进程。
  - 独立手机 App 访问默认关。Mac 只在用户开启后监听选定的局域网私有 IPv4（HTTPS 4318）。有远程邀请或启用的远程授权时才可另行监听已核实的本机 Tailscale IPv4（同端口），仅接受 Tailscale 节点列表内的来源，禁止远程配对。检查来源地址和 Host，拒绝携带 Origin 或 Cookie 的请求。只允许协议列出的方法和消息，逐次验证对应入口的凭据、Bot 范围和所需权限，新增操作默认不开放。

## 发版

- **升版本号的那次改动，同时在 `src/settings/releases.ts` 最前面写上这个版本的更新记录**：一句标题，几条亮点（每条配一张图或一段几秒的动图，放 `src/settings/releases/<版本>/`，用 WebP），再列其他改进。`conventions.test.ts` 会拦。
- 动图同时给一张静图（`still`），系统设了减少动态效果时显示它。

发版前可在项目内手动调用 `$newbot-release-review` 审查本版变更。审查不会触发发布。发布验收仍遵守[性能目标与验收规则](performance.md)。
