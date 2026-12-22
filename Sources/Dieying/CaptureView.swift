import SwiftUI

struct CaptureButton: View {
    let asset: Asset
    let root: URL
    @State private var shown = false
    var body: some View {
        Button {
            shown.toggle()
        } label: {
            Image(systemName: "info.circle").padding(4)
        }
        .buttonStyle(.plain).help("查看原片的拍摄参数及定位状态")
        .accessibilityLabel("原片信息")
        .popover(isPresented: $shown) {
            SourceDetails(asset: asset, root: root)
        }
    }
}
struct SourceDetails: View {
    let asset: Asset
    let root: URL
    @State private var data: Capture?
    @State private var failed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Still(url: asset.url(in: root)).frame(width: 54, height: 54).outline(false)
                VStack(alignment: .leading, spacing: 5) {
                    Text(asset.name).lineLimit(1).truncationMode(.middle).font(.headline)
                    Text("\(asset.ext.uppercased()) · \(String(asset.width)) × \(String(asset.height))")
                        .font(.caption).foregroundStyle(Color.faint)
                }
            }
            ThinLine()
            if let data {
                if !data.hasCapture { Note("这份原片未提供可保留的拍摄参数。") }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    ForEach(data.details, id: \.0) { row in
                        GridRow {
                            Text(row.0).foregroundStyle(Color.faint)
                            Text(row.1).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.font(.system(size: 12))
            } else if failed {
                Note("无法读取当前原片的信息。")
            } else {
                ProgressView().controlSize(.small)
            }
        }.padding(18).frame(width: 335, alignment: .leading).foregroundStyle(Color.pale).background(Color.panel)
            .task(id: asset.id) {
                data = nil
                failed = false
                let url = asset.url(in: root)
                let info = await Task.detached(priority: .userInitiated) { try? Capture.read(url) }.value
                if !Task.isCancelled {
                    data = info
                    failed = info == nil
                }
            }
    }
}

struct AuditKey: Equatable {
    var scope: Scope
    var mode: MetadataMode
    var edge: Int
}
struct ExportReview: View {
    @EnvironmentObject var s: Studio
    @Binding var ready: Bool
    @State private var report: ExportAudit?
    var body: some View {
        let mode = s.export.mode
        let key = AuditKey(scope: s.scope, mode: mode, edge: s.export.edge)
        VStack(alignment: .leading, spacing: 8) {
            Picker("信息", selection: $s.export.mode) {
                ForEach(MetadataMode.allCases) { m in Text(m.title).tag(m) }
            }.pickerStyle(.segmented)
            Label(mode.hint, systemImage: mode == .original ? "location.fill" : "location.slash")
                .foregroundStyle(mode == .original ? Color.orangeKey : Color.pale)
                .font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            if let report {
                if report.unreadable.isEmpty {
                    Note(report.summary)
                } else {
                    Note(
                        "无法读取本次导出的第 " + report.unreadable.prefix(8).map(String.init).joined(separator: "、")
                            + " 张作品，请检查素材文件。")
                }
            } else {
                Note("正在检查原片和输出尺寸…")
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.raised.opacity(0.62), in: RoundedRectangle(cornerRadius: 10))
            .task(id: key) {
                ready = false
                report = nil
                guard let root = s.root else { return }
                let pages = s.exportPages
                let book = s.book
                let options = s.export
                let job = Task.detached(priority: .userInitiated) {
                    ExportAudit.inspect(pages, book: book, root: root, options: options, stop: { Task.isCancelled })
                }
                let result = await withTaskCancellationHandler(
                    operation: { await job.value }, onCancel: { job.cancel() })
                guard !Task.isCancelled else { return }
                report = result
                ready = result.unreadable.isEmpty && result.pages > 0
            }
    }
}
