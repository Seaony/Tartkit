#!/bin/bash
# 核对应用、内嵌工具、更新源和分发压缩包。
set -euo pipefail
app="${1:?用法：validate-release.sh 应用路径 [appcast路径 压缩包路径 Sparkle工具目录]}"
feed="${2:-}"
archive="${3:-}"
tools="${4:-}"
monitor="$app/Contents/Helpers/TartkitRunMonitor"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$monitor"

python3 - "$app" "$feed" "$archive" "$tools" <<'PY'
from pathlib import Path
import base64
import os
import plistlib
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

def require(condition, message):
    if not condition:
        raise SystemExit(message)

app = Path(sys.argv[1])
bundle = app / "Contents"
info = plistlib.loads((bundle / "Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
build = str(info["CFBundleVersion"])
require(version == os.getenv("VERSION", version), "营销版本不匹配")
require(build == os.getenv("BUILD_NUMBER", build), "构建号不匹配")
require(info["CFBundleIdentifier"] == "com.seaony.Tartkit", "应用标识不匹配")
require(info["LSMinimumSystemVersion"] == "26.0", "最低系统版本不匹配")
require(info["SUFeedURL"] == "https://github.com/Seaony/Tartkit/releases/latest/download/appcast.xml", "更新源不匹配")
require(info["SUPublicEDKey"] == "FnPUWAEY6WKwo0yvQLOBvEt7xjuhAabwNu1Y9QalNQc=", "更新公钥不匹配")
require(info.get("SURequireSignedFeed") is True and info.get("SUVerifyUpdateBeforeExtraction") is True, "更新验签配置不完整")
require(info.get("SUEnableAutomaticChecks") is True and info.get("SUScheduledCheckInterval") == 86400, "自动检查更新配置不完整")
require((bundle / "Frameworks/Sparkle.framework").is_dir(), "缺少 Sparkle.framework")

for binary in (bundle / "MacOS" / info["CFBundleExecutable"], bundle / "Helpers/TartkitRunMonitor"):
    architectures = subprocess.check_output(["lipo", "-archs", binary], text=True).split()
    require(architectures == ["arm64"], f"{binary.name} 应只包含 arm64")
    details = subprocess.run(["codesign", "-dvv", binary], capture_output=True, text=True, check=True).stderr
    require("(runtime)" in details, f"{binary.name} 缺少 Hardened Runtime")
    identity = os.getenv("SIGN_IDENTITY")
    if identity:
        require(f"Authority={identity}" in details.splitlines(), f"{binary.name} 签名证书不匹配")

entitlements = plistlib.loads(subprocess.check_output(
    ["codesign", "-d", "--entitlements", "-", "--xml", app], stderr=subprocess.DEVNULL
))
require(entitlements.get("com.apple.security.virtualization") is True, "应用缺少虚拟化权限")
require(not entitlements.get("com.apple.security.get-task-allow"), "应用带了调试权限")

if sys.argv[2]:
    feed, archive, tools = map(Path, sys.argv[2:])
    require(archive.is_file(), "必须同时提供更新压缩包")
    key_tool = tools / "generate_keys"
    signing_tool = tools / "sign_update"
    require(key_tool.is_file() and signing_tool.is_file(), "缺少 Sparkle 验签工具")
    account = os.getenv("SPARKLE_ACCOUNT", "com.seaony.Moni")
    public_key = subprocess.check_output([key_tool, "--account", account, "-p"], text=True).strip()
    require(public_key == info["SUPublicEDKey"], "验签账户公钥与应用不一致")
    subprocess.run([signing_tool, "--account", account, "--verify", feed], check=True)
    namespace = {"s": "http://www.andymatuschak.org/xml-namespaces/sparkle"}
    items = ET.parse(feed).findall("./channel/item")
    require(len(items) == 1, "appcast 必须包含一个版本")
    item, = items
    require(item.findtext("s:version", namespaces=namespace) == build, "appcast 构建号不匹配")
    require(item.findtext("s:shortVersionString", namespaces=namespace) == version, "appcast 营销版本不匹配")
    require(item.findtext("s:minimumSystemVersion", namespaces=namespace) == "26.0", "appcast 最低系统版本不匹配")
    enclosure = item.find("enclosure")
    require(enclosure is not None, "appcast 缺少更新包")
    expected = f"https://github.com/Seaony/Tartkit/releases/download/v{version}/{archive.name}"
    require(enclosure.attrib["url"] == expected, "更新包地址不匹配")
    require(int(enclosure.attrib["length"]) == archive.stat().st_size, "更新包长度不匹配")
    signature = enclosure.attrib[f"{{{namespace['s']}}}edSignature"]
    require(len(base64.b64decode(signature, validate=True)) == 64, "更新包签名格式不正确")
    subprocess.run([signing_tool, "--account", account, "--verify", archive, signature], check=True)
    with tempfile.TemporaryDirectory(prefix="tartkit-validate-release-") as folder:
        subprocess.run(["ditto", "-x", "-k", archive, folder], check=True)
        packaged = Path(folder) / "Tartkit.app"
        packed_info = plistlib.loads((packaged / "Contents/Info.plist").read_bytes())
        require(packed_info == info, "更新包里的应用配置不匹配")
        subprocess.run(["codesign", "--verify", "--deep", "--strict", packaged], check=True)
        subprocess.run(["xcrun", "stapler", "validate", packaged], check=True)
PY
echo '已验证 Tartkit 的应用、内嵌工具及更新配置'
