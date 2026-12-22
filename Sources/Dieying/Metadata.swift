import Foundation
import ImageIO

enum MetadataMode: String, Codable, CaseIterable, Identifiable {
    case social, original, clean
    var id: Self { self }
    var title: String {
        switch self {
        case .social: return "社交分享"
        case .original: return "摄影原片"
        case .clean: return "纯净图片"
        }
    }
    var hint: String {
        switch self {
        case .social: return "单张保留拍摄时间、机型和摄影参数，移除 GPS。"
        case .original: return "单张保留拍摄信息和原有 GPS，分享时可能暴露位置。"
        case .clean: return "仅保留尺寸、色彩等图像信息，清除拍摄信息和 GPS。"
        }
    }
}

// A rendered image starts with an empty metadata set. Never merge the entire
// source dictionary: it can include a thumbnail, orientation, serial numbers,
// free text, face regions or a vendor-specific copy of location data.
struct Capture {
    typealias Fields = [String: Any]
    private static let tiffKeys: Set<String> = ["Make", "Model", "DateTime"]
    private static let exifKeys: Set<String> = [
        "DateTimeOriginal", "DateTimeDigitized", "OffsetTime", "OffsetTimeOriginal", "OffsetTimeDigitized",
        "SubsecTime", "SubsecTimeOriginal", "SubsecTimeDigitized", "ExposureTime", "FNumber",
        "ExposureProgram", "ISOSpeedRatings", "SensitivityType", "PhotographicSensitivity",
        "ShutterSpeedValue", "ApertureValue", "BrightnessValue", "ExposureBiasValue", "MaxApertureValue",
        "MeteringMode", "LightSource", "Flash", "FocalLength", "ExposureMode", "WhiteBalance",
        "DigitalZoomRatio", "FocalLenIn35mmFilm", "SceneCaptureType", "LensMake", "LensModel", "LensSpecification",
    ]
    private static let gpsKeys: Set<String> = [
        "Latitude", "LatitudeRef", "Longitude", "LongitudeRef", "Altitude", "AltitudeRef",
        "TimeStamp", "DateStamp", "Speed", "SpeedRef", "Track", "TrackRef", "ImgDirection",
        "ImgDirectionRef", "HPositioningError", "DOP", "MapDatum",
    ]
    var tiff: Fields = [:]
    var exif: Fields = [:]
    var gps: Fields = [:]
    var hasCapture: Bool { !tiff.isEmpty || !exif.isEmpty }
    var hasGPS: Bool { !gps.isEmpty }

    static func properties(_ url: URL) throws -> Fields {
        let source = try Engine.source(url)
        guard let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? Fields else {
            throw StudioError("无法读取照片属性。")
        }
        return values
    }
    static func read(_ url: URL) throws -> Capture { filtered(try properties(url)) }
    static func filtered(_ properties: Fields) -> Capture {
        func pick(_ key: String, _ allow: Set<String>) -> Fields {
            let values = properties[key] as? Fields ?? [:]
            return values.filter { allow.contains($0.key) }
        }
        return Capture(tiff: pick("{TIFF}", tiffKeys), exif: pick("{Exif}", exifKeys), gps: pick("{GPS}", gpsKeys))
    }
    func keeping(_ mode: MetadataMode) -> Capture {
        switch mode {
        case .original: return self
        case .clean: return Capture()
        case .social: return Capture(tiff: tiff, exif: exif)
        }
    }
    func add(to properties: inout [CFString: Any]) {
        if !exif.isEmpty { properties[kCGImagePropertyExifDictionary] = exif }
        if !tiff.isEmpty { properties[kCGImagePropertyTIFFDictionary] = tiff }
        if !gps.isEmpty { properties[kCGImagePropertyGPSDictionary] = gps }
    }

