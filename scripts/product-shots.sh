#!/bin/bash
# 生成 README 产品图：先用开发版截真实面板（中英、深浅），再合成到 docs/assets/product-<主题>-<语言>.jpg。
# 用法：scripts/product-shots.sh（会先 make build）
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
make build >/dev/null
app="build/DerivedData/Build/Products/Debug/Tartkit.app/Contents/MacOS/Tartkit"
shots="$(mktemp -d /tmp/tartkit-product.XXXXXX)"
trap 'rm -rf "$shots"' EXIT
TARTKIT_PRODUCT_OUTPUT="$shots" "$app" --render-product-shot -AppleLanguages '(zh-Hans)'
TARTKIT_PRODUCT_OUTPUT="$shots" "$app" --render-product-shot -AppleLanguages '(en)'
mkdir -p docs/assets
for theme in light dark; do
  for language in en zh; do
    swift tools/product-shot.swift "$shots/panel-$theme-$language.png" \
      App/Assets.xcassets/AppIcon.appiconset/AppIcon-512.png \
      App/Assets.xcassets/MenuBarIcon.imageset/MenuBarIcon.svg \
      "$theme" "$language" "docs/assets/product-$theme-$language.jpg"
  done
done
ls -l docs/assets/product-*.jpg
