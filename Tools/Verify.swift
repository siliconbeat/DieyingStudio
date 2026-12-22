import AppKit
import ImageIO
import UniformTypeIdentifiers

@main struct Verify {
    static func check(_ pass: Bool, _ label: String) throws {
        if !pass { throw StudioError("FAIL \(label)") }
        print("PASS", label)
    }
    static func main() {
        do { try run() } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    static func run() throws {
        setbuf(stdout, nil)
        let qa = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let root = try Disk.fresh(in: qa)
        let inputs = try Fixtures.make(qa.appendingPathComponent("Fixtures"))
        let t = StopToken()
        let report = Disk.ingest(
            inputs + [Input(url: qa.appendingPathComponent("missing.jpg"))], at: root, token: t
        ) { _, _ in }
        print(report.failures)
        try check(report.incoming.count == 9 && report.failures.count == 1, "HEIC ingest, missing input isolated")
        var book = Book(name: "测试 / 海岸线")
        book.add(report.incoming, makePages: true)
        try metadataTests(book, root: root, qa: qa)
        try smartTests(book, root: root, qa: qa)
        for i in 0..<9 { book.pages[i].cells[0].grade = Look.builtins[i].grade }
        var pages: [Page] = []
        for l in Layout.allCases {
            var test = book
            test.arrange(l, asNew: true)
            var p = test.page!
            p.caption = Caption(title: "山海之间", subtitle: "PACIFIC    /    2026")
            p.corner = 2.0
            p.cells[0].placement = Placement(
                zoom: 1.12, x: -0.4, y: 0.8, turns: 1, mirror: true, angle: 3, horizontal: 22, vertical: -18)
            pages.append(p)
            let r = try Engine.render(p, assets: book.assets, root: root, size: CGSize(width: 480, height: 640))
            try check(
                r.geometry.count == l.count && Set(p.cells.map(\.asset)).count == l.count, "Layout \(l.rawValue)")
        }
        book.pages = pages
        book.choose(pages[3].id)
        try Disk.save(book, root)
        let back = try Disk.read(root)
        try check(book == back, "project round trip")
        let dest = qa.appendingPathComponent(UUID().uuidString + ".dieying")
        try Disk.copy(book, from: root, to: dest)
        try check(try Disk.read(dest) == book, "portable backup")
        try check(try Disk.read(root) == back, "unmodified source manifest")
        for k in ExportOptions.Kind.allCases {
            let dir = try Disk.export(
                [pages[3], pages.last!], book: book, root: root,
                options: ExportOptions(kind: k, edge: 1920, p3: k == .heic), to: qa, token: t
            ) { _, _ in }
            let files = try Disk.fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            try check(files.count == 2, "export \(k.rawValue)")
            for f in files {
                let s = try Engine.source(f)
                let attrs = CGImageSourceCopyPropertiesAtIndex(s, 0, nil)! as NSDictionary
                let m = try Engine.metadata(f)
                try check(
                    m.0 == 1440 && m.1 == 1920 && attrs[kCGImagePropertyGPSDictionary] == nil,
                    "size, no GPS, \(attrs[kCGImagePropertyProfileName] ?? "-")")
            }
        }
        let folder = try Proof.generate(book, root: root, to: qa, source: .pages, token: t) { _, _ in }
        let sheets = try Disk.fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let captures = try sheets.map { try Capture.read($0) }
        try check(
            sheets.count == 2 && captures.allSatisfy { !$0.hasCapture && !$0.hasGPS }, "paginated clean proof")
        t.cancel()
        do {
            _ = try Disk.export(pages, book: book, root: root, options: ExportOptions(), to: qa, token: t) { _, _ in
            }
            throw StudioError("cancel failed")
        } catch is CancellationError { print("PASS cancelled export") }
        print("DONE", root.path)
    }
}
extension Verify {
    static func metadataTests(_ book: Book, root: URL, qa: URL) throws {
        let legacy = Data(#"{"quality":0.91,"kind":"JPEG","edge":1920,"p3":false}"#.utf8)
        let migrated = try JSONDecoder().decode(ExportOptions.self, from: legacy)
        try check(migrated.mode == .social && migrated.edge == 1920, "old preferences use social")
        let encoded = try JSONEncoder().encode(ExportOptions(mode: .original))
        try check(
            try JSONDecoder().decode(ExportOptions.self, from: encoded).mode == .social, "do not persist GPS opt-in"
        )
        var collage = book
        collage.arrange(.hero, asNew: true)
        let originals = try book.assets.map { try Data(contentsOf: $0.url(in: root)) }
        let pages = [book.pages[0], book.pages[1], book.pages[2], book.pages[3], collage.page!]
        let first = try Capture.properties(book.assets[0].url(in: root))
        try check(
            first["{GPS}"] != nil && (first["{Exif}"] as? Capture.Fields)?["UserComment"] != nil,
            "fixture includes location and private fields")
        for mode in MetadataMode.allCases {
            for format in ExportOptions.Kind.allCases {
                let options = ExportOptions(kind: format, edge: 420, p3: format == .heic, mode: mode)
                let audit = ExportAudit.inspect(pages, book: book, root: root, options: options)
                try check(
                    audit.collages == 1 && audit.withGPS == (mode == .original ? 1 : 0)
                        && audit.withCapture == (mode == .clean ? 0 : 3) && audit.missingCapture == 1,
                    "audit \(mode) \(format)")
                let folder = try Disk.export(
                    pages, book: book, root: root, options: options, to: qa, token: StopToken()
                ) { _, _ in }
                let files = try Disk.fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted {
                    $0.path < $1.path
                }
                try check(files.count == pages.count, "file count \(mode) \(format)")
                for (i, u) in files.enumerated() {
                    let p = try Capture.properties(u)
                    let ti = p["{TIFF}"] as? Capture.Fields ?? [:]
                    let ex = p["{Exif}"] as? Capture.Fields ?? [:]
                    let gps = p["{GPS}"] as? Capture.Fields
                    let keep = mode != .clean && [0, 1, 3].contains(i)
                    let location = mode == .original && i == 0
                    guard (gps != nil) == location, ti["Artist"] == nil, ti["Software"] == nil,
                        ex["BodySerialNumber"] == nil, ex["LensSerialNumber"] == nil, ex["UserComment"] == nil,
                        (ti["Model"] as? String) == (keep ? "Sample Camera" : nil),
                        (ex["DateTimeOriginal"] as? String) == (keep ? "2020:01:02 03:04:05" : nil),
                        (ex["LensModel"] as? String) == (keep ? "Example 35" : nil),
                        (ex["ISOSpeedRatings"] as? [Int]) == (keep ? [125] : nil),
                        !location
                            || (gps?["LatitudeRef"] as? String == "S" && gps?["LongitudeRef"] as? String == "W"),
                        (p["Orientation"] as? Int ?? 1) == 1
                    else {
                        throw StudioError("FAIL privacy \(mode) \(format) #\(i+1)")
                    }
                }
                print("PASS metadata", mode.rawValue, format.rawValue)
            }
        }
        let after = try book.assets.map { try Data(contentsOf: $0.url(in: root)) }
        try check(originals == after, "source files byte-identical")
        let bad = qa.appendingPathComponent("bad.json")
        try Data(#"{"pages":[{"cells":[{"asset":1,"placement":{"zoom":-2}}]}]}"#.utf8).write(to: bad)
        try check((try? Plan.build(source: book, root: root, file: bad)) == nil, "invalid plan rejected")
        let good = try Plan.build(source: book, root: root, file: URL(fileURLWithPath: "Examples/story.json"))
        try check(
            good.pages.count == 3 && good.pages[0].layout == .hero && good.pages[0].cells[0].grade.ev == 0.12,
            "reusable plan")
        let revised = try Plan.build(source: good, root: root, file: URL(fileURLWithPath: "Examples/adjust.json"))
        var expected = good
        expected.name = "冬日散步 · 第二版"
        expected.pages[0].cells[1].grade.highlights = -33
        expected.pages[0].cells[1].placement.zoom = 1.08
        expected.pages[0].caption.y = 30
        expected.pages[1].cells[0].grade =
            Analysis.read(try Engine.decode(book.assets[1].url(in: root), edge: 480)).auto
        expected.pages[1].cells[0].grade.vibrance = 8
        try check(
            revised == expected && good.pages[0].cells[1].placement.zoom == 1, "exact edits and automatic grade")
        for (i, json) in [
            #"{"edits":[{"page":1,"slots":[{"slot":1},{"slot":1}]}]}"#,
            #"{"edits":[{"page":1},{"page":1}]}"#,
            #"{"edits":[{"page":1,"slots":[{"slot":0}]}]}"#,
            #"{"edits":[{"page":1,"slots":[{"slot":4}]}]}"#,
            #"{"edits":[{"page":1}],"pages":[{"page":2}]}"#,
            #"{"edits":[{"page":1,"slots":[{"slot":1,"grade":{"brighter":1}}]}]}"#,
            #"{"edits":[{"page":1,"cells":[{"asset":2}]}]}"#,
            #"{"edits":[{"page":1,"slots":[{"slot":2,"placement":{"zoom":20}}]}]}"#,
        ].enumerated() {
            try Data(json.utf8).write(to: bad)
            try check(
                (try? Plan.build(source: good, root: root, file: bad)) == nil, "invalid edit rejected #\(i+1)")
        }
        var invalid = book
        invalid.assets.remove(at: 1)
        let before = try Disk.fm.contentsOfDirectory(atPath: qa.path).sorted()
        let attempt = try? Disk.export(
            Array(pages.prefix(2)), book: invalid, root: root, options: ExportOptions(edge: 420), to: qa,
            token: StopToken()
        ) { _, _ in }
        let end = try Disk.fm.contentsOfDirectory(atPath: qa.path).sorted()
        try check(attempt == nil && before == end, "atomic rollback after a later file fails")
    }
}
