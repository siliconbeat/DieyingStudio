import SwiftUI

struct ExportSheet: View {
    @EnvironmentObject var s: Studio
    @State private var ready = false
    let edges = [1440, 1920, 2560, 2880, 3840, 4096, 6144, 0]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("导出作品").font(.system(size: 21, weight: .semibold))
                Spacer()
                Text("\(s.exportPages.count) 张").foregroundStyle(Color.orangeKey).font(.headline)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    if let root = s.root {
                        ForEach(s.exportPages.prefix(30)) { p in
                            Mini(root: root, assets: s.book.assets, page: p, edge: 210).frame(width: 65, height: 76)
                                .outline(false, 4)
                        }
                    }
                    if s.exportPages.isEmpty { Note("还未勾选作品，请切换导出范围。") }
                }
            }.frame(height: 79)
            Picker("范围", selection: $s.scope) {
                ForEach(Scope.allCases) { x in Text(x.rawValue).tag(x) }
            }.pickerStyle(.segmented)
            ThinLine()
            HStack {
                Button("小红书 · 高清") {
                    s.export = ExportOptions(kind: .jpg, quality: 0.95, edge: 1920, mode: s.export.mode)
                }.buttonStyle(
                    Flat(
                        on: s.export.kind == .jpg && s.export.edge == 1920 && !s.export.p3
                            && abs(s.export.quality - 0.95) < 0.001, small: true))
                Button("高清大图") {
                    s.export = ExportOptions(kind: .jpg, quality: 0.97, edge: 3840, mode: s.export.mode)
                }.buttonStyle(
                    Flat(
                        on: s.export.kind == .jpg && s.export.edge == 3840 && !s.export.p3
                            && abs(s.export.quality - 0.97) < 0.001, small: true))
                Button("无损 PNG") { s.export = ExportOptions(kind: .png, edge: 0, mode: s.export.mode) }.buttonStyle(
                    Flat(on: s.export.kind == .png && s.export.edge == 0 && !s.export.p3, small: true))
            }
            Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 12) {
                GridRow {
                    Text("格式")
                    Picker("", selection: $s.export.kind) {
                        ForEach(ExportOptions.Kind.allCases) { k in Text(k.rawValue).tag(k) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text("长边")
                    Picker("", selection: $s.export.edge) {
                        ForEach(edges, id: \.self) { n in
                            Text(n == 0 ? "原片长边 · 拼图 4096 px" : "\(String(n)) px").tag(n)
                        }
                    }.labelsHidden()
                }
                GridRow {
                    Text("色彩")
                    Picker("", selection: $s.export.p3) {
                        Text("sRGB · 通用").tag(false)
                        Text("Display P3").tag(true)
                    }.labelsHidden().pickerStyle(.segmented)
                }
                if s.export.kind != .png {
                    GridRow {
                        Text("质量")
                        HStack {
                            Slider(value: $s.export.quality, in: 0.55...1, step: 0.01)
                            Text("\(Int((s.export.quality*100).rounded()))%").monospacedDigit().frame(width: 42)
                        }
                    }
                }
            }.font(.system(size: 13))
            ExportReview(ready: $ready)
            if let p = s.exportPages.first {
                let sz = s.export.size(p, s.book.assets)
                Note("首张 \(String(Int(sz.width))) × \(String(Int(sz.height))) px，按画布比例输出。原片长边上限 8192 px。")
            }
            ThinLine()
            HStack {
                Button("取消") { s.sheet = nil }.keyboardShortcut(.cancelAction).buttonStyle(Flat())
                Spacer()
                Button("选择导出位置…") { s.chooseDestination() }.keyboardShortcut(.defaultAction).buttonStyle(
                    Flat(key: true)
                ).disabled(!ready || s.exportPages.isEmpty)
            }
        }.padding(20).frame(width: 500).background(Color.panel)
    }
}
struct LookSheet: View {
    @EnvironmentObject var s: Studio
    @State private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("保存调色预设").font(.title3.bold())
            TextField("例如，晚餐暖光", text: $name).textFieldStyle(.roundedBorder)
            Note("保存当前格子的光线、色彩与细节设置，可用于所有项目。")
            HStack {
                Button("取消") { s.sheet = nil }.keyboardShortcut(.cancelAction).buttonStyle(Flat())
                Spacer()
                Button("保存") {
                    s.sheet = nil
                    s.saveLook(String(name.prefix(16)))
                }.buttonStyle(Flat(key: true)).keyboardShortcut(.defaultAction)
                    .disabled(
                        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 16
                            || s.allLooks.contains(where: {
                                $0.name == name.trimmingCharacters(in: .whitespacesAndNewlines)
                            }))
            }
        }.padding(24).frame(width: 340).background(Color.panel)
    }
}
struct Guide: View {
    @EnvironmentObject var s: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("快速上手").font(.title2.bold())
                Spacer()
                Brand()
            }
            tip("01", "导入照片", "选本机文件、拖入文件夹，或用照片图库选择器。手机原片需已同步到 Mac 的照片图库，也可先隔空投送。应用仅处理静态画面。")
            tip("02", "单张调色", "左侧选择作品，右侧自动调整或套预设，点击滑杆数值可复位。同步菜单可把调色应用到所有已勾选作品。")
            tip("03", "拼图与取景", "点击「拼图 → 新建拼图」保留单张。点格子后点下方素材换图，拖动画面取景，捏合可缩放。底部放大镜只改变查看倍率。")
            tip("04", "文字与成片", "在文字页输入标题并拖动调整高度。左侧上下箭头调整作品顺序，勾选后导出。要批量改 3:4，点作品栏顶部的清单按钮。")
            tip("05", "检查拍摄信息", "点画布上的 ⓘ 查看原片信息。每次导出默认「社交分享」，去除 GPS。「摄影原片」会保留已有定位，「纯净图片」也移除拍摄参数。拼图不带拍摄信息。")
            tip("06", "智能整理与备份", "按 ⇧⌘A 比较相似照片、统一色调或推荐拼图。应用后按 ⌘Z 可撤销。用「文件」菜单导出总览或复制项目编号。⇧⌘S 的备份包含原片，请妥善保存。")
            ThinLine()
            Text("⌘Z 撤销     ⇧⌘Z 重做     ⇧⌘B 滑动对比     ⌘D 复制     ⌘E 导出     ⌘← / → 切换").font(.system(size: 12))
                .foregroundStyle(Color.faint)
            HStack {
                Button("查看本机项目目录") { NSWorkspace.shared.open(Disk.library) }.buttonStyle(Flat())
                Spacer()
                Button("知道了") { s.sheet = nil }.keyboardShortcut(.defaultAction).buttonStyle(Flat(key: true))
            }
        }.frame(width: 484).padding(27).background(Color.panel)
    }
    func tip(_ num: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 15) {
            Text(num).font(.system(size: 14, weight: .medium, design: .monospaced)).foregroundStyle(Color.orangeKey)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(Color.faint).font(.system(size: 13)).lineSpacing(3).fixedSize(
                    horizontal: false, vertical: true)
            }
        }
    }
}
