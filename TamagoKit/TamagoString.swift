import Foundation

/// Chuỗi tên theo bảng mã riêng của Tamagotchi — tương đương `TamagoString.cs`.
///
/// Mỗi ký tự = 2 byte: byte 1 = mã ngôn ngữ (4 = Japanese, 8 = English, 0 = Unknown),
/// byte 2 = chỉ số ký tự = (hàng << 4) | cột trong bảng 16×16 bên dưới.
/// Giải mã dừng ở cặp đầu tiên có byte ngôn ngữ khác 4 và 8.
public struct TamagoString: Equatable {
    public enum Language: UInt8 {
        case unknown = 0
        case japanese = 4
        case english = 8

        public var code: String {
            switch self {
            case .unknown: return "Unknown"
            case .japanese: return "JP"
            case .english: return "EN"
            }
        }
    }

    /// 16 hàng × 16 ký tự — chép nguyên văn từ `TamagoString.TamagoMojis` của bản gốc.
    /// Hàng C (12): 8 ô cuối là ký tự trắng (space) trong code gốc.
    public static let table: [[Character]] = [
        Array("　あいうえおかきくけこさしすせそ"),
        Array("たちつてとなにぬねのはひふへほま"),
        Array("みむめもやゆよらりるれろわをんぁ"),
        Array("ぃぅぇぉっゃゅょがぎぐげござじず"),
        Array("ぜぞだぢづでどばびぶべぼぱぴぷぺ"),
        Array("ぽー～…、。()「」.・!?&○"),
        Array("×┣◎★┳♪┫↑↓→←￥　012"),
        Array("3456789アイウエオカキクケ"),
        Array("コサシスセソタチツテトナニヌネノ"),
        Array("ハヒフヘホマミムメモヤユヨラリル"),
        Array("レロワヲンァィゥェォッャュョガギ"),
        Array("グゲゴザジズゼゾダヂヅデドバビブ"),
        Array("ベボパピプペポヴ        "),
        Array("│┌┐┘└├┬┤┴┼━┃┏┓┛┗"),
        Array("ABCDEFGHIJKLMNOP"),
        Array("QRSTUVWXYZ%-+  \n"),
    ]

    /// Tập ký tự được coi là "tiếng Anh" khi suy ngôn ngữ từ text (bản gốc thiếu chữ J — giữ nguyên).
    public static let englishCharacters = Set("ABCDEFGHIKLMNOPQRSTUVWXYZ !%-+\n0123456789")

    /// Tra ký tự → chỉ số trong bảng (lần xuất hiện đầu tiên thắng).
    /// LƯU Ý: code gốc lặp qua mọi hàng và ghi thêm một cặp cho *mỗi* hàng chứa ký tự
    /// (ký tự space xuất hiện ở 2 hàng sẽ bị ghi 2 lần) — đó là lỗi gốc; bản này dùng
    /// lần xuất hiện đầu tiên, xem README.
    private static let reverseLookup: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for row in 0..<16 {
            for col in 0..<16 {
                let ch = table[row][col]
                if map[ch] == nil {
                    map[ch] = UInt8((row << 4) | col)
                }
            }
        }
        return map
    }()

    public private(set) var ascii: String
    public private(set) var mojis: Data
    public private(set) var language: Language

    public init() {
        ascii = ""
        mojis = Data()
        language = .unknown
    }

    /// Tạo từ chuỗi hiển thị (tương đương `TamagoString(string)` / `SetAscii`):
    /// viết hoa toàn bộ, suy ngôn ngữ, mã hoá thành mojis.
    public init(ascii text: String) {
        let upper = text.uppercased()
        ascii = upper
        language = upper.allSatisfy { TamagoString.englishCharacters.contains($0) } ? .english : .japanese
        mojis = TamagoString.encode(upper, language: language)
    }

    /// Tạo từ dữ liệu mojis thô (tương đương `TamagoString(byte[])` / `SetMojis`).
    public init(mojis raw: Data) {
        mojis = raw
        language = Language(rawValue: raw.first ?? 0) ?? .unknown
        ascii = TamagoString.decode(raw)
    }

    /// Giải mã mojis → chuỗi hiển thị. Dừng ở cặp đầu tiên có byte ngôn ngữ ∉ {4, 8}.
    public static func decode(_ raw: Data) -> String {
        var result = ""
        var i = raw.startIndex
        while i + 1 < raw.endIndex {
            let lang = raw[i]
            guard lang == Language.japanese.rawValue || lang == Language.english.rawValue else { break }
            let idx = raw[raw.index(after: i)]
            result.append(table[Int(idx >> 4)][Int(idx & 0xF)])
            i = raw.index(i, offsetBy: 2)
        }
        return result
    }

    /// Mã hoá chuỗi → mojis. Ký tự không có trong bảng bị bỏ qua lặng lẽ (giống bản gốc).
    public static func encode(_ text: String, language: Language) -> Data {
        var out = Data()
        for ch in text {
            if let idx = reverseLookup[ch] {
                out.append(language.rawValue)
                out.append(idx)
            }
        }
        return out
    }
}
