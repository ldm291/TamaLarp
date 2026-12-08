import Foundation

/// Bốn bộ phận của nhân vật (thứ tự trong code gốc: "BMAK").
public enum CharacterPart: String, CaseIterable {
    case body = "B"
    case face = "M"
    case head = "A"
    case back = "K"

    /// Chỉ số phần trong tiền tố tên file (B=0, M=1, A=2, K=3).
    public var fileIndex: Int {
        switch self {
        case .body: return 0
        case .face: return 1
        case .head: return 2
        case .back: return 3
        }
    }

    /// Số ảnh bắt buộc để part được dùng dựng hình (CharacterPartImageCount).
    public var requiredImageCount: Int {
        switch self {
        case .body: return 14
        case .face: return 19
        case .head: return 11
        case .back: return 7
        }
    }

    /// Chỉ số ảnh "nhỏ" 48×40 (CharacterSmallIndices).
    public var smallImageIndex: Int {
        switch self {
        case .body: return 9
        case .face: return 15
        case .head: return 7
        case .back: return 6
        }
    }

    public var displayName: String {
        switch self {
        case .body: return "Body"
        case .face: return "Face"
        case .head: return "Head"
        case .back: return "Back"
        }
    }
}

/// Dữ liệu một bộ phận của một nhân vật: 3 file Offset/Tbl/Char + các ảnh đã giải mã.
public final class CharacterPartData {
    public let part: CharacterPart
    public let characterID: Int
    public var offsetData: Data?
    public var tblJapanese: Data?
    public var tblEnglish: Data?
    public var charData: Data?
    public var images: [TamagoImageData] = []
    public var accessoireOnFront = false

    init(part: CharacterPart, characterID: Int) {
        self.part = part
        self.characterID = characterID
    }

    public func tableData(language: TamagoString.Language) -> Data? {
        language == .english ? tblEnglish : tblJapanese
    }

    /// Ảnh tại chỉ số cho trước, chỉ hợp lệ khi tổng số ảnh khớp đúng số bắt buộc (giống GetCharacterImage).
    public func validImage(at index: Int) -> TamagoImageData? {
        guard images.count == part.requiredImageCount, images.indices.contains(index) else { return nil }
        return images[index]
    }
}

/// Kho assets nhân vật — tương đương `CharacterManager.Load` + `TamagoCharacter.LoadFromFiles`.
///
/// Tên file: `{NN}c{ID:0000}_{Offset|Tbl|Char}_{B|M|A|K}.txt`,
/// NN = chỉ số phần + hằng số loại (Offset=1, Tbl=5, Char=9).
/// Tra cứu không phân biệt hoa/thường vì 24 ID dùng hậu tố `TBL` viết hoa
/// (đọc được trên Windows nhờ hệ file không phân biệt hoa/thường).
public final class CharacterLibrary {
    /// Exclude the malformed Santa body sample that overlaps other composed parts.
    private let excludedCharacterIDs: Set<Int> = [205]
    public private(set) var ids: [Int] = []
    private var parts: [Int: [CharacterPart: CharacterPartData]] = [:]

    public func load(from directory: URL) {
        ids = []
        parts = [:]
        accumulate(from: directory)
    }

    /// Nạp thêm một thư mục nhân vật mà không xoá những gì đã nạp
    /// (dùng cho thư mục nhân vật tuỳ chỉnh của người dùng — tab Custom Character).
    public func loadAdditional(from directory: URL) {
        accumulate(from: directory)
    }

