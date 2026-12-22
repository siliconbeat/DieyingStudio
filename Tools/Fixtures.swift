import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Self-contained test inputs. These colors, fields and coordinates are synthetic.
enum Fixtures {
    static func make(_ folder: URL) throws -> [Input] {
        try Disk.folder(folder)
        return try (1...9).map { n in
            let url = folder.appendingPathComponent("sample-\(n).heic")
            let cg = try SampleArt.image(n)
            guard
                let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil)
            else { throw StudioError("HEIC unavailable") }
            var props: [CFString: Any] = [:]
            if n != 3 {
                props[kCGImagePropertyTIFFDictionary] = [
                    "Make": "Test Make", "Model": "Sample Camera", "Artist": "Private Test Author",
                    "Software": "Internal",
                ]
                props[kCGImagePropertyExifDictionary] = [
                    "DateTimeOriginal": "2020:01:02 03:04:05", "OffsetTimeOriginal": "+08:00",
                    "ExposureTime": 0.008, "LensModel": "Example 35", "FocalLength": 35, "FNumber": 2.8,
                    "ISOSpeedRatings": [125],
                    "BodySerialNumber": "PRIVATE-CAMERA", "LensSerialNumber": "PRIVATE-LENS",
                    "UserComment": "Do not copy",
                ]
            }
            if n == 1 {
                props[kCGImagePropertyGPSDictionary] = [
                    "Latitude": 0.01, "LatitudeRef": "S", "Longitude": 0.02, "LongitudeRef": "W", "Altitude": 2,
                    "AltitudeRef": 0,
                ]
            }
            if n == 4 { props[kCGImagePropertyOrientation] = 6 }
            CGImageDestinationAddImage(dest, cg, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw StudioError("Cannot encode fixture") }
            return Input(url: url)
        }
    }
}
