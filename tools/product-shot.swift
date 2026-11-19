// 把演示模式导出的真实面板截图合成为 README 产品图。
// 面板截图用开发版的 --render-product-shot 生成；整套产品图用 scripts/product-shots.sh 一次出齐。
// 用法：swift tools/product-shot.swift <面板 PNG> <图标 PNG> <菜单栏图标 SVG> <dark|light> <en|zh> <输出 JPEG>
import AppKit
import SwiftUI

let arguments = CommandLine.arguments
guard arguments.count == 7,
  let panel = NSImage(contentsOfFile: arguments[1]),
  let icon = NSImage(contentsOfFile: arguments[2]),
  let statusIcon = NSImage(contentsOfFile: arguments[3])
else {
  FileHandle.standardError.write(Data("用法：swift tools/product-shot.swift <面板 PNG> <图标 PNG> <菜单栏图标 SVG> <dark|light> <en|zh> <输出 JPEG>\n".utf8))
  exit(1)
}
statusIcon.isTemplate = true
let dark = arguments[4] == "dark"
let english = arguments[5] == "en"
let output = URL(filePath: arguments[6])

// 截图是 2 倍像素，按点数摆放
let panelSize = CGSize(
  width: CGFloat(panel.representations[0].pixelsWide) / 2,
  height: CGFloat(panel.representations[0].pixelsHigh) / 2)
panel.size = panelSize

struct Canvas: View {
  let panel: NSImage
  let icon: NSImage
  let statusIcon: NSImage
  let dark: Bool
  let english: Bool

  private let size = CGSize(width: 1040, height: 640)
  private let screen = CGRect(x: 470, y: 52, width: 528, height: 536)
  private var ink: Color { dark ? .white : Color(red: 0.07, green: 0.09, blue: 0.14) }
  // Tartkit 的强调色
  private let accent = Color(red: 0x2A / 255, green: 0x72 / 255, blue: 0xE5 / 255)

  var body: some View {
    ZStack(alignment: .topLeading) {
      background
      copy
        .frame(width: 392, alignment: .leading)
        .offset(x: 64)
        .frame(maxHeight: .infinity, alignment: .center)
      screenView
        .frame(width: screen.width, height: screen.height)
        .offset(x: screen.minX, y: screen.minY)
    }
    .frame(width: size.width, height: size.height)
    .environment(\.colorScheme, dark ? .dark : .light)
  }

