import Foundation

/// Ảnh RGBA8888 trung gian dùng trong toàn app (thay cho System.Drawing.Bitmap của bản gốc).
public struct RGBAImage: Equatable {
    public let width: Int
    public let height: Int
    /// 4 byte/pixel theo thứ tự R, G, B, A; raster trái→phải, trên→dưới.
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * 4)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: (r: UInt8, g: UInt8, b: UInt8, a: UInt8)) {
        var px = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: px.count, by: 4) {
            px[i] = fill.r; px[i + 1] = fill.g; px[i + 2] = fill.b; px[i + 3] = fill.a
        }
        self.init(width: width, height: height, pixels: px)
    }

    public func pixel(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let i = (y * width + x) * 4
        return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
    }

    public mutating func setPixel(x: Int, y: Int, r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let i = (y * width + x) * 4
        pixels[i] = r; pixels[i + 1] = g; pixels[i + 2] = b; pixels[i + 3] = a
    }
}

/// Một khối ảnh TamagoImage — tương đương `TamagoImage.cs`.
///
/// Bố cục khối: [0]=Width, [1]=Height, [2]=số màu palette N,
/// [3..4]=Verifier u16 BE (1 = 4bpp khi N ≤ 16; 256 = 8bpp khi N > 16),
/// [5]=0xFF (bộ ghi luôn ghi), [6..]=N màu RGB565 big-endian, rồi dữ liệu pixel.
/// RGB565 ở đây bố cục đảo: [15:11]=Blue, [10:5]=Green, [4:0]=Red.
public struct TamagoImageData: Equatable {
    public var width: Int
    public var height: Int
    /// Bảng màu đã giải ra 8-bit/kênh.
    public var palette: [(r: UInt8, g: UInt8, b: UInt8)]
    /// Chỉ số palette cho từng pixel, raster trái→phải, trên→dưới.
    public var indices: [UInt8]
    /// Nguyên văn khối ảnh như trong file (đúng `CalculateActualSize` byte đầu) — ImageBuffer của bản gốc.
    public var imageBuffer: Data

    public static func == (lhs: TamagoImageData, rhs: TamagoImageData) -> Bool {
        lhs.width == rhs.width && lhs.height == rhs.height && lhs.indices == rhs.indices
            && lhs.palette.map { [$0.r, $0.g, $0.b] } == rhs.palette.map { [$0.r, $0.g, $0.b] }
    }

    /// Kích thước khối thực tế = 6 + 2N + (W×H/2 nếu N ≤ 16, ngược lại W×H).
    public var actualSize: Int {
        var px = width * height
        if palette.count <= 16 { px /= 2 }
        return 6 + palette.count * 2 + px
    }

    // MARK: - Giải mã (FromTamagoBuffer)

    /// Giải một khối ảnh từ đầu `buffer`. Trả nil nếu verifier không phải 1/256 (giống bản gốc).
    public static func decode(from buffer: Data) -> TamagoImageData? {
        guard buffer.count >= 6 else { return nil }
        let verifier = buffer.beUInt16(at: 3)
        guard verifier == 1 || verifier == 256 else { return nil }
        let w = Int(buffer[0])
        let h = Int(buffer[1])
        let n = Int(buffer[2])
        guard w > 0, h > 0 else { return nil }
        var palette: [(r: UInt8, g: UInt8, b: UInt8)] = []
        palette.reserveCapacity(n)
        for i in 0..<n {
            let off = 6 + i * 2
            guard off + 2 <= buffer.count else { return nil }
            palette.append(rgb565To888(buffer.beUInt16(at: off)))
        }
        let pixelStart = 6 + n * 2
        var indices = [UInt8](repeating: 0, count: w * h)
        if n <= 16 {
            // 4bpp: nibble thấp là pixel trước, nibble cao là pixel sau.
            guard pixelStart + w * h / 2 <= buffer.count else { return nil }
            for j in 0..<(w * h / 2) {
                let byte = buffer[pixelStart + j]
                indices[j * 2] = byte & 0xF
                indices[j * 2 + 1] = byte >> 4
            }
        } else {
            guard pixelStart + w * h <= buffer.count else { return nil }
            for k in 0..<(w * h) {
                indices[k] = buffer[pixelStart + k]
            }
        }
        let size = 6 + n * 2 + (n <= 16 ? w * h / 2 : w * h)
        let raw = buffer.prefix(size)
        return TamagoImageData(width: w, height: h, palette: palette, indices: indices, imageBuffer: Data(raw))
    }

