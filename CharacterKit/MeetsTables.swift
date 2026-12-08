import Foundation

/// Dựng bảng Tbl/Offset cho nhân vật tuỳ chỉnh — chuyển nguyên văn `meets-tables.js`
/// của Weddingotchi.
///
/// Hành vi đã đối chiếu với ZIP nhân vật ID 244 do Weddingotchi xuất:
/// - Tbl_B giữ nguyên các byte mặc định (personality), byte 2–3 = 138
///   (personality[2]) — gene ID KHÔNG ghi vào Tbl, chỉ nằm trong tên file;
///   Weddingotchi gọi `build({accessoryFront})` không truyền id.
/// - Tbl_B byte 28 = 1, byte 29 = 0 (EN) / 4 (JP).
/// - Hai câu thoại mặc định "marry me?" @48 và "hello!" @108, mã hoá u16 BE.
/// - Tbl_K = [0,0,205,0,3,3,front,0] với front = 1 khi accessory ở trước.
public enum MeetsTables {
    /// Byte tính cách mặc định (personality) của bản JS.
    public static let defaultPersonality: [UInt8] =
        [0, 0, 138, 0, 1, 2, 0, 5, 9, 0, 0, 0, 1, 0, 0, 0, 4, 5, 50, 15, 40, 70, 60, 7, 22, 0, 0, 0]
    public static let defaultTblM: [UInt8] = [0, 0, 51, 0]
    public static let defaultTblA: [UInt8] = [0, 0, 51, 0, 17, 0, 1, 1, 0, 0, 0, 0]
    public static let defaultTblK: [UInt8] = [0, 0, 205, 0, 3, 3, 0, 0]
    public static let defaultPhrases = ["marry me?", "hello!"]

    /// Mã hoá chữ cho câu thoại: a–z = 0x08E0 + (chữ − 'a'), dấu cách 0x086C,
    /// '?' 0x085D, '!' 0x085C; ghi big-endian, tối đa 30 ký tự.
    public static func encodeText(_ value: String) -> [UInt8] {
        var out: [UInt8] = []
        for ch in value.lowercased().prefix(30) {
            let code: Int
            switch ch {
            case "a"..."z":
                code = 0x08E0 + Int(ch.unicodeScalars.first!.value - 97)
            case " ":
                code = 0x086C
            case "?":
                code = 0x085D
            case "!":
                code = 0x085C
            default:
                continue
            }
            out.append(UInt8((code >> 8) & 0xFF))
            out.append(UInt8(code & 0xFF))
        }
        return out
    }

    /// Tbl_B 228 byte. `id` chỉ được ghi khi người gọi truyền rõ (mặc định nil,
    /// khớp hành vi Weddingotchi: ID sống trong tên file, không trong Tbl).
    public static func tblB(language: TamagoString.Language, id: Int? = nil,
                            personality: [UInt8] = defaultPersonality,
                            phrases: [String] = defaultPhrases) -> Data {
        var b = [UInt8](repeating: 0, count: 228)
        for (i, v) in personality.prefix(b.count).enumerated() { b[i] = v }
        if let id {
            b[2] = UInt8(id & 0xFF)
            b[3] = UInt8((id >> 8) & 0xFF)
        }
        b[28] = 1
        b[29] = language == .japanese ? 4 : 0
        for (i, phrase) in phrases.enumerated() {
            let encoded = encodeText(phrase)
            let at = 48 + i * 60
            for (j, v) in encoded.enumerated() where at + j < b.count {
                b[at + j] = v
            }
        }
        return Data(b)
    }

    /// Bảng nhỏ (Tbl_M/Tbl_A/Tbl_K): sao chép mặc định, ghi id khi được truyền.
    public static func small(_ defaults: [UInt8], id: Int? = nil) -> Data {
        var b = defaults
        if let id, b.count >= 4 {
            b[2] = UInt8(id & 0xFF)
            b[3] = UInt8((id >> 8) & 0xFF)
        }
        return Data(b)
    }

    /// File Offset khởi tạo: COUNT u32 LE, mục đầu = vị trí vùng Char của part
    /// trong khối 32 KB (BASE của meets-protocol.js: B 1024, M 14416, A 21248,
    /// K 29184 — đã đối chiếu ZIP mẫu 244: mục đầu của Offset_B đúng là 1024),
    /// còn lại 0. (Ứng dụng ghi đè các mục khi đóng gói Char — như `packPart`.)
    public static func offsets(for part: CharacterPart) -> Data {
        var out = [UInt8](repeating: 0, count: part.requiredImageCount * 4)
        let base = CharacterBuilder.regionOffsets[part]!.char
        out[0] = UInt8(base & 0xFF)
        out[1] = UInt8((base >> 8) & 0xFF)
        out[2] = UInt8((base >> 16) & 0xFF)
        out[3] = UInt8((base >> 24) & 0xFF)
        return Data(out)
    }

    /// Bộ 9 file bảng (Tbl ×5 + Offset ×4) cho một nhân vật tuỳ chỉnh.
    public static func build(accessoryFront: Bool, id: Int? = nil,
                             personality: [UInt8] = defaultPersonality,
                             phrases: [String] = defaultPhrases) -> [String: Data] {
        var tblK = defaultTblK
        tblK[6] = accessoryFront ? 1 : 0
        return [
            "Tbl_B": tblB(language: .japanese, id: id, personality: personality, phrases: phrases),
            "Tbl_B_en": tblB(language: .english, id: id, personality: personality, phrases: phrases),
            "Tbl_M": small(defaultTblM, id: id),
            "Tbl_A": small(defaultTblA, id: id),
            "Tbl_K": small(tblK, id: id),
            "Offset_B": offsets(for: .body),
            "Offset_M": offsets(for: .face),
            "Offset_A": offsets(for: .head),
            "Offset_K": offsets(for: .back),
        ]
    }
}
