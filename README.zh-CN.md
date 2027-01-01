<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/illustrations/01-hero-zh-dark.webp" />
  <img alt="NewBot 界面示意：侧边栏分组列出 Bot 团队，主 Bot 分派任务" src="./assets/illustrations/01-hero-zh-light.webp" />
</picture>

---

<div align="center">

<img width="120" alt="NewBot icon" src="./build/icon-1024.png" />

# NewBot for UGREEN NAS

**运行在绿联 NAS 上的 AI 助手团队 —— PC 端与手机端均可打开，支持 amd64 / arm64 双架构**

[![Release](https://img.shields.io/github/v/release/thinkcodee/new-bot-ugapp?label=release)](https://github.com/thinkcodee/new-bot-ugapp/releases)
[![Build UGOS UPK](https://img.shields.io/github/actions/workflow/status/thinkcodee/new-bot-ugapp/build-upk.yml?branch=main&label=build)](https://github.com/thinkcodee/new-bot-ugapp/actions/workflows/build-upk.yml)
[![UGOS](https://img.shields.io/badge/UGOS-1.18%2B-blue)](#安装到绿联-nas)
[![Arch](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-green)](#下载与校验)

简体中文 · [English](./README.md)

[特性](#特性) · [下载与校验](#下载与校验) · [安装到绿联 nas](#安装到绿联-nas) · [首次使用](#首次使用) · [构建与发布](#构建与发布) · [已知限制](#已知限制) · [致谢与许可](#致谢与许可)

</div>

本仓库是 [NewBot](https://github.com/zhukunpenglinyutong/new-bot) 的**绿联 NAS 原生 UPK 应用**发布仓库，应用 ID 为 `com.personal.thinkcodee.newbot`。上游 NewBot 的同步仍在 [thinkcodee/new-bot](https://github.com/thinkcodee/new-bot) 进行；本仓库专注于通过 GitHub Actions 生成可安装到 UGOS 设备的双架构 UPK、源码压缩包及 SHA-256 校验文件。

## 特性

- **NewBot 核心能力**：主 Bot 接活分派，其他 Bot 各管一摊；支持后台任务、定时任务、可复用 Flow、小应用、资料库与多种模型服务。
- **UGOS 原生 UPK**：遵循绿联 UPK 规范，使用系统动态端口（`APP_HTTP_PORT`）与网关代理（`proxy_path: api`），兼容 UGREENlink 远程访问。
- **桌面原生窗口**：桌面点击图标在 UGOS 桌面内以独立窗口打开（`open_type: inner`），由系统网关鉴权，**无需访问口令**。
- **Web 浏览器访问**（可选，**默认关闭**）：需要时在「设置 → Web 浏览器访问」打开开关，手机或其它设备即可在浏览器直连（显示 IP、端口与访问地址），访问需口令；端口可自定义。
- **双架构**：同时构建 `amd64`（x86_64 NAS）与 `arm64`（ARM NAS），每个包自带对应架构的 Node.js 24 运行时，不依赖设备额外安装环境。
- **PC 端 + 手机端**：宽屏打开完整版 `App`（含设置、资料库等），窄屏自动切换手机版 `PhoneApp`，两端共用同一份数据。
- **访问口令保护**（可选）：只作用于浏览器直连端口 —— 在应用设置中配置访问口令后，手机或其它设备用浏览器直连需要登录，会话以 `HttpOnly` Cookie 保持 7 天。经 UGOS 网关打开（桌面原生窗口、手机原生窗口）由系统登录态鉴权，无需口令。
- **自定义工作空间目录**：可授权个人文件夹/共享文件夹给应用，并在设置中把工作空间切到该目录。
- **数据留在本地 NAS**：对话、资料库与 API Key 加密凭证均存放在 `UGAPP_DATA_DIR`。

## 下载与校验

从 [Releases](https://github.com/thinkcodee/new-bot-ugapp/releases/latest) 下载与设备架构匹配的文件：

| 文件 | 说明 |
| --- | --- |
| `amd64_nasync_com.personal.thinkcodee.newbot_<版本>.upk` | x86_64 架构 NAS 安装包 |
| `arm64_nasync_com.personal.thinkcodee.newbot_<版本>.upk` | ARM64 架构 NAS 安装包 |
| `new-bot-ugapp-<版本>-<build>-src.tar.gz` | 对应版本的完整源码压缩包 |
| `*.sha256` / `SHA256SUMS.txt` | 各文件单独的 SHA-256 值与汇总清单 |

下载后建议先校验完整性（将待校验文件与 `SHA256SUMS.txt` 放在同一目录）：

```bash
sha256sum -c SHA256SUMS.txt
```

> 不确定设备架构时，可在绿联 NAS「控制面板 > 关于本机」查看 CPU 架构；x86_64 选 `amd64`，ARM 选 `arm64`。

## 安装到绿联 NAS

1. 登录[绿联云开发者中心](https://developer.ugnas.com/)，进入「设备签名申请」，提交设备管理员用户名、设备序列号与**内置网卡 1** 的 MAC 地址（可在「控制面板 > 关于本机」查询）。
2. 申请通过后下载授权文件，重命名为 `ugdev.sig`，放到设备管理员用户的 `个人文件夹/ugdev.sig`（不要放在子目录）。
3. UGOS 1.16.0.0000 及以上还需在「应用中心 > 设置 > 应用开发设置」点击**授权**，完成整机授权。
4. 在「应用中心」手动安装与架构匹配的 `.upk` 包；本应用要求 UGOS `1.18.0.0000` 及以上。

## 首次使用

1. **桌面端**：在 UGOS 桌面点击 NewBot 图标，会在桌面内以独立窗口打开（免口令）。
2. **手机端**：用 UGOS 手机客户端打开；或在手机浏览器访问「设置 → Web 浏览器访问」里显示的 `http://<NAS IP>:<端口>`（需要访问口令）。
3. **首次使用**：应用会引导你连接模型服务（填入自己的 API Key）、给主助手起名并组建团队。PC 端与手机端都能独立完成这一步，不必换到另一台设备。
4. 如需口令保护，在「应用中心 → 应用设置 → 访问口令」中设置并重启应用；此后浏览器打开需输入口令。
5. **Web 浏览器访问**默认关闭：需要时在应用内「设置 → Web 浏览器访问」打开开关（立即生效），并可在同一页填写「服务端口」自定义端口（留空则由系统自动分配）；端口被占用会提示换一个。
6. **自定义工作空间**：先在「应用中心 → 应用设置」授权个人文件夹或共享文件夹，再在应用内「设置 → Web 浏览器访问 → 已授权目录」中选一个设为工作空间（重启生效）。
7. 应用日志位于 `/var/packages/com.personal.thinkcodee.newbot/log/com.personal.thinkcodee.newbot.log`，数据目录为 `/volumeN/@appdata/com.personal.thinkcodee.newbot`。

## 构建与发布

GitHub Actions 工作流 [`.github/workflows/build-upk.yml`](./.github/workflows/build-upk.yml) 在绿联官方要求的 **Debian 12** 容器中自动构建并发布：

- 触发方式：推送 `main`、推送 `v*` 标签，或在 Actions 页面手动运行 `Build UGOS UPK (amd64 + arm64)`（可指定 build 号、勾选发布 Release）。
- 构建内容：后端打包 + 前端构建 + 双架构 Node.js 24 运行时 + `ugcli check` / `ugcli pack` + 源码 `tar.gz` + 每个产物的 `.sha256` 与 `SHA256SUMS.txt`。
- 推送 `v*` 标签时会把 `ugnas/project.yaml` 的 `version` 同步为标签版本号，并自动创建/更新 GitHub Release；每次运行同时上传 Actions Artifacts。
- Release 说明由 [`CHANGELOG.md`](./CHANGELOG.md) 中对应版本的段落自动生成，无需手工维护发布文案。

### 版本号规则

安装包版本号为 `x.y.z.b` 四段（如 `1.0.4.0003`）：

- **三段版本号 `x.y.z` 跟随上游 NewBot**（[zhukunpenglinyutong/newbot](https://github.com/zhukunpenglinyutong/newbot)）发布的版本号，上游升级后本应用自动跟随，便于同步。
- **第 4 段 `b` 是本地构建号**：本仓库相对上游的改动（UGOS 移植、启动修复、打包脚本等）只递增构建号，不再单独提升三段版本号。

同一上游版本下的多个本地修订会呈现为 `1.0.4.0001`、`1.0.4.0002`、`1.0.4.0003`；若本仓库已发布的版本号高于上游（例如上游尚未更新），则保持已发布的高版本号以确保设备端可以覆盖升级。

本地 Debian 12 复现构建：

```bash
curl -fsSL https://osswaf.ugnas.com/pro/ugcli/download/ugcli-v1.1.0.31-linux-amd64 -o /usr/local/bin/ugcli
chmod +x /usr/local/bin/ugcli
BUILD=1 ./ugnas/scripts/build.sh
```

移植架构、目录结构与运行时细节见 [ugnas/README.md](./ugnas/README.md)。

## 已知限制

- 访问口令只保护**浏览器直连**的端口（监听 0.0.0.0，面向整个局域网）；经 UGOS 网关的入口由系统登录态鉴权，免口令。直连端口未设置口令时不对应用内数据做校验，建议在可信网络或 UGREENlink HTTPS 入口下使用。
- 原生文件选择对话框、桌面通知与 Electron 自动更新在 NAS 上不可用；应用升级通过绿联应用中心或本仓库 Releases 完成。
- 手机端以 `PhoneApp` 呈现（窄屏自动切换），可直接完成模型服务配置与欢迎引导；资料库、定时任务与连接器等完整设置仍需在 PC 端使用。
- 卸载应用会删除 `UGAPP_DATA_DIR`，请提前备份对话与资料库数据。

## 致谢与许可

- 基于 [Zhu Kunpeng 的 NewBot](https://github.com/zhukunpenglinyutong/new-bot) 移植，上游同步版本见 [thinkcodee/new-bot](https://github.com/thinkcodee/new-bot)。
- 绿联 UPK 规范与 `ugcli` 参考[绿联云应用开发者文档](https://developer.ugnas.com/cn/doc/backend/quick-start/prepare)。
- 许可条款见 [LICENSE](LICENSE)（NewBot Community License 1.0）：个人使用、内部部署与内部定制免费；以产品或服务形式对外提供需先取得[书面商业授权](COMMERCIAL.md)。商标说明见 [TRADEMARKS.md](TRADEMARKS.md)，第三方声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，联网与数据保留见[隐私说明](PRIVACY.zh-CN.md)，安全问题请[私密报告](SECURITY.md)，许可条款详解见[中文说明](docs/licenseGuide.zh-CN.md)与[英文说明](docs/licenseGuide.md)。
