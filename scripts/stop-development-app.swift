import AppKit
import Foundation

// 正常退出会让正在写磁盘或归档的任务收尾。
let instances = NSRunningApplication.runningApplications(withBundleIdentifier: "com.seaony.Tartkit")
for app in instances where !app.isTerminated {
    guard app.terminate() else {
        FileHandle.standardError.write(Data("无法退出正在运行的 Tartkit\n".utf8))
        exit(1)
    }
}
while instances.contains(where: { !$0.isTerminated }) {
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
}
