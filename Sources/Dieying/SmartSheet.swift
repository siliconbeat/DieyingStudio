import SwiftUI

enum SmartTab: String, Identifiable, CaseIterable {
    case cull = "相似筛选"
    case tone = "统一色调"
    case collage = "拼图推荐"
    var id: Self { self }
    var icon: String {
        switch self {
        case .cull: return "square.on.square"
        case .tone: return "circle.lefthalf.filled"
        case .collage: return "rectangle.split.2x2"
        }
    }
}

extension Studio {
    func showSmart(_ tab: SmartTab = .cull) {
        guard root != nil, busy == nil, sheet == nil, book.assets.count > 1 else { return }
        smartStart = tab
        sheet = .smart
    }

    func commitSmart(_ updated: Book, from review: SmartReview, tab: SmartTab) {
        guard root == review.root, book == review.source, busy == nil else {
            sheet = nil
            alert("项目内容已变化，请重新打开智能整理。")
            return
        }
        do {
            let checked = try Disk.checked(updated)
            sheet = nil
            guard checked != book else { return }
            let wasComparing = compare
            compare = false
            splitCompare = false
            mutate { $0 = checked }
            if wasComparing { refresh() }
            if tab == .collage { tool = .layout }
            tell(tab.rawValue + "已应用，⌘Z 可撤销")
        } catch {
            sheet = nil
            fail(error)
        }
    }
}

struct SmartReview {
    let source: Book
    let root: URL
    let scan: PhotoScan
    let groups: [SimilarityLevel: [SimilarGroup]]
    let suggested: [UUID]
    let singles: Set<UUID>

    static func prepare(
        _ book: Book, root: URL, stop: () -> Bool = { false },
        progress: (String, Int, Int) -> Void = { _, _, _ in }
    ) throws -> SmartReview {
        let scan = try PhotoScan.analyze(book, root: root, stop: stop) { i, n in progress("分析原片和调色", i, n) }
        if !scan.unreadable.isEmpty {
            throw StudioError(
                "无法读取素材 " + scan.unreadable.prefix(10).map(String.init).joined(separator: "、") + "，请检查项目中的原片。")
        }
        let index = try SimilarityIndex(scan.items, stop: stop) { i, n in progress("比较画面", i, n) }
        var groups = [SimilarityLevel: [SimilarGroup]]()
        for level in SimilarityLevel.allCases {
            if stop() { throw CancellationError() }
            groups[level] = index.groups(level, in: book)
        }
        let selected = CollageAdvice.choose(scan.items, groups: groups[.standard] ?? [])
        return SmartReview(
            source: book, root: root, scan: scan, groups: groups, suggested: selected.map(\.id),
            singles: Set(book.pages.filter { $0.layout == .single }.map { $0.cells[0].asset }))
    }
}

struct SmartSheet: View {
    @EnvironmentObject var s: Studio
    let source: Book
    let root: URL
    let start: SmartTab
    @State private var review: SmartReview?
    @State private var status = "准备分析…"
    @State private var percent = 0.0
    @State private var error: String?
    var body: some View {
        Group {
            if let review {
                SmartPanel(review: review, tab: start)
            } else {
                VStack(spacing: 19) {
                    Image(systemName: error == nil ? "sparkles" : "exclamationmark.triangle").font(
                        .system(size: 28)
                    )
                    .foregroundStyle(Color.orangeKey)
                    Text(error ?? status).font(.headline)
                    if error == nil {
                        ProgressView(value: percent).frame(width: 280)
                        Text("仅在本机分析，不修改原片").foregroundStyle(Color.faint)
                    }
                    Button(error == nil ? "取消" : "关闭") { s.sheet = nil }.keyboardShortcut(.cancelAction)
                        .buttonStyle(Flat())
                }.frame(width: 420, height: 245).background(Color.panel)
            }
        }.task {
            guard review == nil else { return }
            let book = source
            let url = root
            let job = Task.detached(priority: .userInitiated) {
                try SmartReview.prepare(book, root: url, stop: { Task.isCancelled }) { stage, i, n in
                    if i % max(1, n / 100) == 0 || i == n - 1 {
                        Task { @MainActor in
                            status = "\(stage)  \(i+1) / \(n)"
                            let part = Double(i) / Double(max(1, n))
                            percent = stage == "比较画面" ? 0.82 + part * 0.18 : part * 0.82
                        }
                    }
                }
            }
            do {
                let result = try await withTaskCancellationHandler(
                    operation: { try await job.value }, onCancel: { job.cancel() })
                if !Task.isCancelled { review = result }
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}

struct SmartPanel: View {
    let review: SmartReview
    @State var tab: SmartTab
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Color.orangeKey)
                Text("智能整理").font(.system(size: 18, weight: .semibold))
                Text("\(review.scan.items.count) 张素材").font(.system(size: 12)).foregroundStyle(Color.faint)
                Spacer()
                HStack(spacing: 3) {
                    ForEach(SmartTab.allCases) { t in
                        Button {
                            tab = t
                        } label: {
                            GlyphText(symbol: t.icon, title: t.rawValue).frame(minWidth: 89)
                        }.buttonStyle(Flat(on: tab == t, blank: tab != t))
                            .accessibilityAddTraits(tab == t ? [.isSelected] : [])
                    }
                }.padding(4).background(Color.ink, in: RoundedRectangle(cornerRadius: 10))
            }.padding(.horizontal, 22).frame(height: 68)
            ThinLine()
            switch tab {
            case .cull: SimilarReview(review: review)
            case .tone: MatchReview(review: review)
            case .collage: LayoutReview(review: review)
            }
        }.frame(width: 866, height: 590).font(.system(size: 13)).background(Color.panel)
    }
}

struct SmartFooter: View {
    @EnvironmentObject var s: Studio
    let info: String
    let label: String
    let enabled: Bool
    let run: () -> Void
    var body: some View {
        ThinLine()
        HStack(spacing: 12) {
            Text(info).foregroundStyle(Color.faint).font(.system(size: 12)).lineLimit(2)
            Spacer()
            Button("取消") { s.sheet = nil }.buttonStyle(Flat()).keyboardShortcut(.cancelAction)
            Button(label, action: run).buttonStyle(Flat(key: true)).disabled(!enabled).keyboardShortcut(
                .defaultAction)
        }.padding(.horizontal, 22).frame(height: 62)
    }
}

struct ReviewThumb: View {
    let item: PhotoProfile
    let root: URL
    let active: Bool
    var checked: Bool? = nil
    var body: some View {
        Still(url: item.asset.url(in: root)).frame(width: 68, height: 70)
            .overlay(alignment: .bottomLeading) {
                Text(String(format: "%02d", item.number)).monospacedDigit().font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 5).padding(.vertical, 2).background(
                        .black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4)
                    )
                    .padding(4)
            }.overlay(alignment: .topTrailing) {
                if let checked {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle").font(
                        .system(size: 16, weight: .semibold)
                    )
                    .foregroundStyle(checked ? Color.orangeKey : Color.pale).background(
                        .black.opacity(0.7), in: Circle()
                    ).padding(4)
                }
            }.opacity(checked == false ? 0.67 : 1).outline(active)
            .accessibilityLabel("素材 \(item.number)")
    }
}
