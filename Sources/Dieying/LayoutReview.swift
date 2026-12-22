import SwiftUI

struct LayoutReview: View {
    @EnvironmentObject var s: Studio
    let review: SmartReview
    @State private var pool: [UUID]
    @State private var hero: UUID?
    @State private var ratio: Ratio?
    @State private var ideas: [CollageAdvice] = []
    @State private var choice = 0
    @State private var alternatives = false
    @State private var rendered: Key?
    struct Key: Equatable {
        let ids: [UUID]
        let ratio: Ratio?
        let hero: UUID?
    }

    init(review: SmartReview) {
        self.review = review
        _pool = State(initialValue: review.suggested)
    }

    var body: some View {
        let key = Key(ids: pool, ratio: ratio, hero: hero)
        let ready = rendered == key && ideas.indices.contains(choice)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("比例", selection: $ratio) {
                    Text("自动").tag(Optional<Ratio>.none)
                    ForEach(Ratio.allCases.filter { $0 != .original }) { r in
                        Text(r.rawValue).tag(Optional(r))
                    }
                }.frame(width: 140)
                Picker("主图", selection: $hero) {
                    Text("自动").tag(Optional<UUID>.none)
                    ForEach(pool, id: \.self) { id in
                        if let p = review.scan.byID[id] { Text("素材 \(p.number)").tag(Optional(id)) }
                    }
                }.frame(width: 135)
                Spacer()
                Toggle("同时添加备选", isOn: $alternatives).toggleStyle(.checkbox).disabled(ideas.count < 2)
                Button("自动选片") {
                    pool = review.suggested
                    hero = nil
                }.buttonStyle(Flat(small: true))
                Button("清空") {
                    pool = []
                    hero = nil
                }.buttonStyle(Flat(small: true))
            }.padding(.horizontal, 22).frame(height: 50)
            Group {
                if pool.count < 2 {
                    Text("从下方选择 2–9 张照片，自动选片会避开相似素材。").foregroundStyle(Color.faint)
                } else if ready {
                    HStack(spacing: 14) {
                        ForEach(Array(ideas.enumerated()), id: \.element.id) { j, idea in
                            Button {
                                choice = j
                            } label: {
                                card(idea, j)
                            }.buttonStyle(.plain)
                                .accessibilityLabel(
                                    "方案 \(j+1) \(idea.page.layout.rawValue) \(idea.page.ratio.rawValue)")
                        }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 22)
            HStack {
                Text("已选 \(pool.count) / 9").fontWeight(.medium)
                Text("点缩略图增减素材，主图优先放在最大格。").foregroundStyle(Color.faint)
                Spacer()
                if ready {
                    Text("方案 \(choice+1) · \(ideas[choice].summary)").foregroundStyle(Color.orangeKey)
                }
            }.font(.system(size: 12)).padding(.horizontal, 22).frame(height: 38)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(review.scan.items) { item in
                        let selected = pool.contains(item.id)
                        Button {
                            if selected {
                                pool.removeAll { $0 == item.id }
                                if hero == item.id { hero = nil }
                            } else if pool.count < 9 {
                                pool.append(item.id)
                            }
                        } label: {
                            ReviewThumb(item: item, root: review.root, active: selected, checked: selected)
                        }.buttonStyle(.plain).disabled(pool.count >= 9 && !selected)
                    }
                }.padding(.horizontal, 22)
            }.frame(height: 86).padding(.bottom, 4)
            SmartFooter(
                info: alternatives && ideas.count > 1 ? "新增所有方案，仅勾选当前方案。已有作品保持不变。" : "在当前作品之后新增可编辑拼图，已有作品保持不变。",
                label: "添加拼图", enabled: ready
            ) {
                guard ready else { return }
                var pages = [ideas[choice].page]
                if alternatives {
                    for (i, idea) in ideas.enumerated() where i != choice {
                        var page = idea.page
                        page.selected = false
                        pages.append(page)
                    }
                }
                s.commitSmart(review.source.addingCollages(pages), from: review, tab: .collage)
            }
        }.task(id: key) {
            let items = key.ids.compactMap { review.scan.byID[$0] }
            let job = Task.detached(priority: .userInitiated) {
                CollageAdvice.recommend(items, ratio: key.ratio, hero: key.hero, stop: { Task.isCancelled })
            }
            let results = await withTaskCancellationHandler(
                operation: { await job.value }, onCancel: { job.cancel() })
            if !Task.isCancelled {
                ideas = results
                choice = 0
                rendered = key
            }
        }
    }

    func card(_ idea: CollageAdvice, _ j: Int) -> some View {
        VStack(spacing: 10) {
            Mini(root: review.root, assets: review.source.assets, page: idea.page, edge: 660)
                .background(Color.ink).clipShape(RoundedRectangle(cornerRadius: 5))
            HStack {
                Image(systemName: choice == j ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(choice == j ? Color.orangeKey : Color.faint)
                Text(idea.page.layout.rawValue).fontWeight(.medium)
                Text(idea.page.ratio.rawValue).foregroundStyle(Color.faint)
                Spacer()
                if j == 0 { Text("推荐").foregroundStyle(Color.orangeKey) }
            }.font(.system(size: 13))
        }.padding(10).frame(maxWidth: 365, maxHeight: .infinity)
            .background(choice == j ? Color.orangeKey.opacity(0.09) : Color.raised)
            .outline(choice == j, 10)
    }
}
