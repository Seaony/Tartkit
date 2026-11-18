import SwiftUI
import TartCore

struct JobsView: View {
    let model: AppModel
    var previewJobs: [Job]?
    @State private var expanded: Set<UUID> = []

    var body: some View {
        let jobs = previewJobs ?? model.jobs.jobs
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("任务").font(.title2.bold())
            if jobs.isEmpty {
                VStack(spacing: Space.md) {
                    PhIcon(.jobs, size: 30).foregroundStyle(TartkitTheme.tertiaryText)
                    Text("暂无任务").font(.headline).foregroundStyle(TartkitTheme.secondaryText)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(jobs.reversed()) { job in
                            let kind = job.arguments.first.flatMap(TransferKind.init(rawValue:))
                            VStack(alignment: .leading, spacing: Space.sm) {
                                HStack(spacing: Space.sm) {
                                    Circle().fill(color(job.state)).frame(width: 7, height: 7)
                                    if let kind { Text(kind.verb).font(.headline) }
                                    Text(verbatim: target(job)).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Text(stateLabel(job.state)).font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                                    if [.queued, .running].contains(job.state) {
                                        Button("取消") { model.jobs.cancel(job.id) }.buttonStyle(FlatButtonStyle())
                                    }
                                }
                                if job.state == .running || job.state == .cancelling {
                                    ProgressView(value: job.progress).progressViewStyle(.linear)
                                    HStack {
                                        Text(verbatim: job.stage).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        if let p = job.progress { Text(p.formatted(.percent)).monospacedDigit() }
                                    }.font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                                }
                                if job.state == .failed {
                                    Text(verbatim: errorSummary(job.output))
                                        .foregroundStyle(TartkitTheme.error).font(.callout).textSelection(.enabled)
                                }
                                if job.incompleteExport {
                                    Text("导出中断，所选归档可能不完整。").font(.caption).foregroundStyle(TartkitTheme.warning)
                                }
                                DisclosureGroup("命令与输出", isExpanded: Binding(
                                    get: { expanded.contains(job.id) },
                                    set: { if $0 { expanded.insert(job.id) } else { expanded.remove(job.id) } }
                                )) {
                                    VStack(alignment: .leading, spacing: Space.sm) {
                                        TransferCommandLine(preview: job.previewCommand, replay: job.replayCommand)
                                        if let code = job.exitCode { Text("退出码 \(code)").font(.caption).monospacedDigit() }
                                        if !job.output.isEmpty {
                                            Text(verbatim: job.output.replacingOccurrences(of: #"\x1B\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression))
                                                .font(.caption.monospaced()).textSelection(.enabled)
                                        }
                                    }.padding(.top, Space.sm)
                                }.font(.callout)
                            }
                            .padding(Space.md)
                            .background(TartkitTheme.surface, in: .rect(cornerRadius: Radius.card))
                        }
                    }
                }
            }
        }.padding(Space.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(TartkitTheme.background)
    }

    private func target(_ job: Job) -> String {
        switch job.arguments.first {
        case "import", "clone", "push": job.arguments.dropFirst(2).first ?? ""
        default: job.arguments.dropFirst().first ?? ""
        }
    }

    private func errorSummary(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline)
        return String(lines.last(where: { $0.hasPrefix("Error:") }) ?? lines.last ?? "")
    }

    private func stateLabel(_ state: Job.State) -> LocalizedStringKey {
        switch state {
        case .queued: "排队中"
        case .running: "进行中"
        case .cancelling: "正在取消"
        case .succeeded: "已完成"
        case .failed: "失败"
        case .cancelled: "已取消"
        }
    }

    private func color(_ state: Job.State) -> Color {
        switch state {
        case .queued, .cancelled: TartkitTheme.statusGrey
        case .running, .cancelling: TartkitTheme.statusAmber
        case .succeeded: TartkitTheme.statusGreen
        case .failed: TartkitTheme.statusRed
        }
    }
}
