#!/usr/bin/env python3
"""UGOS 后端端到端冒烟测试。

覆盖：
1. inner 窗口（网关注入 Ugreen-User-ID）免口令访问；
2. 浏览器直连需要口令：未登录 401、错误口令 401、正确口令放行；
3. 同源校验只比主机名（带端口的 Origin 也能通过）；
4. web 端口监听在 0.0.0.0，可直连；
5. /api/ugnas/info 返回 IP、端口、共享目录；
6. 工作空间目录切换（只能选已授权目录）。

用法：python3 ugnas/scripts/smoke-test.py
"""
import http.cookiejar
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SERVER = os.path.join(ROOT, "ugnas", "rootfs_amd64", "bin", "server.mjs")
WWW = os.path.join(ROOT, "ugnas", "rootfs_common", "www")
HTTP_PORT = 21097
WEB_PORT = 21098
TOKEN = "Bot@2026"

passed, failed = 0, 0


def check(name, ok, detail=""):
    global passed, failed
    if ok:
        passed += 1
        print(f"  PASS  {name}")
    else:
        failed += 1
        print(f"  FAIL  {name}  {detail}")


def request(url, data=None, headers=None, cookiejar=None, method=None):
    hdrs = dict(headers or {})
    body = None
    if data is not None:
        body = json.dumps(data).encode()
        hdrs.setdefault("content-type", "application/json")
    req = urllib.request.Request(url, data=body, headers=hdrs, method=method or ("POST" if body else "GET"))
    if cookiejar is not None:
        opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cookiejar))
    else:
        opener = urllib.request.build_opener()
    try:
        with opener.open(req, timeout=8) as resp:
            return resp.status, resp.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:  # noqa: BLE001
        return 0, str(e)


def local_lan_ip():
    """本机的一个非回环 IPv4 地址（用来模拟局域网里的其它设备访问）。"""
    import socket
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip if not ip.startswith("127.") else ""
    except OSError:
        return ""


