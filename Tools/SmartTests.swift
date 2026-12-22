import CoreImage
import Foundation

extension Verify {
    static func smartTests(_ book: Book, root: URL, qa: URL) throws {
        let normal = try PhotoScan.analyze(book, root: root)
        try check(normal.items.count == 9 && normal.unreadable.isEmpty, "read upright synthetic samples")
        let first = normal.items[0]
        try check(first.original.similarity(to: first.original) > 0.9999, "identity similarity")
        let other = normal.items[2]
        let forward = first.original.similarity(to: other.original)
        try check(abs(forward - other.original.similarity(to: first.original)) < 0.00001, "symmetric similarity")
        let fallback = try PhotoScan.analyze(book, root: root, include: [first.id], useVision: false)
        try check(fallback.items.count == 1 && fallback.items[0].original.vision == nil, "local pixel fallback")
        try check((try? PhotoScan.analyze(book, root: root, stop: { true })) == nil, "cancel analysis")
        try check((try? SimilarityIndex(normal.items, stop: { true })) == nil, "cancel comparisons")
        let bad = try PhotoScan.analyze(book, root: qa.appendingPathComponent("missing"), include: [first.id])
        try check(bad.items.isEmpty && bad.unreadable == [1], "unreadable asset flagged by number")
        let dir = try Disk.fresh(in: qa)
        let original = book.assets[0].url(in: root)
        let testImage = try Engine.decode(original, edge: 720)
        let ci = CIImage(cgImage: testImage)
        let blur = ci.clampedToExtent().applyingGaussianBlur(sigma: 5).cropped(to: ci.extent)
        guard
            let softened = Engine.context.createCGImage(
                blur, from: blur.extent, format: .RGBA8, colorSpace: Engine.srgb)
        else { throw StudioError("Cannot draw test image") }
        let blurredURL = dir.appendingPathComponent("soft.png")
        try Engine.write(softened, to: blurredURL, options: ExportOptions(kind: .png, mode: .clean))
        let inputs = [original, blurredURL, original, book.assets[3].url(in: root)].map { Input(url: $0) }
        let added = Disk.ingest(inputs, at: dir, token: StopToken()) { _, _ in }
        var groupBook = Book(name: "Test")
        groupBook.add(added.incoming, makePages: true)
        groupBook.assets[2].favorite = true
        var montage = Page(layout: .rows, cells: [groupBook.pages[0].cells[0], groupBook.pages[1].cells[0]])
        montage.caption.title = "Keep this page"
        groupBook.pages.append(montage)
        let analyzed = try PhotoScan.analyze(groupBook, root: dir)
        let data = analyzed.items
        let index = try SimilarityIndex(data)
        let groups = index.groups(.standard, in: groupBook)
        guard let family = groups.first(where: { $0.members.contains(where: { $0.number == 1 }) })
        else { throw StudioError("No near-duplicate group") }
        try check(
            family.members.map(\.number) == [1, 2, 3],
            "duplicate and defocused copy grouped, distinct image retained")
        try check(
            family.keep.number == 3 && data[0].original.quality > data[1].original.quality,
            "star priority and sharpness")
        try check(
            index.groups(.strict, in: groupBook).contains { $0.members.contains { $0.number == 3 } },
            "strict identical pair")
        let filtered = SimilarityIndex.applying(groups, to: groupBook)
        try check(
            filtered.pages.map(\.selected) == [false, false, true, true, true], "cull affects single pages only")
        try check(
            filtered.assets == groupBook.assets && filtered.pages.last == montage, "no asset or collage deletion")
        let manual = SimilarityIndex.applying(groups, to: groupBook, choices: [family.id: data[0].id])
        try check(manual.pages.map(\.selected) == [true, false, false, true, true], "manual keeper")
        try check(SimilarityIndex.applying(groups, to: groupBook, skipped: [family.id]) == groupBook, "skip group")
        try check(SimilarityIndex.applying(groups, to: filtered) == filtered, "reapplying cull is stable")
        let picked = CollageAdvice.choose(data, groups: groups)
        try check(picked.count == 2 && picked.contains { $0.number == 3 }, "automatic collage avoids duplicates")
        try toneTests(groupBook, root: dir)
        try layoutTests(normal, book: book, root: root)
    }

