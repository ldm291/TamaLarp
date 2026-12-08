import Foundation

/// Thư viện vật phẩm — tương đương `TamagoManager.cs`:
/// quét thư mục items theo ngôn ngữ (en/jp), parse mọi file *.txt,
/// khử trùng theo (vân tay SHA-256, Destination, Language, ID).
public final class TamagoManager {
    public struct Entry {
        public let file: TamagoFile
        public let language: TamagoString.Language
        public let url: URL
        public var fingerprint: UInt64 { file.fingerprint }
        /// Ảnh đại diện (ảnh đầu tiên trong container).
        public var thumbnail: TamagoImageData? { file.images.first }
        public var displayName: String { file.itemName.ascii }
        public var priceText: String { file.itemPrice == 0 ? "FREE" : "\(file.itemPrice) GP" }
    }

    public private(set) var entries: [Entry] = []

    /// Nạp thư mục items gốc (chứa hai thư mục con en/ và jp/).
    public func loadItems(from itemsDirectory: URL) {
        entries = []
        loadItems(from: itemsDirectory.appendingPathComponent("en", isDirectory: true), language: .english)
        loadItems(from: itemsDirectory.appendingPathComponent("jp", isDirectory: true), language: .japanese)
    }

    public func loadAdditionalItems(from directory: URL, language: TamagoString.Language = .english) {
        loadItems(from: directory, language: language)
    }

    private func loadItems(from directory: URL, language: TamagoString.Language) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where url.pathExtension.lowercased() == "txt" {
            guard let data = try? Data(contentsOf: url),
                  let file = TamagoFile.parse(data) else { continue }
            let duplicate = entries.contains {
                $0.fingerprint == file.fingerprint && $0.file.destination == file.destination
                    && $0.language == language && $0.file.id == file.id
            }
            if !duplicate { entries.append(Entry(file: file, language: language, url: url)) }
        }
    }

    public func entries(language: TamagoString.Language, type: TamagoType) -> [Entry] {
        entries.filter { $0.language == language && $0.file.itemType == type }
    }

    public func entry(byFingerprint fingerprint: UInt64) -> Entry? {
        entries.first { $0.fingerprint == fingerprint }
    }

    public var totalCount: Int { entries.count }
}
