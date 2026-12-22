import SwiftUI

struct Library: View {
    @EnvironmentObject var s: Studio
    @State private var query = ""
    var matching: [Summary] {
        s.library.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 15) {
                Brand()
                Spacer()
                Button {
                    s.sheet = .guide
                } label: {
                    GlyphText(symbol: "questionmark.circle", title: "使用指南")
                }.buttonStyle(Flat(blank: true))
                Button {
                    s.openBackup()
                } label: {
                    GlyphText(symbol: "folder", title: "打开项目包")
                }.buttonStyle(Flat())
            }.padding(.horizontal, 32).frame(height: 62)
            ThinLine()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    hero
                    HStack(alignment: .center, spacing: 10) {
                        Text("本机项目").font(.system(size: 19, weight: .semibold))
                        Text("\(s.library.count)").font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.faint)
                        Spacer()
                        if !s.library.isEmpty {
                            HStack {
                                Image(systemName: "magnifyingglass")
                                TextField("搜索项目", text: $query).textFieldStyle(.plain)
                                if !query.isEmpty {
                                    Button {
                                        query = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                    }.buttonStyle(.plain)
                                }
                            }
                            .foregroundStyle(Color.faint).padding(.horizontal, 10).frame(width: 194, height: 30)
                            .background(Color.panel, in: RoundedRectangle(cornerRadius: 7))
                        }
                        IconButton("arrow.clockwise", "刷新项目") { s.reload() }
                    }
                    if s.library.isEmpty {
                        intro
                    } else if matching.isEmpty {
                        Text("没有匹配的项目").foregroundStyle(Color.faint)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 226), spacing: 20)], spacing: 22) {
                            ForEach(matching) { item in ProjectCard(item: item) }
                        }
                    }
                }.padding(.vertical, 32).frame(maxWidth: 1240).padding(.horizontal, 46).frame(maxWidth: .infinity)
            }
        }.background(Color.ink)
    }
    var hero: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    Color.orangeKey.frame(width: 20, height: 1)
                    Text("PHOTO STUDIO").font(.system(size: 11, weight: .semibold, design: .monospaced)).tracking(
                        2.4
                    ).foregroundStyle(Color.orangeKey)
                }.padding(.bottom, 19)
                Text("从一组照片开始").font(.system(size: 32, weight: .semibold))
                Text("拖入照片或文件夹，开始调色、拼图和排版。").foregroundStyle(Color.faint).font(.system(size: 14)).padding(.top, 10)
                HStack(spacing: 12) {
                    Button {
                        s.openFiles()
                    } label: {
                        GlyphText(symbol: "plus", title: "导入照片").frame(width: 105, height: 35)
                    }.buttonStyle(Flat(key: true))
                    Button {
                        s.picker = true
                    } label: {
                        GlyphText(symbol: "photo.on.rectangle", title: "从照片图库选择").frame(height: 35)
                    }.buttonStyle(Flat())
                }.padding(.top, 28)
                Button {
                    s.sample()
                } label: {
                    HStack(spacing: 6) {
                        Text("用示例项目试一试")
                        Image(systemName: "arrow.up.right").font(.system(size: 10))
                    }
                    .foregroundStyle(Color.orangeKey).font(.system(size: 12.5))
                }.buttonStyle(.plain).padding(.top, 21)
            }.padding(.leading, 42).frame(minWidth: 386, alignment: .leading)
            Spacer(minLength: 0)
            ContactSheet().frame(maxWidth: 590)
        }.frame(height: s.library.isEmpty ? 340 : 292)
            .background(
                LinearGradient(
                    colors: [Color("27272A"), Color("222326"), Color("34302E")], startPoint: .topLeading,
                    endPoint: .bottomTrailing)
            )
            .outline(false, 17)
    }
    var intro: some View {
        HStack(spacing: 0) {
            hint("square.stack.3d.up", "原片独立保存", "自动保存调色与构图，随时可重改。")
            ThinLine(vertical: true).frame(height: 38)
            hint("rectangle.3.group", "多图成组", "单张和拼图放在同一项目，按顺序导出。")
            ThinLine(vertical: true).frame(height: 38)
            hint("externaldrive", "本地工作室", "可将素材和参数备份到一个项目包。")
        }.padding(.vertical, 20).background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
    }
    func hint(_ icon: String, _ label: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 21, weight: .light)).foregroundStyle(Color.orangeKey)
            VStack(alignment: .leading, spacing: 5) {
                Text(label).font(.system(size: 13, weight: .semibold))
                Note(text)
            }
        }.padding(.horizontal, 21).frame(maxWidth: .infinity, alignment: .leading)
    }
}
private struct ContactSheet: View {
    let path = URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails")
    func printCard(_ name: String, _ index: String, _ type: String, _ w: Double) -> some View {
        VStack(spacing: 0) {
            let url = path.appendingPathComponent(name + ".heic")
            Group {
                if Disk.fm.fileExists(atPath: url.path) {
                    Still(url: url, edge: 600)
                } else if let image = try? SampleArt.image(Int(index) ?? 1) {
                    PhotoView(cg: image)
                }
            }.frame(width: w, height: w * 1.17)
            HStack {
                Text(type).tracking(1.3)
                Spacer()
                Text(index)
            }.font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(Color("463F38")).frame(
                height: w * 0.155)
        }.frame(width: w).padding([.top, .horizontal], w * 0.045).background(Color("EEEAE1")).clipShape(
            RoundedRectangle(cornerRadius: 3)
        )
        .shadow(color: .black.opacity(0.4), radius: 11, x: 1, y: 8)
    }
    var body: some View {
        GeometryReader { g in
            let x = min(g.size.width / 2.65, g.size.height / 1.88)
            ZStack {
                printCard("Big Sur Coastline", "01", "COAST", x).rotationEffect(.degrees(-13)).offset(
                    x: -x * 0.69, y: x * 0.055)
                printCard("Catalina Silhouette", "03", "DUSK", x).rotationEffect(.degrees(13)).offset(
                    x: x * 0.67, y: -x * 0.02)
                printCard("Catalina Evening", "02", "PACIFIC", x * 1.07).rotationEffect(.degrees(-2)).offset(
                    y: -x * 0.02)
            }.frame(width: g.size.width, height: g.size.height).offset(x: -18)
        }
    }
}
private struct ProjectCard: View {
    @EnvironmentObject var s: Studio
    let item: Summary
    @State var hover = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                s.open(item)
            } label: {
                ZStack {
                    Color.raised
                    if let page = item.cover {
                        Mini(root: item.id, assets: item.assets, page: page, edge: 600, fill: true)
                    } else {
                        Image(systemName: item.broken ? "exclamationmark.triangle" : "photo.stack").font(.title)
                            .foregroundStyle(Color.faint)
                    }
                }.frame(height: 157).contentShape(Rectangle())
            }.buttonStyle(.plain)
            HStack {
                Button {
                    s.open(item)
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(item.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Text("\(item.count) 张作品   ·   \(item.modified.formatted(.relative(presentation:.named)))")
                            .font(.system(size: 11.5)).foregroundStyle(Color.faint)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis").frame(width: 22, height: 22)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.padding(14)
        }.background(Color.panel).outline(hover, 11).onHover { hover = $0 }.contextMenu { actions }
    }
    @ViewBuilder var actions: some View {
        Button("打开") { s.open(item) }
        Button("复制项目") {
            do { s.duplicate(try Disk.read(item.id), item.id) } catch { s.fail(error) }
        }.disabled(item.broken)
        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.id]) }
        Divider()
        Button("移到废纸篓", role: .destructive) { s.trash(item) }
    }
}
