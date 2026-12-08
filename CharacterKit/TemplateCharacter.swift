import Foundation

/// Một vùng pose trên template PNG 1216×256 của Weddingotchi.
public struct TemplateRegion {
    public var part: CharacterPart
    public var index: Int
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
}

/// Bố cục 51 pose trên template — trích từ `sample-data.js` (regions "PART:index")
/// của Weddingotchi; kích thước từng vùng đã đối chiếu bằng đúng kích thước frame
/// gốc của cả 51 pose trong bộ file mẫu.
public enum TemplateLayout {
    public static let sheetWidth = 1216
    public static let sheetHeight = 256

    public static let regions: [TemplateRegion] = {
        var out: [TemplateRegion] = []
        func add(_ part: CharacterPart, _ index: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            out.append(TemplateRegion(part: part, index: index, x: x, y: y, width: w, height: h))
        }
        // Thân (B): 9 pose lớn 44×50, 4 pose nhỏ 30×36, 1 pose nằm 36×30.
        for i in 0...8 { add(.body, i, 10 + i * 64, 7, 44, 50) }
        for i in 9...12 { add(.body, i, 593 + (i - 9) * 64, 14, 30, 36) }
        add(.body, 13, 846, 17, 36, 30)
        // Mặt (M): 15 pose 44×16, 3 pose nhỏ 30×10, 1 pose dọc 10×30.
        for i in 0...14 { add(.face, i, 10 + i * 64, 88, 44, 16) }
        for i in 15...17 { add(.face, i, 977 + (i - 15) * 64, 91, 30, 10) }
        add(.face, 18, 1179, 81, 10, 30)
        // Đầu/phụ kiện trên (A): 7 pose 44×38, 3 pose nhỏ 30×26, 1 pose 26×30.
        for i in 0...6 { add(.head, i, 10 + i * 64, 141, 44, 38) }
        for i in 7...9 { add(.head, i, 465 + (i - 7) * 64, 147, 30, 26) }
        add(.head, 10, 659, 145, 26, 30)
        // Sau (K): 4 pose 44×26, 3 pose nhỏ 30×18.
        for i in 0...3 { add(.back, i, 10 + i * 64, 211, 44, 26) }
        for i in 4...6 { add(.back, i, 273 + (i - 4) * 64, 215, 30, 18) }
        return out
    }()

    public static func region(part: CharacterPart, index: Int) -> TemplateRegion {
        regions.first { $0.part == part && $0.index == index }!
    }
}

/// Kết quả kiểm tra một pose sau khi đóng gói.
public struct TemplatePoseCheck {
    public var part: CharacterPart
    public var index: Int
    /// true = pose được dựng lại từ bản vẽ; false = giữ nguyên byte gốc.
    public var rebuilt: Bool
    public var sizeOK: Bool
    /// Chỉ áp dụng cho part B: 3 điểm neo còn nguyên + 4 pixel điều khiển giữ nguyên mã.
    public var anchorsOK: Bool?
    /// Có pixel mờ/đục chạm chu vi vùng pose (nguy cơ bị cắt ở mép).
    public var touchesBorder: Bool
    /// ≥90% pixel đục trên chu vi cùng một màu (dấu hiệu nền đặc — cảnh báo của Weddingotchi).
    public var solidBorder: Bool
    public var paletteCount: Int
    public var paletteLimit: Int
    public var report: HexPalette.RebuildReport?
}

/// Kết quả dựng bộ nhân vật tuỳ chỉnh.
public struct TemplateBuildResult {
    /// 13 file theo đúng thứ tự ZIP của Weddingotchi.
    public var files: [(name: String, data: Data)]
    /// Nội dung theo khoá logic ("Char_B", "Tbl_B_en", …).
    public var contents: [String: Data]
    public var checks: [TemplatePoseCheck]
    public var geneID: Int
    public var fixedColor: Bool
    public var accessoryFront: Bool
    public var changedPoses: Int

