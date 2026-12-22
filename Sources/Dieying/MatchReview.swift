import SwiftUI

struct MatchReview: View {
    @EnvironmentObject var s: Studio
    let review: SmartReview
    @State private var all = false
    @State private var ignored = Set<UUID>()
    @State private var anchor: UUID?
    @State private var focus: UUID?
    @State private var strength = 65.0

    var body: some View {
        let ids = review.source.photoIDs(allPages: all)
        let available = review.scan.items.filter { ids.contains($0.id) }
        let pool = available.filter { !ignored.contains($0.id) }
        let match = ToneMatch(pool, reference: anchor, strength: strength / 100)
        let current = available.first { $0.id == focus } ?? available.first
        let updated = match.applying(to: review.source, allPages: all)
        let edits = updated.gradeChanges(from: review.source)
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Picker("范围", selection: $all) {
                    Text("已勾选").tag(false)
                    Text("全部作品").tag(true)
                }.pickerStyle(.segmented).frame(width: 185)
                    .onChange(of: all) { _, _ in
                        ignored.removeAll()
                        anchor = nil
                        focus = nil
                    }
                Picker("参考", selection: $anchor) {
                    Text("整组中值").tag(Optional<UUID>.none)
                    ForEach(pool) { item in Text("素材 \(item.number)").tag(Optional(item.id)) }
                }.frame(width: 160)
                Spacer()
                Text("强度")
                Slider(value: $strength, in: 0...100, step: 1).frame(width: 140)
                Text("\(Int(strength))%").monospacedDigit().foregroundStyle(Color.orangeKey).frame(width: 43)
            }.frame(height: 48).padding(.horizontal, 22)
            if let item = current {
                HStack(spacing: 12) {
                    comparison("当前", page: item.page())
                    comparison("统一后", page: item.page(match.grade(for: item)))
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 22)
                HStack(spacing: 9) {
                    Text("素材 \(item.number)").font(.system(size: 13, weight: .semibold))
                    if ignored.contains(item.id) {
                        Text("已排除，保留当前调色").foregroundStyle(Color.faint)
                    } else if item.id == anchor {
                        Text("参考图，保持不变").foregroundStyle(Color.orangeKey)
                    } else if let change = match.changes[item.id] {
                        Text(change.summary).monospacedDigit().foregroundStyle(Color.faint)
                        if change.protectedLight { Text("明暗保护").foregroundStyle(Color.orangeKey) }
                    }
                    Spacer()
                    Button(item.id == anchor ? "取消参考" : "以此为参考") {
                        anchor = item.id == anchor ? nil : item.id
                    }.buttonStyle(Flat(on: item.id == anchor, small: true)).disabled(ignored.contains(item.id))
                    Button(ignored.contains(item.id) ? "重新加入" : "排除此图") {
                        if ignored.contains(item.id) {
                            ignored.remove(item.id)
                        } else {
                            ignored.insert(item.id)
                            if anchor == item.id { anchor = nil }
                        }
                    }.buttonStyle(Flat(small: true))
                }.font(.system(size: 12)).padding(.horizontal, 22).frame(height: 45)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(available) { p in
                            Button {
                                focus = p.id
                            } label: {
                                ReviewThumb(item: p, root: review.root, active: item.id == p.id)
                                    .opacity(ignored.contains(p.id) ? 0.4 : 1.0)
                                    .overlay(alignment: .topTrailing) {
                                        if p.id == anchor {
                                            Image(systemName: "scope").padding(5).background(
                                                .black.opacity(0.75), in: Circle()
                                            ).foregroundStyle(Color.orangeKey)
                                        }
                                    }
                            }.buttonStyle(.plain).help("查看素材 \(p.number) 的调整效果")
                        }
                    }.padding(.horizontal, 22)
                }.frame(height: 86).padding(.bottom, 4)
            } else {
                Text("没有可调整的作品，请切换到「全部作品」或先添加单张。")
                    .foregroundStyle(Color.faint).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            let info = pool.count < 2 ? "请至少选两张不同的素材" : "\(pool.count) 张素材 · 调整 \(edits) 个画面，保留各自的构图和细节设置"
            SmartFooter(info: info, label: "应用色调", enabled: edits > 0 && pool.count >= 2) {
                s.commitSmart(updated, from: review, tab: .tone)
            }
        }
    }
    func comparison(_ title: String, page: Page) -> some View {
        Mini(root: review.root, assets: review.source.assets, page: page, edge: 720, wait: true)
            .id(page.cells[0].asset)
            .background(Color.workbench).outline(false, 9)
            .overlay(alignment: .topLeading) {
                Text(title).font(.system(size: 12, weight: .medium)).padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.black.opacity(0.65), in: Capsule()).padding(10)
            }
    }
}
