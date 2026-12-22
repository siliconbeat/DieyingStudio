import AppKit
import CoreText

/// Contact sheets are rendered on fresh canvases with sequence numbers only.
/// Pages keep the project's exact order, including unselected candidates.
enum Proof {
    enum Source: String { case assets, pages }
    static func generate(
        _ book: Book, root: URL, to target: URL, source: Source, token: StopToken, progress: (Int, Int) -> Void
    ) throws -> URL {
        let count = source == .assets ? book.assets.count : book.pages.count
        guard count > 0 else { throw StudioError("没有可预览的图片。") }
        let stage = target.appendingPathComponent(".dy-proof-" + UUID().uuidString)
        try Disk.folder(stage)
        defer { try? Disk.fm.removeItem(at: stage) }
        let tag = source == .assets ? "素材" : "作品"
        for offset in stride(from: 0, to: count, by: 12) {
            try autoreleasepool {
                let items = min(12, count - offset)
                let columns = min(4, items)
                let rows = (items + columns - 1) / columns
                let w = columns * 388 + 20
                let h = rows * 445 + 74
                guard
                    let c = CGContext(
                        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: Engine.srgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { throw StudioError("无法准备预览。") }
                c.setFillColor(NSColor(hex: "17181B").cgColor)
                c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                c.interpolationQuality = .high
                func label(_ s: String, _ x: Int, _ y: Int, color: String) {
                    let str = NSAttributedString(
                        string: s,
                        attributes: [
                            .font: NSFont.monospacedSystemFont(ofSize: 18, weight: .medium),
                            .foregroundColor: NSColor(hex: color),
                        ])
                    c.textPosition = CGPoint(x: x, y: y)
                    CTLineDraw(CTLineCreateWithAttributedString(str), c)
                }
                label(
                    "DIEYING   /   \(tag)     \(offset+1)–\(offset+items)  /  \(count)", 28, h - 41, color: "FFB37A"
                )
                for j in 0..<items {
                    if token.stopped { throw CancellationError() }
                    let k = j + offset
                    progress(k, count)
                    try autoreleasepool {
                        let photo: CGImage
                        if source == .assets {
                            photo = try Engine.decode(book.assets[k].url(in: root), edge: 720)
                        } else {
                            let p = book.pages[k]
                            photo = try Engine.render(
                                p, assets: book.assets, root: root,
                                size: Engine.size(aspect: p.aspect(book.assets), edge: 720), stop: { token.stopped }
                            ).image
                        }
                        let x = 28 + (j % columns) * 388
                        let y = h - 58 - (1 + j / columns) * 445 + 52
                        let box = CGRect(x: x, y: y, width: 372, height: 390)
                        c.setFillColor(NSColor(hex: "101113").cgColor)
                        c.fill(box)
                        let pos = Engine.position(
                            CGSize(width: photo.width, height: photo.height), in: box, Placement(fit: true))
                        c.draw(photo, in: pos.visible)
                        label(String(format: "%02d", k + 1), x, y - 28, color: "F5F1EA")
                    }
                }
                guard let image = c.makeImage() else { throw StudioError("无法生成预览图。") }
                let url = stage.appendingPathComponent(String(format: "%03d.jpg", offset / 12 + 1))
                try Engine.write(image, to: url, options: ExportOptions(quality: 0.90, mode: .clean))
            }
        }
        if token.stopped { throw CancellationError() }
        return try Disk.finish(stage, in: target, prefix: "叠映-" + tag + "总览")
    }
}
