# macOS 启动参数实测

2026-11-18，在已停止的测试克隆 `tartkit-test-1` 上创建两套临时 Profile。每套都经应用的启动入口运行；等待 5.25 秒后检查实际状态为 running，再用 `ps -ww -p <PID> -o args=` 和应用读取的参数数组逐项核对。两轮结束后均强制停止。

| 本次核对的参数 | 结果 | 原样读取的命令尾部 |
| --- | --- | --- |
| 可挂起、无窗口 | 通过 | `tart run tartkit-test-1 --no-graphics --suspendable` |
| 恢复模式、禁用触控板、无窗口 | 通过 | `tart run tartkit-test-1 --no-graphics --recovery --no-trackpad` |

两次预览与运行进程的可执行文件及所有参数一致。关闭了图形窗口，因此没有目视检查恢复环境的显示内容。
