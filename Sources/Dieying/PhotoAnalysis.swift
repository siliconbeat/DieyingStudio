import CoreImage
import Foundation
import Vision

/// Small, upright sRGB samples only. Row zero is the top edge, as in Page.frames.
struct PixelSample {
    static let side = 160
    let data: [UInt8]

    init(_ image: CGImage) throws {
        let n = Self.side
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            guard
                let c = CGContext(
                    data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8,
                    bytesPerRow: 4 * n, space: Engine.srgb,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { throw StudioError("无法读取分析缩略图。") }
            c.interpolationQuality = .high
            c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        data = bytes
    }

    func rgb(_ i: Int) -> (Double, Double, Double) {
        (Double(data[i * 4]) / 255, Double(data[i * 4 + 1]) / 255, Double(data[i * 4 + 2]) / 255)
    }
}

struct ToneStats {
    let light, low, high, warmth, tint, color, neutral, clipped: Double
    init(_ sample: PixelSample) {
        var hist = [Int](repeating: 0, count: 256)
        var warm = 0.0
        var magenta = 0.0
        var neutralWeight = 0.0
        var colorSum = 0.0
        var clippedPixels = 0
        let count = PixelSample.side * PixelSample.side
        for i in 0..<count {
            let (r, g, b) = sample.rgb(i)
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            hist[Int((y * 255).rounded())] += 1
            let mx = max(r, g, b)
            let chroma = mx - min(r, g, b)
            if y > 0.98 { clippedPixels += 1 }
            // Estimate the illuminant from midtone neutrals, so green leaves
            // or a brightly colored plate cannot set the white point alone.
            let sat = chroma / max(0.12, mx)
            let w = max(0, 1 - sat / 0.38) * clamp((y - 0.10) * 5, 0, 1) * clamp((0.98 - y) * 8, 0, 1)
            neutralWeight += w
            warm += (r - b) * w
            magenta += ((r + b) * 0.5 - g) * w
            colorSum += min(0.64, chroma)
        }
        func percentile(_ p: Double) -> Double {
            let target = Int(p * Double(count))
            var n = 0
            for (i, v) in hist.enumerated() {
                n += v
                if n >= target { return Double(i) / 255 }
            }
            return 1
        }
        low = percentile(0.1)
        high = percentile(0.94)
        light = 0.25 * percentile(0.25) + 0.5 * percentile(0.50) + 0.25 * percentile(0.75)
        warmth = warm / max(1, neutralWeight)
        tint = magenta / max(1, neutralWeight)
        neutral = min(1, neutralWeight / (Double(count) * 0.15))
        color = colorSum / Double(count)
        clipped = Double(clippedPixels) / Double(count)
    }
}

/// The spatial fingerprint is measured on unedited pixels. Average each tile
/// before comparison to tolerate compression, noise and small changes in focus.
struct Fingerprint {
    static let side = 20
    let luma, red, blue: [Double]
    let detail, quality: Double
    let focus: CGRect
    let vision: VNFeaturePrintObservation?

    init(_ sample: PixelSample, image: CGImage, pixels: Double, useVision: Bool) throws {
        let n = PixelSample.side
        let k = Self.side
        let block = n / k
        let weight = 1.0 / Double(block * block)
        var gray = [Double](repeating: 0, count: n * n)
        var l = [Double](repeating: 0, count: k * k)
        var u = l
        var v = l
        var clips = 0
        for i in 0..<(n * n) {
            let (r, g, b) = sample.rgb(i)
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let j = i / n / block * k + i % n / block
            gray[i] = y
            l[j] += y * weight
            u[j] += (r - g) * weight
            v[j] += (b - g) * weight
            if y < 0.016 || y > 0.984 { clips += 1 }
        }
        luma = l
        red = u
        blue = v
        let avg = l.reduce(0, +) / Double(k * k)
        var sharp = 0.0
        var mass = 0.0
        var sx = 0.0
        var sy = 0.0
        var weights = 0.0
        for y in 1..<(n - 1) {
            for x in 1..<(n - 1) {
                let i = y * n + x
                let px = Double(x) / Double(n)
                let py = Double(y) / Double(n)
                let center = 1.0 - 1.7 * ((px - 0.5) * (px - 0.5) + (py - 0.5) * (py - 0.5))
                let edge = abs(gray[i - 1] - gray[i + 1]) + abs(gray[i - n] - gray[i + n])
                let lap = abs(4 * gray[i] - gray[i - 1] - gray[i + 1] - gray[i - n] - gray[i + n])
                let strength = min(0.28, edge) * center
                mass += strength
                sx += px * strength
                sy += py * strength
                sharp += min(0.22, lap) * center
                weights += center
            }
        }
        detail = min(1, 0.68 * log1p(55 * sharp / weights) / log(13.0) + 0.32 * min(1, sharp / max(1, mass)))
        let clipping = min(1, 4 * Double(clips) / Double(n * n))
        let resolution = min(1, sqrt(pixels / 12_000_000))
        quality = clamp(
            0.63 * detail + 0.17 * (1 - clipping) + 0.10 * (1 - abs(avg - 0.5)) + 0.10 * resolution, 0, 1)
        let fallback = CGRect(
            x: clamp((sx + 1) / (mass + 2) - 0.25, 0.0, 0.5),
            y: clamp((sy + 1) / (mass + 2) - 0.25, 0.0, 0.5), width: 0.5, height: 0.5)
        let features = useVision ? Self.analyze(image) : (nil, nil)
        vision = features.0
        focus = features.1 ?? fallback
    }

