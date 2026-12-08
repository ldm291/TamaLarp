import Foundation
import CryptoKit

/// Mã đích (u32 BE tại offset 0x4E). Tên chính theo bản Meets Studio;
/// bản MyMeets gọi 4 mã Food ngược lại (Restaurant ↔ Storage) — mâu thuẫn nhãn
/// giữa hai app gốc, không xác định được phía đúng (xem spec-data §2.2).
public enum TamagoDestination: UInt32 {
    case storageFood = 2164326657        // 0x81010101 — MyMeets gọi là RestaurantFood
    case storageDessert = 2164326658     // 0x81010102 — MyMeets gọi là RestaurantDessert
    case restaurantFood = 2164326913     // 0x81010201 — MyMeets gọi là StorageFood
    case restaurantDessert = 2164329730  // 0x81010D02 — MyMeets gọi là StorageDessert
    case accessoire = 2164405248         // 0x81023400
    case accessoireShop = 2164405504     // 0x81023500
    case item = 2164533761               // 0x81042A01
    case wallpaper = 2164727552          // 0x81071F00
    case station = 2483177218            // 0x94024702
    case gameCenter = 2483182337         // 0x94025B01
    case unknown = 0

    /// Kích thước unknown block sau header; nil = không có (Station/GameCenter dùng payload riêng).
    public var unknownBlockSize: Int? {
        switch self {
        case .wallpaper, .item, .storageFood, .storageDessert, .restaurantFood, .restaurantDessert:
            return 388
        case .accessoire, .accessoireShop:
            return 1350
        case .station, .gameCenter, .unknown:
            return nil
        }
    }

    /// Tiền tố tên file theo quy ước Studio (gh = món chính, oy = tráng miệng, bg, as, ac, ode, gm).
    public var filePrefix: String {
        switch self {
        case .storageFood, .restaurantFood: return "gh"
        case .storageDessert, .restaurantDessert: return "oy"
        case .accessoire, .accessoireShop: return "ac"
        case .item: return "as"
        case .wallpaper: return "bg"
        case .station: return "ode"
        case .gameCenter: return "gm"
        case .unknown: return ""
        }
    }
}

public enum TamagoType: UInt8 {
    case none = 0
    case wallpaper = 1
    case food = 2
    case item = 3
    case accessoire = 4
    case stations = 5
    case games = 6

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .wallpaper: return "Wallpaper"
        case .food: return "Food"
        case .item: return "Items"
        case .accessoire: return "Accessories"
        case .stations: return "Stations"
        case .games: return "Games"
        }
    }
}

/// Container TAMAGO của vật phẩm — tương đương `TamagoFile.cs` (cả hai app gốc).
///
/// Header 124 byte big-endian, sau đó unknown block (theo Destination),
/// bảng ảnh (u16 BE số ảnh; mỗi ảnh: u16 BE độ dài + khối TamagoImage),
/// cuối file là checksum u16 BE = tổng mọi byte trước nó mod 65536.
public struct TamagoFile {
    public static let magic = "TAMAGO"
    public static let headerSize = 124

    public var language: TamagoString.Language = .japanese
    public var itemType: TamagoType = .none
    public var realFileName: String = ""
    public var realFileSize: UInt32 = 0
    public var tamagoFileName: String = ""
    public var tamagoFileSize: UInt32 = 0
    public var romVersion: UInt16 = 0x0301
    public var destination: TamagoDestination = .unknown
    public var signature: UInt64 = 0
    public var id: UInt16 = 0
    public var itemName = TamagoString()
    public var itemPrice: UInt16 = 0
    public var animationID: UInt8 = 0
    public var effectHunger: UInt8 = 0
    public var effectHappiness: UInt8 = 0
    public var images: [TamagoImageData] = []

    /// Dữ liệu thô của file đã nạp (GetData() của bản gốc).
    public private(set) var rawData: Data?
    /// Unknown block đọc được khi parse (giữ lại để compile bảo toàn file chính hãng).
    public var unknownBlock: Data?
    /// Payload riêng sau header của Station/GameCenter (cả hai app gốc đều không giải mã).
    public var opaquePayload: Data?

    public init() {}

    // MARK: - Parse (Load)

    /// Nạp container từ dữ liệu. Trả nil nếu file < 120 byte hoặc sai magic (giống bản gốc).
    public static func parse(_ raw: Data) -> TamagoFile? {
        guard raw.count >= 120 else { return nil }
        var reader = BigEndianReader(raw)
        do {
            let magicBytes = try reader.readBytes(6)
            guard String(bytes: magicBytes, encoding: .ascii) == magic else { return nil }
            var file = TamagoFile()
            file.rawData = raw
            file.realFileName = try reader.readUTF16BEString(byteCount: 42)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            file.realFileSize = try reader.readUInt32()
            file.tamagoFileName = try reader.readASCIIString(byteCount: 20)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            file.tamagoFileSize = try reader.readUInt32()
            file.romVersion = try reader.readUInt16()
            file.destination = TamagoDestination(rawValue: try reader.readUInt32()) ?? .unknown
            file.signature = try reader.readUInt64()
            file.id = try reader.readUInt16()
            _ = try reader.readUInt16() // dự trữ
            let nameRaw = try reader.readBytes(24)
            file.language = TamagoString.Language(rawValue: nameRaw.first ?? 0) ?? .unknown
            file.itemName = TamagoString(mojis: nameRaw)
            file.itemPrice = try reader.readUInt16()
            file.animationID = try reader.readUInt8()
            _ = try reader.readUInt8() // byte dự trữ (file chính hãng = AnimationID)
            file.effectHunger = try reader.readUInt8()
            file.effectHappiness = try reader.readUInt8()

            switch file.destination {
            case .wallpaper: file.itemType = .wallpaper
            case .accessoire, .accessoireShop: file.itemType = .accessoire
            case .storageFood, .storageDessert, .restaurantFood, .restaurantDessert: file.itemType = .food
            case .item: file.itemType = .item
            case .gameCenter:
                file.itemType = .games
                file.opaquePayload = raw.subdata(in: headerSize..<raw.count)
                return file
            case .station:
                file.itemType = .stations
                file.opaquePayload = raw.subdata(in: headerSize..<raw.count)
                return file
            case .unknown:
                file.itemType = .none
                return file
            }

            if let blockSize = file.destination.unknownBlockSize {
                file.unknownBlock = try reader.readBytes(blockSize)
            }
            let count = try reader.readUInt16()
            for _ in 0..<count {
                let length = try reader.readUInt16()
                let imageData = try reader.readBytes(Int(length))
                if let image = TamagoImageData.decode(from: imageData) {
                    file.images.append(image)
                }
            }
            return file
        } catch {
            return nil
        }
    }

