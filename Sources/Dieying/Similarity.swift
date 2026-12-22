import Foundation
import Vision

enum SimilarityLevel: String, Codable, CaseIterable, Identifiable {
    case strict, standard, broad
    var id: Self { self }
    var title: String {
        switch self {
        case .strict: return "严格"
        case .standard: return "标准"
        case .broad: return "宽松"
        }
    }
    var threshold: Double {
        switch self {
        case .strict: return 0.955
        case .standard: return 0.855
        case .broad: return 0.755
        }
    }
}

extension Fingerprint {
    private func compare(_ other: Fingerprint, scale: Double, dx: Double, dy: Double) -> Double {
        let n = Fingerprint.side
        let center = Double(n - 1) / 2
        var a = 0.0
        var b = 0.0
        var aa = 0.0
        var bb = 0.0
        var ab = 0.0
        var chroma = 0.0
        // Bilinear interpolation permits small changes of framing between shots.
        for y in 1..<(n - 1) {
            let py = (Double(y) - center) * scale + center + dy
            let iy = Int(py)
            let fy = py - Double(iy)
            for x in 1..<(n - 1) {
                let px = (Double(x) - center) * scale + center + dx
                let ix = Int(px)
                let fx = px - Double(ix)
                let k = iy * n + ix
                let j = y * n + x
                func read(_ v: [Double]) -> Double {
                    let upper = v[k] + fx * (v[k + 1] - v[k])
                    let lower = v[k + n] + fx * (v[k + n + 1] - v[k + n])
                    return upper + fy * (lower - upper)
                }
                let u = read(luma)
                let v = other.luma[j]
                a += u
                b += v
                aa += u * u
                bb += v * v
                ab += u * v
                chroma += abs(read(red) - other.red[j]) + abs(read(blue) - other.blue[j])
            }
        }
        let count = Double((n - 2) * (n - 2))
        let va = max(0, aa / count - a * a / (count * count))
        let vb = max(0, bb / count - b * b / (count * count))
        let rho = clamp((ab / count - a * b / (count * count) + 0.00003) / (sqrt(va * vb) + 0.00003), 0, 1)
        let color = exp(-3.6 * chroma / count)
        let light = exp(-1.8 * abs(a - b) / count)
        let contrast = (2 * sqrt(va * vb) + 0.0005) / (va + vb + 0.0005)
        if min(va, vb) < 0.0003 {
            return color * light * contrast * rho
        }
        return 0.70 * rho + 0.18 * color + 0.06 * light + 0.06 * contrast
    }

    func similarity(to other: Fingerprint) -> Double {
        let base = compare(other, scale: 1, dx: 0, dy: 0)
        if base > 0.999995 { return 1 }
        var semantic: Double?
        if let vision, let b = other.vision {
            var d: Float = 0
            if (try? vision.computeDistance(&d, to: b)) != nil, d.isFinite {
                semantic = exp(-pow(Double(d) / 0.52, 2))
            }
        }
        var structural = base
        if base > 0.50 || (semantic ?? 0) > 0.45 {
            for s in [0.90, 0.80] {
                structural = max(
                    structural, compare(other, scale: s, dx: 0, dy: 0) - 0.012,
                    other.compare(self, scale: s, dx: 0, dy: 0) - 0.012)
            }
            for (x, y) in [(0.85, 0.0), (-0.85, 0.0), (0.0, 0.85), (0.0, -0.85)] {
                structural = max(
                    structural, compare(other, scale: 1, dx: x, dy: y) - 0.012,
                    other.compare(self, scale: 1, dx: x, dy: y) - 0.012)
            }
        }
        guard let semantic else { return clamp(structural, 0, 1) }
        // A strong pixel match survives blur, which can change a feature print considerably.
        // A similar subject on its own must not hide a genuinely different photograph.
        if structural >= 0.93 { return clamp(structural, 0, 1) }
        return clamp(max(0.91 * structural + 0.09 * semantic, 0.50 * structural + 0.50 * semantic), 0, 1)
    }
}

struct SimilarGroup: Identifiable {
    let members: [PhotoProfile]
    let keep: PhotoProfile
    let minimum: Double
    var id: UUID { members[0].id }
}

