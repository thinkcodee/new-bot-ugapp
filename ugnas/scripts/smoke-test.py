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


def main():
    if not os.path.exists(SERVER):
        print(f"missing {SERVER}; run node ugnas/scripts/build-backend.mjs first")
        return 1

    home = tempfile.mkdtemp(prefix="ugnas-smoke-")
    shared = os.path.join(home, "shared")
    os.makedirs(os.path.join(shared, "docs"), exist_ok=True)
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
        print("\n[1] inner 窗口免口令（网关注入 Ugreen-User-ID）")
        inner_headers = {"Ugreen-User-ID": "1000", "Ugreen-User-Name": "sysadmin"}
        status, body = request(f"{base}/api/auth/session", headers=inner_headers)
        data = json.loads(body) if body.startswith("{") else {}
        check("inner 会话免口令", status == 200 and data.get("required") is False, f"{status} {body[:120]}")
        status, _ = request(f"{base}/api/call/getLanguage", [], headers=inner_headers)
        check("inner 可调用 bridge 方法", status == 200, f"status={status}")

        print("\n[2] 浏览器直连需要口令")
        status, body = request(f"{base}/api/auth/session")
        data = json.loads(body) if body.startswith("{") else {}
        check("浏览器会话要求口令", status == 200 and data.get("required") is True, f"{status} {body[:120]}")
        status, body = request(f"{base}/api/call/getLanguage", [])
        check("未登录调用被拒 401", status == 401, f"status={status} body={body[:80]}")

        print("\n[3] 同源校验只比主机名")
        status, body = request(f"{base}/api/auth/login", {"password": "wrong"},
                               headers={"Origin": f"http://127.0.0.1:{HTTP_PORT}"})
        check("错误口令 401", status == 401 and "invalid_password" in body, f"{status} {body[:120]}")
        status, body = request(f"{base}/api/auth/login", {"password": TOKEN},
                               headers={"Origin": f"http://127.0.0.1:{HTTP_PORT}"})
        check("带端口 Origin 登录成功（不再 403）", status == 200, f"{status} {body[:160]}")
        status, body = request(f"{base}/api/auth/login", {"password": TOKEN},
                               headers={"Origin": f"https://nas.example.lan:10024"})
        check("跨主机 Origin 被拒 403", status == 403, f"status={status}")

        print("\n[4] 登录会话可访问")
        jar = http.cookiejar.CookieJar()
        status, body = request(f"{base}/api/auth/login", {"password": TOKEN}, cookiejar=jar)
        check("登录返回会话 Cookie", status == 200 and len(list(jar)) == 1, f"{status} cookies={len(list(jar))}")
        status, _ = request(f"{base}/api/call/getLanguage", [], cookiejar=jar)
        check("Cookie 会话访问成功", status == 200, f"status={status}")

        print("\n[5] web 端口直连")
        status, body = request(f"{web_base}/api/auth/session")
        check("web 端口可访问且要求口令",
              status == 200 and json.loads(body).get("required") is True, f"{status} {body[:120]}")

        print("\n[5b] 自定义 web 端口")
        custom_home = tempfile.mkdtemp(prefix="ugnas-port-")
        # 用一组与主测试进程不冲突的端口：系统分配 21096，自定义 21500
        custom_env = env.copy()
        custom_env.update({"UGAPP_DATA_DIR": custom_home, "UGAPP_INSTALL_DIR": custom_home,
                           "UGNAS_WEB_PORT": "21500", "APP_WEB_PORT": "21096",
                           "APP_HTTP_PORT": "21094", "UGAPP_PORTS_JSON": json.dumps({"http": 21094, "web": 21096})})
        custom_proc = subprocess.Popen(["node", SERVER], env=custom_env,
                                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        try:
            time.sleep(2.0)
            status, body = request("http://127.0.0.1:21500/api/auth/session")
            check("自定义端口生效", status == 200, f"status={status} body={body[:100]}")
            status, _ = request("http://127.0.0.1:21096/api/auth/session")
            check("系统分配端口未被占用", status == 0, f"status={status}")
        finally:
            custom_proc.terminate()
            try:
                custom_proc.communicate(timeout=8)
            except subprocess.TimeoutExpired:
                custom_proc.kill()
            shutil.rmtree(custom_home, ignore_errors=True)

        print("\n[6] /api/ugnas/info")
        status, body = request(f"{base}/api/ugnas/info")
        info = json.loads(body) if body.startswith("{") else {}
        check("info 接口可用", status == 200, f"status={status}")
        check("返回 web 端口", info.get("webPort") == WEB_PORT, str(info.get("webPort")))
        check("返回局域网地址", len(info.get("addresses") or []) > 0, str(info.get("addresses")))
        check("返回共享目录条目", info.get("sharedEntries") == ["docs"], str(info.get("sharedEntries")))
        check("返回工作空间根", bool(info.get("workspaceRoot")), str(info.get("workspaceRoot")))

        print("\n[7] 工作空间目录切换")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": "docs"})
        check("切换到已授权目录成功", status == 200 and json.loads(body).get("ok") is True, f"{status} {body[:160]}")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": "../../etc"})
        check("越权路径被拒 400", status == 400, f"status={status} body={body[:120]}")
        status, body = request(f"{base}/api/ugnas/workspace", {"root": ""})
        check("恢复默认可用", status == 200, f"status={status} body={body[:120]}")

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
