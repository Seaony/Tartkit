# AGENTS.md

## 发布版本

- Tartkit 已迁移至局域网 Mac mini 的 GitHub Self-hosted Runner 自动发版（`.github/workflows/release.yml` → `Seaony/mac-release-hub`），**不在主力机本地构建、签名或公证**；专属配置在 `scripts/release-config.sh`。
- 正式发版：源码（含手写的 `docs/release-notes/v<版本号>.md`）推上 `origin/main` 后，打注释标签并推送，自动触发 Mac mini Runner：
  ```bash
  git tag -a v<MAJOR.MINOR.PATCH> -m "Tartkit <MAJOR.MINOR.PATCH>" && git push origin v<MAJOR.MINOR.PATCH>
  ```
  版本号以标签为准，发版时只临时写入 `project.yml`，不再提交「发布 x.y.z」；标签打在已推到 `main` 的提交上即可，不必是最新一条。
- 手动触发：试跑用 `gh workflow run release.yml --ref main -f version=<版本号>`（默认 `dry_run=true`，不打标签不发布）；加 `-f dry_run=false` 则由云端在 `main` 最新提交上替你打标签推送，发版仍由标签触发的那次运行完成。需要附临时更新提示时写进标签说明正文：`git tag -a v<版本号> -m "Tartkit <版本号>" -m "临时提示"`（手动触发用 `-f release_note="……"`）。
- 推标签后用 `gh run list --workflow release.yml --limit 1` 拿到标签运行的 run ID，`gh run watch <run_id> --exit-status` 盯到完成（以它的退出码为准），并核实 `gh release view v<版本号>` 已公开再汇报；遇到网络或公证排队超时直接 `gh run rerun <run_id>` 断点续等，不要回退到本地发版，也不要移动已发布的标签或手工修改 `appcast.xml`。
