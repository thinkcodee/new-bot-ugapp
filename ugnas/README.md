# NewBot for UGOS（绿联 NAS 原生应用）

本仓库（`thinkcodee/new-bot-ugapp`）独立发布 NewBot 的绿联 NAS 原生 UPK 应用，支持 **amd64 / arm64 双架构**与 **PC 端 / 手机端**访问；上游 NewBot 同步仍在 `thinkcodee/new-bot` 仓库进行。
移植代码集中在 `ugnas/` 与 `src/ugnas/`，对上游 Electron 源码仅改动 `src/main.tsx` 一个分支，便于持续合并上游更新。

## 架构

```
UGOS 网关 (proxy_path: api, UGREENlink 远程访问)
   ├── www/                     # rootfs_common/www：Vite 构建的 React 前端
   │     ├── 宽屏 -> App         # PC 完整版（含设置、资料库、定时任务）
   │     └── 窄屏 -> PhoneApp    # 手机端精简版
   │           └── 未完成引导 -> UgnasMobileSetup   # 手机端自己配置模型服务并组建团队
   └── /api/* -> 127.0.0.1:$APP_HTTP_PORT
         ├── GET/POST /api/auth/*      # 访问口令登录、会话查询与登出
         ├── POST /api/call/<method>   # AppBridge 全量 RPC
         ├── GET  /api/events          # SSE 事件流
         ├── GET  /api/attachment|app|library/*
         └── start_cmd: /var/packages/{app_id}/bin/node /var/packages/{app_id}/bin/server.mjs
```

- 目录结构遵循官方打包规范：`rootfs_common/` 放 `icon.png` 与 `www/`，`rootfs_amd64/`、`rootfs_arm64/` 各自放 `bin/node`、`bin/server.mjs`（权限 0755）。
- `start_cmd` 直接启动随包附带的 `bin/node` ELF 二进制，**不能**经过 `#!/bin/sh` 包装脚本：UGOS 应用沙箱默认只映射 `/lib`、`/sys`、`/dev`，未声明 `SYSTEM.EXEC_SYSTEM_COMMAND` 时 `/bin/sh` 不可访问，会导致 systemd 报 `203/EXEC`。
- `start_cmd` 必须写**绝对路径**（`/var/packages/{app_id}` 是安装目录的软链接）：应用启动后工作目录会被设为安装目录下的 `data` 子目录，相对路径会按工作目录解析，导致 node 报 `Cannot find module '.../bin/server.mjs'`。
- 后端复用上游 `electron/handlers.ts`、`harness/*`、`shared/*`；构建时用 rolldown alias 将 `electron` / `electron-updater` 替换为 `ugnas/backend/*-shim.ts`，因此上游核心逻辑无需 fork 修改。
- `safeStorage` 兼容层使用 `UGAPP_DATA_DIR/.credential.key`（AES-256-GCM，0600）保护模型服务 API Key。
- `project.yaml` 使用 `dynamic_port`（系统分配 `APP_HTTP_PORT`）+ `proxy_path: api` + `open_type: inner`：桌面与手机都在 UGOS 的原生窗口内打开，由系统网关鉴权。
- `inner` 模式可以用 UGOS Core 的 `getThirdToken`：前端取到 `Ugreen-Ttk` 令牌随每个请求带上，网关校验通过后向后端注入 `Ugreen-User-*`，因此**原生窗口免访问口令**。
- 浏览器直连走单独的 `web` 端口（默认关闭，用户在设置页按需开启并可自定义端口），这条路径没有宿主能力，需要访问口令 + HttpOnly Cookie。
- 后端只在**来自回环地址**的请求上信任网关注入的头：web 端口监听 `0.0.0.0`，任何人都能伪造 `Ugreen-User-ID` / `Ugreen-Ttk`，不加这层判断就能绕过口令。

## 构建（Debian 12 / GitHub Actions）

官方要求用于安装测试或上架的 UPK 在 **Linux（Debian 12）** 上打包，以保证 Unix 文件权限正确。本仓库的 `.github/workflows/build-upk.yml` 已在 `debian:12` 容器中自动完成构建，推送 `main`、打 `v*` 标签或手动触发 `Build UGOS UPK` 后，产出：

- `amd64_*.upk` 与 `arm64_*.upk` 双架构安装包
- `new-bot-ugapp-<version>-<build>-src.tar.gz` 源码压缩包
- 每个产物的 `.sha256` 与 `SHA256SUMS.txt` 校验文件

打标签或手动勾选 Publish Release 时会自动创建/更新 GitHub Release 并附上全部产物；每次运行也会上传 Actions Artifacts。
同一 `version` 下再次打包必须递增 `BUILD`（默认取 GitHub Run Number，可在手动触发时指定）。

本地 Debian 12 复现：

```bash
# 1. 安装 ugcli（https://developer.ugnas.com/cn/doc/tools/ugcli）
curl -fsSL https://osswaf.ugnas.com/pro/ugcli/download/ugcli-v1.1.0.31-linux-amd64 -o /usr/local/bin/ugcli
chmod +x /usr/local/bin/ugcli

# 2. 构建（自动完成后端打包、前端构建、双架构 Node 24 运行时下载、校验与打包）
cd new-bot-ugapp
BUILD=1 ./ugnas/scripts/build.sh
```

