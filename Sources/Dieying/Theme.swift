import PhotosUI
import SwiftUI

extension Color {
    init(_ hex: String) { self.init(nsColor: NSColor(hex: hex)) }
    static let ink = Color("141517"), panel = Color("1E1F22"), raised = Color("2A2C30")
    static let workbench = Color("101113"), line = Color.white.opacity(0.085)
    static let orangeKey = Color("FFAA73"), pale = Color("F1F0EC"), faint = Color("A3A5AB")
}
struct ThinLine: View {
    var vertical = false
    var body: some View { if vertical { Color.line.frame(width: 1) } else { Color.line.frame(height: 1) } }
}
struct Flat: ButtonStyle {
    var key = false
    var on = false
    var small = false
    var blank = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, key: key, on: on, small: small, blank: blank)
            .opacity(enabled ? 1 : 0.38)
    }
    struct Surface: View {
        let configuration: Configuration
        let key: Bool, on: Bool, small: Bool, blank: Bool
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: small ? 11.5 : 13, weight: key ? .semibold : .medium))
                .padding(.horizontal, small ? 7 : 12).frame(height: small ? 26 : 34)
                .foregroundStyle(key ? Color.ink : (on ? Color.orangeKey : Color.pale))
                .background(
                    key
                        ? Color.orangeKey
                        : (on ? Color.orangeKey.opacity(0.14) : (blank ? Color.clear : Color.raised))
                )
                .overlay(Color.white.opacity(hover ? 0.075 : 0))
                .clipShape(RoundedRectangle(cornerRadius: small ? 6 : 8))
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.68 : 1).onHover { hover = $0 }
        }
    }
}
struct IconButton: View {
    var symbol: String
    var name: String
    var on = false
    var action: () -> Void
    init(_ symbol: String, _ name: String, on: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.name = name
        self.on = on
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 15, height: 20)
        }
        .buttonStyle(Flat(on: on, small: true, blank: true)).help(name).accessibilityLabel(name)
    }
}
struct Brand: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
            Text("叠映").font(.system(size: 17, weight: .semibold))
            Text("DIEYING").font(.system(size: 10, weight: .semibold)).tracking(2).foregroundStyle(Color.faint)
        }
    }
}
struct Subhead: View {
    var title: String
    var detail: String?
    init(_ title: String, _ detail: String? = nil) {
        self.title = title
        self.detail = detail
    }
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if let d = detail { Text(d).font(.system(size: 11)).foregroundStyle(Color.faint) }
            Spacer(minLength: 0)
        }
    }
}
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(Color.faint).lineSpacing(4).fixedSize(
            horizontal: false, vertical: true
        ).frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct PhotoView: View {
    let cg: CGImage
    var fill = true
    var body: some View {
        GeometryReader { geo in
            Image(decorative: cg, scale: 1).resizable().interpolation(.high)
                .aspectRatio(contentMode: fill ? .fill : .fit)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
    }
}
enum Thumb {
    static let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .userInitiated
        return q
    }()
    static func load(_ render: @escaping () throws -> CGImage) async -> CGImage? {
        let t = StopToken()
        return await withTaskCancellationHandler(
            operation: {
                await withCheckedContinuation { c in
                    queue.addOperation {
                        if t.stopped {
                            c.resume(returning: nil)
                            return
                        }
                        let image = autoreleasepool { try? render() }
                        c.resume(returning: image)
                    }
                }
            }, onCancel: { t.cancel() })
    }
}
struct Mini: View {
    let root: URL
    let assets: [Asset]
    let page: Page
    var edge = 208
    var fill = false
    var wait = false
    @State private var cg: CGImage?
    var body: some View {
        ZStack {
            Color.black.opacity(0.2)
            if let cg { PhotoView(cg: cg, fill: fill) }
        }
        .task(id: page) {
            if wait { try? await Task.sleep(for: .milliseconds(275)) }
            guard !Task.isCancelled else { return }
            let value = await Thumb.load {
                try Engine.render(
                    page, assets: assets, root: root, size: Engine.size(aspect: page.aspect(assets), edge: edge)
                ).image
            }
            if !Task.isCancelled { cg = value }
        }
    }
}
struct Still: View {
    let url: URL
    var edge: Int = 200
    @State private var cg: CGImage?
    var body: some View {
        ZStack {
            Color.raised
            if let cg { PhotoView(cg: cg) }
        }.task(id: url) {
            let img = await Thumb.load { try Engine.decode(url, edge: edge, cache: true) }
            if !Task.isCancelled { cg = img }
        }
    }
}
extension View {
    func outline(_ on: Bool = false, _ radius: Double = 7) -> some View {
        self.clipShape(RoundedRectangle(cornerRadius: radius)).overlay(
            RoundedRectangle(cornerRadius: radius).strokeBorder(
                on ? Color.orangeKey : Color.line, lineWidth: on ? 1.7 : 1))
    }
}
struct GlyphText: View {
    let symbol: String
    let title: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(title)
        }
    }
}