    /// ZIP hoàn chỉnh: 13 file dưới assets/characters/ + README + WORKSHOP_INFO.
    public func zipData() -> Data {
        var entries = files.map { ZipWriter.Entry(name: "assets/characters/\($0.name)", data: $0.data) }
        let readme = """
        MyMeets character files for custom ID \(geneID)

        Copy the 13 .txt files from assets/characters/ into the assets/characters/ folder of MyMeets 2.3.7 on Windows, or into the Custom Characters folder of MyMeets Mac. Back up existing files first.

        Custom character ID: \(geneID)
        Fixed Color: \(fixedColor ? "ON (colors kept)" : "OFF (grays mix with the partner)")
        Accessory position: \(accessoryFront ? "in front of the body" : "behind the body") (written into Tbl_K byte 6)

        """
        entries.append(ZipWriter.Entry(name: "README-MYMEETS.txt", data: Data(readme.utf8)))
        let manifest: [String: Any] = [
            "app": "MyMeets Mac",
            "customId": geneID,
            "fixedColor": fixedColor,
            "accessoryFront": accessoryFront,
            "files": files.map { "assets/characters/\($0.name)" },
            "changedPoses": changedPoses,
            "note": "This file is informational; MyMeets does not read it.",
        ]
        if let json = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]) {
            entries.append(ZipWriter.Entry(name: "WORKSHOP_INFO.json", data: json))
        }
        return ZipWriter.zip(entries: entries)
    }
}

public enum TemplateError: Error, CustomStringConvertible {
    case missingResource(String)
    case invalidBase(CharacterPart)
    case sheetSize(Int, Int)
    case exceedsCapacity(CharacterPart, Int, Int)

    public var description: String {
        switch self {
        case .missingResource(let name): return "Thiếu tài nguyên template: \(name)"
        case .invalidBase(let part): return "File Char gốc của part \(part.rawValue) không hợp lệ"
        case .sheetSize(let w, let h): return "Template phải đúng 1216×256, nhận được \(w)×\(h)"
        case .exceedsCapacity(let part, let need, let cap):
            return "Part \(part.rawValue) cần \(need) byte, vượt sức chứa \(cap) — hãy dùng ít màu hơn"
        }
    }
}

/// Bộ chuyển đổi template PNG → 13 file nhân vật, chuyển theo `packPart`/`build`
/// trong app.js của Weddingotchi và đối chiếu với ZIP mẫu ID 244.
public final class TemplateCharacterBuilder {
    /// Sức chứa file Char theo part (app.js).
    public static let capacities: [CharacterPart: Int] = [.body: 13392, .face: 6832, .head: 7936, .back: 3584]
    /// Tiền tố số của từng khoá file (PREFIX trong app.js).
    private static let prefixes: [(key: String, code: String)] = [
        ("Char_B", "09"), ("Char_M", "10"), ("Char_A", "11"), ("Char_K", "12"),
        ("Offset_B", "01"), ("Offset_M", "02"), ("Offset_A", "03"), ("Offset_K", "04"),
        ("Tbl_B", "05"), ("Tbl_B_en", "05"), ("Tbl_M", "06"), ("Tbl_A", "07"), ("Tbl_K", "08"),
    ]

    struct BaseFrame {
        var image: TamagoImageData
        var offset: Int
        var length: Int // đã align4
    }
    struct BasePart {
        var raw: Data
        var frames: [BaseFrame]
        var used: Int
    }

    private var base: [CharacterPart: BasePart]?

    public init() {}

    // MARK: - Nạp frame gốc từ tài nguyên Template đi kèm

    public func loadBase() throws {
        if base != nil { return }
        var loaded: [CharacterPart: BasePart] = [:]
        for part in CharacterPart.allCases {
            let name = "Char_\(part.rawValue)"
            guard let url = Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Template")
                    ?? Bundle.module.url(forResource: "Template/\(name)", withExtension: "txt") else {
                throw TemplateError.missingResource(name)
            }
            let raw = try Data(contentsOf: url)
            loaded[part] = try Self.parsePart(raw: raw, part: part)
        }
        base = loaded
    }

    static func parsePart(raw: Data, part: CharacterPart) throws -> BasePart {
        var frames: [BaseFrame] = []
        var offset = 0
        for _ in 0..<part.requiredImageCount {
            guard offset + 6 <= raw.count,
                  let image = TamagoImageData.decode(from: Data(raw[offset...])) else {
                throw TemplateError.invalidBase(part)
            }
            let length = (image.actualSize + 3) & ~3
            frames.append(BaseFrame(image: image, offset: offset, length: length))
            offset += length
        }
        return BasePart(raw: raw, frames: frames, used: offset)
    }

    // MARK: - Đóng gói

