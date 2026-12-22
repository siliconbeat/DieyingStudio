import Foundation

struct CollageAdvice: Identifiable {
    let page: Page
    let order: [Int]
    let score, retained, focusRetained, leastRetained: Double
    var id: UUID { page.id }
    var summary: String {
        "平均保留 \(Int((retained*100).rounded()))% 画面 · \(Int((focusRetained*100).rounded()))% 重点区域"
    }

    // Reserve the first candidate for the chosen subject or a favorite, then
    // prefer sharp pictures with diverse composition, lighting and orientation.
    static func choose(_ pool: [PhotoProfile], groups: [SimilarGroup], count: Int = 3, hero: UUID? = nil)
        -> [PhotoProfile]
    {
        var omitted = Set<UUID>()
        for group in groups {
            let members = group.members.filter { a in pool.contains { $0.id == a.id } }
            let keep =
                members.first(where: { $0.id == hero }) ?? members.first(where: { $0.id == group.keep.id })
                ?? members.max(by: { $0.original.quality < $1.original.quality })
            omitted.formUnion(members.filter { $0.id != keep?.id }.map(\.id))
        }
        var available = pool.filter { !omitted.contains($0.id) }
        var chosen = [PhotoProfile]()
        while !available.isEmpty && chosen.count < min(count, 9) {
            var winner = 0
            var top = -Double.infinity
            for (i, p) in available.enumerated() {
                var value = 0.8 * p.original.quality + (p.asset.favorite ? 0.42 : 0)
                if p.id == hero { value += 2 }
                if !chosen.isEmpty {
                    var separation = 1.0
                    for other in chosen {
                        let aspect = min(1, abs(log(p.aspect / other.aspect)))
                        let color = min(
                            1, abs(p.stats.light - other.stats.light) + abs(p.stats.color - other.stats.color))
                        let d = 0.65 * (1 - p.original.similarity(to: other.original)) + 0.2 * aspect + 0.15 * color
                        separation = min(separation, d)
                    }
                    value += separation * 0.64
                }
                if value > top {
                    top = value
                    winner = i
                }
            }
            chosen.append(available.remove(at: winner))
        }
        return chosen
    }

    private struct Fit {
        let cell: Cell
        let value, area, focus: Double
    }
    private static func fit(_ item: PhotoProfile, to frame: CGRect, weight: Double) -> Fit {
        var cell = item.base
        var p = cell.placement
        p.fit = false
        p.zoom = 1
        var region = item.original.focus
        for _ in 0..<p.turns {
            region = CGRect(x: 1 - region.maxY, y: region.minX, width: region.height, height: region.width)
        }
        if p.mirror { region.origin.x = 1 - region.maxX }
        let aspect = frame.width / frame.height
        let w = min(1, aspect / item.aspect)
        let h = min(1, item.aspect / aspect)
        func origin(_ start: Double, _ length: Double, _ extent: Double) -> Double {
            guard extent < 1 else { return 0 }
            // Keep the subject in the frame, prefer centering when there is room.
            let middle = (1 - extent) / 2
            let target = (start + length / 2 - extent / 2) * 0.80 + 0.20 * middle
            let safe = length < extent ? clamp(target, start + length - extent, start) : target
            return clamp(safe, 0, 1 - extent)
        }
        let x = origin(region.minX, region.width, w)
        let y = origin(region.minY, region.height, h)
        let cropped = CGRect(x: x, y: y, width: w, height: h)
        let seen = cropped.intersection(region)
        let matched =
            seen.isNull ? 0 : min(1, seen.width * seen.height / max(0.000001, region.width * region.height))
        // Placement uses normalized pan. Positive values move the picture to the right/down.
        p.x = w > 0.9999 ? 0 : clamp(1 - 2 * x / (1 - w), -1, 1)
        p.y = h > 0.9999 ? 0 : clamp(1 - 2 * y / (1 - h), -1, 1)
        cell.placement = p
        let source = Double(item.asset.width) * Double(item.asset.height)
        let resolution = min(1, sqrt(source * w * h / (frame.width * frame.height)))
        let quality = item.original.quality + (item.asset.favorite ? 0.20 : 0)
        let losses = max(0, 0.48 - w * h) * 0.82 + max(0, 0.70 - matched) * 0.75
        let value = (0.53 * w * h + 0.35 * matched + 0.06 * resolution + 0.06 * quality - losses) * weight
        return Fit(cell: cell, value: value, area: w * h, focus: matched)
    }