    // MARK: - Compile (bản đúng)

    /// Dựng lại container từ các trường — bản compile ĐÚNG:
    /// ghi AnimationID vào cả offset 120 và 121 như file chính hãng và bản Studio
    /// (bản MyMeets quên ghi, lệch 2 byte — lỗi gốc, không lặp lại).
    /// Unknown block: ưu tiên khối đã parse được; nếu chưa có thì Wallpaper điền 0x03
    /// (quy ước file tg19, khớp bg50000.txt), các loại khác điền 0.
    public func compile() -> Data {
        // Station/GameCenter: header + payload nguyên văn (hai app gốc không tạo loại này).
        if let payload = opaquePayload, destination == .station || destination == .gameCenter {
            var w = BigEndianWriter()
            writeHeader(to: &w, totalSize: UInt32(Self.headerSize + payload.count))
            w.writeBytes(payload)
            return w.data
        }
        let unknownSize = destination.unknownBlockSize ?? 0
        var total = Self.headerSize + unknownSize + 2 + 2 // header + unknown + số ảnh + checksum
        for image in images { total += 2 + image.imageBuffer.count }

        var w = BigEndianWriter()
        writeHeader(to: &w, totalSize: UInt32(total))
        if unknownSize > 0 {
            if let stored = unknownBlock, stored.count == unknownSize {
                w.writeBytes(stored)
            } else if destination == .wallpaper {
                w.writeBytes(Data(repeating: 0x03, count: unknownSize))
            } else {
                w.writeBytes(Data(count: unknownSize))
            }
        }
        w.writeUInt16(UInt16(images.count))
        for image in images {
            w.writeUInt16(UInt16(image.imageBuffer.count))
            w.writeBytes(image.imageBuffer)
        }
        let body = w.data
        let checksum = TamagoFile.checksum16(of: body)
        var out = body
        out.append(UInt8(checksum >> 8))
        out.append(UInt8(checksum & 0xFF))
        return out
    }

    private func writeHeader(to w: inout BigEndianWriter, totalSize: UInt32) {
        w.writeBytes(Data(TamagoFile.magic.utf8))
        w.writeUTF16BEString(realFileName, maxBytes: 42)
        w.writeUInt32(totalSize) // RealFileSize — Studio Compile gán bằng kích thước thật
        w.writeASCIIString(tamagoFileName, maxBytes: 20)
        w.writeUInt32(totalSize) // TamagoFileSize
        w.writeUInt16(romVersion)
        w.writeUInt32(destination.rawValue)
        w.writeUInt64(signature)
        w.writeUInt16(id)
        w.writeUInt16(0) // dự trữ
        var mojis = itemName.mojis
        if mojis.count > 24 { mojis = mojis.prefix(24) }
        w.writeBytes(mojis)
        if mojis.count < 24 { w.writeBytes(Data(count: 24 - mojis.count)) }
        w.writeUInt16(itemPrice)
        w.writeUInt8(animationID)
        w.writeUInt8(animationID) // byte dự trữ = AnimationID (khớp file chính hãng)
        w.writeUInt8(effectHunger)
        w.writeUInt8(effectHappiness)
    }

    // MARK: - Checksum & vân tay

    /// Checksum đuôi file: tổng (mod 65536) của mọi byte đứng trước nó.
    public static func checksum16(of data: Data) -> UInt16 {
        var sum: UInt16 = 0
        for b in data { sum = sum &+ UInt16(b) }
        return sum
    }

    /// Kiểm tra checksum đuôi của dữ liệu file thô.
    public static func verifyTrailingChecksum(_ raw: Data) -> Bool {
        guard raw.count >= 2 else { return false }
        let stored = raw.beUInt16(at: raw.count - 2)
        return stored == checksum16(of: raw.prefix(raw.count - 2))
    }

    /// Thuộc tính `Checksum` của bản gốc: 8 byte đầu của SHA-256 toàn file, đọc LE thành u64.
    /// CHỈ là vân tay nhận diện file .tamago (khử trùng thư viện), không liên quan gói BLE.
    public static func sha256Fingerprint(of data: Data) -> UInt64 {
        let digest = SHA256.hash(data: data)
        var value: UInt64 = 0
        for (i, byte) in digest.prefix(8).enumerated() {
            value |= UInt64(byte) << UInt64(8 * i)
        }
        return value
    }

    /// Vân tay của file này (tính trên rawData đã nạp, hoặc trên bản compile nếu chưa nạp).
    public var fingerprint: UInt64 {
        TamagoFile.sha256Fingerprint(of: rawData ?? compile())
    }

    /// Tên file gợi ý khi Studio xuất: `tg19_<prefix><ID:0000>.txt`.
    public var suggestedExportFileName: String {
        String(format: "tg19_%@%04d.txt", destination.filePrefix, Int(id))
    }
}