    public func build(sheet: RGBAImage, geneID: Int, fixedColor: Bool, accessoryFront: Bool) throws -> TemplateBuildResult {
        guard sheet.width == TemplateLayout.sheetWidth, sheet.height == TemplateLayout.sheetHeight else {
            throw TemplateError.sheetSize(sheet.width, sheet.height)
        }
        try loadBase()
        let base = self.base!

        var contents: [String: Data] = MeetsTables.build(accessoryFront: accessoryFront)
        var checks: [TemplatePoseCheck] = []
        var changedTotal = 0

        for part in CharacterPart.allCases {
            let basePart = base[part]!
            let packed = try packPart(part: part, basePart: basePart, sheet: sheet, fixedColor: fixedColor)
            contents["Char_\(part.rawValue)"] = packed.data
            // Offset: mục i = giá trị đầu của bảng gốc + vị trí tương đối của frame i.
            var offsetData = MeetsTables.offsets(for: part)
            let first = Int(offsetData.leUInt32(at: 0))
            for (i, rel) in packed.relativeOffsets.enumerated() {
                let value = UInt32(first + rel)
                for k in 0..<4 {
                    offsetData[i * 4 + k] = UInt8((value >> UInt32(8 * k)) & 0xFF)
                }
            }
            contents["Offset_\(part.rawValue)"] = offsetData
            checks.append(contentsOf: packed.checks)
            changedTotal += packed.checks.filter { $0.rebuilt }.count
        }

        let stem = "c0" + String(format: "%03d", geneID)
        let files: [(name: String, data: Data)] = Self.prefixes.map { entry in
            ("\(entry.code)\(stem)_\(entry.key).txt", contents[entry.key]!)
        }
        return TemplateBuildResult(
            files: files, contents: contents, checks: checks,
            geneID: geneID, fixedColor: fixedColor, accessoryFront: accessoryFront,
            changedPoses: changedTotal)
    }

    /// Đóng gói một part — chuyển theo `packPart` của app.js.
    private func packPart(part: CharacterPart, basePart: BasePart, sheet: RGBAImage, fixedColor: Bool)
        throws -> (data: Data, relativeOffsets: [Int], checks: [TemplatePoseCheck]) {
        var records: [Data] = []
        var relative: [Int] = []
        var cursor = 0
        var checks: [TemplatePoseCheck] = []

        for (i, frame) in basePart.frames.enumerated() {
            let region = TemplateLayout.region(part: part, index: i)
            let art = crop(sheet, region: region)
            let nativeRecord = Data(basePart.raw[frame.offset..<(frame.offset + frame.length)])
            let unchanged = Self.isUnchanged(frame: frame.image, art: art)

            var result: (palette: [UInt16], pixels: [UInt8], report: HexPalette.RebuildReport)?
            if !unchanged || fixedColor {
                let r = try HexPalette.rebuild(part: part, frame: frame.image, art: art, fixedColor: fixedColor)
                if !(unchanged && r.report.semanticChanges == 0 && r.report.markerRestores == 0) {
                    result = r
                }
            }

            let record: Data
            let finalImage: TamagoImageData
            if let result {
                record = Self.encodeRecord(nativeHeader: nativeRecord, palette: result.palette, pixels: result.pixels)
                finalImage = TamagoImageData.build(width: frame.image.width, height: frame.image.height,
                                                   paletteCodes: result.palette, indices: result.pixels)
            } else {
                record = nativeRecord
                finalImage = frame.image
            }
            records.append(record)
            relative.append(cursor)
            cursor += record.count

            checks.append(makeCheck(part: part, index: i, rebuilt: result != nil,
                                    native: frame.image, final: finalImage, art: art,
                                    report: result?.report))
        }

        // Đuôi file: chỉ giữ khi chứa byte khác 0/0xFF (vd tên lưu sau frame K).
        let tail = basePart.raw.dropFirst(basePart.used)
        let meaningfulTail = tail.contains { $0 != 0 && $0 != 0xFF } ? Data(tail) : Data()
        let capacity = Self.capacities[part]!
        guard cursor + meaningfulTail.count <= capacity else {
            throw TemplateError.exceedsCapacity(part, cursor + meaningfulTail.count, capacity)
        }
        let total = max(basePart.raw.count, cursor + meaningfulTail.count)
        let fill: UInt8 = (!meaningfulTail.isEmpty || tail.isEmpty || !tail.allSatisfy { $0 == 0xFF }) ? 0 : 0xFF
        var bytes = Data(repeating: fill, count: total)
        var pos = 0
        for record in records {
            bytes.replaceSubrange(pos..<(pos + record.count), with: record)
            pos += record.count
        }
        if !meaningfulTail.isEmpty {
            bytes.replaceSubrange(pos..<(pos + meaningfulTail.count), with: meaningfulTail)
        }
        return (bytes, relative, checks)
    }