def main():
    if not os.path.exists(SERVER):
        print(f"missing {SERVER}; run node ugnas/scripts/build-backend.mjs first")
        return 1

    home = tempfile.mkdtemp(prefix="ugnas-smoke-")
    shared = os.path.join(home, "shared")
    os.makedirs(os.path.join(shared, "docs"), exist_ok=True)
    # 真实 NAS 上授权目录是软链（shared/volume2/data/app/NewBot -> /volume2/data/app/NewBot），
    # 链接目标在应用沙箱里是真实路径。这里用一个本地目录当目标，模拟同样的结构。
    authorized = os.path.join(home, "volume2", "data", "app", "NewBot")
    os.makedirs(authorized, exist_ok=True)
    os.makedirs(os.path.join(shared, "volume2", "data", "app"), exist_ok=True)
    link = os.path.join(shared, "volume2", "data", "app", "NewBot")
    if not os.path.islink(link):
        os.symlink(authorized, link)
    os.makedirs(os.path.join(home, "data"), exist_ok=True)

    env = os.environ.copy()
    env.update({
        "UGAPP_DATA_DIR": home,
        "UGAPP_INSTALL_DIR": home,
        "UGAPP_SHARED_DIR": shared,
        "UGNAS_WWW_DIR": WWW,
        "APP_HTTP_PORT": str(HTTP_PORT),
        "APP_WEB_PORT": str(WEB_PORT),
        "UGNAS_ACCESS_TOKEN": TOKEN,
        "UGAPP_PORTS_JSON": json.dumps({"http": HTTP_PORT, "web": WEB_PORT}),
    })

    proc = subprocess.Popen(["node", SERVER], env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    base = f"http://127.0.0.1:{HTTP_PORT}"
    web_base = f"http://127.0.0.1:{WEB_PORT}"
    try:
        time.sleep(2.5)
        print("\n[1] 网关入口免口令（UGOS 已校验系统登录态）")
        status, body = request(f"{base}/api/auth/session")
        data = json.loads(body) if body.startswith("{") else {}
        check("网关会话免口令", status == 200 and data.get("required") is False, f"{status} {body[:120]}")
        status, _ = request(f"{base}/api/call/getLanguage", [])
        check("网关可调用 bridge 方法", status == 200, f"status={status}")
        status, body = request(f"{base}/api/auth/login", {"password": "wrong"},
                               headers={"Origin": f"http://127.0.0.1:{HTTP_PORT}"})
        check("网关入口登录不再校验口令", status == 200 and json.loads(body).get("required") is False,
              f"{status} {body[:120]}")

        print("\n[2] web 浏览器访问：默认关闭")
        status, body = request(f"{web_base}/api/auth/session")
        check("默认不监听 web 端口", status == 0, f"status={status} body={body[:80]}")
        status, body = request(f"{base}/api/ugnas/info")
        info = json.loads(body) if body.startswith("{") else {}
        check("info 显示 web 未开启", info.get("webEnabled") is False, str(info.get("webEnabled")))
        check("info 显示无 web 端口", info.get("webPort") is None, str(info.get("webPort")))

        print("\n[3] 开启 web 访问并指定端口")
        status, body = request(f"{base}/api/ugnas/web", {"enabled": True, "port": WEB_PORT})
        check("开启成功", status == 200 and json.loads(body).get("webEnabled") is True, f"{status} {body[:160]}")
        status, body = request(f"{web_base}/api/auth/session")
        check("开启后 web 端口可访问且要求口令",
              status == 200 and json.loads(body).get("required") is True, f"{status} {body[:120]}")
        status, body = request(f"{web_base}/api/call/getLanguage", [])
        check("web 端口未登录调用被拒 401", status == 401, f"status={status} body={body[:80]}")
        status, body = request(f"{base}/api/ugnas/info")
        info = json.loads(body) if body.startswith("{") else {}
        check("info 反映开启状态与端口",
              info.get("webEnabled") is True and info.get("webPort") == WEB_PORT,
              f"{info.get('webEnabled')} {info.get('webPort')}")

        print("\n[4] 同源校验只比主机名（web 直连）")
        status, body = request(f"{web_base}/api/auth/login", {"password": "wrong"},
                               headers={"Origin": f"http://127.0.0.1:{WEB_PORT}"})
        check("错误口令 401", status == 401 and "invalid_password" in body, f"{status} {body[:120]}")
        status, body = request(f"{web_base}/api/auth/login", {"password": TOKEN},
                               headers={"Origin": f"http://127.0.0.1:{WEB_PORT}"})
        check("带端口 Origin 登录成功（不再 403）", status == 200, f"{status} {body[:160]}")
        status, body = request(f"{web_base}/api/auth/login", {"password": TOKEN},
                               headers={"Origin": f"https://nas.example.lan:10024"})
        check("跨主机 Origin 被拒 403", status == 403, f"{status}")

        print("\n[5] 登录会话可访问（web 直连）")
        jar = http.cookiejar.CookieJar()
        status, body = request(f"{web_base}/api/auth/login", {"password": TOKEN}, cookiejar=jar)
        check("登录返回会话 Cookie", status == 200 and len(list(jar)) == 1, f"{status} cookies={len(list(jar))}")
        status, _ = request(f"{web_base}/api/call/getLanguage", [], cookiejar=jar)
        check("Cookie 会话访问成功", status == 200, f"status={status}")

        print("\n[5c] 伪造网关头不能绕过口令（web 端口对外暴露）")
        # 从非回环地址访问，模拟局域网里的其它设备（回环会被当成网关同机请求）
        lan_ip = local_lan_ip()
        if not lan_ip:
            print("  SKIP  未找到非回环地址，跳过伪造头检查")
        else:
            status, body = request(f"http://{lan_ip}:{WEB_PORT}/api/call/getLanguage", [],
                                   headers={"Ugreen-User-ID": "1000", "Ugreen-Ttk": "forged"})
            check("伪造 Ugreen-User-ID 被拒 401", status == 401, f"status={status} body={body[:80]}")
            status, body = request(f"http://{lan_ip}:{WEB_PORT}/api/auth/session", headers={"Ugreen-User-ID": "1000"})
            data = json.loads(body) if body.startswith("{") else {}
            check("伪造头仍要求口令", data.get("required") is True, body[:120])

        print("\n[5d] 关闭 web 访问")
        status, body = request(f"{base}/api/ugnas/web", {"enabled": False})
        check("关闭成功", status == 200 and json.loads(body).get("webEnabled") is False, f"{status} {body[:160]}")
        status, _ = request(f"{web_base}/api/auth/session")
        check("关闭后端口不再监听", status == 0, f"status={status}")
        status, body = request(f"{base}/api/ugnas/web", {"enabled": True, "port": WEB_PORT})
        check("可再次开启", status == 200, f"{status} {body[:120]}")

        print("\n[6] /api/ugnas/info")
        status, body = request(f"{base}/api/ugnas/info")
        info = json.loads(body) if body.startswith("{") else {}
        check("info 接口可用", status == 200, f"status={status}")
        check("返回 web 端口", info.get("webPort") == WEB_PORT, str(info.get("webPort")))
        check("返回局域网地址", len(info.get("addresses") or []) > 0, str(info.get("addresses")))
        names = [e["name"] for e in info.get("sharedEntries", [])]
        # 只列最深的叶子目录，中间层是路径前缀，不单独列出
        check("返回共享目录条目", names == ["docs", "NewBot"], str(names))
        check("返回工作空间根", bool(info.get("workspaceRoot")), str(info.get("workspaceRoot")))
        check("返回只读数据目录", str(info.get("dataDir", "")).startswith("/"), str(info.get("dataDir")))
        entries = {e["relative"]: e for e in info.get("sharedEntries", [])}
        check("授权目录带真实路径", all(e["path"].startswith("/") for e in entries.values()),
              str(entries))
        check("授权目录含下级层级", "volume2/data/app/NewBot" in entries, str(sorted(entries)))

        print("\n[7] 工作空间目录切换")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": "docs"})
        check("切换到已授权目录成功", status == 200 and json.loads(body).get("ok") is True, f"{status} {body[:160]}")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": "volume2/data/app/NewBot"})
        check("切换到嵌套授权目录成功", status == 200 and json.loads(body).get("ok") is True, f"{status} {body[:160]}")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": "../../etc"})
        check("越权路径被拒 400", status == 400, f"status={status} body={body[:120]}")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": "/etc"})
        check("越权绝对路径被拒 400", status == 400, f"status={status} body={body[:120]}")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": os.path.join(shared, "docs")})
        check("手动填写已授权路径成功", status == 200 and json.loads(body).get("ok") is True, f"{status} {body[:160]}")
        # 软链的绝对路径（应用沙箱里可见的真实目标）也要能选中
        status, body = request(f"{base}/api/ugnas/workspace", {"root": os.path.join(home, "volume2", "data", "app", "NewBot")})
        check("手动填写软链目标路径成功", status == 200 and json.loads(body).get("ok") is True, f"{status} {body[:160]}")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": ""})
        check("恢复默认可用", status == 200, f"status={status} body={body[:120]}")

        print("\n[7c] MCP 连接器（连接器页）")
        # 连接器要保存带密钥的 MCP 配置：UGOS 用应用私有密钥做 safeStorage，
        # 少了 getSelectedStorageBackend 时上游会抛「无法保护或读取 MCP 配置」。
        mcp_config = json.dumps({
            "mcpServers": {
                "probe": {
                    "url": "https://example.invalid/mcp",
                    "type": "http",
                    "headers": {"Authorization": "Bearer probe-secret"},
                }
            }
        })
        status, body = request(f"{base}/api/call/addMcpServers", [mcp_config])
        check("可添加 MCP 服务器", status == 200, f"status={status} body={body[:200]}")
        status, body = request(f"{base}/api/call/getMcpConfig", [])
        view = json.loads(body) if body.startswith("{") else {}
        names = [s.get("name") for s in view.get("servers", [])]
        check("MCP 服务器已保存", "probe" in names, str(names)[:200])
        # 配置里的密钥要加密落盘，明文不能出现在文件里
        mcp_file = os.path.join(home, "mcp.json")
        raw = ""
        if os.path.exists(mcp_file):
            with open(mcp_file, encoding="utf-8") as handle:
                raw = handle.read()
        check("MCP 配置已加密落盘", "probe-secret" not in raw and "encryptedMcp" in raw,
              raw[:120])

        print("\n[7d] 技能安装（NAS 上没有文件选择框）")
        # 已授权目录里的技能文件夹要能被列出来
        skill_dir = os.path.join(authorized, "probe-skill")
        os.makedirs(skill_dir, exist_ok=True)
        with open(os.path.join(skill_dir, "SKILL.md"), "w", encoding="utf-8") as handle:
            handle.write("---\nname: probe-skill\ndescription: a probe skill\n---\n\nhello\n")
        status, body = request(f"{base}/api/ugnas/skills")
        found = json.loads(body) if body.startswith("{") else {}
        paths = [s.get("path") for s in found.get("skills", [])]
        # macOS 上 /var 会解析成 /private/var，所以按尾部比较
        check("列出已授权目录里的技能", any(p.endswith("probe-skill") for p in paths), str(paths)[:200])
        # 前端提交选中的路径，后端存起来给文件对话框读
        status, body = request(f"{base}/api/ugnas/pick", {"path": skill_dir})
        check("提交技能路径成功", status == 200 and json.loads(body).get("ok") is True, f"{status} {body[:160]}")
        pick_file = os.path.join(home, ".pending-pick")
        picked = ""
        if os.path.exists(pick_file):
            with open(pick_file, encoding="utf-8") as handle:
                picked = handle.read().strip()
        check("后端已记录待选路径", picked.endswith("probe-skill"), picked[:120])
        # 越权路径不能提交
        status, body = request(f"{base}/api/ugnas/pick", {"root": "/etc"})
        check("越权路径被拒 400", status == 400, f"{status} {body[:120]}")
        status, body = request(f"{base}/api/ugnas/pick", {"path": "/etc"})
        check("越权绝对路径被拒 400", status == 400, f"{status} {body[:120]}")

        print("\n[7b] 可选参数按 Electron IPC 语义还原")        # JSON.stringify(['chief', undefined]) 会写成 ["chief",null]，后端 .optional() 会拒绝；
        # 前端改用 $undefined 标记，后端还原成 undefined，真正的 null 仍按 null 处理。
        undefined_arg = {"$undefined": True}
        status, body = request(f"{base}/api/call/historyPage", ["chief", undefined_arg])
        check("historyPage 的 before 可省略", status == 200, f"{status} {body[:200]}")
        status, body = request(f"{base}/api/call/panel", ["chief", undefined_arg])
        check("panel 的 scope 可省略", status == 200, f"{status} {body[:200]}")
        status, body = request(f"{base}/api/call/historyPage", ["chief", None])
        check("真正的 null 仍被拒绝", status == 400 and "received null" in body, f"{status} {body[:200]}")
        status, body = request(f"{base}/api/call/historyPage", ["chief", 1])
        check("显式 before 参数仍可用", status == 200, f"{status} {body[:160]}")

        print("\n[8] 静态资源")
        status, body = request(f"{base}/")
        check("首页可访问", status == 200 and "<html" in body.lower(), f"status={status}")

        print("\n[9] 优雅退出")
        proc.send_signal(signal.SIGTERM)
        try:
            out, _ = proc.communicate(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
            out, _ = proc.communicate()
        check("SIGTERM 退出码 0", proc.returncode == 0, f"code={proc.returncode}")
        if "Same-origin only" in out:
            print("  WARN  日志中出现 Same-origin only（应已修复）")
    finally:
        if proc.poll() is None:
            proc.kill()
        shutil.rmtree(home, ignore_errors=True)

    print(f"\n{'=' * 46}\n通过 {passed} 项，失败 {failed} 项")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
