import Foundation

/// Đối tượng "người đến thăm" — tương đương `TamagoVisit.cs`.
/// Các giá trị mặc định chép đúng bản gốc: Username "TAMA", Generation 2,
/// Growth 4, Birthday 257, Twins 0, Unknown1/Unknown2 = 0.
public struct TamagoVisit {
    public var sex: UInt8
    public var username = TamagoString(ascii: "TAMA")
    public var randomID1: UInt16
    public var randomID2: UInt16
    /// ID bộ phận thân (B) của nhân vật được tạo — bản gốc truyền qua phép ép (byte).
    public var id: UInt16
    public var generation: UInt16 = 2
    public var growth: UInt8 = 4
    public var twins: UInt8 = 0
    public var birthday: UInt16 = 257
    public var unknown1: UInt16 = 0
    public var unknown2: UInt16 = 0
    public var dna: UInt8
    public var dnaPattern: [UInt8]
    /// 3 byte màu nhân vật (chỉ số palette của B, A, K).
    public var paletteColor: [UInt8]

    public init(sex: UInt8, id: UInt16, randomID1: UInt16, randomID2: UInt16,
                dnaValue: UInt8, dnaPattern: [UInt8], paletteColor: [UInt8]) {
        self.sex = sex
        self.id = id
        self.randomID1 = randomID1
        self.randomID2 = randomID2
        self.dna = dnaValue
        self.dnaPattern = dnaPattern
        self.paletteColor = paletteColor
    }

    /// Khối CharacterInformation 140 byte, little-endian (`CreateCharacterInformation`):
    /// u32 1, u32 1, u32 128, u16 Sex, u16 3, 64 byte 0, u16 Birthday, u16 Generation,
    /// tên mojis 18 byte, u16 0, tên mojis 18 byte, u16 Twins — ghi 124 byte đầu, còn lại 0.
    public func createCharacterInformation() -> Data {
        var w = LittleEndianWriter()
        w.writeUInt32(1)
        w.writeUInt32(1)
        w.writeUInt32(128)
        w.writeUInt16(UInt16(sex))
        w.writeUInt16(3)
        w.writeBytes(Data(count: 64))
        w.writeUInt16(birthday)
        w.writeUInt16(generation)
        var name = Data(username.mojis.prefix(18))
        if name.count < 18 { name.append(Data(count: 18 - name.count)) }
        w.writeBytes(name)
        w.writeUInt16(0)
        w.writeBytes(name)
        w.writeUInt16(UInt16(twins))
        var out = w.data
        if out.count < 140 { out.append(Data(count: 140 - out.count)) }
        return out
    }

    /// Khối ParentImages 6.156 byte, little-endian (`CreateParentImages`):
    /// u32 8, u32 1, u32 6144, rồi 2 khe 3.072 byte chứa ImageBuffer của cha/mẹ.
    public static func createParentImages(left: TamagoImageData, right: TamagoImageData) -> Data {
        var w = LittleEndianWriter()
        w.writeUInt32(8)
        w.writeUInt32(1)
        w.writeUInt32(6144)
        for parent in [left, right] {
            var slot = Data(count: 3072)
            let copy = min(parent.imageBuffer.count, 3072)
            slot.replaceSubrange(0..<copy, with: parent.imageBuffer.prefix(copy))
            w.writeBytes(slot)
        }
        return w.data
    }
}

/// Ghép khối nhân vật 32 KiB và các tiện ích tạo nhân vật ngẫu nhiên —
/// tương đương phần tương ứng của `CharacterManager.cs`.
public enum CharacterBuilder {
    /// 16 byte header của khối 32 KiB: 4 × u32 LE = {256, 484, 488, 500}.
    public static let offsetTableHeader: [UInt8] = [
        0, 1, 0, 0, 228, 1, 0, 0, 232, 1, 0, 0, 244, 1, 0, 0,
    ]

    /// (offset của Offset, của Tbl, của Char) cho từng part theo thứ tự B, M, A, K.
    public static let regionOffsets: [CharacterPart: (offset: Int, tbl: Int, char: Int)] = [
        .body: (16, 256, 1024),
        .face: (72, 484, 14416),
        .head: (148, 488, 21248),
        .back: (192, 500, 29184),
    ]

