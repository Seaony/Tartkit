# AGENTS.md

## 发布版本

- Tartkit 已迁移至局域网 Mac mini 的 GitHub Self-hosted Runner 自动发版（`.github/workflows/release.yml` → `Seaony/mac-release-hub`），**不在主力机本地构建、签名或公证**；专属配置在 `scripts/release-config.sh`。
- 因 Tartkit 发版时会自动更新并提交 `project.yml` 再打标签，源码推上 `origin/main` 后通过 GitHub Actions 触发：
  ```bash
  gh workflow run release.yml --ref main -f version=<MAJOR.MINOR.PATCH> -f dry_run=false
  ```
  仅试跑时将 `dry_run` 设为 `true`；需要附加临时更新提示时传 `-f release_note="……"`。
- 触发后必须用 `gh run watch <run_id> --exit-status` 盯到完成并核实 `gh release view v<版本号>` 已公开再汇报；遇到网络或公证排队超时直接 `gh run rerun <run_id>` 断点续等，不要回退到本地发版，也不要移动已发布的标签或手工修改 `appcast.xml`。
