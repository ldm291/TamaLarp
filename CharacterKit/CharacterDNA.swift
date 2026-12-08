import Foundation

/// Bộ sinh số ngẫu nhiên dùng chung, ngữ nghĩa khớp `System.Random.Next(min, max)`
/// của bản gốc: trả số nguyên trong [min, max).
public struct TamaRNG {
    private var generator = SystemRandomNumberGenerator()

    public init() {}

    public mutating func next(_ range: Range<Int>) -> Int {
        Int.random(in: range, using: &generator)
    }

    public mutating func next(min: Int, max: Int) -> Int {
        next(min..<max)
    }
}

/// Mẫu di truyền 8 byte — tương đương `CharacterDNA.cs`.
public enum CharacterDNA {
    public enum DNAType {
        case marry
        case getCharacter
        case randomDNA
    }

    /// 4 nhóm × 4 mẫu — chép nguyên văn từ `CharacterDNA.DNA_PATTERNS`.
    public static let patterns: [[[UInt8]]] = [
        [
            [0, 1, 10, 11, 8, 9, 2, 3],
            [8, 9, 2, 3, 0, 1, 10, 11],
            [0, 9, 10, 3, 8, 1, 2, 11],
            [8, 1, 2, 11, 0, 9, 10, 3],
        ],
        [
            [0, 1, 10, 11, 12, 9, 6, 3],
            [8, 9, 2, 3, 4, 1, 14, 11],
            [0, 9, 10, 3, 12, 1, 6, 11],
            [8, 1, 2, 11, 4, 9, 14, 3],
        ],
        [
            [0, 1, 10, 11, 12, 1, 2, 11],
            [8, 1, 2, 11, 4, 9, 10, 3],
            [0, 1, 10, 11, 12, 9, 2, 3],
            [8, 9, 2, 3, 4, 1, 10, 11],
        ],
        [
            [0, 9, 10, 3, 8, 1, 6, 11],
            [8, 1, 2, 11, 0, 9, 14, 3],
            [0, 1, 10, 11, 8, 9, 6, 3],
            [8, 9, 2, 3, 0, 1, 14, 11],
        ],
    ]

    /// 14 mẫu E — chép nguyên văn từ `CharacterDNA.DNA_PATTERN_E`.
    /// Trong code gốc nhánh chọn bảng này không bao giờ kích hoạt (biến điều kiện
    /// luôn là 0xFF tại điểm kiểm tra — xem `getDNAPattern`), giữ lại để đối chiếu.
    public static let patternsE: [[UInt8]] = [
        [0, 9, 10, 11, 12, 13, 14, 15],
        [8, 1, 10, 11, 12, 13, 14, 15],
        [8, 9, 2, 11, 12, 13, 14, 15],
        [8, 9, 10, 3, 12, 13, 14, 15],
        [0, 1, 10, 11, 12, 13, 14, 15],
        [0, 9, 2, 11, 12, 13, 14, 15],
        [0, 9, 10, 3, 12, 13, 14, 15],
        [8, 1, 2, 11, 12, 13, 14, 15],
        [8, 2, 10, 3, 12, 13, 14, 15],
        [8, 9, 2, 3, 12, 13, 14, 15],
        [0, 1, 2, 11, 12, 13, 14, 15],
        [0, 1, 10, 3, 12, 13, 14, 15],
        [0, 9, 2, 3, 12, 13, 14, 15],
        [8, 1, 2, 3, 12, 13, 14, 15],
    ]

    /// Tương đương `GetDNAFromType`: trả (giá trị DNA, pattern 8 byte).
    /// - getCharacter: pattern = 8 byte đều bằng 8, giá trị trả về 0xFF.
    /// - randomDNA: 8 byte ngẫu nhiên 0–11, giá trị trả về 0xFF.
    /// - marry: theo `getDNAPattern`.
    public static func dnaFromType(_ type: DNAType, dna: UInt8, rng: inout TamaRNG) -> (value: UInt8, pattern: [UInt8]) {
        switch type {
        case .getCharacter:
            return (0xFF, [UInt8](repeating: 8, count: 8))
        case .randomDNA:
            return (0xFF, (0..<8).map { _ in UInt8(rng.next(0..<12)) })
        case .marry:
            return getDNAPattern(dna: dna, rng: &rng)
        }
    }

    /// Tương đương `GetDNAPattern`. Với `dna` đầu vào của mọi luồng UI (= 0):
    /// rút một số 0–99, chọn nhóm theo phần tư, chọn mẫu trong nhóm theo cùng số đó
    /// (index = num % 10 > 3 ? num % 10 % 3 + 1 : 0) — chép đúng code gốc.
    public static func getDNAPattern(dna: UInt8, rng: inout TamaRNG) -> (value: UInt8, pattern: [UInt8]) {
        var b: UInt8 = 0xFF
        if dna > 1 {
            // Code gốc: b = (b > 3) ? 0xFF : dna - 1 — b đang là 0xFF nên luôn giữ 0xFF,
            // nhánh bảng E dưới đây không bao giờ chạy. Giữ nguyên hành vi.
            b = (b > 3) ? 0xFF : dna - 1
        }
        if b != 0xFF {
            return (b, patternsE[Int(b)])
        }
        let num = rng.next(0..<100)
        let group: Int = num >= 25 ? (num < 50 ? 1 : (num >= 75 ? 3 : 2)) : 0
        var index = 0
        if num % 10 > 3 {
            index = num % 10 % 3 + 1
        }
        return (UInt8(group), patterns[group][index])
    }
}
