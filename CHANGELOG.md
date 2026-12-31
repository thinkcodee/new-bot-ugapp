# Changelog

本文件记录 **NewBot UGOS**（绿联 NAS 原生 UPK 应用）的版本变更，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

> 注意：本仓库的版本号只描述 **UGOS 原生应用包**（UPK）。桌面上游 NewBot 的功能演进见 [thinkcodee/new-bot](https://github.com/thinkcodee/new-bot) 与 [zhukunpenglinyutong/new-bot](https://github.com/zhukunpenglinyutong/new-bot)。

## [1.0.6] - 2026-12-31

### 变更

- 应用元信息中的「开发者」改为原作者 **Zhu Kunpeng**（<https://github.com/zhukunpenglinyutong/newbot>），不再显示移植者账号。

## [1.0.5] - 2026-12-31

### 修复

- 修复应用安装后无法启动的问题（systemd `203/EXEC`）：`start_cmd` 由 `#!/bin/sh` 包装脚本改为直接执行随包携带的 Node ELF 二进制。UGOS 应用沙箱默认只读映射 `/lib`、`/sys`、`/dev`，未声明 `SYSTEM.EXEC_SYSTEM_COMMAND` 时 `/bin/sh` 不可见，导致启动命令根本无法执行。
- 构建时使用 `patchelf` 将 amd64 Node 的 ELF 解释器从 `/lib64/ld-linux-x86-64.so.2` 调整到沙箱可见的 `/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2`（arm64 官方二进制原生为 `/lib/ld-linux-aarch64.so.1`，无需修改）。

## [1.0.4] - 2026-12-31

### 新增

- 首个可安装版本：提供 amd64 / arm64 双架构 UPK 安装包。
- 同源 HTTP/SSE 后端，复用 NewBot 的 handlers / harness / store，`/api/call/*` 提供全量 AppBridge RPC，`/api/events` 提供事件推送。
- PC 端完整版界面与手机端精简版界面自动切换，支持局域网与 UGREENlink 远程访问。
- 可选「访问口令」保护：登录后换取 HttpOnly 会话 Cookie（有效期 7 天）。
- GitHub Actions 自动构建双架构 UPK、源码压缩包与 SHA-256 校验文件，并发布 GitHub Release。

### 已知限制

- `open_type: tab` 模式下无法使用 UGOS 桌面 JS-SDK 鉴权，访问口令由应用自行实现。
- 原生文件选择对话框、桌面通知与自动更新在 NAS 上不可用，升级由绿联应用中心管理。

[1.0.6]: https://github.com/thinkcodee/new-bot-ugapp/releases/tag/v1.0.6
[1.0.5]: https://github.com/thinkcodee/new-bot-ugapp/releases/tag/v1.0.5
[1.0.4]: https://github.com/thinkcodee/new-bot-ugapp/releases/tag/v1.0.4
