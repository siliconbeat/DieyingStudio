import AppKit

// Draw original samples locally if the system wallpaper previews aren't installed.
enum SampleArt {
    static func image(_ index: Int) throws -> CGImage {
        let n = clamp(index, 1, 9)
        let w = 720
        let h = 900
        guard
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: Engine.srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw StudioError("Cannot allocate fixture")
        }
        let palettes = [
            ("0C2848", "F8B27E"), ("A04835", "F0BE76"), ("145354", "A5D0B3"), ("202530", "6664AB"),
            ("454774", "EAAA9B"), ("103852", "8DADBD"), ("87303B", "F9B66B"), ("2B3243", "E68965"),
            ("362B54", "DCB4AF"),
        ]
        let pair = palettes[n - 1]
        let colors = [NSColor(hex: pair.0).cgColor, NSColor(hex: pair.1).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: Engine.srgb, colors: colors, locations: [0, 1])!
        c.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: 900), end: CGPoint(x: 200, y: 180),
            options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        c.setFillColor(NSColor(hex: "FFE4B5").cgColor)
        c.fillEllipse(in: CGRect(x: 120 + (n * 97) % 348, y: 388 + (n * 157) % 187, width: 146, height: 146))
        for i in 0...3 {
            let base = CGFloat(360 - i * 75)
            c.move(to: .zero)
            c.addLine(to: CGPoint(x: 0, y: base))
            let lift = CGFloat((i * 147 + n * 53) % 277) - 110
            c.addCurve(
                to: CGPoint(x: 720, y: base - lift * 0.63), control1: CGPoint(x: 211, y: base + lift * 1.3),
                control2: CGPoint(x: 500, y: base - lift))
            c.addLine(to: CGPoint(x: 720, y: 0))
            c.closePath()
            c.setFillColor(NSColor(hex: pair.0).withAlphaComponent(0.48 + CGFloat(i) / 7).cgColor)
            c.fillPath()
        }

        guard let cg = c.makeImage() else { throw StudioError("无法创建示例。") }
        return cg
    }
    static func files(in dir: URL) throws -> [Input] {
        try Disk.folder(dir)
        return try (1...9).map { n in
            let u = dir.appendingPathComponent("Landscape-\(n).jpg")
            try Engine.write(image(n), to: u, options: ExportOptions(mode: .clean))
            return Input(url: u)
        }
    }
}
