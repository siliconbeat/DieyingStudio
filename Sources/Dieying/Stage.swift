import SwiftUI

struct Stage: View {
    @EnvironmentObject var s: Studio
    @State private var start: Placement?
    @State private var lens = CGSize.zero
    @State private var firstLens: CGSize?
    @State private var startZoom: Double?
    @State private var startTitle: Double?
    @State private var dragging = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                if let a = s.book.active {
                    if let root = s.root { CaptureButton(asset: a, root: root) }
                    Text(a.name).lineLimit(1).truncationMode(.middle)
                    Text("·  \(String(a.width)) × \(String(a.height))").layoutPriority(1)
                }
                Spacer()
                if s.rendering { ProgressView().controlSize(.mini) }
                if let p = s.book.page {
                    Text(p.ratio.rawValue).monospacedDigit().padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.raised, in: RoundedRectangle(cornerRadius: 4))
                }
            }.font(.system(size: 11)).foregroundStyle(Color.faint).padding(.horizontal, 17).frame(height: 37)
            GeometryReader { geo in
                ZStack {
                    if let err = s.renderError {
                        VStack {
                            Text(err).foregroundStyle(Color.faint)
                            Button("重新加载") { s.refresh() }.buttonStyle(Flat())
                        }.padding()
                    } else if let page = s.book.page {
                        let size = fit(geo.size, page.aspect(s.book.assets))
                        stage(page, size).frame(width: size.width, height: size.height)
                            .shadow(color: .black.opacity(0.55), radius: 9, y: 3)
                            .scaleEffect(s.magnification)
                            .offset(lens)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "photo.stack").font(.largeTitle)
                            Text("点击下方素材新建一张作品")
                        }.foregroundStyle(Color.faint)
                    }
                    if s.compare && !s.splitCompare {
                        Text("原图 · 保留构图").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10)
                            .padding(.vertical, 6).background(.black.opacity(0.72), in: Capsule()).frame(
                                maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading
                            ).padding(10).allowsHitTesting(false)
                    }
                }.frame(width: geo.size.width, height: geo.size.height).clipped()
            }.padding(.horizontal, 18)
            HStack(spacing: 6) {
                IconButton("squareshape.split.3x3", "九宫格辅助线", on: s.grid) { s.grid.toggle() }
                IconButton("minus.magnifyingglass", "缩小查看") { zoom(-0.5) }.disabled(s.magnification <= 1)
                Button(s.magnification == 1 ? "适合窗口" : "\(Int(s.magnification*100))%") { zoom(-4) }.font(
                    .system(size: 11)
                ).buttonStyle(.plain).foregroundStyle(Color.faint)
                IconButton("plus.magnifyingglass", "放大查看") { zoom(0.5) }.disabled(
                    s.magnification >= 3 || (s.compare && s.splitCompare))
                Spacer(minLength: 2)
                if s.compare && s.splitCompare {
                    Note("左原图 · 右效果")
                } else if s.magnification > 1 {
                    Note("拖动查看")
                } else if s.tool == .type && s.book.page?.caption.visible == true {
                    Note("拖动文字")
                } else if let p = s.book.page, p.cells.count > 1 {
                    Text("第 \(s.book.slot+1) 格").font(.caption).foregroundStyle(Color.orangeKey)
                }
                Spacer(minLength: 2)
                IconButton("chevron.left", "上一张  ⌘←") { s.step(-1) }.disabled(s.book.index == 0)
                Text("\(s.book.pages.isEmpty ? 0 : s.book.index+1) / \(s.book.pages.count)").font(
                    .system(size: 11, design: .monospaced))
                IconButton("chevron.right", "下一张  ⌘→") { s.step(1) }.disabled(
                    s.book.index >= s.book.pages.count - 1)
            }.frame(height: 44).padding(.horizontal, 12)
        }.background(Color.workbench)
            .onChange(of: s.magnification) { _, v in if v == 1 { lens = .zero } }
            .onChange(of: s.book.current) { _, _ in lens = .zero }
    }
    func zoom(_ delta: Double) {
        s.magnification = clamp(s.magnification + delta, 1, 3)
        s.refresh()
    }
    func fit(_ area: CGSize, _ ratio: Double) -> CGSize {
        let width = max(1, min(area.width - 2, (area.height - 2) * ratio))
        return CGSize(width: width, height: width / ratio)
    }
    func stage(_ p: Page, _ size: CGSize) -> some View {
        let frames = p.frames(size)
        return ZStack(alignment: .topLeading) {
            if let image = s.preview?.image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).frame(
                    width: size.width, height: size.height)
            } else {
                Color.raised
            }
            if s.compare && s.splitCompare, let root = s.root {
                SplitPreview(page: p, assets: s.book.assets, root: root, size: size).id(p.id)
            }
            if !s.compare && !s.focus && s.magnification == 1 && s.tool != .type {
                if frames.indices.contains(s.book.slot) {
                    let f = frames[s.book.slot]
                    if frames.count > 1 {
                        RoundedRectangle(cornerRadius: p.corner * min(size.width, size.height) / 100)
                            .strokeBorder(Color.orangeKey, lineWidth: 1.7).frame(width: f.width, height: f.height)
                            .offset(x: f.minX, y: f.minY)
                    }
                    if s.grid || dragging {
                        Path { path in
                            for pos in [1.0 / 3, 2.0 / 3] {
                                path.move(to: CGPoint(x: f.minX + f.width * pos, y: f.minY))
                                path.addLine(to: CGPoint(x: f.minX + f.width * pos, y: f.maxY))
                                path.move(to: CGPoint(x: f.minX, y: f.minY + f.height * pos))
                                path.addLine(to: CGPoint(x: f.maxX, y: f.minY + f.height * pos))
                            }
                        }.stroke(.white.opacity(0.75), lineWidth: 0.7).shadow(radius: 2)
                    }
                }
            }
        }.frame(width: size.width, height: size.height).contentShape(Rectangle())
            .gesture(drag(frames, size))
            .simultaneousGesture(
                MagnifyGesture().onChanged { v in
                    guard !s.compare, !s.focus, let c = s.book.cell else { return }
                    if startZoom == nil { startZoom = c.placement.zoom }
                    let z = clamp((startZoom ?? 1) * v.magnification, 1, 5)
                    s.edit("pinch") {
                        $0.placement.fit = false
                        $0.placement.zoom = z
                    }
                }.onEnded { _ in startZoom = nil }
            )
            .dropDestination(for: String.self) { strings, point in
                guard !s.compare, let raw = strings.first, let id = UUID(uuidString: raw), let a = s.book.asset(id),
                    let slot = frames.firstIndex(where: { $0.contains(point) })
                else { return false }
                s.replace(a, slot: slot)
                return true
            }
    }
    func drag(_ frames: [CGRect], _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { v in
            if s.magnification > 1 {
                if firstLens == nil { firstLens = lens }
                let anchor = firstLens ?? .zero
                let dx = size.width * (s.magnification - 1) / 2
                let dy = size.height * (s.magnification - 1) / 2
                lens = CGSize(
                    width: clamp(anchor.width + v.translation.width * s.magnification, -dx, dx),
                    height: clamp(anchor.height + v.translation.height * s.magnification, -dy, dy))
                return
            }
            if s.compare || s.focus { return }
            if s.tool == .type, let cap = s.book.page?.caption, cap.visible {
                if startTitle == nil { startTitle = cap.y }
                let new = clamp((startTitle ?? 50) + 100 * v.translation.height / size.height, 3, 97)
                s.modify("captionY") { $0.caption.y = new }
                return
            }
            guard let i = frames.firstIndex(where: { $0.contains(v.startLocation) }) else { return }
            if start == nil {
                s.chooseSlot(i)
                start = s.book.cell?.placement
            }
            guard let t = start, !t.fit, let a = s.book.active else { return }
            let source = CGSize(width: t.flipped ? a.height : a.width, height: t.flipped ? a.width : a.height)
            let travel = Engine.position(source, in: frames[i], t).travel
            if abs(v.translation.width) + abs(v.translation.height) < 1 { return }
            dragging = true
            s.edit("drag\(i)") { c in
                if travel.width > 0.1 { c.placement.x = clamp(t.x + v.translation.width / travel.width, -1, 1) }
                if travel.height > 0.1 { c.placement.y = clamp(t.y + v.translation.height / travel.height, -1, 1) }
            }
        }.onEnded { _ in
            start = nil
            firstLens = nil
            dragging = false
            startTitle = nil
        }
    }
}