产物：`ugnas/build_dir/pkgs/upk/{amd64,arm64}_nasync_com.personal.thinkcodee.newbot_1.0.4.0001.upk`

在 macOS 上执行 `build.sh` 会完成构建与 `ugcli check`，但跳过 `ugcli pack`。

## 设备安装测试

1. 登录绿联云开发者中心 →「设备签名申请」，提交设备管理员用户名、设备序列号与**内置网卡 1** 的 MAC 地址。
2. 下载授权文件，重命名为 `ugdev.sig`，放到设备管理员用户的 `个人文件夹/ugdev.sig`（不要放子目录）。
3. UGOS 1.16.0.0000+ 还需在「应用中心 > 设置 > 应用开发设置」点击**授权**完成整机授权。
4. 在应用中心手动安装与设备架构匹配的 `.upk`（x86_64 NAS 用 amd64，ARM NAS 用 arm64）。
5. 打开应用：桌面点图标在 UGOS 内以独立窗口打开；手机端用 UGOS 手机客户端打开。两者都在原生窗口内运行，**免访问口令**。
6. 首次使用会进入引导：连接模型服务（填自己的 API Key）、给主助手起名、挑选团队。**PC 端与手机端都能独立完成**，不必换到另一台设备。
7. 若需要用浏览器访问，在应用内「设置 → Web 浏览器访问」打开开关（默认关闭，立即生效），可自定义端口；此后浏览器首次打开需输入访问口令，登录状态通过 `HttpOnly` Cookie 保持 7 天。脚本调用也可继续携带 `X-Ugnas-Token` 请求头。

日志：`/var/packages/com.personal.thinkcodee.newbot/log/com.personal.thinkcodee.newbot.log`

## 实机自检

`ugnas/scripts/gateway-probe.mjs` 在 NAS 上跑一遍用户实际会走的路：经网关免口令、模型服务能存能读能删（凭证加密的整条链路）。

```bash
# 应用已安装并运行，在容器里跑（挂载 @appstore 以便用应用自带的 node）
node gateway-probe.mjs [网关端口]   # 端口默认 10023
```

`ugnas/scripts/smoke-test.py` 是本地跑的端到端测试：网关入口免口令、浏览器直连要口令、伪造网关头绕不过口令、工作空间切换、优雅退出。CI 里也会跑。

## 本地安装（不走应用中心）

绿联应用中心只接受**应用 ID** 安装，本地 `.upk` 文件装不进去（`unc app install` 也不收路径或 URL）。要用本地文件更新设备，走容器落文件：

```bash
# 1. 解包，确认里面是想要的内容（需要 python3）
python3 ugnas/scripts/upk_extract.py \
  amd64_nasync_com.personal.thinkcodee.newbot_1.0.6.0034.upk /tmp/upk-out

# 2. 把 UPK 与解包脚本放到 NAS 上
unc file upload ./amd64_nasync_com.personal.thinkcodee.newbot_1.0.6.0034.upk /volume2/Downloads/
unc file upload ./ugnas/scripts/upk_extract.py /volume3/docker/compose/upkinstall/

# 3. 用一个 debian 容器执行安装（容器内需要 python3；debian:12 自带）
#    挂载 /volume3/@appstore 到 /appstore，脚本会替换 bin/ 与 www/，
#    保留 UGOS 生成的符号链接（cache/data/log）与 init.d、server.d，
#    并把 config.json 的版本更新为 UPK 里带的那一个。
unc app stop com.personal.thinkcodee.newbot --yes
# sh /work/install.sh <app_id> <upk 路径> <解包脚本路径>

# 4. 启动
unc app start com.personal.thinkcodee.newbot --yes
```

`ugnas/scripts/upk_install.sh` 就是第 3 步的脚本。

**注意**：应用中心自己的数据库里记的还是旧版本（它不读 `config.json`），所以「应用中心 → 应用信息」显示的版本可能与实际安装的文件不一致；文件本身是新的。真正用应用中心更新时不会有这个落差。

## 已知限制与注意事项

- 浏览器直连不经过 UGOS 网关，因此那条路径需要访问口令：口令通过 `project.yaml` 的 `parameters` 配置并注入 `UGNAS_ACCESS_TOKEN` 环境变量，未配置时不对应用内数据做口令校验，请按需设置。会话 Cookie 因局域网可能使用 HTTP 访问而未加 `Secure` 标志，仅建议在可信局域网或 UGREENlink HTTPS 入口下使用。
- 原生文件选择对话框（`pickChatImage`、`pickSkill`）、桌面通知与 Electron 自动更新在 NAS 上不可用；应用升级由绿联应用中心管理。
- 手机端以 `PhoneApp` 呈现（窄屏自动切换），模型服务配置与欢迎引导可在手机端完成；资料库、定时任务与连接器等完整设置仍需在 PC 端使用。
- 数据存放在 `UGAPP_DATA_DIR`（即 `/volumeN/@appdata/com.personal.thinkcodee.newbot`），包含 NewBot 的 `app.db`、`data/library` 与凭证密钥；卸载应用会删除该目录，请提前导出备份。
