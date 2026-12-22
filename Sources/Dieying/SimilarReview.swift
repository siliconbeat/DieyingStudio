import SwiftUI

struct SimilarReview: View {
    @EnvironmentObject var s: Studio
    let review: SmartReview
    @State private var level = SimilarityLevel.standard
    @State private var choices = [UUID: UUID]()
    @State private var skipped = Set<UUID>()

    var body: some View {
        let groups = review.groups[level] ?? []
        let output = SimilarityIndex.applying(groups, to: review.source, choices: choices, skipped: skipped)
        let changed = output.checkedChanges(from: review.source)
        VStack(spacing: 0) {
            HStack {
                Subhead("找到 \(groups.count) 组相似照片", "比较原片构图、色彩和细节")
                Picker("相似程度", selection: $level) {
                    ForEach(SimilarityLevel.allCases) { l in Text(l.title).tag(l) }
                }.pickerStyle(.segmented).frame(width: 274).onChange(of: level) { _, _ in
                    choices.removeAll()
                    skipped.removeAll()
                }
            }.padding(.horizontal, 22).frame(height: 50)
            if groups.isEmpty {
                VStack(spacing: 20) {
                    Spacer()
                    Image(systemName: "checkmark.circle").font(.system(size: 34)).foregroundStyle(Color.orangeKey)
                    Text("没有发现相似照片").font(.system(size: 18, weight: .medium))
                    Text("当前勾选会保留。想多比较一些画面，可以试试「宽松」。")
                        .foregroundStyle(Color.faint)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 9) {
                            ForEach(review.scan.items.prefix(10)) { p in
                                ReviewThumb(item: p, root: review.root, active: false)
                            }
                        }
                    }.scrollBounceBehavior(.basedOnSize).frame(height: 80).fixedSize(
                        horizontal: true, vertical: false)
                    Spacer()
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(
                    Color.ink, in: RoundedRectangle(cornerRadius: 12)
                )
                .padding(.horizontal, 22).padding(.bottom, 12)
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { i, group in
                            groupRow(group, i + 1)
                        }
                    }.padding(.horizontal, 22).padding(.bottom, 12)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            SmartFooter(info: "将变更 \(changed) 个单张勾选 · 保留原片、拼图和其他作品，可撤销", label: "应用筛选", enabled: changed > 0) {
                s.commitSmart(output, from: review, tab: .cull)
            }
        }
    }

    func groupRow(_ group: SimilarGroup, _ number: Int) -> some View {
        let skip = skipped.contains(group.id)
        let selected = choices[group.id] ?? group.keep.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("第 \(number) 组").font(.headline)
                Text("\(group.members.count) 张 · 点选要保留的素材").foregroundStyle(Color.faint)
                Spacer()
                Button(skip ? "参与筛选" : "跳过本组") {
                    if skip { skipped.remove(group.id) } else { skipped.insert(group.id) }
                }.buttonStyle(Flat(on: skip, small: true))
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(group.members) { item in
                        let chosen = item.id == selected
                        let valid = review.singles.contains(item.id)
                        Button {
                            choices[group.id] = item.id
                        } label: {
                            VStack(spacing: 7) {
                                Mini(
                                    root: review.root, assets: review.source.assets,
                                    page: Page(id: item.id, cells: [Cell(asset: item.id)]), edge: 440
                                )
                                .frame(width: 174, height: 155).outline(chosen)
                                HStack(spacing: 5) {
                                    Text(String(format: "%02d", item.number)).monospacedDigit()
                                    if item.asset.favorite {
                                        Image(systemName: "star.fill").foregroundStyle(Color.orangeKey)
                                    }
                                    if item.id == group.keep.id { Text("推荐").foregroundStyle(Color.orangeKey) }
                                    Spacer()
                                    Text(valid ? (chosen ? "保留" : "备选") : "仅素材")
                                    if valid { Image(systemName: chosen ? "checkmark.circle.fill" : "circle") }
                                }.font(.system(size: 12)).foregroundStyle(chosen ? Color.orangeKey : Color.faint)
                                Text(
                                    "细节 \(Int((item.original.detail*100).rounded()))  ·  \(item.asset.width) × \(item.asset.height)"
                                )
                                .font(.system(size: 11)).foregroundStyle(Color.faint)
                            }.frame(width: 174)
                        }.buttonStyle(.plain).disabled(skip || !valid)
                    }
                }.padding(.bottom, 6)
            }.frame(height: 219).opacity(skip ? 0.45 : 1)
        }.padding(14).background(Color.ink, in: RoundedRectangle(cornerRadius: 11))
    }
}