private struct SplitPreview: View {
    let page: Page
    let assets: [Asset]
    let root: URL
    let size: CGSize
    @State var original: CGImage?
    @State var fraction = 0.5
    var body: some View {
        ZStack(alignment: .leading) {
            if let image = original {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .frame(width: size.width, height: size.height)
                    .mask(alignment: .leading) { Rectangle().frame(width: size.width * fraction) }
                Rectangle().fill(Color.white).frame(width: 1.4, height: size.height)
                    .shadow(color: .black.opacity(0.6), radius: 2).offset(x: size.width * fraction - 0.7)
                Image(systemName: "arrow.left.and.right").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.ink).frame(width: 30, height: 30)
                    .background(Color.white, in: Circle()).shadow(radius: 3)
                    .offset(x: size.width * fraction - 15)
            }
        }.frame(width: size.width, height: size.height, alignment: .leading)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0).onChanged { v in fraction = clamp(v.location.x / size.width, 0, 1) }
            )
            .task(id: page) {
                let img = await Thumb.load {
                    try Engine.render(
                        page, assets: assets, root: root,
                        size: Engine.size(aspect: page.aspect(assets), edge: 1664), space: Engine.p3, original: true
                    ).image
                }
                if !Task.isCancelled { original = img }
            }
    }
}
