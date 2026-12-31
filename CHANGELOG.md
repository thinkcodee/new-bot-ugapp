# Changelog

本文件记录 **NewBot UGOS**（绿联 NAS 原生 UPK 应用）的版本变更，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## 版本号规则

应用版本号由 **三段版本号 + 构建号** 组成（如 `1.0.4.0002`）：

- **三段版本号**（`x.y.z`）**跟随上游 NewBot**（[zhukunpenglinyutong/newbot](https://github.com/zhukunpenglinyutong/newbot)）发布的版本号，便于与上游同步。上游升到 `1.0.5` 时，本应用的三段版本号随之变成 `1.0.5`。
- **构建号**（第 4 段，4 位）表示本仓库在同一个三段版本号下的第几次构建。本仓库的本地改动（UGOS 移植、启动修复、打包脚本等）只递增构建号，不再单独提升三段版本号。

因此同一个上游版本下可能出现 `1.0.4.0001`、`1.0.4.0002`、`1.0.4.0003` 等多个构建，它们对应上游 `1.0.4` 之上的不同本地修订。

> 桌面版 NewBot 的功能演进见 [thinkcodee/new-bot](https://github.com/thinkcodee/new-bot)（同步上游）与 [zhukunpenglinyutong/new-bot](https://github.com/zhukunpenglinyutong/new-bot)（原始仓库）。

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
