import SwiftUI

extension Studio {
    func pageValue<T>(_ k: WritableKeyPath<Page, T>, _ fallback: T) -> Binding<T> {
        Binding(
            get: { self.book.page?[keyPath: k] ?? fallback },
            set: { v in self.modify(String(describing: k)) { $0[keyPath: k] = v } })
    }
    func placement<T>(_ k: WritableKeyPath<Placement, T>, _ fallback: T) -> Binding<T> {
        Binding(
            get: { self.book.cell?.placement[keyPath: k] ?? fallback },
            set: { v in self.edit(String(describing: k)) { $0.placement[keyPath: k] = v } })
    }
    func grade(_ k: WritableKeyPath<Grade, Double>) -> Binding<Double> {
        Binding(
            get: { self.book.cell?.grade[keyPath: k] ?? 0 },
            set: { v in self.edit(String(describing: k)) { $0.grade[keyPath: k] = v } })
    }
    func hsl(_ b: Band, _ k: WritableKeyPath<HSL, Double>) -> Binding<Double> {
        Binding(
            get: { self.book.cell?.grade.mix[b.rawValue]?[keyPath: k] ?? 0 },
            set: { v in
                self.edit(b.rawValue + String(describing: k)) {
                    $0.grade.mix[b.rawValue, default: HSL()][keyPath: k] = v
                }
            })
    }
    func caption<T>(_ k: WritableKeyPath<Caption, T>, _ value: T) -> Binding<T> {
        Binding(
            get: { self.book.page?.caption[keyPath: k] ?? value },
            set: { v in self.modify(String(describing: k)) { $0.caption[keyPath: k] = v } })
    }
}
struct Inspector: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(Tool.allCases) { tool in
                    Button {
                        s.tool = tool
                        if s.compare { s.switchCompare() }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: tool.icon).font(.system(size: 17, weight: .medium)).frame(height: 20)
                            Text(tool.rawValue).font(.system(size: 11.5, weight: .medium))
                        }.foregroundStyle(s.tool == tool ? Color.orangeKey : Color.faint).frame(maxWidth: .infinity)
                            .frame(height: 55)
                            .background(
                                s.tool == tool ? Color.orangeKey.opacity(0.1) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 9)
                            )
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(8)
            ThinLine()
            if s.book.page != nil {
                if s.compare {
                    Button("结束原图对比") { s.switchCompare() }.buttonStyle(Flat(on: true)).padding(.top, 12)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch s.tool {
                        case .grade: Develop()
                        case .crop: Crop()
                        case .layout: Montage()
                        case .type: Typography()
                        }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }.id(s.tool).disabled(s.compare)
            } else {
                Spacer()
                Text("请先添加作品").foregroundStyle(Color.faint)
                Spacer()
            }
        }
    }
}
struct Dial: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let step: Double
    @State private var hover = false
    init(
        _ name: String, _ binding: Binding<Double>, _ range: ClosedRange<Double> = -100...100,
        _ defaultValue: Double = 0, step: Double = 1
    ) {
        label = name
        _value = binding
        self.range = range
        self.defaultValue = defaultValue
        self.step = step
    }
    var formatted: String { String(format: step < 0.1 ? "%.2f" : (step < 1 ? "%.1f" : "%.0f"), value) }
    var body: some View {
        HStack(spacing: 7) {
            Text(label).font(.system(size: 12)).foregroundStyle(Color.pale).frame(width: 51, alignment: .leading)
                .lineLimit(1)
            GeometryReader { g in
                let w = max(1, g.size.width - 10)
                let pos = clamp((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0, 1) * w + 5
                let center = (defaultValue - range.lowerBound) / (range.upperBound - range.lowerBound) * w + 5
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.17)).frame(height: 3)
                    Capsule().fill(Color.orangeKey).frame(width: abs(pos - center), height: 3).offset(
                        x: min(pos, center))
                    Circle().fill(Color.pale).frame(width: hover ? 12 : 10, height: hover ? 12 : 10).shadow(
                        radius: 1
                    ).offset(x: pos - (hover ? 6 : 5))
                }.frame(height: 21).contentShape(Rectangle()).onHover { hover = $0 }
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { v in
                            let x = (v.location.x - 5) / w
                            let next = range.lowerBound + x * (range.upperBound - range.lowerBound)
                            value = clamp((next / step).rounded() * step, range.lowerBound, range.upperBound)
                        })
            }.frame(height: 21)
            Button {
                value = defaultValue
            } label: {
                Text(formatted).font(.system(size: 11, design: .monospaced)).foregroundStyle(
                    abs(value - defaultValue) > 0.0001 ? Color.orangeKey : Color.faint
                ).frame(width: 39, alignment: .trailing).contentShape(Rectangle())
            }.buttonStyle(.plain).help("点击还原 \(label)")
        }.frame(height: 23).accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(
            formatted
        )
        .accessibilityAdjustableAction { dir in
            value = clamp(value + (dir == .increment ? step : -step), range.lowerBound, range.upperBound)
        }
    }
}
struct Swatches: View {
    @Binding var hex: String
    let options = ["FFFFFF", "FBF8F2", "E3D6C2", "A5B6B0", "283843", "222222", "000000"]
    var body: some View {
        HStack(spacing: 7) {
            ForEach(options, id: \.self) { v in
                Button {
                    hex = v
                } label: {
                    Circle().fill(Color(v)).frame(width: 19, height: 19).overlay(Circle().stroke(Color.line))
                        .padding(2).overlay(
                            Circle().stroke(hex == v ? Color.orangeKey : Color.clear, lineWidth: 1.5))
                }.buttonStyle(.plain).help("#" + v)
            }
            Spacer(minLength: 1)
            ColorPicker(
                "", selection: Binding(get: { Color(hex) }, set: { hex = NSColor($0).hex }), supportsOpacity: false
            ).labelsHidden().frame(width: 24).help("自定义颜色")
        }
    }
}
private struct Histogram: View {
    let values: [Double]
    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            for x in [0.25, 0.5, 0.75] {
                let rect = CGRect(x: size.width * x, y: 0, width: 0.7, height: size.height)
                ctx.fill(Path(rect), with: .color(Color.line))
            }
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            for (i, v) in values.enumerated() {
                path.addLine(
                    to: CGPoint(x: Double(i) * size.width / Double(values.count - 1), y: size.height * (1 - v)))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            ctx.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [Color("646B77"), Color("C5CAD3"), Color("FFF1D9")]), startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: 0)))
        }.frame(height: 49).padding(.horizontal, 5).padding(.top, 6).background(Color.ink).outline(false, 5).help(
            "当前作品亮度直方图")
    }
}
struct Develop: View {
    @EnvironmentObject var s: Studio
    @State var band = Band.orange
    @State var mixOpen = false
    @State var curveOpen = false
    var body: some View {
        Group {
            Histogram(values: s.stats)
            quick
            presets
            ThinLine()
            VStack(spacing: 5) {
                Subhead("光线").padding(.bottom, 4)
                Dial("曝光", s.grade(\.ev), -3...3, step: 0.05)
                Dial("对比度", s.grade(\.contrast))
                Dial("高光", s.grade(\.highlights))
                Dial("阴影", s.grade(\.shadows))
                Dial("黑位", s.grade(\.black))
            }
            ThinLine()
            VStack(spacing: 5) {
                Subhead("色彩").padding(.bottom, 4)
                Dial("色温", s.grade(\.temperature))
                Dial("色调", s.grade(\.tint))
                Dial("饱和度", s.grade(\.saturation))
                Dial("自然饱和", s.grade(\.vibrance))
            }
            ThinLine()
            colorMix
            DisclosureGroup("明暗曲线", isExpanded: $curveOpen) {
                VStack(spacing: 6) {
                    Dial("暗部", s.grade(\.low))
                    Dial("中间调", s.grade(\.mid))
                    Dial("亮部", s.grade(\.high))
                }.padding(.top, 8)
            }
            ThinLine()
            VStack(spacing: 5) {
                Subhead("细节与效果").padding(.bottom, 4)
                Dial("清晰度", s.grade(\.texture), 0...100)
                Dial("锐化", s.grade(\.sharpen), 0...100)
                Dial("降噪", s.grade(\.noise), 0...100)
                Dial("暗角", s.grade(\.vignette), 0...100)
                Dial("褪色", s.grade(\.fade), 0...100)
            }
            Note("点击滑杆右边的数值可还原该项。")
        }
    }
    var quick: some View {
        HStack(spacing: 7) {
            Button {
                s.auto()
            } label: {
                GlyphText(symbol: "wand.and.stars", title: "自动").frame(maxWidth: .infinity)
            }.buttonStyle(Flat(on: true, small: true)).help("按当前原片分析亮度，替换调色参数")
            Button("还原") { s.edit { $0.grade = Grade() } }.buttonStyle(Flat(small: true))
            Menu {
                Button("复制调色") {
                    s.copied = s.book.cell?.grade
                    s.tell("已复制调色参数")
                }
                Button("粘贴调色") { if let g = s.copied { s.edit { $0.grade = g } } }.disabled(s.copied == nil)
                Divider()
                Button("按每张照片统一色调…") { s.showSmart(.tone) }.disabled(s.book.assets.count < 2)
                Button("应用到本张所有格子") { if let g = s.book.cell?.grade { s.apply(g, toAll: false) } }.disabled(
                    s.book.page?.layout == .single)
                Button("应用到已勾选作品的全部照片") { if let g = s.book.cell?.grade { s.apply(g, toAll: true) } }.disabled(
                    !s.book.pages.contains(where: \.selected))
            } label: {
                GlyphText(symbol: "square.on.square", title: "同步").font(.system(size: 12)).padding(.horizontal, 8)
                    .frame(height: 26).background(Color.raised, in: RoundedRectangle(cornerRadius: 6))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }
    var presets: some View {
        VStack(spacing: 8) {
            HStack {
                Subhead("预设")
                Button {
                    s.sheet = .look
                } label: {
                    GlyphText(symbol: "plus", title: "存为预设").font(.system(size: 11)).foregroundStyle(
                        Color.orangeKey)
                }.buttonStyle(.plain)
            }
            ScrollView(.horizontal, showsIndicators: true) {
                LazyHStack(spacing: 7) {
                    if let a = s.book.active, let root = s.root {
                        ForEach(s.allLooks) { look in
                            Button {
                                s.edit { $0.grade = look.grade }
                            } label: {
                                VStack(spacing: 5) {
                                    LookTile(url: a.url(in: root), g: look.grade).frame(width: 56, height: 54)
                                        .outline(s.book.cell?.grade == look.grade, 6)
                                    Text(look.name).font(.system(size: 11)).lineLimit(1).frame(width: 56)
                                }
                            }.buttonStyle(.plain).help(look.name)
                                .contextMenu {
                                    if s.savedLooks.contains(look) {
                                        Button("删除预设", role: .destructive) {
                                            s.confirm("删除预设「\(look.name)」？", "删除") {
                                                s.updateLooks(s.savedLooks.filter { $0 != look })
                                            }
                                        }
                                    }
                                }
                        }
                    }
                }.padding(.bottom, 7)
            }.frame(height: 84)
        }
    }
    var colorMix: some View {
        DisclosureGroup("分色调节 · HSL", isExpanded: $mixOpen) {
            VStack(spacing: 6) {
                HStack(spacing: 7) {
                    ForEach(Band.allCases) { b in
                        Button {
                            band = b
                        } label: {
                            Circle().fill(Color(hue: b.center / 360, saturation: 0.72, brightness: 0.96)).frame(
                                width: 20, height: 20
                            ).padding(2)
                                .overlay(Circle().stroke(band == b ? Color.white : Color.clear, lineWidth: 1.5))
                        }.buttonStyle(.plain).help(b.rawValue + "色")
                    }
                }.padding(.vertical, 7)
                Dial("色相", s.hsl(band, \.hue), -45...45)
                Dial("饱和度", s.hsl(band, \.saturation))
                Dial("明度", s.hsl(band, \.light))
            }.padding(.top, 5)
        }
    }
}
struct LookTile: View {
    let url: URL
    let g: Grade
    @State var image: CGImage?
    var body: some View {
        ZStack {
            Color.raised
            if let image { PhotoView(cg: image) }
        }.task(id: url) {
            let cg = await Thumb.load {
                let original = try Engine.decode(url, edge: 196, cache: true)
                let tuned = Engine.tone(CIImage(cgImage: original), g)
                guard let img = Engine.context.createCGImage(tuned, from: tuned.extent) else {
                    throw StudioError("无法预览")
                }
                return img
            }
            if !Task.isCancelled { image = cg }
        }
    }
}
