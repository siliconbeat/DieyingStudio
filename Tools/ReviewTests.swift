import AppKit
import SwiftUI

/// Exercise the real SwiftUI sheet and Studio history with an isolated project.
/// No reading of the local library, user preferences, or photo picker.
@main struct ReviewTests {
    static func check(_ pass: Bool, _ message: String) throws {
        guard pass else { throw StudioError("FAIL " + message) }
        print("PASS", message)
    }
    @MainActor static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await run()
                exit(0)
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        }
        app.run()
    }

    @MainActor static func run() async throws {
        let tmp = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = try Disk.fresh(in: tmp)
        let fixtures = try Fixtures.make(tmp.appendingPathComponent("Fixtures"))
        let importResult = Disk.ingest(
            [fixtures[0], fixtures[0], fixtures[1], fixtures[3]], at: root, token: StopToken()
        ) { _, _ in }
        var book = Book(name: "Studio test")
        book.add(importResult.incoming, makePages: true)
        try Disk.save(book, root)
        let studio = Studio(loadLibrary: false)
        studio.enter(book, root)
        let view = NSHostingView(rootView: Root().environmentObject(studio))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1100, height: 710),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = view
        window.setFrameOrigin(NSPoint(x: -3500, y: 0))
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(300))
        studio.showSmart(.collage)
        try check(studio.sheet == .smart && studio.smartStart == .collage, "open smart layout from Studio")
        for _ in 0..<120 {
            if let sheet = window.attachedSheet, sheet.frame.width >= 860, sheet.frame.height >= 580 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let size = window.attachedSheet?.frame.size ?? .zero
        print("Review size", size)
        try check(size.width >= 860 && size.height >= 580, "analysis expands into full review sheet")
        studio.sheet = nil
        try await Task.sleep(for: .milliseconds(420))
        try check(
            studio.book == book && studio.history.isEmpty && !studio.dirty,
            "dismiss preview leaves project unchanged")
        let review = try SmartReview.prepare(book, root: root)
        let culled = SimilarityIndex.applying(review.groups[.standard] ?? [], to: book)
        let toned = ToneMatch(review.scan.items).applying(to: book, allPages: false)
        let pool = review.suggested.compactMap { review.scan.byID[$0] }
        guard let idea = CollageAdvice.recommend(pool).first else { throw StudioError("No layout") }
        let composed = book.addingCollages([idea.page])
        for (tab, output) in [(SmartTab.cull, culled), (.tone, toned), (.collage, composed)] {
            let before = studio.history.count
            studio.commitSmart(output, from: review, tab: tab)
            try check(
                studio.history.count == before + 1 && studio.book == output && studio.flush(),
                "commit \(tab.rawValue)")
            try check(try Disk.read(root) == output, "persist \(tab.rawValue)")
            studio.undo()
            try check(studio.book == book && studio.history.count == before, "one-step undo \(tab.rawValue)")
            studio.redo()
            try check(studio.book == output, "redo \(tab.rawValue)")
            studio.undo()
            _ = studio.flush()
        }
        studio.mutate { $0.name = "Changed after preview" }
        let changed = studio.book
        studio.commitSmart(toned, from: review, tab: .tone)
        try check(studio.book == changed && studio.dialog != nil, "reject a stale preview")
        studio.dialog = nil
        studio.undo()
        let ok = studio.flush()
        let saved = try Disk.read(root)
        try check(ok && saved == book, "final project preserved")
        window.orderOut(nil)
    }
}
