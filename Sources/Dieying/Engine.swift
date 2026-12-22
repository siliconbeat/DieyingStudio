import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

struct ExportOptions: Codable {
    enum Kind: String, CaseIterable, Codable, Identifiable {
        case jpg = "JPEG"
        case png = "PNG"
        case heic = "HEIC"
        var id: Self { self }
        var type: UTType {
            switch self {
            case .jpg: return .jpeg
            case .png: return .png
            case .heic: return .heic
            }
        }
        var ext: String { type.preferredFilenameExtension ?? "jpg" }
    }
    var kind = Kind.jpg
    var quality = 0.94
    var edge = 2560
    var p3 = false
    // Scope a location-bearing choice to one export. Keep older saved preferences readable.
    var mode = MetadataMode.social
    private enum CodingKeys: String, CodingKey { case kind, quality, edge, p3 }
    var space: CGColorSpace { p3 ? Engine.p3 : Engine.srgb }
    func size(_ page: Page, _ assets: [Asset]) -> CGSize {
        var pixels = edge
        if edge == 0 {
            if page.layout == .single, let a = assets.first(where: { $0.id == page.cells[0].asset }) {
                pixels = min(8192, max(a.width, a.height))
            } else {
                pixels = 4096
            }
        }
        return Engine.size(aspect: page.aspect(assets), edge: pixels)
    }
}
extension NSColor {
    convenience init(hex: String) {
        let n = Int(hex, radix: 16) ?? 0
        self.init(
            srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255,
            blue: CGFloat(n & 255) / 255, alpha: 1)
    }
    var hex: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "FFFFFF" }
        return String(
            format: "%02X%02X%02X", Int((255 * rgb.redComponent).rounded()),
            Int((255 * rgb.greenComponent).rounded()), Int((255 * rgb.blueComponent).rounded()))
    }
}
struct FrameInfo {
    let slot: CGRect
    let visible: CGRect
    var travel: CGSize {
        .init(width: max(0, (visible.width - slot.width) / 2), height: max(0, (visible.height - slot.height) / 2))
    }
}
struct Render {
    let image: CGImage
    let geometry: [FrameInfo]
}
enum Engine {
    static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    static let context = CIContext(options: [.cacheIntermediates: false, .name: "Dieying"])
    static let previews: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.totalCostLimit = 240 * 1024 * 1024
        return c
    }()
    static func size(aspect: Double, edge: Int) -> CGSize {
        let n = Double(edge)
        if aspect >= 1 { return CGSize(width: n, height: max(1, (n / aspect).rounded())) }
        return CGSize(width: max(1, (n * aspect).rounded()), height: n)
    }
    static func source(_ url: URL) throws -> CGImageSource {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw StudioError("无法读取图片「\(url.lastPathComponent)」。") }
        return s
    }
    static func metadata(_ url: URL) throws -> (Int, Int, String) {
        let s = try source(url)
        guard let type = CGImageSourceGetType(s), let ut = UTType(type as String),
            ut.conforms(to: .image)
                || [
                    "public.heic", "public.heif", "public.jpeg", "public.png", "public.tiff", "public.avif",
                    "org.webmproject.webp", "com.compuserve.gif", "com.microsoft.bmp", "com.adobe.raw-image",
                ].contains(type as String),
            let attrs = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
            let w = attrs[kCGImagePropertyPixelWidth] as? Int, let h = attrs[kCGImagePropertyPixelHeight] as? Int,
            w > 0, h > 0, w <= 120000, h <= 120000, let suffix = ut.preferredFilenameExtension
        else { throw StudioError("格式不支持或文件损坏。") }
        let turn = (attrs[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return (turn ? h : w, turn ? w : h, suffix)
    }
    static func decode(_ url: URL, edge: Int, cache: Bool = false) throws -> CGImage {
        let key = "\(url.path)|\(edge)" as NSString
        if cache, let v = previews.object(forKey: key) { return v }
        let s = try source(url)
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: edge, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(s, 0, opts as CFDictionary) else {
            throw StudioError("无法解码图像，文件可能已损坏。")
        }
        if cache { previews.setObject(image, forKey: key, cost: image.bytesPerRow * image.height) }
        return image
    }
    static func oriented(_ input: CIImage, _ p: Placement) -> CIImage {
        var i = input.oriented([CGImagePropertyOrientation.up, .right, .down, .left][p.turns % 4])
        if p.mirror { i = i.oriented(.upMirrored) }
        i = i.transformed(by: .init(translationX: -i.extent.minX, y: -i.extent.minY))
        let w = i.extent.width
        let h = i.extent.height
        if p.horizontal != 0 || p.vertical != 0 {
            let a = p.horizontal * 0.002 * h
            let b = p.vertical * 0.002 * w
            let tl = CIVector(x: min(0, -b), y: h + max(0, -a))
            let tr = CIVector(x: w + max(0, b), y: h + max(0, a))
            let bl = CIVector(x: min(0, b), y: min(0, a))
            let br = CIVector(x: w + max(0, -b), y: min(0, -a))
            i = i.applyingFilter(
                "CIPerspectiveTransform",
                parameters: [
                    "inputTopLeft": tl, "inputTopRight": tr, "inputBottomLeft": bl, "inputBottomRight": br,
                ]
            ).cropped(to: i.extent)
        }
        if p.angle != 0 {
            let rad = -p.angle * Double.pi / 180
            let s = cos(rad) + abs(sin(rad)) * max(w / h, h / w)
            let t = CGAffineTransform(translationX: w / 2, y: h / 2).rotated(by: rad).scaledBy(x: s, y: s)
                .translatedBy(x: -w / 2, y: -h / 2)
            i = i.clampedToExtent().transformed(by: t).cropped(to: i.extent)
        }
        return i
    }
    static func position(_ size: CGSize, in box: CGRect, _ p: Placement) -> FrameInfo {
        let xf = box.width / size.width
        let yf = box.height / size.height
        let scale = p.fit ? min(xf, yf) : max(xf, yf) * p.zoom
        let w = size.width * scale
        let h = size.height * scale
        let x = box.midX - w / 2 + max(0, w - box.width) * p.x / 2
        let y = box.midY - h / 2 + max(0, h - box.height) * p.y / 2
        return FrameInfo(slot: box, visible: CGRect(x: x, y: y, width: w, height: h))
    }
    static func render(
        _ page: Page, assets: [Asset], root: URL, size: CGSize, space: CGColorSpace = srgb, preview: Bool = true,
        original: Bool = false, stop: () -> Bool = { false }
    ) throws -> Render {
        guard
            let c = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw StudioError("画布太大，请降低导出尺寸。") }
        c.setFillColor(NSColor(hex: page.paper).cgColor)
        c.fill(CGRect(origin: .zero, size: size))
        c.interpolationQuality = .high
        let frames = page.frames(size)
        let radius = min(size.width, size.height) * page.corner / 100
        var geometry: [FrameInfo] = []
        for (i, cell) in page.cells.enumerated() {
            if stop() { throw CancellationError() }
            try autoreleasepool {
                guard let a = assets.first(where: { $0.id == cell.asset }) else {
                    throw StudioError("找不到第 \(i+1) 格的原片。")
                }
                let frame = frames[i]
                let p = cell.placement
                let ratio = p.flipped ? Double(a.height) / Double(a.width) : Double(a.width) / Double(a.height)
                let bounds = position(CGSize(width: ratio, height: 1), in: frame, p).visible
                let desired = Int(ceil(max(bounds.width, bounds.height)))
                let edge =
                    preview
                    ? (desired < 450 ? 480 : (desired <= 1550 ? 1600 : min(3456, ((desired + 511) / 512) * 512)))
                    : min(10000, desired + 4)
                let decoded: CGImage
                do { decoded = try decode(a.url(in: root), edge: edge, cache: preview) } catch {
                    throw StudioError("原片「\(a.name)」无法读取。\n\(error.localizedDescription)")
                }
                var image = oriented(CIImage(cgImage: decoded), p)
                if !original { image = tone(image, cell.grade) }
                let info = position(image.extent.size, in: frame, p)
                geometry.append(info)
                let v = info.visible
                let target = CGRect(x: v.minX, y: size.height - v.maxY, width: v.width, height: v.height)
                let mask = CGRect(
                    x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height)
                let region = target.intersection(mask)
                let sx = target.width / image.extent.width
                let sy = target.height / image.extent.height
                let sample = CGRect(
                    x: (region.minX - target.minX) / sx, y: (region.minY - target.minY) / sy,
                    width: region.width / sx, height: region.height / sy
                ).integral.intersection(image.extent)
                if stop() { throw CancellationError() }
                guard let cg = context.createCGImage(image, from: sample, format: .RGBA8, colorSpace: space) else {
                    throw StudioError("渲染失败，请重试或减小画布。")
                }
                c.saveGState()
                if radius > 0 {
                    let r = min(radius, min(mask.width, mask.height) / 2)
                    c.addPath(CGPath(roundedRect: mask, cornerWidth: r, cornerHeight: r, transform: nil))
                    c.clip()
                } else {
                    c.setShouldAntialias(false)
                    c.clip(
                        to: CGRect(
                            x: mask.minX.rounded(), y: mask.minY.rounded(),
                            width: mask.maxX.rounded() - mask.minX.rounded(),
                            height: mask.maxY.rounded() - mask.minY.rounded()))
                }
                let draw = CGRect(
                    x: target.minX + sample.minX * sx, y: target.minY + sample.minY * sy, width: sample.width * sx,
                    height: sample.height * sy)
                c.draw(cg, in: draw)
                c.restoreGState()
            }
        }
        if page.caption.visible && !original { lettering(page.caption, context: c, size: size) }
        guard let img = c.makeImage() else { throw StudioError("图像内存不足。") }
        return Render(image: img, geometry: geometry)
    }
    static func write(_ image: CGImage, to url: URL, options: ExportOptions, capture: Capture = Capture()) throws {
        guard
            let dest = CGImageDestinationCreateWithURL(
                url as CFURL, options.kind.type.identifier as CFString, 1, nil)
        else { throw StudioError("无法创建 \(url.lastPathComponent)。") }
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: options.quality]
        let expected = capture.keeping(options.mode)
        expected.add(to: &properties)
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw StudioError("无法写入 \(options.kind.rawValue)，请检查空间或更换格式。")
        }
        try expected.validate(url, size: CGSize(width: image.width, height: image.height))
    }
}
