import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Lifecycle: NSObject, NSApplicationDelegate {
    weak var studio: Studio?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let s = studio else { return .terminateNow }
        if s.busy != nil {
            let a = NSAlert()
            a.messageText = "正在处理文件"
            a.informativeText = "请先等待当前操作完成，或在窗口中取消操作。"
            a.runModal()
            return .terminateCancel
        }
        if s.flush() { return .terminateNow }
        let a = NSAlert()
        a.messageText = "项目未保存"
        a.informativeText = "保存失败。退出会丢失本次尚未写入的编辑。"
        a.addButton(withTitle: "继续编辑")
        a.addButton(withTitle: "放弃并退出")
        return a.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
#if !STUDIO_TEST
    @main
#endif
struct Dieying: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) var lifecycle
    @StateObject private var s = Studio()
    var body: some Scene {
        Window("叠映", id: "studio") {
            Root().environmentObject(s).onAppear { lifecycle.studio = s }
                .onOpenURL { u in if u.isFileURL { s.importURLs([u]) } }
                .protectWork(s.busy != nil)
        }.windowStyle(.hiddenTitleBar).defaultSize(width: 1330, height: 850).windowResizability(.contentMinSize)
            .commands { StudioCommands(s: s) }
    }
}
struct StudioCommands: Commands {
    @ObservedObject var s: Studio
    var blocked: Bool { s.busy != nil || s.sheet != nil }
    var text: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("导入照片…") { s.openFiles() }.keyboardShortcut("i").disabled(blocked)
            Button("从照片图库选择…") { s.picker = true }.keyboardShortcut("i", modifiers: [.command, .shift]).disabled(
                blocked)
            Button("打开项目包…") { s.openBackup() }.keyboardShortcut("o").disabled(blocked)
            Button("返回项目库") { s.home() }.keyboardShortcut("l").disabled(blocked || s.root == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("保存项目") { if s.flush() { s.tell("已保存到本机") } }.keyboardShortcut("s").disabled(
                s.root == nil || blocked)
            Button("备份项目包…") { s.backup() }.keyboardShortcut("s", modifiers: [.shift, .command]).disabled(
                s.root == nil || blocked)
            Button("导出作品总览…") { s.makeProof(.pages) }.disabled(s.book.page == nil || blocked)
            Button("导出素材总览…") { s.makeProof(.assets) }.disabled(s.book.assets.isEmpty || blocked)
            Button("复制项目编号") {
                if let id = s.root?.lastPathComponent, s.flush() {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(id, forType: .string)
                    s.tell("项目编号已复制")
                }
            }.disabled(s.root == nil || blocked)
            Button("导出作品…") { s.showExport() }.keyboardShortcut("e").disabled(s.book.page == nil || blocked)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("撤销") { if let v = text { v.undoManager?.undo() } else { s.undo() } }.keyboardShortcut("z")
                .disabled(blocked)
            Button("重做") { if let v = text { v.undoManager?.redo() } else { s.redo() } }.keyboardShortcut(
                "z", modifiers: [.shift, .command]
            ).disabled(blocked)
        }
        CommandMenu("作品") {
            Button("智能整理…") { s.showSmart() }.keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(blocked || s.book.assets.count < 2)
            Divider()
            Group {
                Button("上一张") { if let v = text { v.moveToBeginningOfLine(nil) } else { s.step(-1) } }
                    .keyboardShortcut(.leftArrow)
                Button("下一张") { if let v = text { v.moveToEndOfLine(nil) } else { s.step(1) } }.keyboardShortcut(
                    .rightArrow)
                Button("复制当前作品") { s.clonePage() }.keyboardShortcut("d")
                Button("新建拼图") { s.layout(.hero, new: true) }.keyboardShortcut("j")
                Divider()
                Button(s.compare ? "查看效果" : "查看原图") { s.switchCompare() }.keyboardShortcut("b")
                Button("滑动对比") { s.switchCompare(split: true) }.keyboardShortcut(
                    "b", modifiers: [.command, .shift])
                Button(s.focus ? "退出专注预览" : "专注预览") { s.focus.toggle() }.keyboardShortcut(
                    "f", modifiers: [.shift, .command])
            }.disabled(blocked || s.book.page == nil)
        }
        CommandGroup(replacing: .help) { Button("叠映使用指南") { s.sheet = .guide }.disabled(blocked) }
    }
}
struct Root: View {
    @EnvironmentObject var s: Studio
    @State private var over = false
    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            Group {
                if s.root == nil { Library() } else { Workspace() }
            }.disabled(s.busy != nil)
            if over {
                RoundedRectangle(cornerRadius: 15).fill(Color.orangeKey.opacity(0.07)).overlay(
                    RoundedRectangle(cornerRadius: 15).strokeBorder(
                        Color.orangeKey, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                ).padding(12).allowsHitTesting(false)
            }
            if let text = s.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 9) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.orangeKey)
                        Text(text)
                        if let url = s.toastURL {
                            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(
                                Flat(small: true))
                        }
                    }.font(.system(size: 13)).padding(12).background(
                        Color("323338"), in: RoundedRectangle(cornerRadius: 11)
                    ).shadow(color: .black.opacity(0.25), radius: 8).padding(.bottom, 32)
                }
            }
            if let b = s.busy {
                Color.black.opacity(0.42).ignoresSafeArea()
                VStack(spacing: 16) {
                    Text(b.title).font(.headline)
                    if b.total > 0 {
                        ProgressView(value: Double(b.current), total: Double(b.total))
                        Text("\(min(b.current+1,b.total)) / \(b.total)").monospacedDigit().foregroundStyle(
                            Color.faint)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    if b.cancellable { Button("取消") { s.token.cancel() }.buttonStyle(Flat()) }
                }.padding(25).frame(width: 305).background(Color.panel).outline(false, 14)
            }
        }.frame(minWidth: 1010, minHeight: 660)
            .tint(Color.orangeKey).foregroundStyle(Color.pale).preferredColorScheme(.dark)
            .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty, s.busy == nil else { return false }
                s.importURLs(files)
                return true
            } isTargeted: {
                over = $0
            }
            .photosPicker(
                isPresented: $s.picker, selection: $s.items, maxSelectionCount: nil, selectionBehavior: .ordered,
                matching: .images, preferredItemEncoding: .current
            )
            .onChange(of: s.items) { _, items in if !items.isEmpty { s.photos(items) } }
            .sheet(item: $s.sheet) { item in
                Group {
                    switch item {
                    case .export: ExportSheet()
                    case .look: LookSheet()
                    case .guide: Guide()
                    case .smart:
                        if let root = s.root { SmartSheet(source: s.book, root: root, start: s.smartStart) }
                    }
                }.environmentObject(s).preferredColorScheme(.dark).tint(Color.orangeKey).foregroundStyle(Color.pale)
            }
            .alert(item: $s.dialog) { item in
                if let action = item.action {
                    return Alert(
                        title: Text("叠映"), message: Text(item.message),
                        primaryButton: .destructive(Text(action)) { item.run?() },
                        secondaryButton: .cancel(Text("取消")))
                }
                return Alert(title: Text("叠映"), message: Text(item.message), dismissButton: .default(Text("知道了")))
            }
    }
}
extension View {
    @ViewBuilder fileprivate func protectWork(_ active: Bool) -> some View {
        if #available(macOS 15, *) {
            self.windowDismissBehavior(active ? .disabled : .automatic)
        } else {
            self.interactiveDismissDisabled(active)
        }
    }
}
