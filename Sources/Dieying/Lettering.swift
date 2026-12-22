import AppKit
import CoreText

extension Engine {
    static func lettering(_ style: Caption, context c: CGContext, size: CGSize) {
        c.saveGState()
        defer { c.restoreGState() }
        let unit = min(size.width, size.height) / 100
        let inset = size.width * style.inset / 100
        let room = size.width - inset * 2
        let color = NSColor(hex: style.color)
        let center = size.height * (1 - style.y / 100)
        if style.shade > 0 {
            let dark = (color.redComponent + color.greenComponent + color.blueComponent) > 1.55
            let base: NSColor = dark ? .black : .white
            let shade = base.withAlphaComponent(style.shade / 100).cgColor
            let clear = base.withAlphaComponent(0).cgColor
            let height = max(size.height * 0.38, style.size * unit * 2.8)
            let colors = [clear, shade, shade, clear] as CFArray
            if let gradient = CGGradient(colorsSpace: srgb, colors: colors, locations: [0, 0.43, 0.57, 1]) {
                c.drawLinearGradient(
                    gradient, start: CGPoint(x: 0, y: center - height), end: CGPoint(x: 0, y: center + height),
                    options: [])
            }
        }
        func font(_ point: Double, _ isSmall: Bool) -> NSFont {
            if isSmall { return .systemFont(ofSize: point, weight: .medium) }
            switch style.font {
            case .song:
                return NSFont(name: "Songti SC Bold", size: point) ?? .systemFont(ofSize: point, weight: .medium)
            case .sans: return .systemFont(ofSize: point, weight: .medium)
            case .bold: return .systemFont(ofSize: point, weight: .heavy)
            case .soft:
                return NSFont(name: "Yuanti SC Bold", size: point) ?? .systemFont(ofSize: point, weight: .semibold)
            case .kai: return NSFont(name: "Kaiti SC Bold", size: point) ?? .systemFont(ofSize: point)
            case .serif: return NSFont(name: "Baskerville-SemiBold", size: point) ?? .systemFont(ofSize: point)
            }
        }
        func row(_ text: String, _ point: Double, _ isSmall: Bool) -> (CTLine, Double, Double, Double) {
            func make(_ pt: Double) -> (CTLine, Double, Double, Double) {
                let spacing = pt * (isSmall ? 0.12 : style.tracking / 100)
                let str = NSAttributedString(
                    string: text, attributes: [.font: font(pt, isSmall), .foregroundColor: color, .kern: spacing])
                let line = CTLineCreateWithAttributedString(str)
                var a: CGFloat = 0
                var d: CGFloat = 0
                let width = CTLineGetTypographicBounds(line, &a, &d, nil)
                return (line, width, a, d)
            }
            let l = make(point)
            return l.1 > room ? make(point * room / l.1 * 0.99) : l
        }
        var lines: [(CTLine, Double, Double, Double)] = []
        let pt = style.size * unit
        for line in style.title.split(separator: "\n").prefix(3) { lines.append(row(String(line), pt, false)) }
        if !style.subtitle.isEmpty { lines.append(row(style.subtitle, pt * 0.385, true)) }
        guard !lines.isEmpty else { return }
        let gap = 0.17 * pt
        let total = lines.reduce(0) { $0 + $1.2 + $1.3 } + gap * Double(lines.count - 1)
        var top = clamp(center + total / 2, total + unit * 2, size.height - unit * 2)
        if style.shadow {
            c.setShadow(
                offset: CGSize(width: 0, height: -unit * 0.15), blur: unit * 0.85,
                color: NSColor.black.withAlphaComponent(0.45).cgColor)
        }
        c.textMatrix = .identity
        for (line, width, a, d) in lines {
            let x =
                style.align == .left
                ? inset : (style.align == .center ? (size.width - width) / 2 : size.width - inset - width)
            c.textPosition = CGPoint(x: x, y: top - a)
            CTLineDraw(line, c)
            top -= (a + d + gap)
        }
    }
}
