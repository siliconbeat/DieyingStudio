import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Summary: Identifiable {
    let id: URL
    let name: String
    let modified: Date
    let assets: [Asset]
    let cover: Page?
    let count: Int
    var broken = false
}
struct Input {
    var url: URL
    var name: String?
}
struct ImportReport {
    var incoming: [Asset] = []
    var failures: [String] = []
}
final class StopToken: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func cancel() {
        lock.lock()
        flag = true
        lock.unlock()
    }
    var stopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}
enum Disk {
    static let fm = FileManager.default
    static let home = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
        "DieyingStudio", isDirectory: true)
    static let library = home.appendingPathComponent("Projects", isDirectory: true)
    static let looks = home.appendingPathComponent("Looks.json")
    static func folder(_ path: URL) throws { try fm.createDirectory(at: path, withIntermediateDirectories: true) }
    static func fresh(in parent: URL = library) throws -> URL {
        let root = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try folder(root.appendingPathComponent("Originals"))
        return root
    }
    static func save(_ book: Book, _ root: URL) throws {
        let manifest = root.appendingPathComponent("Project.json")
        let data = try JSONEncoder().encode(book)
        if let previous = try? Data(contentsOf: manifest), previous != data {
            try previous.write(to: root.appendingPathComponent("Previous.json"), options: .atomic)
        }
        try data.write(to: manifest, options: .atomic)
    }
    static func read(_ root: URL, previous: Bool = false) throws -> Book {
        let url = root.appendingPathComponent(previous ? "Previous.json" : "Project.json")
        let attr = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard attr.isRegularFile == true, attr.isSymbolicLink != true, (attr.fileSize ?? 0) < 64_000_000 else {
            throw StudioError("项目文件无法打开。")
        }
        return try checked(JSONDecoder().decode(Book.self, from: Data(contentsOf: url)))
    }
    static func checked(_ input: Book) throws -> Book {
        var book = input
        guard book.version == 1 else { throw StudioError("项目版本不兼容，请更新叠映。") }
        let assets = Set(book.assets.map(\.id))
        guard assets.count == book.assets.count, Set(book.pages.map(\.id)).count == book.pages.count,
            book.assets.allSatisfy({
                $0.ext.range(of: "^[A-Za-z0-9]{1,12}$", options: .regularExpression) != nil
                    && (1...120000).contains($0.width) && (1...120000).contains($0.height)
            })
        else { throw StudioError("项目素材索引损坏。") }
        for p in book.pages {
            guard p.layout.count == p.cells.count, (0...16).contains(p.margin), (0...10).contains(p.gap),
                (0...20).contains(p.corner), (0.2...0.8).contains(p.split),
                (1...24).contains(p.caption.size), (0...100).contains(p.caption.y),
                (0...40).contains(p.caption.inset),
                (0...100).contains(p.caption.shade), (-10...100).contains(p.caption.tracking),
                p.caption.title.count <= 1000, p.caption.subtitle.count <= 1000,
                p.cells.allSatisfy({ a in
                    let t = a.placement
                    return assets.contains(a.asset) && (1...8).contains(t.zoom) && (0...3).contains(t.turns)
                        && abs(t.x) <= 1 && abs(t.y) <= 1 && abs(t.angle) <= 45 && abs(t.horizontal) <= 100
                        && abs(t.vertical) <= 100 && a.grade.isValid
                })
            else { throw StudioError("项目中有无效的画面参数。") }
        }
        if let p = book.page {
            book.current = p.id
            book.slot = clamp(book.slot, 0, p.cells.count - 1)
        } else {
            book.current = nil
            book.slot = 0
        }
        return book
    }
    static func list() throws -> [Summary] {
        try folder(library)
        let dirs = try fm.contentsOfDirectory(
            at: library, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return dirs.compactMap { root -> Summary? in
            let manifest = root.appendingPathComponent("Project.json")
            guard UUID(uuidString: root.lastPathComponent) != nil, fm.fileExists(atPath: manifest.path) else {
                return nil
            }
            let date =
                (try? manifest.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                ?? .distantPast
            guard let b = try? read(root) else {
                return Summary(
                    id: root, name: "项目需要恢复", modified: date, assets: [], cover: nil, count: 0, broken: true)
            }
            return Summary(
                id: root, name: b.name, modified: date, assets: b.assets, cover: b.pages.first, count: b.pages.count
            )
        }.sorted { $0.modified > $1.modified }
    }
    static func copy(_ book: Book, from root: URL, to dest: URL) throws {
        guard !fm.fileExists(atPath: dest.path) else { throw StudioError("同名文件已存在，请换一个名称。") }
        let temp = dest.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
        try folder(temp.appendingPathComponent("Originals"))
        defer { try? fm.removeItem(at: temp) }
        let folder = root.appendingPathComponent("Originals")
        guard (try folder.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true else {
            throw StudioError("项目素材目录不正确。")
        }
        for a in book.assets {
            let u = a.url(in: root)
            let v = try u.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard v.isRegularFile == true, v.isSymbolicLink != true else { throw StudioError("素材「\(a.name)」不存在。") }
            try fm.copyItem(at: u, to: a.url(in: temp))
        }
        try save(book, temp)
        guard try read(temp) == book else { throw StudioError("项目副本写入后校验失败。") }
        try fm.moveItem(at: temp, to: dest)
    }
    static func expand(_ urls: [URL]) -> [Input] {
        urls.flatMap { url -> [Input] in
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let files =
                    (try? fm.contentsOfDirectory(
                        at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
                return files.filter {
                    ["jpg", "jpeg", "heic", "heif", "png", "tiff", "tif", "webp", "avif", "gif", "dng", "bmp"]
                        .contains($0.pathExtension.lowercased())
                        || UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true
                }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map { Input(url: $0) }
            }
            return [Input(url: url)]
        }
    }
    static func ingest(_ files: [Input], at root: URL, token: StopToken, progress: (Int, Int) -> Void)
        -> ImportReport
    {
        var report = ImportReport()
        for (i, file) in files.enumerated() {
            if token.stopped { break }
            progress(i, files.count)
            autoreleasepool {
                let url = file.url
                let name = file.name ?? url.lastPathComponent
                do {
                    let data = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    guard data.isRegularFile == true, data.isSymbolicLink != true else {
                        throw StudioError("请使用普通图像文件。")
                    }
                    let (w, h, ext) = try Engine.metadata(url)
                    _ = try Engine.decode(url, edge: 128)
                    let asset = Asset(id: UUID(), name: name, ext: ext, width: w, height: h)
                    try fm.copyItem(at: url, to: asset.url(in: root))
                    report.incoming.append(asset)
                } catch { report.failures.append(name + " · " + error.localizedDescription) }
            }
        }
        return report
    }
    static func safeName(_ name: String) -> String {
        let x = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(
            separator: "-"
        ).trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
        return x.isEmpty ? "叠映" : String(x.prefix(42))
    }
    // All-or-nothing export. Temporary files and the destination live on the same volume.
    static func export(
        _ pages: [Page], book: Book, root: URL, options: ExportOptions, to destination: URL, token: StopToken,
        progress: (Int, Int) -> Void
    ) throws -> URL {
        guard !pages.isEmpty else { throw StudioError("还没有选择作品。") }
        guard options.edge == 0 || (100...8192).contains(options.edge), (0.55...1).contains(options.quality) else {
            throw StudioError("导出尺寸或质量无效。")
        }
        let prefix = safeName(book.name)
        let stage = destination.appendingPathComponent(".dy-export-" + UUID().uuidString)
        try folder(stage)
        defer { try? fm.removeItem(at: stage) }
        for (index, p) in pages.enumerated() {
            if token.stopped { throw CancellationError() }
            progress(index, pages.count)
            try autoreleasepool {
                let size = options.size(p, book.assets)
                let r = try Engine.render(
                    p, assets: book.assets, root: root, size: size, space: options.space, preview: false,
                    stop: { token.stopped })
                let name = String(format: "%02d", index + 1) + "_" + prefix + "." + options.kind.ext
                let u = stage.appendingPathComponent(name)
                do {
                    var info = Capture()
                    if p.layout == .single, p.cells.count == 1, options.mode != .clean,
                        let asset = book.asset(p.cells[0].asset)
                    {
                        info = try Capture.read(asset.url(in: root))
                    }
                    try Engine.write(r.image, to: u, options: options, capture: info)
                } catch { throw StudioError("第 \(index+1) 张 · " + error.localizedDescription) }
            }
        }
        if token.stopped { throw CancellationError() }
        return try finish(stage, in: destination, prefix: prefix)
    }
    static func finish(_ stage: URL, in destination: URL, prefix: String) throws -> URL {
        var target = destination.appendingPathComponent(prefix)
        var counter = 2
        while fm.fileExists(atPath: target.path) {
            target = destination.appendingPathComponent(prefix + " \(counter)")
            counter += 1
        }
        try fm.moveItem(at: stage, to: target)
        return target
    }
}
extension Grade {
    var isValid: Bool {
        let a = [
            contrast, highlights, shadows, black, temperature, tint, saturation, vibrance, texture, sharpen, noise,
            vignette, fade, low, mid, high,
        ]
        return abs(ev) <= 5 && a.allSatisfy { abs($0) <= 100 }
            && mix.values.allSatisfy { abs($0.hue) <= 100 && abs($0.saturation) <= 100 && abs($0.light) <= 100 }
    }
}