  private var background: some View {
    ZStack {
      LinearGradient(
        colors: dark
          ? [Color(red: 0.04, green: 0.06, blue: 0.11), Color(red: 0.06, green: 0.09, blue: 0.17)]
          : [Color(red: 0.94, green: 0.96, blue: 1.0), Color(red: 0.99, green: 0.96, blue: 0.94)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
      Circle().fill(accent.opacity(dark ? 0.34 : 0.24))
        .frame(width: 560, height: 560).blur(radius: 120).offset(x: 260, y: -170)
      // 青色呼应图标的底色
      Circle().fill(Color(red: 0.3, green: 0.78, blue: 0.95).opacity(dark ? 0.2 : 0.18))
        .frame(width: 480, height: 480).blur(radius: 120).offset(x: -300, y: 230)
    }
    .frame(width: size.width, height: size.height)
    .clipped()
  }

  private var copy: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 10) {
        // 图标自带圆角和投影
        Image(nsImage: icon).resizable().frame(width: 44, height: 44)
          .padding(-4)
        Text("Tartkit").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(ink)
      }
      .padding(.bottom, 26)
      Text(english ? "Every VM.\nOne menu bar." : "所有虚拟机，\n都在菜单栏。")
        .font(.system(size: english ? 44 : 40, weight: .heavy, design: .rounded))
        .foregroundStyle(ink).lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 18)
      Text(english
        ? "Create, start and set up macOS and Linux virtual machines with Tart, from one panel."
        : "新建、启动和设置 macOS 与 Linux 虚拟机，\n不用再记 Tart 命令。")
        .font(.system(size: 16, weight: .medium, design: .rounded))
        .foregroundStyle(ink.opacity(0.62)).lineSpacing(4)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  // 模拟一块屏幕：面板从菜单栏的 Tartkit 图标下弹出，背后是一台正在运行的虚拟机窗口
  private var screenView: some View {
    ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .fill(LinearGradient(
          colors: dark
            ? [Color(red: 0.11, green: 0.14, blue: 0.23), Color(red: 0.06, green: 0.08, blue: 0.14)]
            : [Color(red: 0.82, green: 0.89, blue: 0.99), Color(red: 0.96, green: 0.9, blue: 0.88)],
          startPoint: .top, endPoint: .bottom))
      vmWindow
        .frame(width: 320, height: 230)
        .offset(x: 12, y: 230)
      Image(nsImage: panel)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(ink.opacity(dark ? 0.14 : 0.1), lineWidth: 1)
        }
        .shadow(color: .black.opacity(dark ? 0.45 : 0.18), radius: 24, y: 10)
        .offset(x: screen.width - panelSize.width - 22, y: 32)
      menuBar
    }
    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .strokeBorder(ink.opacity(dark ? 0.12 : 0.08), lineWidth: 1)
    }
    .shadow(color: .black.opacity(dark ? 0.5 : 0.14), radius: 40, y: 20)
  }

  // 屏幕顶部的菜单栏，只是装饰；Tartkit 图标处于按下状态
  private var menuBar: some View {
    HStack(spacing: 14) {
      Image(systemName: "apple.logo").font(.system(size: 12, weight: .semibold))
      ForEach([34, 28, 40, 30], id: \.self) { width in
        Capsule().frame(width: CGFloat(width), height: 5).opacity(0.45)
      }
      Spacer()
      Image(nsImage: statusIcon).renderingMode(.template).resizable().scaledToFit()
        .frame(width: 18, height: 14)
        .frame(width: 30, height: 18)
        .background(ink.opacity(dark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
      ForEach([14, 18], id: \.self) { width in
        RoundedRectangle(cornerRadius: 2).frame(width: CGFloat(width), height: 8).opacity(0.45)
      }
      Text("9:41").font(.system(size: 11, weight: .semibold))
    }
    .foregroundStyle(ink.opacity(0.75))
    .padding(.horizontal, 18)
    .frame(height: 24)
    .frame(maxWidth: .infinity)
    .background(dark ? Color.white.opacity(0.05) : Color.white.opacity(0.4))
  }

  // 背景里正在运行的 tahoe-dev 虚拟机窗口，降低存在感
  private var vmWindow: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        ForEach([Color.red, .yellow, .green], id: \.self) { color in
          Circle().fill(color.opacity(0.7)).frame(width: 9, height: 9)
        }
        Spacer()
        Text(verbatim: "tahoe-dev").font(.system(size: 10, weight: .semibold)).foregroundStyle(ink.opacity(0.6))
        Spacer()
        Color.clear.frame(width: 39, height: 9)
      }
      .padding(.horizontal, 10).frame(height: 26)
      ZStack(alignment: .bottom) {
        LinearGradient(
          colors: [Color(red: 0.28, green: 0.5, blue: 0.86), Color(red: 0.55, green: 0.42, blue: 0.82), Color(red: 0.95, green: 0.62, blue: 0.55)],
          startPoint: .top, endPoint: .bottom)
          .opacity(dark ? 0.7 : 0.85)
        // 虚拟机里的程序坞
        HStack(spacing: 6) {
          ForEach(0..<6, id: \.self) { _ in
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.75)).frame(width: 16, height: 16)
          }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.white.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.bottom, 10)
      }
    }
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(dark ? Color.white.opacity(0.06) : Color.white.opacity(0.55)))
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(ink.opacity(0.08), lineWidth: 1))
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
  }
}

MainActor.assumeIsolated {
  let renderer = ImageRenderer(content: Canvas(panel: panel, icon: icon, statusIcon: statusIcon, dark: dark, english: english))
  renderer.scale = 2
  guard let image = renderer.nsImage,
    let tiff = image.tiffRepresentation,
    let rep = NSBitmapImageRep(data: tiff),
    // 质量 0.88 时渐变和文字没有明显压缩痕迹
    let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])
  else {
    FileHandle.standardError.write(Data("合成失败\n".utf8))
    exit(1)
  }
  do { try data.write(to: output) } catch {
    FileHandle.standardError.write(Data("写入失败：\(error.localizedDescription)\n".utf8))
    exit(1)
  }
}
