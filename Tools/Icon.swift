import AppKit
import ImageIO
import UniformTypeIdentifiers

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let s = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: 1)
}
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = n * scale
        let c = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: s,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        let bg = CGPath(
            roundedRect: CGRect(x: 92, y: 92, width: 840, height: 840), cornerWidth: 191, cornerHeight: 191,
            transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -14), blur: 24, color: CGColor(gray: 0, alpha: 0.28))
        c.setFillColor(rgb(0x171D28))
        c.addPath(bg)
        c.fillPath()
        c.restoreGState()
        c.addPath(bg)
        c.clip()
        func gradient(_ a: Int, _ b: Int, _ low: CGFloat, _ high: CGFloat) {
            let g = CGGradient(colorsSpace: s, colors: [rgb(a), rgb(b)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(
                g, start: CGPoint(x: 512, y: low), end: CGPoint(x: 512, y: high),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        gradient(0x131C29, 0x384659, 95, 943)
        c.translateBy(x: 512, y: 512)
        c.rotate(by: 0.20)
        let box = CGRect(x: -262, y: -282, width: 524, height: 564)
        let p = CGPath(roundedRect: box, cornerWidth: 63, cornerHeight: 63, transform: nil)
        c.setFillColor(rgb(0xFF965C))
        c.addPath(p)
        c.fillPath()
        c.rotate(by: -0.31)
        c.translateBy(x: 34, y: -13)
        c.setShadow(offset: CGSize(width: -6, height: -9), blur: 22, color: CGColor(gray: 0, alpha: 0.42))
        c.setFillColor(rgb(0xFFF3DD))
        c.addPath(p)
        c.fillPath()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        let photo = CGPath(
            roundedRect: box.insetBy(dx: 27, dy: 27), cornerWidth: 42, cornerHeight: 42, transform: nil)
        c.addPath(photo)
        c.clip()
        gradient(0xFFF2D2, 0xFFBB83, -35, 265)
        c.setFillColor(rgb(0xFA683A))
        c.fillEllipse(in: CGRect(x: 17, y: 19, width: 163, height: 163))
        c.move(to: CGPoint(x: -260, y: 0))
        c.addCurve(
            to: CGPoint(x: 250, y: -95), control1: CGPoint(x: -10, y: 235), control2: CGPoint(x: -55, y: -170))
        c.addLine(to: CGPoint(x: 260, y: -300))
        c.addLine(to: CGPoint(x: -260, y: -300))
        c.closePath()
        c.setFillColor(rgb(0x598992))
        c.fillPath()
        c.move(to: CGPoint(x: -260, y: -98))
        c.addCurve(to: CGPoint(x: 280, y: 32), control1: CGPoint(x: 0, y: -172), control2: CGPoint(x: 120, y: 62))
        c.addLine(to: CGPoint(x: 270, y: -282))
        c.addLine(to: CGPoint(x: -280, y: -282))
        c.closePath()
        c.clip()
        gradient(0x1A3040, 0x285569, -260, 45)
        let url = folder.appendingPathComponent("icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, c.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dest))
    }
}
