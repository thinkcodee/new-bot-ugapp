<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/illustrations/01-hero-en-dark.webp" />
  <img alt="NewBot screenshot: a team of bots in the sidebar with a background task on the island" src="./assets/illustrations/01-hero-en-light.webp" />
</picture>

---

<div align="center">

<img width="120" alt="NewBot icon" src="./build/icon-1024.png" />

# NewBot for UGREEN NAS

**A team of AI assistants running on your UGREEN NAS — desktop and mobile ready, built for amd64 and arm64**

[![Release](https://img.shields.io/github/v/release/thinkcodee/new-bot-ugapp?label=release)](https://github.com/thinkcodee/new-bot-ugapp/releases)
[![Build UGOS UPK](https://img.shields.io/github/actions/workflow/status/thinkcodee/new-bot-ugapp/build-upk.yml?branch=main&label=build)](https://github.com/thinkcodee/new-bot-ugapp/actions/workflows/build-upk.yml)
[![UGOS](https://img.shields.io/badge/UGOS-1.18%2B-blue)](#install-on-ugreen-nas)
[![Arch](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-green)](#download-and-verify)

English · [简体中文](./README.zh-CN.md)

[Features](#features) · [Download and verify](#download-and-verify) · [Install on UGREEN NAS](#install-on-ugreen-nas) · [First run](#first-run) · [Build and release](#build-and-release) · [Known limitations](#known-limitations) · [Credits and license](#credits-and-license)

</div>

This repository publishes the **native UGOS UPK application** of [NewBot](https://github.com/zhukunpenglinyutong/new-bot) (app ID `com.personal.thinkcodee.newbot`). Upstream syncing continues in [thinkcodee/new-bot](https://github.com/thinkcodee/new-bot); this repository focuses on producing dual-architecture UPK packages, source archives and SHA-256 checksums via GitHub Actions.

## Features

- **NewBot core**: a main bot delegates to a team of single-purpose bots, with background tasks, scheduled routines, reusable flows, mini apps, a library and many model providers.
- **Native UPK for UGOS**: follows the official UPK spec with a dynamic port (`APP_HTTP_PORT`) and gateway proxy (`proxy_path: api`), compatible with UGREENlink remote access.
- **Both architectures**: builds `amd64` (x86_64 NAS) and `arm64` (ARM NAS), each bundling its own Node.js 24 runtime — nothing extra to install on the NAS.
- **Desktop + mobile**: wide screens load the full `App`, narrow screens load `PhoneApp`, both sharing the same data.
- **Optional access password**: it guards the direct browser port only — configure a password in the app settings and a phone or another device has to log in when it opens the app in a browser (the session lives in an `HttpOnly` cookie). The UGOS gateway authenticates the desktop and phone native windows with the system login, so they need no password.
- **Data stays on your NAS**: chats, library files and encrypted API credentials live under `UGAPP_DATA_DIR`.

## Download and verify

Get the matching package from [Releases](https://github.com/thinkcodee/new-bot-ugapp/releases/latest):

| File | Description |
| --- | --- |
| `amd64_nasync_com.personal.thinkcodee.newbot_<version>.upk` | x86_64 NAS package |
| `arm64_nasync_com.personal.thinkcodee.newbot_<version>.upk` | ARM64 NAS package |
| `new-bot-ugapp-<version>-<build>-src.tar.gz` | Source archive for that release |
| `*.sha256` / `SHA256SUMS.txt` | Per-file SHA-256 checksums and summary |

Verify integrity before installing (put the downloaded files and `SHA256SUMS.txt` in the same directory):

```bash
sha256sum -c SHA256SUMS.txt
```

> Check your NAS CPU architecture in **Control Panel > About**; use `amd64` for x86_64 and `arm64` for ARM.

## Install on UGREEN NAS

1. Sign in to the [UGREEN Developer Center](https://developer.ugnas.com/) and open **Device Signature Application**. Submit the admin username, device serial number and **built-in NIC 1 MAC address** (found in **Control Panel > About**).
2. Once approved, download the license file, rename it to `ugdev.sig`, and place it in the admin user's `个人文件夹/ugdev.sig` (not in a subfolder).
3. On UGOS 1.16.0.0000+, also authorize the whole device under **App Center > Settings > App Development Settings**.
4. Install the `.upk` matching your architecture from **App Center**. UGOS `1.18.0.0000` or newer is required.

## First run

1. Open the app from the desktop or a browser on PC; on mobile, open it through the UGOS mobile app or UGREENlink. Both share the same data.
2. On first run the app walks you through connecting a model service (your own provider API key), naming your main assistant and picking a team. You can finish this on PC or on the phone — no need to switch devices.
3. Optionally set an access password under **App Center → App Settings → Access Password**, then restart the app.
4. Logs: `/var/packages/com.personal.thinkcodee.newbot/log/com.personal.thinkcodee.newbot.log`; data: `/volumeN/@appdata/com.personal.thinkcodee.newbot`.

## Build and release

The [`.github/workflows/build-upk.yml`](./.github/workflows/build-upk.yml) workflow builds on **Debian 12** (as required by UGREEN's official docs):

- Triggers: pushes to `main`, `v*` tags, or manual dispatch of `Build UGOS UPK (amd64 + arm64)` (custom build number and Release publishing optional).
- Produces: bundled backend, web frontend, dual-architecture Node.js 24 runtimes, `ugcli check` / `ugcli pack`, source `tar.gz`, per-file `.sha256` and `SHA256SUMS.txt`.
- `v*` tags sync `version` in `ugnas/project.yaml`, create/update a GitHub Release with all artifacts, and every run also uploads Actions Artifacts.

Local Debian 12 build:

```bash
curl -fsSL https://osswaf.ugnas.com/pro/ugcli/download/ugcli-v1.1.0.31-linux-amd64 -o /usr/local/bin/ugcli
chmod +x /usr/local/bin/ugcli
BUILD=1 ./ugnas/scripts/build.sh
```

See [ugnas/README.md](./ugnas/README.md) for porting architecture and runtime details.

## Known limitations

- The access password protects only the direct browser port (it listens on 0.0.0.0, for the whole LAN). Anything opened through the UGOS gateway — the desktop native window, the phone native window — is authenticated by the system login and needs no password. Without a password the direct port does not guard the data, so use it on a trusted LAN or over UGREENlink HTTPS.
- Native file pickers, desktop notifications and Electron auto-update are unavailable on NAS; upgrade via App Center or the Releases page.
- Mobile uses `PhoneApp` (switched in on narrow screens) and can complete the model setup and the welcome guide on its own; the library, scheduled routines and connectors still need PC.
- Uninstalling the app removes `UGAPP_DATA_DIR` — back up your chats and library first.

## Credits and license

- Based on [NewBot by Zhu Kunpeng](https://github.com/zhukunpenglinyutong/new-bot); upstream syncing lives in [thinkcodee/new-bot](https://github.com/thinkcodee/new-bot).
- UPK specification and `ugcli` reference: [UGREEN App Developer Docs](https://developer.ugnas.com/cn/doc/backend/quick-start/prepare).
- Licensed under the [NewBot Community License 1.0](LICENSE): personal use, internal deployment and internal customization are free; [written commercial permission](COMMERCIAL.md) is required to offer it as a product or service. See also [TRADEMARKS.md](TRADEMARKS.md), [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), the [privacy notice](PRIVACY.md), how to [report a security or privacy issue privately](SECURITY.md), the [license guide](docs/licenseGuide.md) and its [Chinese version](docs/licenseGuide.zh-CN.md).
