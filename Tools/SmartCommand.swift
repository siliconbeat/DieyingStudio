import Foundation

/// Runs the same decisions as the Mac sheet. Defaults to a read-only, path-free
/// JSON report. Applying an operation always targets a new project package.
enum SmartCommand {
    static func run(_ args: [String]) throws {
        guard args.count >= 2 else { throw StudioError(Command.help) }
        let operation = args[0]
        let specific: [String: [String]] = [
            "cull": ["--level", "--keep"],
            "match": ["--scope", "--reference", "--strength"],
            "suggest": ["--count", "--ratio", "--pick", "--hero"],
        ]
        let allowed = Set(["--output", "--assets"] + (specific[operation] ?? []))
        var options = [String: String]()
        var it = args.dropFirst(2).makeIterator()
        while let key = it.next() {
            guard allowed.contains(key), options[key] == nil, let arg = it.next(), !arg.hasPrefix("--"),
                !arg.isEmpty
            else {
                throw StudioError("参数未知、重复或缺少值 \(key)")
            }
            options[key] = arg
        }
        let root = Command.project(args[1])
        let dest = try options["--output"].map(Command.newProject)
        let source = try Disk.read(root)
        func numbers(_ text: String) throws -> [Int] {
            let values = try text.split(separator: ",", omittingEmptySubsequences: false).map { raw -> Int in
                guard let n = Int(raw), n > 0, n <= source.assets.count else { throw StudioError("素材序号无效。") }
                return n
            }
            guard Set(values).count == values.count else { throw StudioError("素材序号重复。") }
            return values
        }
        let chosen = try options["--assets"].map(numbers)
        let scope = options["--scope"] ?? "selected"
        guard ["selected", "all"].contains(scope) else { throw StudioError("调色范围为 selected 或 all。") }
        let target = operation == "match" ? source.photoIDs(allPages: scope == "all") : Set(source.assets.map(\.id))
        let requested = chosen.map { indices in Set(indices.map { source.assets[$0 - 1].id }) } ?? target
        guard requested.isSubset(of: target), !requested.isEmpty else { throw StudioError("素材未用于指定范围内的作品。") }
        let scan = try PhotoScan.analyze(source, root: root, include: requested, useVision: operation != "match")
        guard scan.unreadable.isEmpty else {
            throw StudioError("读取失败的素材编号 \(scan.unreadable)，未生成副本。")
        }
        let items: [PhotoProfile]
        if let chosen {
            items = chosen.compactMap { scan.byID[source.assets[$0 - 1].id] }
        } else {
            items = scan.items
        }
        func photo(_ key: String) throws -> PhotoProfile? {
            guard let text = options[key] else { return nil }
            if key == "--reference", text == "auto" { return nil }
            guard let n = Int(text), let p = items.first(where: { $0.number == n }) else {
                throw StudioError("\(key) 必须是本次所选的素材序号。")
            }
            return p
        }
        var output = source
        var report: [String: Any] = ["command": operation, "assets": items.map(\.number), "preview": dest == nil]
        switch operation {
        case "cull":
            guard let level = SimilarityLevel(rawValue: options["--level"] ?? "standard")
            else { throw StudioError("筛选档位应为 strict、standard 或 broad。") }
            let groups = try SimilarityIndex(items).groups(level, in: source)
            var choices = [UUID: UUID]()
            for number in try options["--keep"].map(numbers) ?? [] {
                let id = source.assets[number - 1].id
                guard let group = groups.first(where: { $0.members.contains(where: { $0.id == id }) }),
                    choices[group.id] == nil,
                    source.pages.contains(where: { $0.layout == .single && $0.cells[0].asset == id })
                else { throw StudioError("请在每个相似组中指定至多一张已有单张作品的素材。") }
                choices[group.id] = id
            }
            output = SimilarityIndex.applying(groups, to: source, choices: choices)
            report["level"] = level.rawValue
            report["groups"] = groups.map { group -> [String: Any] in
                let keep = choices[group.id].flatMap { scan.byID[$0] } ?? group.keep
                return [
                    "members": group.members.map(\.number), "keep": keep.number,
                    "minimumSimilarity": group.minimum, "quality": group.members.map { $0.original.quality },
                ]
            }
            report["changedPages"] = output.checkedChanges(from: source)
            report["selectedPages"] = output.pages.indices.filter { output.pages[$0].selected }.map { $0 + 1 }
        case "match":
            guard items.count >= 2, let amount = Int(options["--strength"] ?? "65"), (0...100).contains(amount)
            else { throw StudioError("统一色调需要至少两张素材，强度为 0–100。") }
            let anchor = try photo("--reference")
            let match = ToneMatch(items, reference: anchor?.id, strength: Double(amount) / 100)
            output = match.applying(to: source, allPages: scope == "all")
            report["scope"] = scope
            report["strength"] = amount
            report["reference"] = anchor.map { String($0.number) } ?? "auto"
            report["changedSlots"] = output.gradeChanges(from: source)
            report["adjustments"] = try items.map { p -> [String: Any] in
                let shift = match.changes[p.id] ?? ToneShift()
                return ["asset": p.number, "shift": try Plan.fields(shift)]
            }
        case "suggest":
            let hero = try photo("--hero")
            let ratio = options["--ratio"] ?? "auto"
            let canvas = Ratio(rawValue: ratio)
            guard ratio == "auto" || (canvas != nil && canvas != .original) else {
                throw StudioError("请选择自动或固定画布比例。")
            }
            guard chosen == nil || options["--count"] == nil else { throw StudioError("指定素材时请省略 --count。") }
            let pool: [PhotoProfile]
            if chosen != nil {
                guard (2...9).contains(items.count) else { throw StudioError("请指定 2–9 张素材。") }
                pool = items
            } else {
                guard let count = Int(options["--count"] ?? "3"), (2...9).contains(count) else {
                    throw StudioError("建议张数为 2–9。")
                }
                let groups = try SimilarityIndex(items).groups(.standard, in: source)
                pool = CollageAdvice.choose(items, groups: groups, count: count, hero: hero?.id)
                if options["--count"] != nil && pool.count != count {
                    throw StudioError("互不相似的照片不足，请减少张数或手动指定 --assets。")
                }
            }
            let ideas = CollageAdvice.recommend(pool, ratio: canvas, hero: hero?.id)
            guard !ideas.isEmpty else { throw StudioError("至少需要两张不同的素材。") }
            let pick = options["--pick"] ?? "1"
            var pages: [Page]
            if pick == "all" {
                pages = ideas.map(\.page)
                for i in pages.indices { pages[i].selected = i == 0 }
            } else {
                guard let rank = Int(pick), rank > 0, rank <= ideas.count else { throw StudioError("所选方案不存在。") }
                pages = [ideas[rank - 1].page]
            }
            output = source.addingCollages(pages)
            report["chosenAssets"] = pool.map(\.number)
            report["suggestions"] = ideas.enumerated().map { i, a -> [String: Any] in
                [
                    "rank": i + 1, "layout": a.page.layout.rawValue, "ratio": a.page.ratio.rawValue,
                    "order": a.order,
                    "split": a.page.split, "retained": a.retained, "focusRetained": a.focusRetained,
                    "leastRetained": a.leastRetained,
                ]
            }
            report["newPages"] = pages.compactMap { p in output.pages.firstIndex { $0.id == p.id }.map { $0 + 1 } }
        default: throw StudioError(Command.help)
        }
        if let dest {
            output.name = dest.deletingPathExtension().lastPathComponent
            try Disk.copy(Disk.checked(output), from: root, to: dest)
            report["project"] = dest.path
        }
        try Command.emit(report)
    }
}
