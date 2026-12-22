import AppKit
import CoreImage
import UniformTypeIdentifiers

func clamp<T: Comparable>(_ x: T, _ a: T, _ b: T) -> T { min(max(x, a), b) }
struct StudioError: LocalizedError {
    let message: String
    init(_ text: String) { message = text }
    var errorDescription: String? { message }
}
enum Ratio: String, Codable, CaseIterable, Identifiable {
    case original = "原片"
    case red = "3:4"
    case square = "1:1"
    case story = "9:16"
    case portrait = "4:5"
    case landscape = "4:3"
    case wide = "16:9"
    case film = "3:2"
    case vertical = "2:3"
    case cinema = "2.35:1"
    var id: String { rawValue }
    var value: Double {
        let pair = rawValue.split(separator: ":").compactMap { Double($0) }
        return pair.count == 2 ? pair[0] / pair[1] : 0.75
    }
}
enum Layout: String, Codable, CaseIterable, Identifiable {
    case single = "单张"
    case rows = "上下"
    case cols = "左右"
    case hero = "上大下二"
    case foot = "上二下大"
    case left = "左大右二"
    case right = "左二右大"
    case strips = "三横"
    case vertical = "三竖"
    case grid = "四格"
    case lead = "一主三副"
    case five = "五格"
    case six = "六格"
    case seven = "七格"
    case eight = "八格"
    case nine = "九格"
    var id: String { rawValue }
    var count: Int { boxes().count }
    var adjustable: Bool { [.rows, .cols, .hero, .foot, .left, .right, .lead, .five, .seven].contains(self) }
    // Unit rectangles use a top-left origin, shared by the canvas, hit-testing and the exporter.
    func boxes(_ split: Double = 0.56) -> [CGRect] {
        func grid(_ cols: Int, _ rows: Int, _ top: Double = 0, _ bottom: Double = 1) -> [CGRect] {
            let width = 1.0 / Double(cols)
            let height = (bottom - top) / Double(rows)
            return (0..<(cols * rows)).map { k in
                CGRect(
                    x: Double(k % cols) * width, y: top + Double(k / cols) * height, width: width, height: height)
            }
        }
        func stack(_ first: Int, _ second: Int, _ bRows: Int = 1) -> [CGRect] {
            grid(first, 1, 0, split) + grid(second, bRows, split)
        }
        func transposed(_ a: [CGRect]) -> [CGRect] {
            a.map { CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width) }
        }
        switch self {
        case .single: return grid(1, 1)
        case .rows: return stack(1, 1)
        case .cols: return transposed(stack(1, 1))
        case .hero: return stack(1, 2)
        case .foot: return stack(2, 1)
        case .left: return transposed(stack(1, 2))
        case .right: return transposed(stack(2, 1))
        case .strips: return grid(1, 3)
        case .vertical: return grid(3, 1)
        case .grid: return grid(2, 2)
        case .lead: return stack(1, 3)
        case .five: return stack(2, 3)
        case .six: return grid(2, 3)
        case .seven: return stack(1, 3, 2)
        case .eight: return grid(2, 4)
        case .nine: return grid(3, 3)
        }
    }
}
struct Asset: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    let ext: String
    let width: Int
    let height: Int
    var favorite = false
    var fileName: String { id.uuidString + "." + ext }
    func url(in root: URL) -> URL { root.appendingPathComponent("Originals").appendingPathComponent(fileName) }
}
enum Band: String, Codable, CaseIterable, Identifiable {
    case red = "红"
    case orange = "橙"
    case yellow = "黄"
    case green = "绿"
    case aqua = "青"
    case blue = "蓝"
    case purple = "紫"
    case pink = "粉"
    var id: String { rawValue }
    var center: Double {
        switch self {
        case .red: return 0
        case .orange: return 30
        case .yellow: return 58
        case .green: return 115
        case .aqua: return 178
        case .blue: return 221
        case .purple: return 270
        case .pink: return 321
        }
    }
}
struct HSL: Codable, Hashable {
    var hue = 0.0, saturation = 0.0, light = 0.0
}
struct Grade: Codable, Hashable {
    var ev = 0.0, contrast = 0.0, highlights = 0.0, shadows = 0.0, black = 0.0
    var temperature = 0.0, tint = 0.0, saturation = 0.0, vibrance = 0.0
    var texture = 0.0, sharpen = 0.0, noise = 0.0, vignette = 0.0, fade = 0.0
    var low = 0.0, mid = 0.0, high = 0.0
    var mix: [String: HSL] = [:]
    var hasMix: Bool { mix.values.contains { $0 != HSL() } }
}
struct Look: Codable, Hashable, Identifiable {
    var name: String
    var grade: Grade
    var id: String { name }
    static let builtins: [Look] = [
        .init(name: "原色", grade: Grade()),
        .init(
            name: "暖食",
            grade: Grade(
                ev: 0.20, contrast: 10, highlights: -26, shadows: 16, temperature: 11, tint: 3, saturation: 5,
                vibrance: 18, texture: 20, sharpen: 12, vignette: 10,
                mix: ["橙": HSL(saturation: 8, light: 6), "黄": HSL(hue: -6, saturation: -8)])),
        .init(
            name: "蓝调",
            grade: Grade(
                ev: -0.08, contrast: 14, highlights: -37, shadows: 24, temperature: -14, tint: 4, vibrance: 28,
                texture: 10, noise: 16, vignette: 18,
                mix: ["蓝": HSL(hue: -7, saturation: 15, light: -6), "橙": HSL(saturation: 14, light: 7)])),
        .init(
            name: "霓虹",
            grade: Grade(
                ev: 0.08, contrast: 18, highlights: -46, shadows: 22, temperature: -6, tint: 12, saturation: 8,
                vibrance: 16, sharpen: 14, noise: 24, vignette: 23, fade: 5)),
        .init(
            name: "奶油",
            grade: Grade(
                ev: 0.32, contrast: -8, highlights: -30, shadows: 20, temperature: 13, tint: 2, saturation: -12,
                vibrance: 9, fade: 13)),
        .init(
            name: "松石",
            grade: Grade(
                contrast: 9, highlights: -28, shadows: 12, temperature: -5, saturation: -7, vibrance: 12, fade: 10,
                mix: ["绿": HSL(hue: 25, saturation: -22), "蓝": HSL(hue: -20), "橙": HSL(saturation: 15)])),
        .init(
            name: "晴空",
            grade: Grade(
                ev: 0.14, contrast: 7, highlights: -28, shadows: 19, temperature: -3, vibrance: 26, texture: 16,
                sharpen: 14)),
        .init(
            name: "胶片",
            grade: Grade(
                ev: 0.05, contrast: 15, highlights: -29, shadows: 13, temperature: 9, tint: -5, saturation: -15,
                texture: 6, vignette: 19, fade: 18, low: -6, high: 7)),
        .init(
            name: "银盐",
            grade: Grade(
                contrast: 24, highlights: -20, shadows: 10, saturation: -100, texture: 23, sharpen: 11,
                vignette: 22, fade: 6)),
    ]
}
struct Placement: Codable, Hashable {
    var zoom = 1.0, x = 0.0, y = 0.0
    var turns = 0
    var mirror = false
    var angle = 0.0, horizontal = 0.0, vertical = 0.0
    var fit = false
    var flipped: Bool { turns % 2 != 0 }
}
struct Cell: Codable, Hashable {
    var asset: UUID
    var grade = Grade()
    var placement = Placement()
}
enum Letter: String, CaseIterable, Codable, Identifiable {
    case song = "宋体"
    case sans = "黑体"
    case bold = "粗黑"
    case soft = "圆体"
    case kai = "楷体"
    case serif = "衬线"
    var id: String { rawValue }
}
enum Align: String, CaseIterable, Codable, Identifiable {
    case left = "左"
    case center = "中"
    case right = "右"
    var id: String { rawValue }
}
struct Caption: Codable, Hashable {
    var title = "", subtitle = ""
    var font = Letter.song
    var align = Align.left
    var color = "FFFFFF"
    var size = 8.0, y = 83.0, inset = 7.0, shade = 42.0, tracking = 3.0
    var shadow = true
    var visible: Bool { !title.isEmpty || !subtitle.isEmpty }
}
struct Page: Identifiable, Codable, Hashable {
    var id = UUID()
    var layout = Layout.single
    var cells: [Cell]
    var ratio = Ratio.original
    var margin = 0.0, gap = 1.0, corner = 0.0, split = 0.56
    var paper = "FBF8F2"
    var caption = Caption()
    var selected = true
    func aspect(_ assets: [Asset]) -> Double {
        if ratio == .original, let cell = cells.first, let a = assets.first(where: { $0.id == cell.asset }) {
            let r = Double(a.width) / Double(a.height)
            return cell.placement.flipped ? 1 / r : r
        }
        return ratio.value
    }
    func frames(_ size: CGSize) -> [CGRect] {
        let unit = min(size.width, size.height) / 100
        let border = margin * unit
        let space = layout == .single ? 0 : gap * unit
        let w = size.width - 2 * border + space
        let h = size.height - 2 * border + space
        return layout.boxes(split).map { b in
            let x = border + b.minX * w
            let y = border + b.minY * h
            return CGRect(x: x, y: y, width: max(1, b.width * w - space), height: max(1, b.height * h - space))
        }
    }
}
struct Book: Codable, Equatable {
    var version = 1
    var name: String
    var assets: [Asset] = []
    var pages: [Page] = []
    var current: UUID?
    var slot = 0
    var index: Int { pages.firstIndex(where: { $0.id == current }) ?? 0 }
    var page: Page? { pages.isEmpty ? nil : pages[index] }
    var cell: Cell? {
        guard let p = page else { return nil }
        return p.cells[clamp(slot, 0, p.cells.count - 1)]
    }
    func asset(_ id: UUID) -> Asset? { assets.first { $0.id == id } }
    var active: Asset? { cell.flatMap { asset($0.asset) } }
    mutating func choose(_ id: UUID) {
        current = id
        slot = 0
    }
    mutating func add(_ incoming: [Asset], makePages: Bool) {
        assets += incoming
        if makePages || pages.isEmpty {
            let extra = incoming.map { Page(cells: [Cell(asset: $0.id)]) }
            pages += extra
            if let first = extra.first { choose(first.id) }
        }
    }
    mutating func arrange(_ layout: Layout, asNew: Bool) {
        guard var p = page, let cell = cell else { return }
        let old = p.layout
        if asNew {
            p = Page(layout: layout, cells: [cell], ratio: .red, margin: 1.6)
            p.cells[0].placement = Placement()
        }
        if layout == .single {
            p.cells = [cell]
        } else {
            if old == .single && !asNew {
                p.margin = 1.6
                if p.ratio == .original { p.ratio = .red }
            }
            let start = assets.firstIndex(where: { $0.id == p.cells[0].asset }) ?? 0
            let ordered = Array(assets[start...]) + Array(assets[..<start])
            let unused = ordered.filter { a in !p.cells.contains(where: { $0.asset == a.id }) }
            var next = 0
            while p.cells.count < layout.count {
                let a = next < unused.count ? unused[next] : ordered[(next - unused.count) % ordered.count]
                next += 1
                let matched = pages.first(where: { $0.layout == .single && $0.cells[0].asset == a.id })?.cells[0]
                p.cells.append(Cell(asset: a.id, grade: matched?.grade ?? Grade()))
            }
            p.cells = Array(p.cells.prefix(layout.count))
        }
        p.layout = layout
        if old != layout || asNew {
            p.split = [.cols, .rows].contains(layout) ? 0.5 : (layout == .seven ? 0.4 : 0.56)
        }
        if asNew { pages.insert(p, at: index + 1) } else { pages[index] = p }
        choose(p.id)
    }
}