    private func accumulate(from directory: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
        // Ánh xạ tên thường → URL để tra không phân biệt hoa/thường.
        var byLowerName: [String: URL] = [:]
        var foundIDs = Set<Int>()
        for url in files {
            byLowerName[url.lastPathComponent.lowercased()] = url
            let name = url.deletingPathExtension().lastPathComponent
            // ID = 4 ký tự tại vị trí 3..6 (Substring(3,4) trong bản gốc).
            guard name.count >= 7 else { continue }
            let start = name.index(name.startIndex, offsetBy: 3)
            let end = name.index(start, offsetBy: 4)
            if let id = Int(name[start..<end]), !excludedCharacterIDs.contains(id) {
                foundIDs.insert(id)
            }
        }
        ids = Array(Set(ids).union(foundIDs)).sorted()
        for id in foundIDs {
            var dict: [CharacterPart: CharacterPartData] = [:]
            for part in CharacterPart.allCases {
                if let loaded = loadPart(id: id, part: part, byLowerName: byLowerName) {
                    dict[part] = loaded
                }
            }
            if !dict.isEmpty {
                // Thư mục nạp sau ghi đè theo từng part (nhân vật tuỳ chỉnh thay bản cũ).
                parts[id] = (parts[id] ?? [:]).merging(dict) { _, new in new }
            }
        }
    }

    public func part(id: Int, _ part: CharacterPart) -> CharacterPartData? {
        parts[id]?[part]
    }

    public var characterCount: Int { parts.count }

    // MARK: - Nạp một part

    private func fileName(id: Int, part: CharacterPart, type: String, typeConstant: Int) -> String {
        String(format: "%02dc%04d_%@_%@.txt", part.fileIndex + typeConstant, id, type, part.rawValue)
    }

    private func loadPart(id: Int, part: CharacterPart, byLowerName: [String: URL]) -> CharacterPartData? {
        let result = CharacterPartData(part: part, characterID: id)
        func read(_ type: String, _ constant: Int) -> Data? {
            let name = fileName(id: id, part: part, type: type, typeConstant: constant).lowercased()
            guard let url = byLowerName[name] else { return nil }
            return try? Data(contentsOf: url)
        }
        guard let offset = read("Offset", 1) else { return nil }
        result.offsetData = offset
        guard let tbl = read("Tbl", 5) else { return nil }
        result.tblJapanese = tbl
        if part == .body {
            // Chỉ B có biến thể ngôn ngữ: file không hậu tố = JP, thêm "_en" = EN.
            let enName = fileName(id: id, part: part, type: "Tbl", typeConstant: 5)
                .replacingOccurrences(of: "_B.txt", with: "_B_en.txt").lowercased()
            if let url = byLowerName[enName], let data = try? Data(contentsOf: url) {
                result.tblEnglish = data
            }
        }
        if part == .back, tbl.count > 6, tbl[6] != 0 {
            result.accessoireOnFront = true
        }
        guard let char = read("Char", 9) else { return nil }
        result.charData = char
        result.images = CharacterLibrary.decodeCharImages(char, part: part)
        return result
    }

    /// Giải chuỗi khối ảnh TamagoImage nối tiếp trong file Char.
    /// Bước nhảy = size + (size % 4). Gặp ảnh "rỗng" (mọi pixel cùng màu pixel (0,0))
    /// thì dừng nạp — trừ part K và A vẫn nạp tiếp (LoadCharacterPart của bản gốc).
    public static func decodeCharImages(_ char: Data, part: CharacterPart) -> [TamagoImageData] {
        var images: [TamagoImageData] = []
        var offset = 0
        while offset < char.count {
            guard let size = TamagoImageData.headerSize(from: char, at: offset),
                  size > 0, offset + size <= char.count else { break }
            let slice = char.subdata(in: offset..<(offset + size))
            guard let image = TamagoImageData.decode(from: slice) else { break }
            if isImageEmpty(image), part != .back, part != .head { break }
            images.append(image)
            offset += size + (size % 4)
        }
        return images
    }

    /// Ảnh rỗng = mọi pixel cùng màu với pixel (0,0) (sau MakeTransparent trong bản gốc).
    public static func isImageEmpty(_ image: TamagoImageData) -> Bool {
        guard let first = image.indices.first else { return true }
        let firstColor: [UInt8] = first < image.palette.count
            ? [image.palette[Int(first)].r, image.palette[Int(first)].g, image.palette[Int(first)].b]
            : [0, 0, 0]
        for idx in image.indices {
            let c: [UInt8] = idx < image.palette.count
                ? [image.palette[Int(idx)].r, image.palette[Int(idx)].g, image.palette[Int(idx)].b]
                : [0, 0, 0]
            if c != firstColor { return false }
        }
        return true
    }
}
