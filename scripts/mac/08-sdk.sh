#!/bin/bash
# 生成物 8：内置 iOS 16.4 SDK 与资源清单 -> build/sdk-bundle/
# SDK.zip 以 SDK 根目录为归档根；清单 SHA-256 锁定最终 zip 字节。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

python3 - <<'PY'
from pathlib import Path
import hashlib
import os
import plistlib
import shutil
import tempfile
import zipfile

root = Path.cwd()
sdk = root / "DylixResources/SDK"
cache = root / "build/embedded-SDK.zip"
out = root / "build/sdk-bundle"
settings_path = sdk / "SDKSettings.plist"
if not settings_path.is_file():
    raise SystemExit(f"ERROR: missing {settings_path}")
with settings_path.open("rb") as f:
    settings = plistlib.load(f)
version = settings.get("Version")
if str(version) != "16.4":
    raise SystemExit(f"ERROR: SDKSettings.plist Version must be 16.4, got {version!r}")

files = sorted(p for p in sdk.rglob("*") if p.is_file())
if not files:
    raise SystemExit(f"ERROR: SDK source is empty: {sdk}")
latest_source_mtime = max(p.stat().st_mtime_ns for p in files)
rebuild = not cache.is_file() or cache.stat().st_mtime_ns < latest_source_mtime
if rebuild:
    cache.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix="embedded-SDK.", suffix=".zip", dir=cache.parent)
    os.close(fd)
    tmp = Path(tmp_name)
    try:
        with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            for path in files:
                rel = path.relative_to(sdk)
                if any(part == "__MACOSX" or part == ".DS_Store" or part.startswith(".") for part in rel.parts):
                    continue
                archive.write(path, rel.as_posix())
        with zipfile.ZipFile(tmp, "r") as archive:
            names = set(archive.namelist())
            for required in ("SDKSettings.plist", "usr/include/stdio.h"):
                if required not in names:
                    raise SystemExit(f"ERROR: generated SDK.zip missing {required}")
        os.replace(tmp, cache)
    finally:
        if tmp.exists():
            tmp.unlink()
    print(f"OK   regenerated {cache} ({cache.stat().st_size} bytes)")
else:
    print(f"OK   using current cache {cache} ({cache.stat().st_size} bytes)")

out.mkdir(parents=True, exist_ok=True)
shutil.copy2(cache, out / "SDK.zip")
digest = hashlib.sha256(cache.read_bytes()).hexdigest()
with (out / "SDKResource.plist").open("wb") as f:
    plistlib.dump({"version": "16.4", "sha256": digest}, f, fmt=plistlib.FMT_XML, sort_keys=True)
with (out / "SDK26Resource.plist").open("wb") as f:
    plistlib.dump({"version": "26.0", "sha256": "3671d08c6cc54298517126494b38dab4829fd8235ba240ba913d74a17f71def7"}, f, fmt=plistlib.FMT_XML, sort_keys=True)
print(f"OK   {out}/SDK.zip")
print(f"OK   {out}/SDKResource.plist sha256={digest}")
print(f"OK   {out}/SDK26Resource.plist")
PY
