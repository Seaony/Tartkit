# 由私有发版中心 Seaony/mac-release-hub 的 scripts/mac-release 读取，由 Mac mini Runner 执行。安装包和更新源挂在本仓库的 Release 上。
APP_NAME=Tartkit
RELEASE_BRANCH=main
RELEASE_ARCHS=arm64
# 版本号以发版标签为准：release_set_version 只在构建时写入 project.yml，发完还原，不提交
VERSION_FILES=project.yml
DMG_SETTINGS=scripts/dmg/dmg-settings.py

release_test() { make test; }

release_set_version() {
  python3 - "$VERSION" "$BUILD_NUMBER" <<'PY'
from pathlib import Path
import re
import sys

project = Path("project.yml")
text = project.read_text()
for key, value in zip(("MARKETING_VERSION", "CURRENT_PROJECT_VERSION"), sys.argv[1:]):
    pattern = rf'^    {key}: "[^"]+"$'
    text, count = re.subn(pattern, f'    {key}: "{value}"', text, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit(f"project.yml 需要有且只有一处 {key}")
project.write_text(text)
PY
}

release_build() {
  local derived="$PWD/build/ReleaseDerivedData"
  make gen
  # 先由 Xcode 写入虚拟化权限，再交给共用脚本保留权限并重新签名。
  xcodebuild -quiet -project Tartkit.xcodeproj -scheme Tartkit -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build
  APP_PATH="$derived/Build/Products/Release/Tartkit.app"
  SPARKLE_BIN="$derived/SourcePackages/artifacts/sparkle/Sparkle/bin"
  sign_inside_out "$APP_PATH"
}

release_validate() { scripts/validate-release.sh "$@"; }