struct SimilarityIndex {
    private struct Pair: Hashable {
        let low, high: Int
        init(_ i: Int, _ j: Int) {
            low = min(i, j)
            high = max(i, j)
        }
    }
    private let scores: [Pair: Double]
    let items: [PhotoProfile]

    init(_ items: [PhotoProfile], stop: () -> Bool = { false }, progress: (Int, Int) -> Void = { _, _ in }) throws {
        self.items = items
        var links = [Pair: Double]()
        for (i, a) in items.enumerated() {
            if stop() { throw CancellationError() }
            progress(i, items.count)
            for j in 0..<i {
                if j % 64 == 0, stop() { throw CancellationError() }
                let b = items[j]
                let score = a.original.similarity(to: b.original)
                if score >= SimilarityLevel.broad.threshold {
                    links[Pair(a.index, b.index)] = score
                }
            }
        }
        scores = links
    }

    func groups(_ level: SimilarityLevel, in book: Book) -> [SimilarGroup] {
        let checked = Set(book.pages.filter { $0.selected && $0.layout == .single }.map { $0.cells[0].asset })
        let singles = Set(book.pages.filter { $0.layout == .single }.map { $0.cells[0].asset })
        let ordered = items.sorted { a, b in
            if checked.contains(a.id) != checked.contains(b.id) { return checked.contains(a.id) }
            if singles.contains(a.id) != singles.contains(b.id) { return singles.contains(a.id) }
            if a.asset.favorite != b.asset.favorite { return a.asset.favorite }
            if a.original.quality != b.original.quality { return a.original.quality > b.original.quality }
            return a.index < b.index
        }
        // Only visit plausible pairs. Most shoots have many unique photos.
        let rank = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($0.element.index, $0.offset) })
        var links = [Int: [Int]]()
        for (pair, score) in scores where score >= level.threshold {
            guard let a = rank[pair.low], let b = rank[pair.high] else { continue }
            links[min(a, b), default: []].append(max(a, b))
        }
        var used = Set<Int>()
        var result = [SimilarGroup]()
        for (i, best) in ordered.enumerated() where !used.contains(best.index) {
            guard let neighbors = links[i] else { continue }
            var group = [best]
            var minimum = 1.0
            used.insert(best.index)
            for j in neighbors.sorted() where !used.contains(ordered[j].index) {
                let candidate = ordered[j]
                // Complete linkage prevents A~B~C chains from swallowing distinct A and C.
                var floor = 1.0
                for member in group {
                    floor = min(floor, scores[Pair(member.index, candidate.index)] ?? 0)
                    if floor < level.threshold { break }
                }
                guard floor >= level.threshold else { continue }
                used.insert(candidate.index)
                group.append(candidate)
                minimum = min(minimum, floor)
            }
            if group.count > 1 {
                result.append(
                    SimilarGroup(members: group.sorted { $0.index < $1.index }, keep: best, minimum: minimum))
            }
        }
        return result.sorted { $0.members[0].index < $1.members[0].index }
    }

    // Only single-photo checkmarks are changed. Skipped groups, collages, and
    // alternate edits of the winning asset keep their original selections.
    static func applying(
        _ groups: [SimilarGroup], to book: Book, choices: [UUID: UUID] = [:],
        skipped: Set<UUID> = []
    ) -> Book {
        var result = book
        for group in groups where !skipped.contains(group.id) {
            let winner = choices[group.id] ?? group.keep.id
            let members = Set(group.members.map(\.id))
            guard members.contains(winner) else { continue }
            let pages = result.pages.indices.filter {
                let page = result.pages[$0]
                return page.layout == .single && members.contains(page.cells[0].asset)
            }
            guard pages.contains(where: { result.pages[$0].selected }),
                let first = pages.first(where: { result.pages[$0].cells[0].asset == winner })
            else { continue }
            var active = false
            for i in pages {
                if result.pages[i].cells[0].asset == winner {
                    active = active || result.pages[i].selected
                } else {
                    result.pages[i].selected = false
                }
            }
            if !active { result.pages[first].selected = true }
        }
        return result
    }
}