    static func toneTests(_ group: Book, root: URL) throws {
        var input = group
        input.pages[0].cells[0].grade = Grade(ev: 0.48, temperature: 15, texture: 25)
        input.pages[2].cells[0].grade = Grade(ev: -0.42, temperature: -10, noise: 12, mix: ["橙": HSL(light: 3)])
        input.pages[3].selected = false
        let ids: Set<UUID> = [input.assets[0].id, input.assets[2].id]
        let pair = try PhotoScan.analyze(input, root: root, include: ids, useVision: false).items
        let original = input
        let match = ToneMatch(pair, strength: 0.8)
        let adjusted = match.applying(to: input, allPages: false)
        let result = try PhotoScan.analyze(adjusted, root: root, include: ids, useVision: false).items
        func gap(_ a: [PhotoProfile], _ key: KeyPath<ToneStats, Double>) -> Double {
            abs(a[0].stats[keyPath: key] - a[1].stats[keyPath: key])
        }
        try check(gap(result, \.light) < gap(pair, \.light), "rendered brightness moves closer")
        try check(gap(result, \.warmth) < gap(pair, \.warmth), "rendered neutral balance moves closer")
        try check(match.changes[pair[0].id]!.ev < 0 && match.changes[pair[1].id]!.ev > 0, "opposing corrections")
        try check(input == original && adjusted.assets == original.assets, "tone match leaves source intact")
        try check(
            adjusted.pages[1] == original.pages[1] && adjusted.pages[3] == original.pages[3],
            "unselected and excluded unchanged")
        try check(
            adjusted.pages[4].cells[0].grade != original.pages[4].cells[0].grade
                && adjusted.pages[4].cells[1] == original.pages[4].cells[1]
                && adjusted.pages[4].caption == original.pages[4].caption,
            "selected collage slot adjusted, other slot and caption preserved")
        let grade = adjusted.pages[2].cells[0].grade
        try check(
            grade.noise == 12 && grade.mix["橙"]?.light == 3 && adjusted.pages[0].cells[0].grade.texture == 25,
            "detail and HSL edits retained")
        try check(
            ToneMatch(pair, strength: 0).applying(to: input, allPages: true) == input, "zero strength identity")
        let anchored = ToneMatch(pair, reference: pair[1].id, strength: 1).applying(to: input, allPages: true)
        try check(
            anchored.pages[2] == original.pages[2] && anchored.pages[0] != original.pages[0],
            "reference stays fixed")
        var hidden = input
        hidden.pages[2].selected = false
        try check(
            match.applying(to: hidden, allPages: false).pages[2] == hidden.pages[2]
                && match.applying(to: hidden, allPages: true).pages[2] != hidden.pages[2], "selected vs all")
        let mono = Grade(saturation: -100)
        try check(match.changes[pair[0].id]!.applied(to: mono).saturation == -100, "preserve monochrome")
        var night = input
        night.pages[0].cells[0].grade = Grade(ev: -4)
        let dark = try PhotoScan.analyze(night, root: root, include: ids, useVision: false).items
        let protected = ToneMatch(dark, reference: dark[1].id, strength: 1)
        try check(
            protected.changes[dark[0].id]!.protectedLight && abs(protected.changes[dark[0].id]!.ev) < 0.10,
            "night exposure guarded")
        _ = try Disk.checked(adjusted)
    }

    static func layoutTests(_ scan: PhotoScan, book: Book, root: URL) throws {
        for count in 2...9 {
            let pool = Array(scan.items.prefix(count))
            let options = CollageAdvice.recommend(pool, ratio: .red, hero: pool[1].id)
            try check(
                !options.isEmpty && options.count <= 3
                    && options.allSatisfy {
                        $0.page.cells.count == count && Set($0.page.cells.map(\.asset)) == Set(pool.map(\.id))
                            && $0.page.ratio == .red && $0.retained > 0 && $0.retained <= 1 && $0.focusRetained <= 1
                    }, "layout coverage \(count)")
            for option in options {
                let p = option.page
                let areas = p.frames(CGSize(width: 480, height: 640)).map { $0.width * $0.height }
                let i = p.cells.firstIndex { $0.asset == pool[1].id }!
                guard abs(areas[i] - areas.max()!) < 0.01 else { throw StudioError("Hero slot mismatch") }
                _ = try Disk.checked(book.addingCollages([p]))
            }
            let r = try Engine.render(
                options[0].page, assets: book.assets, root: root, size: CGSize(width: 360, height: 480))
            try check(r.geometry.count == count, "render suggested layout \(count)")
        }
        let pool = Array(scan.items.prefix(3))
        let a = CollageAdvice.recommend(pool)
        let b = CollageAdvice.recommend(pool)
        try check(
            a.map(\.order) == b.map(\.order) && a.map(\.page.layout) == b.map(\.page.layout),
            "repeatable layout assignment")
        try check(
            CollageAdvice.recommend([pool[0], pool[0]]).isEmpty && CollageAdvice.recommend([pool[0]]).isEmpty,
            "reject duplicate or insufficient inputs")
        try check(CollageAdvice.recommend(pool, stop: { true }).isEmpty, "cancel layout matching")
        let result = book.addingCollages(a.map(\.page))
        try check(
            result.pages.count == book.pages.count + a.count && result.page == a.first?.page
                && result.pages.filter { p in book.pages.contains { $0.id == p.id } } == book.pages,
            "append without replacing original works")
    }
}