    // Read back the encoded file before committing a batch. The encoder can
    // add its own structural fields; only capture fields are compared.
    func validate(_ url: URL, size: CGSize) throws {
        let props = try Self.properties(url)
        let actual = Self.filtered(props)
        guard props["PixelWidth"] as? Int == Int(size.width), props["PixelHeight"] as? Int == Int(size.height),
            (props["Orientation"] as? Int ?? 1) == 1
        else { throw StudioError("成品尺寸或方向不正确。") }
        guard props["{MakerApple}"] == nil, props["{IPTC}"] == nil, props["{MakerCanon}"] == nil,
            hasGPS || props["{GPS}"] == nil, actual.hasGPS == hasGPS, actual.hasCapture == hasCapture
        else {
            throw StudioError("成品隐私检查未通过，已停止导出。")
        }
        for (group, expected, got) in [
            ("EXIF", exif, actual.exif), ("TIFF", tiff, actual.tiff), ("GPS", gps, actual.gps),
        ] {
            for (key, value) in expected {
                guard let result = got[key], Self.equivalent(value, result) else {
                    throw StudioError("成品未能保留 \(group) · \(key)，请更换格式或选择纯净图片。")
                }
            }
        }
    }
    private static func equivalent(_ left: Any, _ right: Any) -> Bool {
        if let a = left as? NSNumber, let b = right as? NSNumber {
            return abs(a.doubleValue - b.doubleValue) <= max(0.000001, abs(a.doubleValue) * 0.0000001)
        }
        if let a = left as? [Any], let b = right as? [Any] {
            return a.count == b.count && zip(a, b).allSatisfy { equivalent($0, $1) }
        }
        return (left as? NSObject)?.isEqual(right) == true
    }

    var details: [(String, String)] {
        var result: [(String, String)] = []
        if let date = exif["DateTimeOriginal"] as? String {
            result.append(("拍摄时间", date + " " + (exif["OffsetTimeOriginal"] as? String ?? "")))
        }
        if let camera = tiff["Model"] as? String { result.append(("设备", camera)) }
        if let lens = exif["LensModel"] as? String { result.append(("镜头", lens)) }
        var parameters: [String] = []
        if let d = exif["FocalLength"] as? NSNumber { parameters.append(String(format: "%.1f mm", d.doubleValue)) }
        if let f = exif["FNumber"] as? NSNumber { parameters.append(String(format: "ƒ/%.2g", f.doubleValue)) }
        if let t = (exif["ExposureTime"] as? NSNumber)?.doubleValue, t > 0 {
            parameters.append(t < 0.5 ? String(format: "1/%.0f s", 1 / t) : String(format: "%.2g s", t))
        }
        if let iso = (exif["ISOSpeedRatings"] as? [NSNumber])?.first { parameters.append("ISO \(iso)") }
        if !parameters.isEmpty { result.append(("拍摄参数", parameters.joined(separator: " · "))) }
        result.append(("定位信息", hasGPS ? "含 GPS，分享模式会移除" : "未检测到 GPS"))
        return result
    }
}

struct ExportAudit: Codable, Equatable {
    var pages = 0, collages = 0, withCapture = 0, withGPS = 0, missingCapture = 0, upscaled = 0
    var unreadable: [Int] = []
    var summary: String {
        var lines = ["\(pages) 张", "\(withCapture) 张含拍摄信息", "\(withGPS) 张含定位"]
        if collages > 0 { lines.append("拼图 \(collages) 张不附拍摄信息") }
        if missingCapture > 0 { lines.append("原片缺信息 \(missingCapture) 张") }
        if upscaled > 0 { lines.append("放大 \(upscaled) 张") }
        if !unreadable.isEmpty { lines.append("读取失败 \(unreadable.count) 张") }
        return lines.joined(separator: " · ")
    }
    static func inspect(
        _ pages: [Page], book: Book, root: URL, options: ExportOptions, stop: () -> Bool = { false }
    ) -> ExportAudit {
        var report = ExportAudit()
        var cache: [UUID: Capture] = [:]
        let lookup = Dictionary(uniqueKeysWithValues: book.assets.map { ($0.id, $0) })
        for (i, p) in pages.enumerated() {
            if stop() { break }
            report.pages += 1
            let size = options.size(p, book.assets)
            var scaled = false
            do {
                for (cell, frame) in zip(p.cells, p.frames(size)) {
                    guard let a = lookup[cell.asset] else { throw StudioError("找不到素材。") }
                    let source: Capture
                    if let c = cache[a.id] {
                        source = c
                    } else {
                        source = try Capture.read(a.url(in: root))
                        cache[a.id] = source
                    }
                    let placement = cell.placement
                    let native = CGSize(
                        width: placement.flipped ? a.height : a.width,
                        height: placement.flipped ? a.width : a.height)
                    if Engine.position(native, in: frame, placement).visible.width > native.width + 1 {
                        scaled = true
                    }
                    if p.layout == .single {
                        let kept = source.keeping(options.mode)
                        if !source.hasCapture { report.missingCapture += 1 }
                        if kept.hasCapture { report.withCapture += 1 }
                        if kept.hasGPS { report.withGPS += 1 }
                    }
                }
                if p.layout != .single { report.collages += 1 }
                if scaled { report.upscaled += 1 }
            } catch { report.unreadable.append(i + 1) }
        }
        return report
    }
}
