import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension Studio {
    func openFiles() {
        guard busy == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "添加照片或文件夹"
        panel.prompt = "导入"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK { importURLs(panel.urls) }
    }
    func importURLs(_ urls: [URL], demo: Bool = false) {
        guard busy == nil, !urls.isEmpty else { return }
        if urls.count == 1, let u = urls.first, u.pathExtension.lowercased() == "dieying" {
            openBackup(u)
            return
        }
        begin("读取照片")
        Task {
            let files = await Task.detached(priority: .userInitiated) { Disk.expand(urls) }.value
            await ingest(files, demo: demo)
        }
    }
    func sample() {
        let path = URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails")
        let names = [
            "Catalina Evening", "Big Sur Coastline", "Catalina Silhouette", "Big Sur Road", "Catalina Clouds",
            "The Lake Light", "Big Sur Aerial", "Big Sur Night Grasses", "Catalina Sunset",
        ]
        let urls = names.map { path.appendingPathComponent($0 + ".heic") }.filter {
            Disk.fm.fileExists(atPath: $0.path)
        }
        if urls.count == names.count {
            importURLs(urls, demo: true)
            return
        }
        begin("准备示例项目")
        Task {
            let temp = Disk.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? Disk.fm.removeItem(at: temp) }
            do {
                let files = try await Task.detached { try SampleArt.files(in: temp) }.value
                await ingest(files, demo: true)
            } catch {
                busy = nil
                fail(error)
            }
        }
    }
    func begin(_ title: String, cancel: Bool = true) {
        token = StopToken()
        busy = WorkState(title: title, cancellable: cancel)
    }
    func photos(_ chosen: [PhotosPickerItem]) {
        guard busy == nil, !chosen.isEmpty else { return }
        items = []
        begin("从照片图库读取")
        Task {
            let stage = Disk.fm.temporaryDirectory.appendingPathComponent("Dieying-" + UUID().uuidString)
            defer { try? Disk.fm.removeItem(at: stage) }
            do {
                try Disk.folder(stage)
                var files: [Input] = []
                var errors: [String] = []
                for (n, item) in chosen.enumerated() {
                    if token.stopped { break }
                    busy = .init(title: "从照片图库读取", current: n, total: chosen.count)
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw StudioError("未能读取静态图片，请确认原片已下载。")
                        }
                        let f = stage.appendingPathComponent(UUID().uuidString)
                        try await Task.detached { try data.write(to: f, options: .atomic) }.value
                        files.append(Input(url: f, name: String(format: "图库照片 %03d", book.assets.count + n + 1)))
                    } catch { errors.append("第 \(n+1) 张 · " + error.localizedDescription) }
                }
                await ingest(files, issues: errors)
            } catch {
                busy = nil
                fail(error)
            }
        }
    }
    func ingest(_ files: [Input], demo: Bool = false, issues: [String] = []) async {
        let new = root == nil
        let target: URL
        do { target = try root ?? Disk.fresh() } catch {
            busy = nil
            fail(error)
            return
        }
        let token = token
        let result = await Task.detached(priority: .userInitiated) { [self] in
            Disk.ingest(files, at: target, token: token) { i, n in
                DispatchQueue.main.async {
                    if self.token === token, self.busy != nil {
                        self.busy = .init(title: "添加到项目", current: i, total: n)
                    }
                }
            }
        }.value
        busy = nil
        let failures = issues + result.failures
        if result.incoming.isEmpty {
            if new { try? Disk.fm.removeItem(at: target) }
            if !token.stopped {
                alert(failures.isEmpty ? "没有找到可导入的照片。文件夹仅扫描第一层。" : failures.prefix(4).joined(separator: "\n"))
            }
            return
        }
        if new {
            let date = DateFormatter()
            date.dateFormat = "M 月 d 日"
            var b = Book(name: demo ? "海岸漫游 · 示例" : date.string(from: Date()) + " · 新相册")
            b.add(result.incoming, makePages: true)
            if demo {
                for i in b.pages.indices { b.pages[i].ratio = .red }
                b.arrange(.hero, asNew: true)
                let index = b.index
                var p = b.pages.remove(at: index)
                p.caption = Caption(title: "海岸漫游", subtitle: "PACIFIC   /   A COASTAL JOURNAL", y: 42)
                p.cells[0].grade = Look.builtins[1].grade
                p.cells[1].grade = Look.builtins[6].grade
                p.cells[2].grade = Look.builtins[2].grade
                p.corner = 0.35
                b.pages.insert(p, at: 0)
                b.pages.removeLast()
            }
            enter(b, target)
            dirty = true
            flush()
            if demo { tool = .layout }
        } else {
            let create = makePages
            mutate { $0.add(result.incoming, makePages: create) }
            onlyStars = false
            flush()
        }
        tell(demo ? "示例素材仅供练习" : "已导入 \(result.incoming.count) 张照片")
        if !failures.isEmpty { alert("有 \(failures.count) 张未导入。\n" + failures.prefix(5).joined(separator: "\n")) }
    }
    func openBackup(_ url: URL? = nil) {
        guard busy == nil, flush() else { return }
        var src = url
        if src == nil {
            let panel = NSOpenPanel()
            panel.title = "打开叠映项目副本"
            panel.allowedContentTypes = [UTType(filenameExtension: "dieying") ?? .package]
            panel.treatsFilePackagesAsDirectories = false
            guard panel.runModal() == .OK else { return }
            src = panel.url
        }
        guard let src else { return }
        do {
            let b = try Disk.read(src)
            let dest = Disk.library.appendingPathComponent(UUID().uuidString)
            copyPackage(b, src, dest, open: true)
        } catch { fail(error) }
    }
    func backup() {
        guard let root, busy == nil, flush() else { return }
        let panel = NSSavePanel()
        panel.title = "备份项目和原片"
        panel.nameFieldStringValue = Disk.safeName(book.name) + ".dieying"
        panel.allowedContentTypes = [UTType(filenameExtension: "dieying") ?? .package]
        if panel.runModal() == .OK, let dest = panel.url { copyPackage(book, root, dest, open: false) }
    }
    func copyPackage(_ b: Book, _ src: URL, _ dest: URL, open: Bool) {
        begin(open ? "载入项目副本" : "备份项目和原片", cancel: false)
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try Disk.copy(b, from: src, to: dest) }.value
                busy = nil
                if open { enter(b, dest) } else { tell("项目已备份", url: dest) }
            } catch {
                busy = nil
                fail(error)
            }
        }
    }
    func makeProof(_ source: Proof.Source) {
        guard let root, busy == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.title = source == .pages ? "导出全部作品总览" : "导出全部素材总览"
        panel.prompt = "导出总览"
        panel.message = "包含全部缩略图，每页最多 12 张。标注编号，不带拍摄信息。"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        let b = book
        begin("生成总览")
        let token = token
        Task {
            do {
                let dest = try await Task.detached(priority: .userInitiated) { [self] in
                    try Proof.generate(b, root: root, to: target, source: source, token: token) { i, n in
                        DispatchQueue.main.async {
                            if self.token === token, self.busy != nil {
                                self.busy = .init(title: "生成总览", current: i, total: n)
                            }
                        }
                    }
                }.value
                busy = nil
                tell("已导出总览", url: dest)
                NSWorkspace.shared.open(dest)
            } catch is CancellationError {
                busy = nil
                tell("已取消")
            } catch {
                busy = nil
                fail(error)
            }
        }
    }
    func showExport() {
        guard book.page != nil, busy == nil else { return }
        scope = book.pages.contains(where: { $0.selected }) ? .selected : .current
        export.mode = .social
        sheet = .export
    }
    private func optionsMessage() -> String {
        let mode = export.mode
        return mode.title + " · " + mode.hint + "\n按顺序编号并新建文件夹，已有文件不会被覆盖。"
    }
    func chooseDestination() {
        guard let root, !exportPages.isEmpty, busy == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "选择导出位置"
        panel.prompt = "导出到这里"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = optionsMessage()
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        let b = book
        let pages = exportPages
        let options = export
        UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: "Export")
        sheet = nil
        begin("导出作品")
        let token = token
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) { [self] in
                    try Disk.export(pages, book: b, root: root, options: options, to: dest, token: token) { i, n in
                        DispatchQueue.main.async {
                            if self.token === token, self.busy != nil {
                                self.busy = .init(title: "导出作品", current: i, total: n)
                            }
                        }
                    }
                }.value
                busy = nil
                tell("\(options.mode.title) · 已验证并导出 \(pages.count) 张", url: url)
                NSWorkspace.shared.open(url)
            } catch is CancellationError {
                busy = nil
                tell("已取消导出")
            } catch {
                busy = nil
                fail(error)
            }
        }
    }
}
