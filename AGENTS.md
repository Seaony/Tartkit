# AGENTS.md

## 修改原则

- 改代码前先读 @LESSONS.md：以前做过又返工的事和由此得出的规则。怎么记、怎么计数和升级，写在它的开头。
- 读取或解析失败就是「不知道」，不能当成 0、空或没变：`profiles.json` 解析不了不能当成空的再写回去覆盖，`tart list` 失败或输出读不懂不能当成「没有虚拟机」清空面板。要么保留上一次的值，要么明确显示读取失败。
- 迁移和改默认值的测试要带着用户自己设过的值跑，确认不会被覆盖；改 `profiles.json` 的结构时，用上一个发布版真实存下的文件做夹具，确认新版能接着读。
- 一次任务里有几件互不相干的改动，就分成几个提交。

## 构建与验证

- 修 Bug 补的测试，要把旧代码临时放回去跑一遍，亲眼看到它失败（断言失败才算，编译错误或被跳过不算），在汇报里写明失败信息，再恢复修复确认通过。测试命令见 `Makefile` 的 `make test`。

## 发布版本

- Tartkit 已迁移至局域网 Mac mini 的 GitHub Self-hosted Runner 自动发版（`.github/workflows/release.yml` → `Seaony/mac-release-hub`），**不在主力机本地构建、签名或公证**；专属配置在 `scripts/release-config.sh`。
- 正式发版：源码（含手写的 `docs/release-notes/v<版本号>.md`）推上 `origin/main` 后，打注释标签并推送，自动触发 Mac mini Runner：
  ```bash
  git tag -a v<MAJOR.MINOR.PATCH> -m "Tartkit <MAJOR.MINOR.PATCH>" && git push origin v<MAJOR.MINOR.PATCH>
  ```
  版本号以标签为准，发版时只临时写入 `project.yml`，不再提交「发布 x.y.z」；标签打在已推到 `main` 的提交上即可，不必是最新一条。
- 手动触发：试跑用 `gh workflow run release.yml --ref main -f version=<版本号>`（默认 `dry_run=true`，不打标签不发布）；加 `-f dry_run=false` 则由云端在 `main` 最新提交上替你打标签推送，发版仍由标签触发的那次运行完成。需要附临时更新提示时写进标签说明正文：`git tag -a v<版本号> -m "Tartkit <版本号>" -m "临时提示"`（手动触发用 `-f release_note="……"`）。
- 发版前先按 `LESSONS.md` 开头的办法，把上一个标签以来的提交扫一遍，补记漏掉的返工。
- 推标签后用 `gh run list --workflow release.yml --limit 1` 拿到标签运行的 run ID，`gh run watch <run_id> --exit-status` 盯到完成（以它的退出码为准），并核实 `gh release view v<版本号>` 已公开再汇报；遇到网络或公证排队超时直接 `gh run rerun <run_id>` 断点续等，不要回退到本地发版，也不要移动已发布的标签或手工修改 `appcast.xml`。
