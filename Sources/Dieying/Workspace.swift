import SwiftUI
import UniformTypeIdentifiers

struct Workspace: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(spacing: 0) {
            top
            ThinLine()
            HStack(spacing: 0) {
                if !s.focus {
                    Pages().frame(width: 176)
                    ThinLine(vertical: true)
                }
                VStack(spacing: 0) {
                    Stage()
                    if !s.focus {
                        ThinLine()
                        Assets().frame(height: 126)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if !s.focus {
                    ThinLine(vertical: true)
                    Inspector().frame(width: 292)
                }
            }
        }.background(Color.panel)
    }
    var top: some View {
        HStack(spacing: 9) {
            IconButton("chevron.backward", "返回项目库") { s.home() }
            TextField(
                "项目名称",
                text: Binding(
                    get: { s.book.name }, set: { v in s.mutate("name") { $0.name = String(v.prefix(60)) } })
            )
            .font(.system(size: 15, weight: .semibold)).textFieldStyle(.plain).frame(
                minWidth: 100, idealWidth: 200, maxWidth: 260
            ).help("点击修改项目名称")
            Image(systemName: s.dirty ? "clock" : "checkmark.circle").foregroundStyle(Color.faint).help(
                s.dirty ? "正在保存" : "已保存到本机")
            IconButton("square.and.arrow.down", "备份项目包  ⇧⌘S") { s.backup() }
            Spacer()
            IconButton("arrow.uturn.backward", "撤销  ⌘Z") { s.undo() }.disabled(s.history.isEmpty)
            IconButton("arrow.uturn.forward", "重做  ⇧⌘Z") { s.redo() }.disabled(s.future.isEmpty)
            ThinLine(vertical: true).frame(height: 18)
            IconButton("rectangle.split.2x1", "滑动对比  ⇧⌘B", on: s.splitCompare && s.compare) {
                s.switchCompare(split: true)
            }.disabled(s.book.page == nil)
            Button {
                s.switchCompare()
            } label: {
                GlyphText(symbol: "rectangle.lefthalf.inset.filled", title: s.compare ? "看效果" : "看原图")
            }
            .buttonStyle(Flat(on: s.compare, small: true, blank: true)).disabled(s.book.page == nil).help(
                "保留裁切，隐藏调色和文字  ⌘B")
            IconButton(
                s.focus ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", "专注预览  ⇧⌘F",
                on: s.focus
            ) { s.focus.toggle() }
            Spacer()
            Button {
                s.sheet = .guide
            } label: {
                Image(systemName: "questionmark.circle").font(.system(size: 15))
            }.buttonStyle(.plain).foregroundStyle(Color.faint).help("操作指南")
            Button {
                s.showSmart()
            } label: {
                GlyphText(symbol: "sparkles", title: "智能整理")
            }.buttonStyle(Flat(on: true)).disabled(s.book.assets.count < 2)
                .help("相似筛选、统一色调与拼图推荐  ⇧⌘A")
            Menu {
                Button("从文件或文件夹导入…") { s.openFiles() }
                Button("从照片图库选择…") { s.picker = true }
                Divider()
                Toggle("导入后创建单张作品", isOn: $s.makePages)
            } label: {
                GlyphText(symbol: "plus", title: "添加照片").padding(.horizontal, 12).frame(height: 32).background(
                    Color.raised, in: RoundedRectangle(cornerRadius: 7))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Button {
                s.showExport()
            } label: {
                GlyphText(symbol: "square.and.arrow.up", title: "导出").frame(minWidth: 58)
            }.buttonStyle(Flat(key: true)).disabled(s.book.pages.isEmpty)
        }.padding(.horizontal, 15).frame(height: 55)
    }
}
private struct Pages: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Subhead("作品", "\(s.book.pages.count)")
                Menu {
                    Button("全部勾选") { s.mutate { b in for i in b.pages.indices { b.pages[i].selected = true } } }
                    Button("全部取消") { s.mutate { b in for i in b.pages.indices { b.pages[i].selected = false } } }
                    Divider()
                    Button("统一为竖版 3:4") {
                        s.mutate { b in
                            for i in b.pages.indices where b.pages[i].selected { b.pages[i].ratio = .red }
                        }
                    }
                    Button("勾选单张恢复原比例") {
                        s.mutate { b in
                            for i in b.pages.indices where b.pages[i].selected && b.pages[i].layout == .single {
                                b.pages[i].ratio = .original
                            }
                        }
                    }
                } label: {
                    Image(systemName: "checklist").frame(width: 21, height: 20)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("批量选择与比例")
            }.padding(.horizontal, 15).frame(height: 46)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 5) {
                        if let root = s.root {
                            ForEach(Array(s.book.pages.enumerated()), id: \.element.id) { i, p in
                                PageRow(index: i, p: p, root: root).id(p.id)
                            }
                        }
                    }.padding(.horizontal, 8).padding(.bottom, 8)
                }.onChange(of: s.book.current, initial: true) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
            }
            ThinLine()
            HStack(spacing: 5) {
                IconButton("arrow.up", "前移") { s.move(-1) }.disabled(s.book.index == 0)
                IconButton("arrow.down", "后移") { s.move(1) }.disabled(s.book.index >= s.book.pages.count - 1)
                IconButton("plus.square.on.square", "复制作品  ⌘D") { s.clonePage() }
                IconButton("trash", "移除作品，保留素材") { s.removePage() }
            }.disabled(s.book.pages.isEmpty).frame(height: 42)
        }
    }
}
private struct PageRow: View {
    @EnvironmentObject var s: Studio
    let index: Int
    let p: Page
    let root: URL
    var active: Bool { s.book.current == p.id }
    var body: some View {
        HStack(spacing: 9) {
            Mini(root: root, assets: s.book.assets, page: p, wait: active).frame(width: 55, height: 68).clipShape(
                RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 8) {
                Text(String(format: "%02d", index + 1)).font(
                    .system(size: 14, weight: .semibold, design: .monospaced)
                ).foregroundStyle(active ? Color.orangeKey : Color.pale)
                Text(p.layout == .single ? "单张" : "\(p.cells.count) 拼").font(.system(size: 11)).foregroundStyle(
                    Color.faint)
            }
            Spacer(minLength: 1)
            Button {
                s.mutate { b in
                    if let i = b.pages.firstIndex(where: { $0.id == p.id }) { b.pages[i].selected.toggle() }
                }
            } label: {
                Image(systemName: p.selected ? "checkmark.circle.fill" : "circle").foregroundStyle(
                    p.selected ? Color.orangeKey : Color.faint
                ).frame(width: 22, height: 27).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("勾选后可批量导出和同步调色")
        }.padding(8).background(
            active ? Color.orangeKey.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Color.orangeKey.opacity(0.7) : Color.clear)
        )
        .contentShape(Rectangle()).onTapGesture { s.select(p.id) }
        .contextMenu {
            Button("复制作品") {
                s.select(p.id)
                s.clonePage()
            }
            Button("移到最前") {
                s.select(p.id)
                s.mutate { b in
                    let x = b.pages.remove(at: b.index)
                    b.pages.insert(x, at: 0)
                }
            }
            Button("移到最后") {
                s.select(p.id)
                s.mutate { b in
                    let x = b.pages.remove(at: b.index)
                    b.pages.append(x)
                }
            }
            Divider()
            Button("移除作品") {
                s.select(p.id)
                s.removePage()
            }
        }
    }
}
private struct Assets: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Text("素材").font(.system(size: 12, weight: .semibold))
                Text("\(s.book.assets.count)").font(.system(size: 11)).foregroundStyle(Color.faint)
                IconButton(s.onlyStars ? "star.fill" : "star", "只看星标", on: s.onlyStars) { s.onlyStars.toggle() }
                Spacer()
                Text(s.book.page == nil ? "点击素材创建作品" : "点击换图 · 右键新建单张").font(.system(size: 11)).foregroundStyle(
                    Color.faint
                ).lineLimit(1)
                Menu {
                    Button("以当前图新建拼图") { s.layout(.hero, new: true) }.disabled(s.book.page == nil)
                    Button("星标素材各建一张作品") {
                        s.mutate { b in
                            let pages = b.assets.filter(\.favorite).map {
                                Page(cells: [Cell(asset: $0.id)], ratio: .red)
                            }
                            b.pages += pages
                            if let p = pages.first { b.choose(p.id) }
                        }
                    }.disabled(!s.book.assets.contains(where: \.favorite))
                } label: {
                    Image(systemName: "plus.square").frame(width: 18)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.frame(height: 22)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        if let root = s.root {
                            ForEach(s.book.assets.filter { !s.onlyStars || $0.favorite }) { a in
                                AssetTile(a: a, root: root).id(a.id)
                            }
                        }
                        if s.onlyStars && !s.book.assets.contains(where: \.favorite) { Note("右键素材可加星标") }
                    }
                }.onChange(of: s.book.active?.id, initial: true) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
            }.frame(height: 74)
        }.padding(.horizontal, 16).frame(maxWidth: .infinity)
    }
}
private struct AssetTile: View {
    @EnvironmentObject var s: Studio
    let a: Asset
    let root: URL
    @State var hover = false
    var body: some View {
        Still(url: a.url(in: root)).frame(width: 70, height: 72).outline(s.book.active?.id == a.id, 5)
            .overlay(alignment: .topTrailing) {
                if a.favorite || hover {
                    Button {
                        s.favorite(a)
                    } label: {
                        Image(systemName: a.favorite ? "star.fill" : "star").font(.system(size: 10))
                            .foregroundStyle(a.favorite ? Color.orangeKey : Color.white).padding(5).background(
                                .black.opacity(0.5), in: Circle())
                    }.buttonStyle(.plain).padding(3)
                }
            }.contentShape(Rectangle()).onHover { hover = $0 }.onTapGesture { s.replace(a) }
            .draggable(a.id.uuidString)
            .help("\(a.name)  ·  \(a.width) × \(a.height)\n点击或拖到画面换图")
            .contextMenu {
                Button("新建单张作品") { s.addPage(a) }
                Button("替换选中格") { s.replace(a) }
                Button(a.favorite ? "取消星标" : "加星标") { s.favorite(a) }
            }
    }
}
