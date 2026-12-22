import Foundation

/// Stable JSON on stdout. Errors and export progress are kept on stderr.
enum Command {
    static let help = """
        DieyingBatch · local photo studio
          projects
          inspect <project> [--details]
          proof <project> <output-folder> [assets|pages]
          create <new.dieying> <file-or-folder> ...
          compose <project> <plan.json> <new.dieying>
          cull <project> [--level strict|standard|broad] [--keep 2,5]
          match <project> [--scope selected|all] [--reference auto|N] [--strength 0...100]
          suggest <project> [--count 2...9] [--ratio auto|3:4|1:1|...] [--hero N] [--pick 1|2|3|all]
          cull, match and suggest also accept [--assets 1,2,3] [--output new.dieying].
          These three commands preview only unless --output is given. Numbers refer to assets.
          export <project> <output-folder> [--dry-run] [--metadata social|original|clean]
            [--scope selected|all|current|1,3,2] [--edge 100...8192|0] [--format jpeg|heic|png]
            [--quality 55...100] [--p3]
          A project is a .dieying package or a local project UUID. Only original can include GPS.
          A collage never inherits camera or location data. Export defaults to social.
        """
    static func handles(_ args: [String]) -> Bool {
        guard let first = args.first else { return true }
        return [
            "projects", "inspect", "proof", "create", "compose", "export", "cull", "match", "suggest", "--help",
            "help", "-h",
        ].contains(
            first)
    }
    static func emit(_ object: Any) throws {
        let data = try JSONSerialization.data(
            withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        FileHandle.standardOutput.write(data + Data([10]))
    }
    static func project(_ ref: String) -> URL {
        if let uuid = UUID(uuidString: ref) { return Disk.library.appendingPathComponent(uuid.uuidString) }
        return URL(fileURLWithPath: ref)
    }
    static func newProject(_ ref: String) throws -> URL {
        let u = URL(fileURLWithPath: ref)
        guard u.pathExtension.lowercased() == "dieying", !Disk.fm.fileExists(atPath: u.path) else {
            throw StudioError("请指定尚不存在的 .dieying 目标包。")
        }
        return u
    }
    static func run(_ a: [String]) throws {
        switch a.first {
        case nil, "-h", "--help", "help": print(help)
        case "cull", "match", "suggest": try SmartCommand.run(a)
        case "projects" where a.count == 1:
            try emit(
                Disk.list().map {
                    [
                        "id": $0.id.lastPathComponent, "title": $0.name, "pages": $0.count,
                        "assets": $0.assets.count, "needsRepair": $0.broken,
                    ] as [String: Any]
                })
        case "create" where a.count >= 3:
            let dest = try newProject(a[1])
            let inputs = Disk.expand(a.dropFirst(2).map { URL(fileURLWithPath: $0) })
            guard !inputs.isEmpty else { throw StudioError("未找到素材。") }
            let dir = dest.deletingLastPathComponent()
            try Disk.folder(dir)
            let stage = dir.appendingPathComponent(".dy-import-" + UUID().uuidString)
            try Disk.folder(stage.appendingPathComponent("Originals"))
            defer { try? Disk.fm.removeItem(at: stage) }
            let report = Disk.ingest(inputs, at: stage, token: StopToken()) { _, _ in }
            if let first = report.failures.first { throw StudioError("导入失败，未保存项目。" + first) }
            var book = Book(name: dest.deletingPathExtension().lastPathComponent)
            book.add(report.incoming, makePages: true)
            try Disk.save(book, stage)
            guard try Disk.read(stage) == book else { throw StudioError("无法核对新项目。") }
            try Disk.fm.moveItem(at: stage, to: dest)
            try emit(["project": dest.path, "assets": book.assets.count, "pages": book.pages.count])
        case "inspect" where a.count == 2 || (a.count == 3 && a[2] == "--details"):
            let root = project(a[1])
            let book = try Disk.read(root)
            let index = Dictionary(
                uniqueKeysWithValues: book.assets.enumerated().map { ($0.element.id, $0.offset + 1) })
            let assets = book.assets.enumerated().map { i, item -> [String: Any] in
                let record = try? Capture.read(item.url(in: root))
                return [
                    "index": i + 1, "width": item.width, "height": item.height, "format": item.ext,
                    "readable": record != nil, "capture": record?.hasCapture ?? false,
                    "gps": record?.hasGPS ?? false,
                ]
            }
            let pages = try book.pages.enumerated().map { i, p -> [String: Any] in
                var info: [String: Any] = [
                    "index": i + 1, "layout": p.layout.rawValue, "assets": p.cells.compactMap { index[$0.asset] },
                    "ratio": p.ratio.rawValue, "selected": p.selected, "caption": p.caption.visible,
                ]
                if a.count == 3 {
                    info["slots"] = try p.cells.enumerated().map { j, cell -> [String: Any] in
                        [
                            "slot": j + 1, "grade": try Plan.fields(cell.grade),
                            "placement": try Plan.fields(cell.placement),
                        ]
                    }
                }
                return info
            }
            try emit([
                "assets": assets, "pages": pages, "looks": ["自动"] + Look.builtins.map(\.name),
                "layouts": Layout.allCases.map(\.rawValue),
            ])
        case "proof" where a.count == 3 || a.count == 4:
            let root = project(a[1])
            let book = try Disk.read(root)
            guard let type = Proof.Source(rawValue: a.count == 4 ? a[3] : "pages") else {
                throw StudioError("总览的来源应为 assets 或 pages。")
            }
            let dest = try Proof.generate(
                book, root: root, to: URL(fileURLWithPath: a[2]), source: type, token: StopToken()
            ) { _, _ in }
            let count = type == .assets ? book.assets.count : book.pages.count
            try emit([
                "folder": dest.path, "source": type.rawValue, "items": count, "sheets": (count + 11) / 12,
                "metadata": "clean",
            ])
        case "compose" where a.count == 4:
            let root = project(a[1])
            let dest = try newProject(a[3])
            let book = try Plan.build(source: Disk.read(root), root: root, file: URL(fileURLWithPath: a[2]))
            try Disk.copy(book, from: root, to: dest)
            try emit([
                "project": dest.path, "pages": book.pages.count, "selected": book.pages.filter(\.selected).count,
            ])
        case "export" where a.count >= 3:
            try export(a)
        default: throw StudioError(help)
        }
    }
    static func export(_ a: [String]) throws {
        let root = project(a[1])
        let book = try Disk.read(root)
        var opts = ExportOptions(quality: 0.95, edge: 2880)
        var dry = false
        var scope = "selected"
        var seen = Set<String>()
        var it = a.dropFirst(3).makeIterator()
        while let flag = it.next() {
            guard seen.insert(flag).inserted else { throw StudioError("参数重复 " + flag) }
            if flag == "--dry-run" {
                dry = true
                continue
            }
            if flag == "--p3" {
                opts.p3 = true
                continue
            }
            guard let arg = it.next() else { throw StudioError("缺少参数值 " + flag) }
            switch flag {
            case "--metadata":
                guard let mode = MetadataMode(rawValue: arg) else {
                    throw StudioError("信息模式应为 social、original 或 clean。")
                }
                opts.mode = mode
            case "--scope": scope = arg
            case "--edge":
                guard let edge = Int(arg), edge == 0 || (100...8192).contains(edge) else {
                    throw StudioError("长边应为 0 或 100–8192。")
                }
                opts.edge = edge
            case "--quality":
                guard let q = Int(arg), (55...100).contains(q) else { throw StudioError("质量应为 55–100。") }
                opts.quality = Double(q) / 100
            case "--format":
                guard let k = ExportOptions.Kind(rawValue: arg == "jpg" ? "JPEG" : arg.uppercased()) else {
                    throw StudioError("格式应为 jpeg、heic 或 png。")
                }
                opts.kind = k
            default: throw StudioError("未知参数 " + flag)
            }
        }
        let indexes: [Int]
        switch scope {
        case "selected": indexes = book.pages.indices.filter { book.pages[$0].selected }
        case "all": indexes = Array(book.pages.indices)
        case "current": indexes = book.page == nil ? [] : [book.index]
        default:
            indexes = try scope.split(separator: ",", omittingEmptySubsequences: false).map { n in
                guard let k = Int(n), k > 0, k <= book.pages.count else { throw StudioError("页码无效。") }
                return k - 1
            }
            guard Set(indexes).count == indexes.count else { throw StudioError("存在重复页码。") }
        }
        guard !indexes.isEmpty else { throw StudioError("未选中作品。") }
        let pages = indexes.map { book.pages[$0] }
        let audit = ExportAudit.inspect(pages, book: book, root: root, options: opts)
        let sizes = pages.map { p -> [Int] in
            let sz = opts.size(p, book.assets)
            return [Int(sz.width), Int(sz.height)]
        }
        var result: [String: Any] = [
            "audit": try JSONSerialization.jsonObject(with: JSONEncoder().encode(audit)),
            "metadata": opts.mode.rawValue, "format": opts.kind.rawValue, "colorSpace": opts.p3 ? "P3" : "sRGB",
            "pages": indexes.map { $0 + 1 }, "sizes": sizes, "dryRun": dry, "verified": false,
        ]
        if !audit.unreadable.isEmpty {
            try emit(result)
            throw StudioError("部分素材无法读取，导出已停止。")
        }
        if !dry {
            let out = URL(fileURLWithPath: a[2])
            let folder = try Disk.export(pages, book: book, root: root, options: opts, to: out, token: StopToken())
            { i, n in
                FileHandle.standardError.write(Data("[\(i+1)/\(n)]\n".utf8))
            }
            result["folder"] = folder.path
            result["verified"] = true
        }
        try emit(result)
    }
}
