import Foundation

/// Relative changes keep the original curves, split colors, texture and framing.
struct ToneShift: Codable, Equatable {
    var ev = 0.0, temperature = 0.0, tint = 0.0, saturation = 0.0
    var shadows = 0.0, highlights = 0.0
    var protectedLight = false

    func applied(to base: Grade) -> Grade {
        var g = base
        g.ev = clamp(base.ev + ev, -5, 5)
        g.highlights = clamp(base.highlights + highlights, -100, 100)
        g.shadows = clamp(base.shadows + shadows, -100, 100)
        if base.saturation > -94 {
            g.temperature = clamp(base.temperature + temperature, -100, 100)
            g.tint = clamp(base.tint + tint, -100, 100)
            g.saturation = clamp(base.saturation + saturation, -100, 100)
        }
        return g
    }

    var summary: String {
        String(format: "曝光 %+.2f EV    色温 %+.1f    色调 %+.1f    饱和度 %+.1f", ev, temperature, tint, saturation)
    }
}

struct ToneMatch {
    let changes: [UUID: ToneShift]

    init(_ items: [PhotoProfile], reference: UUID? = nil, strength: Double = 0.65) {
        guard !items.isEmpty, strength > 0 else {
            changes = [:]
            return
        }
        let anchor = items.first { $0.id == reference }?.stats
        let all = items.map(\.stats)
        let reliable = all.filter { $0.neutral > 0.24 && $0.color > 0.012 }
        func goal(_ key: KeyPath<ToneStats, Double>, color: Bool = false) -> Double {
            if let anchor { return anchor[keyPath: key] }
            let group = color && !reliable.isEmpty ? reliable : all
            let v = group.map { $0[keyPath: key] }.sorted()
            return (v[v.count / 2] + v[(v.count - 1) / 2]) / 2
        }
        let mid = goal(\.light)
        let low = goal(\.low)
        let high = goal(\.high)
        let warmth = goal(\.warmth, color: true)
        let tint = goal(\.tint, color: true)
        let color = goal(\.color)
        let confidence = anchor?.neutral ?? (reliable.isEmpty ? 0 : 1)
        let amount = clamp(strength, 0, 1)
        var shifts = [UUID: ToneShift]()
        for item in items where item.id != reference {
            let s = item.stats
            // A low-key scene among daylight images should still look like night.
            // Use a soft guard on both the source and the target across that boundary.
            let crosses = min(mid, s.light) < 0.34 && max(mid, s.light) > 0.40
            let extreme = min(mid, s.light) < 0.16 || max(mid, s.light) > 0.84
            let protection = crosses || extreme
            let gain = amount * (protection ? 0.18 : 1)
            var shift = ToneShift()
            shift.protectedLight = protection
            var ev = clamp(log2(max(mid, 0.04) / max(s.light, 0.04)) * 1.20, -0.52, 0.52)
            if ev > 0 { ev *= clamp((1.02 - s.high) * 6, 0.18, 1) * clamp(1 - 5 * s.clipped, 0.15, 1) }
            shift.ev = gain * ev
            let neutral = min(s.neutral, confidence)
            if s.color > 0.012, item.base.grade.saturation > -94 {
                // Compensate for the small coupling between exposure and chroma.
                let warmError = warmth - s.warmth - ev * s.warmth * 0.35
                shift.temperature = gain * neutral * clamp(warmError * 315, -15, 15)
                shift.tint = gain * neutral * clamp((tint - s.tint) * 250, -9, 9)
                let delta = color - s.color - ev * s.color * 0.30
                shift.saturation = gain * clamp(delta * 115, -10, 10)
            }
            shift.shadows = gain * clamp((low - s.low - ev * s.low * 0.35) * 66, -12, 12)
            shift.highlights = gain * clamp((high - s.high - ev * s.high * 0.33) * 92, -18, 9)
            func rounded(_ value: Double, _ step: Double) -> Double { (value * step).rounded() / step }
            shift.ev = rounded(shift.ev, 1000)
            shift.temperature = rounded(shift.temperature, 10)
            shift.tint = rounded(shift.tint, 10)
            shift.saturation = rounded(shift.saturation, 10)
            shift.shadows = rounded(shift.shadows, 10)
            shift.highlights = rounded(shift.highlights, 10)
            shifts[item.id] = shift
        }
        changes = shifts
    }

    func grade(for item: PhotoProfile) -> Grade {
        changes[item.id]?.applied(to: item.base.grade) ?? item.base.grade
    }

    func applying(to book: Book, allPages: Bool) -> Book {
        var output = book
        for i in book.pages.indices where allPages || book.pages[i].selected {
            for j in book.pages[i].cells.indices {
                let original = book.pages[i].cells[j]
                if let shift = changes[original.asset] {
                    output.pages[i].cells[j].grade = shift.applied(to: original.grade)
                }
            }
        }
        return output
    }
}

extension Book {
    func photoIDs(allPages: Bool) -> Set<UUID> {
        Set(pages.filter { allPages || $0.selected }.flatMap { $0.cells.map(\.asset) })
    }

    func checkedChanges(from original: Book) -> Int {
        zip(pages, original.pages).filter { $0.selected != $1.selected }.count
    }

    func gradeChanges(from original: Book) -> Int {
        zip(pages, original.pages).reduce(0) { count, pair in
            count + zip(pair.0.cells, pair.1.cells).filter { $0.grade != $1.grade }.count
        }
    }
}
