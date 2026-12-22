import AppKit
import CoreImage

struct Analysis {
    var values: [Double]
    var auto: Grade
    static func read(_ cg: CGImage) -> Analysis {
        let n = 144
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        var h = [Double](repeating: 0, count: 256)
        bytes.withUnsafeMutableBytes { ptr in
            if let c = CGContext(
                data: ptr.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                space: Engine.srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            {
                c.interpolationQuality = .medium
                c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            }
        }
        var sum = 0.0
        for k in stride(from: 0, to: bytes.count, by: 4) {
            let y = (Int(bytes[k]) * 54 + Int(bytes[k + 1]) * 183 + Int(bytes[k + 2]) * 19) >> 8
            h[y] += 1
            sum += Double(y)
        }
        let total = Double(n * n)
        func at(_ fraction: Double) -> Double {
            var accum = 0.0
            for i in 0..<256 {
                accum += h[i]
                if accum >= total * fraction { return Double(i) / 255 }
            }
            return 1
        }
        let mean = sum / (255 * total)
        let shadows = at(0.12)
        let white = at(0.97)
        var g = Grade()
        g.ev = clamp(log2(0.49 / max(0.035, mean)) * 0.78, -0.65, 0.9)
        g.highlights = -clamp((white - 0.77) * 175 + max(g.ev, 0) * 12, 0, 50)
        g.shadows = clamp((0.24 - shadows) * 134, 0, 32)
        g.contrast = clamp((0.86 - (white - shadows)) * 31, 0, 18)
        g.vibrance = 13
        g.sharpen = 9
        if mean < 0.30 { g.noise = 17 }
        let norm = sqrt(h.max() ?? 1)
        return Analysis(values: h.map { sqrt($0) / norm }, auto: g)
    }
}

// HSV sectors are blended with a raised cosine. CIColorCubeWithColorSpace
// evaluates this table in sRGB and converts back to the working color space.
enum Mixer {
    static let cache = NSCache<NSString, NSData>()
    static let side = 32
    static func lut(_ mix: [String: HSL]) -> Data {
        let active = Band.allCases.compactMap { b -> (Band, HSL)? in
            if let v = mix[b.rawValue], v != HSL() { return (b, v) }
            return nil
        }
        let key = active.map { "\($0.0.rawValue)\($0.1)" }.joined() as NSString
        if let found = cache.object(forKey: key) { return found as Data }
        var result = [Float]()
        result.reserveCapacity(side * side * side * 4)
        let scale = 1.0 / Double(side - 1)
        for ib in 0..<side {
            for ig in 0..<side {
                for ir in 0..<side {
                    var r = Double(ir) * scale
                    var g = Double(ig) * scale
                    var b = Double(ib) * scale
                    let mx = max(r, g, b)
                    let mn = min(r, g, b)
                    let diff = mx - mn
                    if diff > 0.0001 {
                        var hue =
                            (mx == r ? (g - b) / diff : (mx == g ? 2 + (b - r) / diff : 4 + (r - g) / diff)) * 60
                        if hue < 0 { hue += 360 }
                        var dh = 0.0
                        var ds = 0.0
                        var dl = 0.0
                        for (band, v) in active {
                            let d = abs(hue - band.center)
                            let size: Double = [.red, .orange, .yellow].contains(band) ? 32 : 54
                            let weight = (cos(min(1, min(d, 360 - d) / size) * Double.pi) + 1) * 0.5
                            dh += weight * v.hue
                            ds += weight * v.saturation
                            dl += weight * v.light
                        }
                        let h = (hue + dh + 720).truncatingRemainder(dividingBy: 360) / 60
                        let s = clamp(diff / mx * (1 + ds / 100), 0, 1)
                        let value = clamp(mx + dl / 160 * min(1, diff * 4), 0, 1)
                        func component(_ n: Double) -> Double {
                            let k = (h + n).truncatingRemainder(dividingBy: 6)
                            return value * (1 - s * max(0, min(k, 4 - k, 1)))
                        }
                        r = component(5)
                        g = component(3)
                        b = component(1)
                    }
                    result += [Float(r), Float(g), Float(b), 1]
                }
            }
        }
        let data = result.withUnsafeBytes { Data($0) }
        cache.countLimit = 12
        cache.setObject(data as NSData, forKey: key)
        return data
    }
}
extension Engine {
    static func tone(_ source: CIImage, _ g: Grade) -> CIImage {
        var im = source
        let area = source.extent
        func apply(_ name: String, _ params: [String: Any]) {
            im = im.applyingFilter(name, parameters: params)
        }
        if g.noise > 0 {
            im = im.clampedToExtent()
            apply("CINoiseReduction", ["inputNoiseLevel": g.noise * 0.00065, "inputSharpness": 0.36])
            im = im.cropped(to: area)
        }
        if g.temperature != 0 || g.tint != 0 {
            apply(
                "CITemperatureAndTint",
                [
                    "inputNeutral": CIVector(x: 6500 + g.temperature * 31, y: g.tint * 1.4),
                    "inputTargetNeutral": CIVector(x: 6500, y: 0),
                ])
        }
        if g.ev != 0 { apply("CIExposureAdjust", ["inputEV": g.ev]) }
        // Work on perceptually spaced tone levels for smoother control of blacks and highlights.
        if g.contrast != 0 || g.shadows != 0 || g.highlights != 0 || g.black != 0 || g.fade != 0 || g.low != 0
            || g.mid != 0 || g.high != 0
        {
            let k = g.contrast * 0.00095
            let a = clamp(g.fade * 0.002 + max(0, g.black) * 0.0012, 0, 0.32)
            let b = clamp(0.25 - k + g.shadows * 0.00175 + g.low * 0.0016 + g.black * 0.001, a + 0.015, 0.48)
            let c = clamp(0.5 + g.mid * 0.0019 + g.shadows * 0.00051 + g.highlights * 0.00043, b + 0.02, 0.74)
            let d = clamp(0.75 + k + g.highlights * 0.00158 + g.high * 0.0016, c + 0.015, 0.99)
            let e = clamp(1 + min(0, g.highlights) * 0.00038 - g.fade * 0.0004, d, 1)
            apply(
                "CIToneCurve",
                [
                    "inputPoint0": CIVector(x: 0, y: a), "inputPoint1": CIVector(x: 0.25, y: b),
                    "inputPoint2": CIVector(x: 0.5, y: c), "inputPoint3": CIVector(x: 0.75, y: d),
                    "inputPoint4": CIVector(x: 1, y: e),
                ])
        }
        if g.vibrance != 0 { apply("CIVibrance", ["inputAmount": g.vibrance / 100]) }
        if g.saturation != 0 { apply("CIColorControls", ["inputSaturation": 1 + g.saturation / 100]) }
        if g.hasMix {
            apply(
                "CIColorCubeWithColorSpace",
                ["inputCubeDimension": Mixer.side, "inputCubeData": Mixer.lut(g.mix), "inputColorSpace": srgb])
        }
        if g.texture > 0 || g.sharpen > 0 {
            im = im.clampedToExtent()
            let radius = max(area.width, area.height) / 1800
            if g.texture > 0 {
                apply("CIUnsharpMask", ["inputRadius": radius * 10, "inputIntensity": g.texture * 0.0055])
            }
            if g.sharpen > 0 {
                apply(
                    "CISharpenLuminance",
                    ["inputSharpness": g.sharpen / 113, "inputRadius": max(0.9, radius * 1.3)])
            }
            im = im.cropped(to: area)
        }
        if g.vignette > 0 { apply("CIVignette", ["inputIntensity": g.vignette * 0.018, "inputRadius": 1.7]) }
        return im.cropped(to: area)
    }
}
