#!/usr/bin/env python3
"""解包绿联 UPK（UGREEN-PKG-FORMAT）。

格式是一串 `key:length:payload`：
  - `sig` / `pub` 是签名与公钥，安装不关心；
  - `ico` 是图标；
  - `ugb` 是 gzip→tar 的外层归档，里面是 uninstall.sh 与各应用的 `.ugb`；
  - 每个 `.ugb` 是 XZ→tar，才是应用真正的文件。

用法：python3 upk_extract.py <包.upk> <输出目录>
输出：<输出目录>/<app_id>/ 里是应用文件。
"""
import gzip
import io
import lzma
import os
import sys
import tarfile

HEADER = b"UGREEN-PKG-FORMAT"


def parse_objects(data: bytes):
    """按 `key:length:payload` 读出每个对象。"""
    objects = []
    pos = 0
    while pos < len(data):
        if data.startswith(HEADER, pos):
            pos += len(HEADER)
            continue
        colon = data.find(b":", pos)
        if colon == -1:
            break
        key = data[pos:colon].decode("ascii", "replace")
        colon2 = data.find(b":", colon + 1)
        if colon2 == -1:
            break
        length = int(data[colon + 1 : colon2])
        objects.append((key, data[colon2 + 1 : colon2 + 1 + length]))
        pos = colon2 + 1 + length
    return objects


def extract_tar(payload: bytes, out_dir: str) -> None:
    """把一个 tar 归档解到 out_dir。"""
    os.makedirs(out_dir, exist_ok=True)
    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:") as tar:
        tar.extractall(out_dir, filter="data")


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    upk_path, out_dir = sys.argv[1], sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    with open(upk_path, "rb") as handle:
        data = handle.read()

    for key, payload in parse_objects(data):
        with open(os.path.join(out_dir, f"{key}.bin"), "wb") as handle:
            handle.write(payload)
        print(f"object {key}: {len(payload)} bytes")
        if key != "ugb":
            continue
        # 外层：gzip → tar，里面是 uninstall.sh 和各应用的 .ugb
        with tarfile.open(fileobj=io.BytesIO(gzip.decompress(payload)), mode="r:") as tar:
            for member in tar.getmembers():
                if not member.isfile():
                    continue
                inner = tar.extractfile(member)
                if inner is None:
                    continue
                blob = inner.read()
                name = os.path.basename(member.name)
                if not name.endswith(".ugb"):
                    with open(os.path.join(out_dir, name), "wb") as handle:
                        handle.write(blob)
                    print(f"  wrote {name}")
                    continue
                # 内层：XZ → tar，是应用真正的内容
                extract_tar(lzma.decompress(blob), os.path.join(out_dir, name[: -len(".ugb")]))
                print(f"  extracted {name[: -len('.ugb')]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