    /// Bản ghi frame mới: 6 byte header sao từ bản ghi gốc (byte 2 = số màu mới),
    /// palette BE, pixel 4bpp nibble thấp trước, độ dài align4 — như app.js.
    static func encodeRecord(nativeHeader: Data, palette: [UInt16], pixels: [UInt8]) -> Data {
        let n = palette.count
        let length = (6 + 2 * n + pixels.count / 2 + 3) & ~3
        var record = Data(repeating: 0, count: length)
        record.replaceSubrange(0..<6, with: nativeHeader.prefix(6))
        record[2] = UInt8(n)
        for (i, code) in palette.enumerated() {
            record[6 + i * 2] = UInt8(code >> 8)
            record[7 + i * 2] = UInt8(code & 0xFF)
        }
        let pixelStart = 6 + 2 * n
        for q in stride(from: 0, to: pixels.count, by: 2) {
            record[pixelStart + q / 2] = pixels[q] | (pixels[q + 1] << 4)
        }
        return record
    }

    /// Pose "không đổi" theo app.js: mọi pixel hoặc trong suốt khớp index 0,
    /// hoặc đục hoàn toàn và khớp mã gốc với sai số làm tròn bằng 0.
    static func isUnchanged(frame: TamagoImageData, art: RGBAImage) -> Bool {
        let original = frame.palette.map { TamagoImageData.rgb888To565($0) }
        for q in 0..<(frame.width * frame.height) {
            let p = art.pixel(x: q % art.width, y: q / art.width)
            let old = Int(frame.indices[q])
            if p.a != 0 && p.a != 255 { return false }
            if p.a == 0 {
                if old != 0 { return false }
            } else if old == 0 || HexPalette.roundingError(original[old], r: Int(p.r), g: Int(p.g), b: Int(p.b)) != 0 {
                return false
            }
        }
        return true
    }

    private func crop(_ sheet: RGBAImage, region: TemplateRegion) -> RGBAImage {
        var pixels = [UInt8](repeating: 0, count: region.width * region.height * 4)
        for y in 0..<region.height {
            for x in 0..<region.width {
                let p = sheet.pixel(x: region.x + x, y: region.y + y)
                let i = (y * region.width + x) * 4
                pixels[i] = p.r; pixels[i + 1] = p.g; pixels[i + 2] = p.b; pixels[i + 3] = p.a
            }
        }
        return RGBAImage(width: region.width, height: region.height, pixels: pixels)
    }

    private func makeCheck(part: CharacterPart, index: Int, rebuilt: Bool,
                           native: TamagoImageData, final: TamagoImageData, art: RGBAImage,
                           report: HexPalette.RebuildReport?) -> TemplatePoseCheck {
        // Kiểm tra biên trên bản vẽ của pose.
        var borderColors: [[UInt8]: Int] = [:]
        var borderOpaque = 0
        var touches = false
        for y in 0..<art.height {
            for x in 0..<art.width where x == 0 || y == 0 || x == art.width - 1 || y == art.height - 1 {
                let p = art.pixel(x: x, y: y)
                if p.a >= 128 {
                    touches = true
                    borderOpaque += 1
                    borderColors[[p.r, p.g, p.b], default: 0] += 1
                }
            }
        }
        let dominant = borderColors.values.max() ?? 0
        let solid = borderOpaque > 0 && Double(dominant) / Double(borderOpaque) >= 0.9

        var anchorsOK: Bool?
        if part == .body {
            let codes = final.indices.map { final.palette[Int($0)] }
            let nativeCodes = native.indices.map { native.palette[Int($0)] }
            let finalCodes565 = codes.map { TamagoImageData.rgb888To565($0) }
            let nativeCodes565 = nativeCodes.map { TamagoImageData.rgb888To565($0) }
            let markersPresent = HexPalette.markers.allSatisfy { marker in
                (4..<finalCodes565.count).contains { finalCodes565[$0] == marker }
            }
            let controlIntact = (0..<4).allSatisfy { finalCodes565[$0] == nativeCodes565[$0] }
            anchorsOK = markersPresent && controlIntact
        }
        return TemplatePoseCheck(
            part: part, index: index, rebuilt: rebuilt,
            sizeOK: final.width == native.width && final.height == native.height,
            anchorsOK: anchorsOK, touchesBorder: touches, solidBorder: solid,
            paletteCount: final.palette.count, paletteLimit: HexPalette.limit(for: part),
            report: report)
    }

}
