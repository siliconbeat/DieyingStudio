import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum Tool: String, CaseIterable, Identifiable {
    case grade = "调色"
    case crop = "构图"
    case layout = "拼图"
    case type = "文字"
    var id: Self { self }
    var icon: String {
        switch self {
        case .grade: return "slider.horizontal.3"
        case .crop: return "crop"
        case .layout: return "square.grid.2x2"
        case .type: return "textformat"
        }
    }
}
enum Sheet: Identifiable {
    case export, look, guide, smart
    var id: Self { self }
}
enum Scope: String, CaseIterable, Identifiable {
    case selected = "已勾选"
    case current = "当前作品"
    case all = "全部作品"
    var id: Self { self }
}
struct WorkState {
    var title: String
    var current: Int = 0
    var total: Int = 0
    var cancellable = true
}
struct Dialog: Identifiable {
    let id = UUID()
    var message: String
    var action: String?
    var run: (() -> Void)?
}
@MainActor final class Studio: ObservableObject {
    @Published var book = Book(name: "")
    @Published var root: URL?
    @Published var library: [Summary] = []
    @Published var tool = Tool.grade
    @Published var busy: WorkState?
    @Published var dialog: Dialog?
    @Published var toast: String?
    @Published var toastURL: URL?
    @Published var sheet: Sheet?
    var smartStart = SmartTab.cull
    @Published var picker = false
    @Published var items: [PhotosPickerItem] = []
    @Published var makePages = true
    @Published var compare = false
    @Published var splitCompare = false
    @Published var grid = false
    @Published var focus = false
    @Published var magnification = 1.0
    @Published var copied: Grade?
    @Published var onlyStars = false
    @Published var dirty = false
    @Published var savedLooks: [Look] = []
    @Published var scope: Scope = .selected
    @Published var export = ExportOptions()
    @Published var preview: Render?
    @Published var previewID: UUID?
    @Published var renderError: String?
    @Published var stats: [Double] = []
    @Published var rendering = false
    @Published var history: [Book] = []
    @Published var future: [Book] = []
    var allLooks: [Look] { Look.builtins + savedLooks }
    var exportPages: [Page] {
        switch scope {
        case .current: return book.page.map { [$0] } ?? []
        case .selected: return book.pages.filter(\.selected)
        case .all: return book.pages
        }
    }
    var token = StopToken()
    private var saveTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var previousKey: String?
    private var previousTime = Date.distantPast
    private var renderingToken = StopToken()
    private var renderGeneration = 0
    private let renderQueue = DispatchQueue(label: "studio.render", qos: .userInitiated)
    init(loadLibrary: Bool = true) {
        guard loadLibrary else { return }
        if let data = try? Data(contentsOf: Disk.looks),
            let list = try? JSONDecoder().decode([Look].self, from: data)
        {
            savedLooks = list.filter { $0.grade.isValid }
        }
        if let data = UserDefaults.standard.data(forKey: "Export"),
            let value = try? JSONDecoder().decode(ExportOptions.self, from: data), (0...8192).contains(value.edge)
        {
            export = value
        }
        reload()
    }
    func reload() { do { library = try Disk.list() } catch { fail(error) } }
    func fail(_ error: Error) { alert(error.localizedDescription) }
    func alert(_ message: String) { dialog = Dialog(message: message) }
    func confirm(_ message: String, _ action: String, _ run: @escaping () -> Void) {
        dialog = Dialog(message: message, action: action, run: run)
    }
    func tell(_ text: String, url: URL? = nil) {
        toastTask?.cancel()
        toastURL = url
        toast = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(url == nil ? 2.3 : 8))
            if !Task.isCancelled {
                self.toast = nil
                self.toastURL = nil
            }
        }
    }
    func queueSave() {
        dirty = true
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(480))
            if !Task.isCancelled { self.flush() }
        }
    }
    @discardableResult func flush() -> Bool {
        saveTask?.cancel()
        guard dirty, let root else { return true }
        do {
            try Disk.save(book, root)
            dirty = false
            return true
        } catch {
            alert("保存失败，请检查磁盘空间。\n" + error.localizedDescription)
            return false
        }
    }
    func home() {
        guard busy == nil, flush() else { return }
        reset()
        root = nil
        book = Book(name: "")
        reload()
    }
    func reset() {
        saveTask?.cancel()
        renderTask?.cancel()
        renderingToken.cancel()
        renderGeneration += 1
        previousKey = nil
        history.removeAll()
        future.removeAll()
        stats = []
        preview = nil
        previewID = nil
        renderError = nil
        rendering = false
        focus = false
        compare = false
        splitCompare = false
        grid = false
        tool = .grade
        onlyStars = false
        makePages = true
        magnification = 1
        dirty = false
    }
    func enter(_ b: Book, _ url: URL) {
        reset()
        root = url
        book = b
        refresh()
    }
    func open(_ s: Summary) {
        guard busy == nil, flush() else { return }
        do { enter(try Disk.read(s.id), s.id) } catch {
            if let b = try? Disk.read(s.id, previous: true) {
                confirm("当前存档无法读取，可从上一版建立副本。原项目会保留。", "恢复到副本") { self.duplicate(b, s.id) }
            } else {
                fail(error)
            }
        }
    }
    func duplicate(_ b: Book, _ src: URL) {
        var copy = b
        copy.name += " 副本"
        let dest = Disk.library.appendingPathComponent(UUID().uuidString)
        copyPackage(copy, src, dest, open: true)
    }
    func trash(_ s: Summary) {
        confirm("将「\(s.name)」及项目内的素材副本移到废纸篓？照片图库和导入前的文件会保留。", "移到废纸篓") {
            do {
                try Disk.fm.trashItem(at: s.id, resultingItemURL: nil)
                self.reload()
            } catch { self.fail(error) }
        }
    }
    func mutate(_ key: String? = nil, _ change: (inout Book) -> Void) {
        guard root != nil, busy == nil else { return }
        let before = book
        var after = before
        change(&after)
        guard before != after else { return }
        if key == nil || previousKey != key || Date().timeIntervalSince(previousTime) > 0.65 {
            history.append(before)
            if history.count > 90 { history.removeFirst() }
        }
        previousKey = key
        previousTime = Date()
        future.removeAll()
        book = after
        if before.current != after.current {
            compare = false
            splitCompare = false
            magnification = 1
        }
        if after.page != before.page || after.current != before.current { refresh(interactive: key != nil) }
        queueSave()
    }
    func modify(_ key: String? = nil, _ body: (inout Page) -> Void) {
        mutate(key) { b in
            guard !b.pages.isEmpty else { return }
            let j = b.index
            body(&b.pages[j])
        }
    }
    func edit(_ key: String? = nil, _ body: (inout Cell) -> Void) {
        let i = book.slot
        modify(key) { p in if p.cells.indices.contains(i) { body(&p.cells[i]) } }
    }
    func undo() {
        guard busy == nil, let old = history.popLast() else { return }
        previousKey = nil
        future.append(book)
        book = old
        compare = false
        refresh()
        queueSave()
    }
    func redo() {
        guard busy == nil, let next = future.popLast() else { return }
        previousKey = nil
        history.append(book)
        book = next
        compare = false
        refresh()
        queueSave()
    }
    func select(_ id: UUID) {
        guard busy == nil, id != book.current, book.pages.contains(where: { $0.id == id }) else { return }
        previousKey = nil
        book.choose(id)
        compare = false
        splitCompare = false
        magnification = 1
        refresh()
        queueSave()
    }
    func step(_ offset: Int) {
        let to = book.index + offset
        if book.pages.indices.contains(to) { select(book.pages[to].id) }
    }
    func chooseSlot(_ i: Int) {
        guard book.page?.cells.indices.contains(i) == true, i != book.slot else { return }
        previousKey = nil
        book.slot = i
        queueSave()
    }
    func move(_ offset: Int) {
        let to = book.index + offset
        guard book.pages.indices.contains(to) else { return }
        mutate { b in b.pages.swapAt(b.index, to) }
    }
    func removePage() {
        guard let p = book.page else { return }
        mutate { b in
            let k = b.index
            b.pages.removeAll { $0.id == p.id }
            if !b.pages.isEmpty {
                b.choose(b.pages[min(k, b.pages.count - 1)].id)
            } else {
                b.current = nil
                b.slot = 0
            }
        }
        tell("已移除作品，⌘Z 可撤销")
    }
    func clonePage() {
        guard var p = book.page else { return }
        p.id = UUID()
        mutate { b in
            b.pages.insert(p, at: b.index + 1)
            b.choose(p.id)
        }
    }
    func layout(_ l: Layout, new: Bool) {
        mutate { $0.arrange(l, asNew: new) }
        tool = .layout
        if l.count > book.assets.count { tell("素材不足，已重复填充。点选格子即可换图。") }
    }
    func addPage(_ a: Asset) {
        let p = Page(cells: [Cell(asset: a.id)])
        mutate { b in
            b.pages.append(p)
            b.choose(p.id)
        }
    }
    func replace(_ a: Asset, slot: Int? = nil) {
        guard book.page != nil else {
            addPage(a)
            return
        }
        if let i = slot { chooseSlot(i) }
        if book.active?.id == a.id { return }
        let grade =
            book.pages.first(where: { $0.layout == .single && $0.cells.first?.asset == a.id })?.cells.first?.grade
            ?? Grade()
        edit { $0 = Cell(asset: a.id, grade: grade) }
    }
    func favorite(_ a: Asset) {
        mutate { b in if let i = b.assets.firstIndex(where: { $0.id == a.id }) { b.assets[i].favorite.toggle() } }
    }
    func apply(_ grade: Grade, toAll: Bool) {
        mutate { b in
            let current = b.index
            for i in b.pages.indices where (toAll ? b.pages[i].selected : i == current) {
                for j in b.pages[i].cells.indices { b.pages[i].cells[j].grade = grade }
            }
        }
        tell(toAll ? "已同步至勾选的作品" : "已同步至当前拼图")
    }
    func auto() {
        guard let a = book.active, let root else { return }
        do {
            let image = try Engine.decode(a.url(in: root), edge: 480, cache: true)
            let g = Analysis.read(image).auto
            edit { $0.grade = g }
            tell("已按原片亮度调整，可继续微调")
        } catch { fail(error) }
    }
    func saveLook(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let g = book.cell?.grade else { return }
        guard !allLooks.contains(where: { $0.name == n }) else {
            alert("这个预设名称已存在。")
            return
        }
        updateLooks(savedLooks + [Look(name: n, grade: g)])
    }
    func updateLooks(_ values: [Look]) {
        do {
            try JSONEncoder().encode(values).write(to: Disk.looks, options: .atomic)
            savedLooks = values
        } catch { fail(error) }
    }
    func switchCompare(split: Bool = false) {
        if split {
            splitCompare.toggle()
            compare = splitCompare
            magnification = 1
        } else {
            compare.toggle()
            splitCompare = false
        }
        refresh()
    }
    func refresh(interactive: Bool = false) {
        renderTask?.cancel()
        renderingToken.cancel()
        renderGeneration += 1
        let generation = renderGeneration
        renderError = nil
        guard let page = book.page, let root else {
            preview = nil
            stats = []
            rendering = false
            return
        }
        if previewID != page.id {
            preview = nil
            stats = []
        }
        let assets = book.assets
        let original = compare && !splitCompare
        let edge = magnification > 1 ? 3000 : 1664
        let t = StopToken()
        renderingToken = t
        rendering = true
        renderTask = Task {
            if interactive {
                self.submit(page, assets, root, 840, original, t, generation, false)
                try? await Task.sleep(for: .milliseconds(185))
            }
            if !Task.isCancelled { self.submit(page, assets, root, edge, original, t, generation, true) }
        }
    }
    private func submit(
        _ p: Page, _ assets: [Asset], _ root: URL, _ edge: Int, _ original: Bool, _ t: StopToken, _ generation: Int,
        _ final: Bool
    ) {
        renderQueue.async {
            guard !t.stopped else { return }
            do {
                let size = Engine.size(aspect: p.aspect(assets), edge: edge)
                let result = try Engine.render(
                    p, assets: assets, root: root, size: size, space: Engine.p3, original: original,
                    stop: { t.stopped })
                let values = Analysis.read(result.image).values
                DispatchQueue.main.async {
                    guard self.renderGeneration == generation, !t.stopped else { return }
                    self.preview = result
                    self.previewID = p.id
                    self.stats = values
                    self.rendering = !final
                }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    guard self.renderGeneration == generation, !t.stopped else { return }
                    self.renderError = message
                    self.rendering = false
                }
            }
        }
    }
}
