import AppKit
import Foundation

/// Chuyển đổi RGBAImage ↔ NSImage và tiện ích nhập ảnh cho Studio.
public enum Imaging {
    /// RGBAImage → NSImage. `chromaKeyGreen`: biến nền xanh lá thuần (0,255,0)
    /// thành trong suốt khi hiển thị (ảnh ghép nhân vật dùng xanh lá làm nền/màu khoá).
    public static func nsImage(from image: RGBAImage, chromaKeyGreen: Bool = false) -> NSImage? {
        var pixels = image.pixels
        if chromaKeyGreen {
            for i in stride(from: 0, to: pixels.count, by: 4)
            where pixels[i] == 0 && pixels[i + 1] == 255 && pixels[i + 2] == 0 {
                pixels[i + 3] = 0
            }
        }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: image.width, pixelsHigh: image.height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: image.width * 4, bitsPerPixel: 32),
              let buffer = rep.bitmapData else { return nil }
        pixels.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                memcpy(buffer, base, pixels.count)
            }
        }
        let image = NSImage(size: NSSize(width: image.width, height: image.height))
        image.addRepresentation(rep)
        return image
    }

    /// NSImage → RGBAImage ở kích thước đích (vẽ scale vào context bitmap).
    /// Kênh alpha bị bỏ qua khi đóng gói TamagoImage, giống FromBitmap của bản gốc.
    public static func rgbaImage(from nsImage: NSImage, width: Int, height: Int) -> RGBAImage? {
        guard let cg = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ok = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(
                data: raw.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        // CGContext vẽ lật dọc so với thứ tự raster của TamagoImage — lật lại hàng.
        var flipped = [UInt8](repeating: 0, count: pixels.count)
        for y in 0..<height {
            let src = (height - 1 - y) * width * 4
            flipped.replaceSubrange((y * width * 4)..<((y + 1) * width * 4),
                                    with: pixels[src..<(src + width * 4)])
        }
        return RGBAImage(width: width, height: height, pixels: flipped)
    }

    /// Đọc file ảnh (bmp/jpg/png) → NSImage.
    public static func loadImage(at url: URL) -> NSImage? {
        NSImage(contentsOf: url)
    }
}

/// Giảm số màu của ảnh nhập — tương đương `ImageFitter` của Studio:
/// tìm ngưỡng khoảng cách màu nhỏ nhất (tìm kiếm nhị phân) sao cho số cụm màu ≤ maxColors,
/// dùng cùng hàm khoảng cách trọng số 0.3/0.59/0.11, rồi ánh xạ mỗi pixel về màu đại diện của cụm.
public enum ImageFitter {
    public static func reduceColors(_ image: RGBAImage, maxColors: Int = 16) -> RGBAImage {
        // Màu duy nhất theo thứ tự raster.
        var unique: [(r: UInt8, g: UInt8, b: UInt8)] = []
        var seen = Set<[UInt8]>()
        for i in stride(from: 0, to: image.pixels.count, by: 4) {
            let key: [UInt8] = [image.pixels[i], image.pixels[i + 1], image.pixels[i + 2]]
            if seen.insert(key).inserted {
                unique.append((key[0], key[1], key[2]))
            }
        }
        if unique.count <= maxColors { return image }

        func cluster(threshold: Double) -> [(r: UInt8, g: UInt8, b: UInt8)] {
            var reps: [(r: UInt8, g: UInt8, b: UInt8)] = []
            for color in unique {
                if !reps.contains(where: { CharacterRenderer.colorDistance($0, color) <= threshold }) {
                    reps.append(color)
                }
            }
            return reps
        }

        var lo = 0.0
        var hi = 442.0 // khoảng cách tối đa có thể trong không gian RGB có trọng số
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if cluster(threshold: mid).count <= maxColors {
                hi = mid
            } else {
                lo = mid
            }
        }
        let reps = cluster(threshold: hi)
        var out = image
        for i in stride(from: 0, to: out.pixels.count, by: 4) {
            let color = (r: out.pixels[i], g: out.pixels[i + 1], b: out.pixels[i + 2])
            var best = reps[0]
            var bestDistance = Double.greatestFiniteMagnitude
            for rep in reps {
                let d = CharacterRenderer.colorDistance(rep, color)
                if d < bestDistance {
                    bestDistance = d
                    best = rep
                }
            }
            out.pixels[i] = best.r
            out.pixels[i + 1] = best.g
            out.pixels[i + 2] = best.b
            out.pixels[i + 3] = 255
        }
        return out
    }
}
