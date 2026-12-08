import Foundation

/// Ghi ZIP kiểu "stored" (không nén) — chuyển nguyên văn hàm `zipFiles` trong
/// app.js của Weddingotchi: local header + central directory, cờ UTF-8 (0x0800),
/// version 20, không có trường phụ. Dùng để xuất bộ file nhân vật tuỳ chỉnh
/// (13 file + README + WORKSHOP_INFO) giống định dạng ZIP mẫu ID 244.
public enum ZipWriter {
    public struct Entry {
        public var name: String
        public var data: Data
        public init(name: String, data: Data) {
            self.name = name
            self.data = data
        }
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static func u16(_ v: Int) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]
    }

    private static func u32(_ v: Int) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }

    /// Đóng gói các mục thành một file ZIP hoàn chỉnh.
    public static func zip(entries: [Entry]) -> Data {
        var body = Data()
        var central = Data()
        for entry in entries {
            let nameBytes = [UInt8](entry.name.utf8)
            let crc = crc32(entry.data)
            let size = entry.data.count
            let localOffset = body.count

            var local = Data()
            local.append(contentsOf: u32(0x04034B50))
            local.append(contentsOf: u16(20))       // version needed
            local.append(contentsOf: u16(0x0800))   // cờ UTF-8
            local.append(contentsOf: u16(0))        // method 0 = stored
            local.append(contentsOf: u16(0))        // time
            local.append(contentsOf: u16(0))        // date
            local.append(contentsOf: u32(Int(crc)))
            local.append(contentsOf: u32(size))
            local.append(contentsOf: u32(size))
            local.append(contentsOf: u16(nameBytes.count))
            local.append(contentsOf: u16(0))        // extra length
            local.append(contentsOf: nameBytes)
            body.append(local)
            body.append(entry.data)

            var record = Data()
            record.append(contentsOf: u32(0x02014B50))
            record.append(contentsOf: u16(20))      // version made by
            record.append(contentsOf: u16(20))      // version needed
            record.append(contentsOf: u16(0x0800))
            record.append(contentsOf: u16(0))
            record.append(contentsOf: u16(0))
            record.append(contentsOf: u16(0))
            record.append(contentsOf: u32(Int(crc)))
            record.append(contentsOf: u32(size))
            record.append(contentsOf: u32(size))
            record.append(contentsOf: u16(nameBytes.count))
            record.append(contentsOf: u16(0))        // extra
            record.append(contentsOf: u16(0))        // comment
            record.append(contentsOf: u16(0))        // disk
            record.append(contentsOf: u16(0))        // internal attrs
            record.append(contentsOf: u32(0))        // external attrs
            record.append(contentsOf: u32(localOffset))
            record.append(contentsOf: nameBytes)
            central.append(record)
        }

        var out = body
        let centralStart = out.count
        out.append(central)
        var eocd = Data()
        eocd.append(contentsOf: u32(0x06054B50))
        eocd.append(contentsOf: u16(0))
        eocd.append(contentsOf: u16(0))
        eocd.append(contentsOf: u16(entries.count))
        eocd.append(contentsOf: u16(entries.count))
        eocd.append(contentsOf: u32(central.count))
        eocd.append(contentsOf: u32(centralStart))
        eocd.append(contentsOf: u16(0))
        out.append(eocd)
        return out
    }
}