    /// Đọc u16 verifier tại offset 3 (BE) — dùng khi duyệt chuỗi khối ảnh trong file Char.
    public static func headerSize(from buffer: Data, at offset: Int) -> Int? {
        guard offset + 6 <= buffer.count else { return nil }
        let verifier = (UInt16(buffer[offset + 3]) << 8) | UInt16(buffer[offset + 4])
        guard verifier == 1 || verifier == 256 else { return nil }
        let w = Int(buffer[offset])
        let h = Int(buffer[offset + 1])
        let n = Int(buffer[offset + 2])
        var px = w * h
        if n <= 16 { px /= 2 }
        return 6 + px + n * 2
    }

    // MARK: - Mã hoá (FromBitmap)

    /// Dựng khối ảnh từ ảnh RGBA — tương đương `FromBitmap`:
    /// gom màu duy nhất theo thứ tự quét cột-trước (x ngoài, y trong) như code gốc,
    /// ghi verifier BE, byte 5 = 0xFF, palette RGB565 BE, pixel 4bpp (nibble thấp trước) hoặc 8bpp.
    /// LƯU Ý: bộ ghi C# đệm ImageBuffer thêm `len % 4` byte 0; file chính hãng không đệm
    /// (đã kiểm bg50000.txt: 8.230 byte, không phải 8.232) nên bản này KHÔNG đệm — xem README.
    public static func encode(from image: RGBAImage) -> TamagoImageData? {
        guard image.width <= 128, image.height <= 128, image.width > 0, image.height > 0 else { return nil }
        var palette: [(r: UInt8, g: UInt8, b: UInt8)] = []
        var paletteIndex: [[UInt8]: Int] = [:]
        var indices = [UInt8](repeating: 0, count: image.width * image.height)
        for x in 0..<image.width {
            for y in 0..<image.height {
                let p = image.pixel(x: x, y: y)
                let key: [UInt8] = [p.r, p.g, p.b]
                let idx: Int
                if let found = paletteIndex[key] {
                    idx = found
                } else {
                    idx = palette.count
                    palette.append((p.r, p.g, p.b))
                    paletteIndex[key] = idx
                }
                indices[y * image.width + x] = UInt8(idx)
            }
        }
        guard palette.count <= 256 else { return nil }
        var writer = BigEndianWriter()
        writer.writeUInt8(UInt8(image.width))
        writer.writeUInt8(UInt8(image.height))
        writer.writeUInt8(UInt8(palette.count))
        writer.writeUInt16(palette.count <= 16 ? 1 : 256)
        writer.writeUInt8(0xFF)
        for c in palette {
            writer.writeUInt16(rgb888To565(c))
        }
        if palette.count <= 16 {
            var k = 0
            while k < indices.count {
                let lo = indices[k] & 0xF
                let hi = (k + 1 < indices.count ? indices[k + 1] : 0) & 0xF
                writer.writeUInt8(lo | (hi << 4))
                k += 2
            }
        } else {
            writer.writeBytes(indices)
        }
        return TamagoImageData(width: image.width, height: image.height,
                               palette: palette, indices: indices, imageBuffer: writer.data)
    }

    // MARK: - Xuất RGBA

    /// Xuất ảnh RGBA: pixel có chỉ số vượt palette → đen (bản gốc có guard lỗi `<= count`,
    /// bản này dùng `< count` an toàn — xem README).
    public func rgbaImage() -> RGBAImage {
        var px = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            let idx = Int(indices[i])
            let c: (r: UInt8, g: UInt8, b: UInt8) = idx < palette.count ? palette[idx] : (0, 0, 0)
            px[i * 4] = c.r; px[i * 4 + 1] = c.g; px[i * 4 + 2] = c.b; px[i * 4 + 3] = 255
        }
        return RGBAImage(width: width, height: height, pixels: px)
    }

    // MARK: - RGB565

    /// u16 (đã đọc BE) → RGB 8-bit: R = bits[4:0] ×255/31, G = bits[10:5] ×255/63, B = bits[15:11] ×255/31.
    public static func rgb565To888(_ color: UInt16) -> (r: UInt8, g: UInt8, b: UInt8) {
        let b = UInt8((Int((color & 0xF800) >> 11) * 255) / 31)
        let g = UInt8((Int((color & 0x7E0) >> 5) * 255) / 63)
        let r = UInt8((Int(color & 0x1F) * 255) / 31)
        return (r, g, b)
    }

    /// RGB 8-bit → u16 RGB565 (đỏ ở bit thấp), ghi ra file dạng big-endian.
    public static func rgb888To565(_ c: (r: UInt8, g: UInt8, b: UInt8)) -> UInt16 {
        let r = UInt16(c.r >> 3) & 0x1F
        let g = UInt16(c.g >> 2) & 0x3F
        let b = UInt16(c.b >> 3) & 0x1F
        return (b << 11) | (g << 5) | r
    }
}