    /// Dựng khối dữ liệu nhân vật 32.768 byte (`ComposeCharacterData`).
    /// Tbl của B lấy theo ngôn ngữ đã chọn, ba part còn lại luôn lấy bản Japanese;
    /// byte tại 256+6 (Tbl_B + 6) bị ghi đè bằng giới tính. Thiếu bất kỳ khối nào → nil.
    public static func composeCharacterData(
        library: CharacterLibrary,
        sex: UInt8,
        bodyID: Int, faceID: Int, headID: Int, backID: Int,
        language: TamagoString.Language
    ) -> Data? {
        var block = Data(count: 32768)
        block.replaceSubrange(0..<16, with: offsetTableHeader)
        let selection: [(CharacterPart, Int)] = [
            (.body, bodyID), (.face, faceID), (.head, headID), (.back, backID),
        ]
        for (part, charID) in selection {
            guard let partData = library.part(id: charID, part),
                  let offsetData = partData.offsetData,
                  let charData = partData.charData,
                  let tblData = part == .body ? partData.tableData(language: language) : partData.tblJapanese,
                  let region = regionOffsets[part] else { return nil }
            block.replaceSubrange(region.offset..<(region.offset + offsetData.count), with: offsetData)
            block.replaceSubrange(region.tbl..<(region.tbl + tblData.count), with: tblData)
            block.replaceSubrange(region.char..<(region.char + charData.count), with: charData)
            if part == .body {
                block[region.tbl + 6] = sex
            }
        }
        return block
    }

    // MARK: - Ngẫu nhiên (CreateRandomCharacter / CreateSemiRandomCharacter)

    /// ID part ngẫu nhiên: rút chỉ số trong [0, số nhân vật − 1) như bản gốc
    /// (Next(0, Count-1) — nhân vật cuối danh sách không bao giờ được chọn, giữ nguyên hành vi);
    /// part không có ảnh thì trả 16.
    public static func randomPartID(part: CharacterPart, library: CharacterLibrary, rng: inout TamaRNG) -> Int {
        let allIDs = library.ids
        guard allIDs.count > 1 else { return allIDs.first ?? 16 }
        let candidate = allIDs[rng.next(0..<(allIDs.count - 1))]
        guard let partData = library.part(id: candidate, part), !partData.images.isEmpty else { return 16 }
        return candidate
    }

    /// Nhân vật ngẫu nhiên hoàn toàn: mỗi part một ID ngẫu nhiên + palette ngẫu nhiên 0–11
    /// (Next(0, ColorPallets.Count - 1) — palette tham chiếu 12 không bao giờ được chọn).
    public static func createRandomCharacter(
        library: CharacterLibrary, rng: inout TamaRNG
    ) -> [CharacterPart: (id: Int, palette: Int)] {
        var result: [CharacterPart: (id: Int, palette: Int)] = [:]
        for part in CharacterPart.allCases {
            result[part] = (randomPartID(part: part, library: library, rng: &rng), rng.next(0..<12))
        }
        return result
    }

    /// Nhân vật bán ngẫu nhiên từ một cơ sở + tỉ lệ giữ lại từng part
    /// (`CreateSemiRandomCharacter` — cơ chế trộn của "cha mẹ giả").
    public static func createSemiRandomCharacter(
        base: [CharacterPart: (id: Int, palette: Int)],
        chances: [CharacterPart: (id: Int, palette: Int)],
        library: CharacterLibrary, rng: inout TamaRNG
    ) -> [CharacterPart: (id: Int, palette: Int)] {
        var result = base
        for part in CharacterPart.allCases {
            var candidateID = randomPartID(part: part, library: library, rng: &rng)
            var candidatePalette = rng.next(0..<12)
            if rng.next(30..<100) > (chances[part]?.id ?? 0) {
                candidateID = base[part]?.id ?? candidateID
            }
            if rng.next(30..<100) > (chances[part]?.palette ?? 0) {
                candidatePalette = base[part]?.palette ?? candidatePalette
            }
            result[part] = (candidateID, candidatePalette)
        }
        return result
    }
}
