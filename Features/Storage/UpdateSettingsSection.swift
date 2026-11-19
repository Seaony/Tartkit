import SwiftUI

struct UpdateSettingsSection: View {
  @Bindable var updater: UpdateController

  var body: some View {
    TartkitFormSection(title: "更新") {
      Toggle(
        "自动检查更新",
        isOn: Binding(
          get: { updater.automaticallyChecksForUpdates },
          set: { updater.setAutomaticallyChecksForUpdates($0) }))
      Toggle(
        "自动下载并安装",
        isOn: Binding(
          get: { updater.automaticallyDownloadsUpdates },
          set: { updater.setAutomaticallyDownloadsUpdates($0) })
      )
      .disabled(!updater.allowsAutomaticUpdates)
      .help(updater.allowsAutomaticUpdates ? "发现更新后自动下载安装" : "此版本暂不支持自动安装更新")
    }
  }
}

// 关于页里的检查更新和显示日志：按钮下面一行写上次检查时间或检查结果
struct UpdateCheckView: View {
  @Bindable var updater: UpdateController
  let showLogs: () -> Void

  var body: some View {
    VStack(spacing: Space.sm) {
      HStack(spacing: Space.sm) {
        Button(action: updater.checkForUpdates) {
          Label { Text("检查更新") } icon: { SolarIcon(.refresh, size: 14) }
        }
        .disabled(!updater.canCheckForUpdates)
        Button(action: showLogs) {
          Label { Text("显示日志") } icon: { SolarIcon(.log, size: 14) }
        }
      }
      .labelStyle(.titleAndIcon)
      Group {
        if let message = updater.message {
          Text(verbatim: message)
        } else if let date = updater.lastUpdateCheckDate {
          HStack(spacing: Space.xs) {
            Text("上次检查")
            Text(date, format: .dateTime.year().month().day().hour().minute())
          }
          .accessibilityElement(children: .combine)
        } else {
          Text("尚未检查")
        }
      }
      .font(.caption).monospacedDigit().foregroundStyle(TartkitTheme.secondaryText)
      .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
  }
}