    /// Exact maximum-weight matching of <= 9 photos and slots. A bit mask records
    /// which inputs have been assigned, so this needs O(n * 2^n) transitions.
    private static func bestOrder(_ grid: [[Fit]], hero: Int?, main: Int) -> [Int] {
        let n = grid.count
        let size = 1 << n
        var best = [Double](repeating: -.infinity, count: size)
        var last = [Int](repeating: 0, count: size)
        best[0] = 0
        for mask in 0..<(size - 1) where best[mask].isFinite {
            let slot = mask.nonzeroBitCount
            for j in 0..<n where mask & (1 << j) == 0 {
                if let hero, (j == hero) != (slot == main) { continue }
                let next = mask | (1 << j)
                let score = best[mask] + grid[slot][j].value
                if score > best[next] + 1e-10 {
                    best[next] = score
                    last[next] = j
                }
            }
        }
        var answer = [Int]()
        var mask = size - 1
        while mask != 0 {
            let i = last[mask]
            answer.append(i)
            mask ^= (1 << i)
        }
        return answer.reversed()
    }

    static func recommend(
        _ items: [PhotoProfile], ratio: Ratio? = nil, hero: UUID? = nil,
        stop: () -> Bool = { false }
    ) -> [CollageAdvice] {
        let n = items.count
        guard (2...9).contains(n), Set(items.map(\.id)).count == n, ratio != .original else { return [] }
        let priority = items.firstIndex { $0.id == hero }
        guard hero == nil || priority != nil else { return [] }
        let aspects = ratio.map { [$0] } ?? [.red, .square, .portrait, .landscape]
        var options = [CollageAdvice]()
        for layout in Layout.allCases where layout.count == n {
            for canvas in aspects {
                var splits = [0.5]
                if layout.adjustable {
                    let range = layout == .seven ? 26...48 : 32...68
                    splits = stride(from: range.lowerBound, through: range.upperBound, by: 3).map {
                        Double($0) / 100
                    }
                }
                var best: CollageAdvice?
                for split in splits {
                    if stop() { return [] }
                    var page = Page(
                        layout: layout, cells: items.map(\.base), ratio: canvas, margin: 1.35, gap: 0.86,
                        corner: 0.48, split: split)
                    let frames = page.frames(Engine.size(aspect: canvas.value, edge: 2880))
                    let areas = frames.map { $0.width * $0.height }
                    let total = areas.reduce(0, +)
                    let largest = areas.max() ?? 1
                    let main = areas.firstIndex { $0 >= largest - 0.001 } ?? 0
                    let grid = frames.enumerated().map { slot, frame -> [Fit] in
                        let weight = 0.65 / Double(n) + 0.35 * areas[slot] / total
                        return items.map { fit($0, to: frame, weight: weight) }
                    }
                    let order = bestOrder(grid, hero: priority, main: main)
                    let fits = order.enumerated().map { grid[$0.offset][$0.element] }
                    page.cells = fits.map(\.cell)
                    var value = fits.reduce(0.0) { $0 + $1.value }
                    value -= abs(split - 0.5) * 0.06
                    if ratio == nil && canvas == .red { value += 0.022 }
                    if layout == .hero || layout == .left { value += 0.006 }
                    if best == nil || value > (best?.score ?? 0) {
                        best = CollageAdvice(
                            page: page, order: order.map { items[$0].number }, score: value,
                            retained: fits.reduce(0) { $0 + $1.area } / Double(n),
                            focusRetained: fits.reduce(0) { $0 + $1.focus } / Double(n),
                            leastRetained: fits.map(\.area).min() ?? 0)
                    }
                }
                if let best { options.append(best) }
            }
        }
        // Do not sacrifice one photograph just to fill the third suggestion.
        if options.contains(where: { $0.leastRetained >= 0.46 }) {
            options.removeAll { $0.leastRetained < 0.40 }
        }
        // Alternate layouts are more useful than three near-identical crops.
        var result = [CollageAdvice]()
        while !options.isEmpty && result.count < 3 {
            var top = -Double.infinity
            var winner = 0
            for (i, option) in options.enumerated() {
                var score = option.score
                if result.contains(where: { $0.page.layout == option.page.layout }) { score -= 0.085 }
                if result.contains(where: { $0.page.ratio == option.page.ratio }) { score -= 0.018 }
                if score > top {
                    winner = i
                    top = score
                }
            }
            result.append(options.remove(at: winner))
        }
        return result
    }
}

extension Book {
    func addingCollages(_ newPages: [Page]) -> Book {
        guard let first = newPages.first else { return self }
        var copy = self
        copy.pages.insert(contentsOf: newPages, at: pages.isEmpty ? 0 : index + 1)
        copy.choose(first.id)
        return copy
    }
}