    private static func analyze(_ image: CGImage) -> (VNFeaturePrintObservation?, CGRect?) {
        let descriptor = VNGenerateImageFeaturePrintRequest()
        descriptor.revision = VNGenerateImageFeaturePrintRequestRevision2
        descriptor.imageCropAndScaleOption = .scaleFill
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        // Some Macs cannot run these models. Keep geometric and pixel-based
        // scoring available even if either Vision request fails.
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([descriptor, saliency])
        var region: CGRect?
        for object in saliency.results?.first?.salientObjects ?? [] {
            let box = object.boundingBox
            let top = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !top.isNull, top.width > 0.02, top.height > 0.02 else { continue }
            region = region?.union(top) ?? top
        }
        return (descriptor.results?.first, region)
    }
}

struct PhotoProfile: Identifiable {
    let index: Int
    let asset: Asset
    var id: UUID { asset.id }
    let original: Fingerprint
    let base: Cell
    let stats: ToneStats
    var number: Int { index + 1 }
    var aspect: Double {
        let r = Double(asset.width) / Double(asset.height)
        return base.placement.flipped ? 1 / r : r
    }
    func page(_ override: Grade? = nil) -> Page {
        var cell = base
        if let override { cell.grade = override }
        return Page(id: id, cells: [cell])
    }
}

struct PhotoScan {
    let items: [PhotoProfile]
    let unreadable: [Int]
    let byID: [UUID: PhotoProfile]

    init(items: [PhotoProfile], unreadable: [Int] = []) {
        self.items = items
        self.unreadable = unreadable
        byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    }

    static func analyze(
        _ book: Book, root: URL, include: Set<UUID>? = nil, useVision: Bool = true,
        stop: () -> Bool = { false }, progress: (Int, Int) -> Void = { _, _ in }
    ) throws -> PhotoScan {
        var result = [PhotoProfile]()
        var failed = [Int]()
        var sources = [UUID: Cell]()
        // Prefer an existing checked single photo over an incidental crop in a collage.
        for pages in [
            book.pages.filter { $0.selected && $0.layout == .single },
            book.pages.filter { $0.layout == .single }, book.pages,
        ] {
            for page in pages {
                for cell in page.cells where sources[cell.asset] == nil { sources[cell.asset] = cell }
            }
        }
        let candidates = book.assets.enumerated().filter { include?.contains($0.element.id) ?? true }
        for (position, pair) in candidates.enumerated() {
            if stop() { throw CancellationError() }
            progress(position, candidates.count)
            let (i, asset) = pair
            do {
                let profile = try autoreleasepool { () throws -> PhotoProfile in
                    let cg = try Engine.decode(asset.url(in: root), edge: 512)
                    let sample = try PixelSample(cg)
                    let fingerprint = try Fingerprint(
                        sample, image: cg, pixels: Double(asset.width) * Double(asset.height), useVision: useVision)
                    let cell = sources[asset.id] ?? Cell(asset: asset.id)
                    let stats: ToneStats
                    if cell.grade == Grade() {
                        stats = ToneStats(sample)
                    } else {
                        let adjusted = Engine.tone(CIImage(cgImage: cg), cell.grade)
                        guard
                            let preview = Engine.context.createCGImage(
                                adjusted, from: adjusted.extent, format: .RGBA8, colorSpace: Engine.srgb)
                        else { throw StudioError("无法读取调色效果。") }
                        stats = ToneStats(try PixelSample(preview))
                    }
                    return PhotoProfile(index: i, asset: asset, original: fingerprint, base: cell, stats: stats)
                }
                result.append(profile)
            } catch { failed.append(i + 1) }
        }
        if stop() { throw CancellationError() }
        return PhotoScan(items: result, unreadable: failed)
    }
}
