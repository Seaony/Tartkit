#!/bin/bash
# 只同步公开资料。源码只读，试跑只在临时目录生成同步预览。
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
dry_run=0
if [[ $# == 1 && "$1" == --dry-run ]]; then
  dry_run=1
elif [[ $# != 0 ]]; then
  echo '用法：scripts/sync-release-repo.sh [--dry-run]' >&2
  exit 1
fi

release_repo=Seaony/Tartkit
work="$(mktemp -d /tmp/tartkit-release-repo.XXXXXX)"
trap 'rm -rf "$work"' EXIT
public="$work/repo"
gh repo clone "$release_repo" "$public" -- --quiet
if git -C "$public" show-ref --verify --quiet refs/remotes/origin/main; then
  git -C "$public" switch --quiet main
elif [[ -z "$(git -C "$public" for-each-ref --format='%(refname)' refs/remotes/origin)" ]]; then
  # 空仓库的首个提交必须落在 main。
  git -C "$public" symbolic-ref HEAD refs/heads/main
else
  echo '公开仓库已存在其他分支，但缺少 main' >&2
  exit 1
fi

mkdir -p "$public/docs/assets"
for name in README.md README.zh-CN.md; do
  python3 - "$name" "$public/$name" <<'PY'
from pathlib import Path
import re
import sys

source, target = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")
text = re.sub(r"<!-- source-only -->.*?<!-- /source-only -->", "", text, flags=re.S)
text = re.sub(r"<!-- public-only (.*?) -->", r"\1", text, flags=re.S)
if "source-only" in text or "public-only" in text:
    raise SystemExit(f"{source.name} 的同步标记没有成对")
target.write_text(re.sub(r"\n{3,}", "\n\n", text), encoding="utf-8")
PY
done
cp App/Assets.xcassets/AppIcon.appiconset/AppIcon-512.png "$public/docs/assets/icon-512.png"
cp docs/THIRD_PARTY_NOTICES.md "$public/docs/"
shopt -s nullglob
products=(docs/assets/product-*.jpg docs/assets/product-*.png)
if (( ${#products[@]} > 0 )); then
  cp "${products[@]}" "$public/docs/assets/"
fi

git -C "$public" add -- README.md README.zh-CN.md docs/THIRD_PARTY_NOTICES.md docs/assets/
if git -C "$public" diff --cached --quiet; then
  echo '发布仓库的公开资料已是最新'
  exit 0
fi
git -C "$public" diff --cached --stat
if (( dry_run )); then
  echo '试跑：公开资料已在临时目录生成预览'
  exit 0
fi
git -C "$public" commit -qm '同步 README 和产品图'
git -C "$public" push -q origin main
