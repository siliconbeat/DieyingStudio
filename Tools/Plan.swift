import Foundation

// Plans use 1-based source indexes. The output is an independent, editable project.
// Never let a plan supply file paths, source UUIDs or executable instructions.
enum Plan {
    typealias Map = [String: Any]
    static func requireKeys(_ object: Map, _ allowed: Set<String>) throws {
        if let unknown = object.keys.first(where: { !allowed.contains($0) }) {
            throw StudioError("排版方案包含未知字段「\(unknown)」。")
        }
    }
    static func fields<T: Encodable>(_ object: T) throws -> Map {
        guard let data = try JSONSerialization.jsonObject(with: JSONEncoder().encode(object)) as? Map else {
            throw StudioError("无法读取默认值。")
        }
        return data
    }
    static func typed<T: Decodable>(_ type: T.Type, _ object: Any) throws -> T {
        do {
            let bytes = try JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed])
            return try JSONDecoder().decode(type, from: bytes)
        } catch {
            throw StudioError("排版方案的数据类型、布局名称或比例无效。")
        }
    }
    static func overlay<T: Codable>(_ base: T, _ changes: Any?) throws -> T {
        guard let changes else { return base }
        guard let map = changes as? Map else { throw StudioError("参数应为 JSON 对象。") }
        var current = try fields(base)
        try requireKeys(map, Set(current.keys))
        current.merge(map) { _, new in new }
        return try typed(T.self, current)
    }
    static func cell(_ item: Map, _ source: Book, root: URL) throws -> Cell {
        try requireKeys(item, ["asset", "look", "grade", "placement"])
        guard let value = item["asset"] else { throw StudioError("缺少素材序号 asset。") }
        let number = try typed(Int.self, value)
        guard number > 0, number <= source.assets.count else { throw StudioError("素材序号 \(number) 超出范围。") }
        let asset = source.assets[number - 1]
        var cell = Cell(asset: asset.id)
        if let p = source.pages.first(where: { $0.layout == .single && $0.cells[0].asset == asset.id }) {
            cell.grade = p.cells[0].grade
        }
        return try adjust(cell, item, source, root: root)
    }
    static func adjust(_ base: Cell, _ item: Map, _ source: Book, root: URL) throws -> Cell {
        var cell = base
        if let name = item["look"] {
            if name as? String == "自动", let asset = source.asset(cell.asset) {
                cell.grade = try autoreleasepool {
                    let image = try Engine.decode(asset.url(in: root), edge: 480, cache: true)
                    return Analysis.read(image).auto
                }
            } else if let look = Look.builtins.first(where: { $0.name == name as? String }) {
                cell.grade = look.grade
            } else {
                throw StudioError("未知内置预设。")
            }
        }
        if var updates = item["grade"] as? Map {
            if let mix = updates.removeValue(forKey: "mix") {
                guard let bands = mix as? Map else { throw StudioError("分色参数应为 JSON 对象。") }
                try requireKeys(bands, Set(Band.allCases.map(\.rawValue)))
                for (band, values) in bands {
                    cell.grade.mix[band] = try overlay(cell.grade.mix[band] ?? HSL(), values)
                }
            }
            cell.grade = try overlay(cell.grade, updates)
        } else if item["grade"] != nil {
            throw StudioError("调色参数应为 JSON 对象。")
        }
        cell.placement = try overlay(cell.placement, item["placement"])
        return cell
    }
    static func color(_ hex: String) -> Bool {
        hex.count == 6 && hex.allSatisfy { $0.isHexDigit }
    }
    static func page(_ item: Map, _ source: Book, root: URL, editing: Bool = false) throws -> Page {
        try requireKeys(
            item,
            [
                "page", "layout", "cells", "ratio", "margin", "gap", "corner", "split", "paper", "caption",
                "selected", "slots",
            ])
        var page: Page
        if let ref = item["page"] {
            let n = try typed(Int.self, ref)
            guard n > 0, n <= source.pages.count, item["cells"] == nil, item["layout"] == nil else {
                throw StudioError("引用原作品时请提供有效页码，且省略 layout 和 cells。")
            }
            page = source.pages[n - 1]
            if !editing { page.id = UUID() }
            if let value = item["slots"] {
                guard let slots = value as? [Map], !slots.isEmpty else { throw StudioError("请提供要调整的格子。") }
                var indexes = Set<Int>()
                for slot in slots {
                    try requireKeys(slot, ["slot", "look", "grade", "placement"])
                    guard let ref = slot["slot"] else { throw StudioError("缺少格子序号 slot。") }
                    let index = try typed(Int.self, ref)
                    guard index > 0, index <= page.cells.count, indexes.insert(index).inserted else {
                        throw StudioError("格子序号超出范围或重复。")
                    }
                    page.cells[index - 1] = try adjust(page.cells[index - 1], slot, source, root: root)
                }
            }
        } else {
            guard !editing, item["slots"] == nil else { throw StudioError("请用 page 指定要调整的作品。") }
            let layout = try typed(Layout.self, item["layout"] ?? Layout.single.rawValue)
            guard let cells = item["cells"] as? [Map], cells.count == layout.count else {
                throw StudioError("「\(layout.rawValue)」需要 \(layout.count) 个格子。")
            }
            page = Page(
                layout: layout, cells: try cells.map { try cell($0, source, root: root) },
                ratio: layout == .single ? .original : .red)
        }
        page.caption = try overlay(page.caption, item["caption"])
        let overrides = item.filter { !["layout", "page", "cells", "slots", "caption"].contains($0.key) }
        page = try overlay(page, overrides)
        guard color(page.paper), color(page.caption.color),
            page.caption.title.components(separatedBy: "\n").count <= 3,
            !page.caption.subtitle.contains("\n")
        else { throw StudioError("请使用六位十六进制颜色、最多三行标题及单行副标题。") }
        return page
    }
    static func build(source: Book, root: URL, file: URL) throws -> Book {
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 4_000_000,
            let plan = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Map,
            (plan["pages"] == nil) != (plan["edits"] == nil),
            let operations = (plan["pages"] ?? plan["edits"]) as? [Map], !operations.isEmpty
        else { throw StudioError("方案需要一个非空的 pages 或 edits 数组，两者不能同时使用。") }
        try requireKeys(plan, ["name", "pages", "edits"])
        var output = source
        output.name = try typed(String.self, plan["name"] ?? (source.name + " · 副本"))
        if plan["edits"] != nil {
            var edited = Set<Int>()
            for (i, item) in operations.enumerated() {
                do {
                    guard let ref = item["page"] else { throw StudioError("缺少作品序号 page。") }
                    let index = try typed(Int.self, ref)
                    guard index > 0, index <= source.pages.count, edited.insert(index).inserted else {
                        throw StudioError("作品序号超出范围或重复。")
                    }
                    output.pages[index - 1] = try page(item, source, root: root, editing: true)
                } catch { throw StudioError("第 \(i+1) 项修改 · " + error.localizedDescription) }
            }
        } else {
            output.pages = try operations.enumerated().map { n, item in
                do { return try page(item, source, root: root) } catch {
                    throw StudioError("第 \(n+1) 页 · " + error.localizedDescription)
                }
            }
            output.choose(output.pages[0].id)
        }
        return try Disk.checked(output)
    }
}
