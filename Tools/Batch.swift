import AppKit
import Foundation

// Build with Tools/batch.sh. Share the exact project reader and renderer with the GUI.
@main struct Batch {
    static func main() {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            if !Command.handles(args) { try run() } else { try Command.run(args) }
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    static func run() throws {
        setbuf(stdout, nil)
        let args = CommandLine.arguments
        guard args.count >= 4 else {
            throw StudioError("用法：DieyingBatch <素材项目目录> <编辑项目目录> <目标目录> [预览长边或 full 或 install]")
        }
        let root = URL(fileURLWithPath: args[1])
        let recipe = URL(fileURLWithPath: args[2])
        let out = URL(fileURLWithPath: args[3])
        let book = try Disk.read(recipe)
        let original = try Disk.read(root)
        guard book.assets == original.assets else { throw StudioError("项目素材不同，停止操作。") }
        let mode = args.count > 4 ? args[4] : "full"
        if mode == "install" {
            guard !Disk.fm.fileExists(atPath: out.path) else { throw StudioError("目标已存在，请另存。") }
            try Disk.copy(book, from: root, to: out)
            guard try Disk.read(out) == book else { throw StudioError("副本校验失败。") }
            print(out.path)
            return
        }
        try Disk.folder(out)
        if mode == "full" {
            let target = try Disk.export(
                book.pages.filter(\.selected), book: book, root: root,
                options: ExportOptions(kind: .jpg, quality: 0.957, edge: 2880), to: out, token: StopToken()
            ) { i, n in print(i + 1, "/", n) }
            print(target.path)
            return
        }
        guard let edge = Int(mode), (100...8192).contains(edge) else { throw StudioError("长边范围 100–8192。") }
        for (i, p) in book.pages.enumerated() {
            try autoreleasepool {
                let u = out.appendingPathComponent(String(format: "%02d.jpg", i + 1))
                guard !Disk.fm.fileExists(atPath: u.path) else { throw StudioError("文件已存在 \(u.path)") }
                let r = try Engine.render(
                    p, assets: book.assets, root: root,
                    size: Engine.size(aspect: p.aspect(book.assets), edge: edge), preview: false)
                // Legacy numeric previews never carry source metadata.
                try Engine.write(r.image, to: u, options: ExportOptions(kind: .jpg, quality: 0.95, mode: .clean))
                let meta = try Engine.metadata(u)
                print(u.lastPathComponent, meta.0, meta.1)
            }
        }
    }
}
