import SwiftUI

struct Ratios: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Subhead("画布比例")
                Button("小红书 3:4") { s.modify { $0.ratio = .red } }.buttonStyle(.plain).font(.caption)
                    .foregroundStyle(Color.orangeKey)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 6) {
                ForEach(Ratio.allCases) { r in
                    Button {
                        s.modify { $0.ratio = r }
                    } label: {
                        Text(r.rawValue).font(.system(size: 11, weight: .medium)).fixedSize().frame(
                            maxWidth: .infinity, minHeight: 27
                        )
                        .foregroundStyle(s.book.page?.ratio == r ? Color.orangeKey : Color.pale)
                        .background(
                            s.book.page?.ratio == r ? Color.orangeKey.opacity(0.13) : Color.raised,
                            in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain).help(r == .original ? "按第一格的照片比例设置画布" : r.rawValue)
                }
            }
        }
    }
}
struct Crop: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        Ratios()
        ThinLine()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Subhead("取景", s.book.page?.layout == .single ? nil : "第 \(s.book.slot+1) 格")
                Button("重置构图") { s.edit { $0.placement = Placement() } }.buttonStyle(Flat(small: true))
            }
            Picker("", selection: s.placement(\.fit, false)) {
                Text("填满画框").tag(false)
                Text("完整显示").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            VStack(spacing: 6) {
                Dial("缩放", s.placement(\.zoom, 1), 1...5, 1, step: 0.01)
                Dial("水平位置", s.placement(\.x, 0), -1...1, step: 0.01)
                Dial("垂直位置", s.placement(\.y, 0), -1...1, step: 0.01)
            }.disabled(s.book.cell?.placement.fit == true)
            Note("双指捏合调整取景，拖动画面移动照片。完整显示会保留全图，并用底色填空。")
        }
        ThinLine()
        VStack(spacing: 9) {
            Subhead("旋转与校正")
            HStack {
                IconButton("rotate.left", "向左旋转 90°") {
                    s.edit { $0.placement.turns = ($0.placement.turns + 3) % 4 }
                }
                IconButton("rotate.right", "向右旋转 90°") {
                    s.edit { $0.placement.turns = ($0.placement.turns + 1) % 4 }
                }
                IconButton(
                    "arrow.left.and.right.righttriangle.left.righttriangle.right", "水平镜像",
                    on: s.book.cell?.placement.mirror == true
                ) { s.edit { $0.placement.mirror.toggle() } }
                Spacer()
                Button("辅助线") { s.grid.toggle() }.buttonStyle(Flat(on: s.grid, small: true))
            }
            Dial("拉直", s.placement(\.angle, 0), -30...30, step: 0.1)
            Dial("水平透视", s.placement(\.horizontal, 0))
            Dial("垂直透视", s.placement(\.vertical, 0))
        }
        ThinLine()
        Paper()
    }
}
struct Paper: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(spacing: 7) {
            Subhead("画框与底色")
            Dial("外边距", s.pageValue(\.margin, 0), 0...12, step: 0.1)
            if s.book.page?.layout != .single { Dial("间距", s.pageValue(\.gap, 1), 0...8, 1, step: 0.1) }
            Dial("圆角", s.pageValue(\.corner, 0), 0...12, step: 0.1)
            Swatches(hex: s.pageValue(\.paper, "FBF8F2")).padding(.top, 5)
        }
    }
}
struct Montage: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        if let p = s.book.page {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Subhead("拼图版式")
                    Button {
                        s.layout(.hero, new: true)
                    } label: {
                        GlyphText(symbol: "plus", title: "新建拼图")
                    }.buttonStyle(Flat(on: true, small: true)).help("保留当前作品，另建一张上大下二拼图")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 7) {
                    ForEach(Layout.allCases) { l in
                        Button {
                            s.layout(l, new: false)
                        } label: {
                            TileMap(l: l, active: l == p.layout)
                        }.buttonStyle(.plain).help("将当前作品改为「\(l.rawValue)」").accessibilityLabel(l.rawValue)
                    }
                }
                Button {
                    s.showSmart(.collage)
                } label: {
                    GlyphText(symbol: "sparkles", title: "按照片推荐拼图").frame(maxWidth: .infinity)
                }.buttonStyle(Flat(on: true, small: true)).disabled(s.book.assets.count < 2)
                Note("点击版式修改当前作品。点选格子后，从下方素材换图。")
                if p.layout.adjustable {
                    Dial("分割比例", s.pageValue(\.split, 0.5), 0.25...0.75, 0.5, step: 0.01)
                }
                if p.layout != .single {
                    HStack {
                        Text("第 \(s.book.slot+1) 格").font(.system(size: 12, weight: .medium))
                        Spacer()
                        Menu("交换位置") {
                            ForEach(p.cells.indices, id: \.self) { i in
                                if i != s.book.slot {
                                    Button("与第 \(i+1) 格交换") {
                                        let j = s.book.slot
                                        s.modify { $0.cells.swapAt(j, i) }
                                        s.chooseSlot(i)
                                    }
                                }
                            }
                        }.fixedSize()
                        Button("裁切") { s.tool = .crop }.buttonStyle(Flat(small: true))
                    }
                }
            }
            ThinLine()
            Paper()
            ThinLine()
            Ratios()
        }
    }
}
struct TileMap: View {
    let l: Layout
    let active: Bool
    var body: some View {
        VStack(spacing: 4) {
            Canvas { ctx, size in
                for b in l.boxes() {
                    let r = CGRect(
                        x: b.minX * size.width, y: b.minY * size.height, width: b.width * size.width,
                        height: b.height * size.height)
                    ctx.fill(
                        Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 1),
                        with: .color(active ? .orangeKey : Color("AAAEB7")))
                }
            }.frame(width: 33, height: 33)
            Text(l.rawValue).font(.system(size: 10.5)).foregroundStyle(active ? Color.orangeKey : Color.faint)
        }.frame(maxWidth: .infinity, minHeight: 62).background(
            active ? Color.orangeKey.opacity(0.13) : Color.raised, in: RoundedRectangle(cornerRadius: 7))
    }
}
struct Typography: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Subhead("封面文字")
                Button("清空") { s.modify { $0.caption = Caption() } }.buttonStyle(Flat(small: true))
            }
            TextField(
                "输入标题，可分三行",
                text: Binding(
                    get: { s.book.page?.caption.title ?? "" },
                    set: { v in
                        let text = v.components(separatedBy: "\n").prefix(3).joined(separator: "\n")
                        s.modify("title") { $0.caption.title = String(text.prefix(150)) }
                    }), axis: .vertical
            ).lineLimit(1...3).textFieldStyle(.roundedBorder)
            TextField(
                "副标题或地点",
                text: Binding(
                    get: { s.book.page?.caption.subtitle ?? "" },
                    set: { v in s.modify("subtitle") { $0.caption.subtitle = String(v.prefix(120)) } })
            ).textFieldStyle(.roundedBorder)
            Note("在画布上拖动可调整文字高度。标题过长时会自动缩小。")
            HStack {
                Button("杂志") {
                    s.modify {
                        $0.caption.font = .song
                        $0.caption.align = .left
                        $0.caption.size = 8
                        $0.caption.y = 83
                        $0.caption.tracking = 3
                        $0.caption.shade = 42
                    }
                }.buttonStyle(Flat(small: true))
                Button("海报") {
                    s.modify {
                        $0.caption.font = .bold
                        $0.caption.align = .center
                        $0.caption.size = 11
                        $0.caption.y = 50
                        $0.caption.tracking = 1
                        $0.caption.shade = 24
                    }
                }.buttonStyle(Flat(small: true))
                Button("题签") {
                    s.modify {
                        $0.caption.font = .kai
                        $0.caption.align = .right
                        $0.caption.size = 6
                        $0.caption.y = 12
                        $0.caption.tracking = 10
                        $0.caption.shade = 22
                    }
                }.buttonStyle(Flat(small: true))
            }
        }
        ThinLine()
        VStack(alignment: .leading, spacing: 10) {
            Picker("字体", selection: s.caption(\.font, .song)) {
                ForEach(Letter.allCases) { f in Text(f.rawValue).tag(f) }
            }
            Picker("对齐", selection: s.caption(\.align, .left)) {
                ForEach(Align.allCases) { a in Text(a.rawValue).tag(a) }
            }.pickerStyle(.segmented)
            Dial("字号", s.caption(\.size, 8), 2...18, 8, step: 0.1)
            Dial("字距", s.caption(\.tracking, 3), -5...40, 3, step: 0.5)
            Dial("高度位置", s.caption(\.y, 83), 3...97, 83, step: 0.5)
            Dial("左右留白", s.caption(\.inset, 7), 1...30, 7, step: 0.5)
        }
        ThinLine()
        Subhead("文字颜色")
        Swatches(hex: s.caption(\.color, "FFFFFF"))
        Dial("渐变衬底", s.caption(\.shade, 42), 0...100, 42)
        Toggle("文字阴影", isOn: s.caption(\.shadow, true)).toggleStyle(.switch).controlSize(.small)
    }
}
