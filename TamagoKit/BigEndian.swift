import Foundation

/// Lỗi khi đọc dữ liệu nhị phân (hết dữ liệu / định dạng sai).
public enum BinaryDataError: Error {
    case outOfBounds
    case invalidFormat(String)
}

/// Bộ đọc big-endian — tương đương `BigEndianReader.cs` của bản gốc.
/// Mọi số 16/32/64-bit trong container TAMAGO đều big-endian;
/// riêng chuỗi RealFileName là UTF-16BE.
public struct BigEndianReader {
    public let data: Data
    public private(set) var offset: Int = 0

    public init(_ data: Data) {
        self.data = data
    }

    public var remaining: Int { data.count - offset }

    public mutating func readBytes(_ count: Int) throws -> Data {
        guard count >= 0, offset + count <= data.count else { throw BinaryDataError.outOfBounds }
        let slice = data.subdata(in: offset..<(offset + count))
        offset += count
        return slice
    }

    public mutating func skip(_ count: Int) throws {
        _ = try readBytes(count)
    }

    public mutating func readUInt8() throws -> UInt8 {
        let b = try readBytes(1)
        return b[b.startIndex]
    }

    public mutating func readUInt16() throws -> UInt16 {
        let b = try readBytes(2)
        let i = b.startIndex
        return (UInt16(b[i]) << 8) | UInt16(b[b.index(i, offsetBy: 1)])
    }

    public mutating func readUInt32() throws -> UInt32 {
        let b = try readBytes(4)
        let i = b.startIndex
        return (UInt32(b[i]) << 24) | (UInt32(b[b.index(i, offsetBy: 1)]) << 16)
            | (UInt32(b[b.index(i, offsetBy: 2)]) << 8) | UInt32(b[b.index(i, offsetBy: 3)])
    }

    public mutating func readUInt64() throws -> UInt64 {
        let b = try readBytes(8)
        let i = b.startIndex
        var v: UInt64 = 0
        for k in 0..<8 {
            v = (v << 8) | UInt64(b[b.index(i, offsetBy: k)])
        }
        return v
    }

    /// Đọc chuỗi UTF-16BE có độ dài cố định theo byte (giữ nguyên ký tự NUL đệm;
    /// việc cắt NUL là trách nhiệm của bên gọi, giống bản gốc).
    public mutating func readUTF16BEString(byteCount: Int) throws -> String {
        let raw = try readBytes(byteCount)
        return String(bytes: raw, encoding: .utf16BigEndian) ?? ""
    }

    /// Đọc chuỗi ASCII có độ dài cố định theo byte.
    public mutating func readASCIIString(byteCount: Int) throws -> String {
        let raw = try readBytes(byteCount)
        return String(bytes: raw, encoding: .ascii) ?? ""
    }
}

/// Bộ ghi big-endian — tương đương `BigEndianWriter.cs` của bản gốc.
public struct BigEndianWriter {
    public private(set) var data = Data()

    public init() {}

    public mutating func writeBytes(_ bytes: Data) {
        data.append(bytes)
    }

    public mutating func writeBytes(_ bytes: [UInt8]) {
        data.append(contentsOf: bytes)
    }

    public mutating func writeUInt8(_ v: UInt8) {
        data.append(v)
    }

    public mutating func writeUInt16(_ v: UInt16) {
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8(v & 0xFF))
    }

    public mutating func writeUInt32(_ v: UInt32) {
        data.append(UInt8((v >> 24) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8(v & 0xFF))
    }

    public mutating func writeUInt64(_ v: UInt64) {
        for shift in stride(from: 56, through: 0, by: -8) {
            data.append(UInt8((v >> UInt64(shift)) & 0xFF))
        }
    }

    /// Ghi chuỗi UTF-16BE, cắt ở `maxBytes`, đệm 0 cho đủ `maxBytes` (giống Compile() của Studio).
    public mutating func writeUTF16BEString(_ s: String, maxBytes: Int) {
        var raw = Data(s.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] })
        if raw.count > maxBytes { raw = raw.prefix(maxBytes) }
        data.append(raw)
        if raw.count < maxBytes {
            data.append(Data(count: maxBytes - raw.count))
        }
    }

    /// Ghi chuỗi ASCII, cắt ở `maxBytes`, đệm 0 cho đủ `maxBytes`.
    public mutating func writeASCIIString(_ s: String, maxBytes: Int) {
        var raw = Data(s.utf8.map { $0 < 0x80 ? $0 : UInt8(ascii: "?") })
        if raw.count > maxBytes { raw = raw.prefix(maxBytes) }
        data.append(raw)
        if raw.count < maxBytes {
            data.append(Data(count: maxBytes - raw.count))
        }
    }
}

/// Bộ đọc little-endian — dùng cho gói BLE (BinaryWriter/.NET mặc định LE)
/// và khối dữ liệu nhân vật 32 KiB.
public struct LittleEndianReader {
    public let data: Data
    public private(set) var offset: Int = 0

    public init(_ data: Data) {
        self.data = data
    }

    public mutating func readBytes(_ count: Int) throws -> Data {
        guard count >= 0, offset + count <= data.count else { throw BinaryDataError.outOfBounds }
        let slice = data.subdata(in: offset..<(offset + count))
        offset += count
        return slice
    }

    public mutating func readUInt8() throws -> UInt8 {
        let b = try readBytes(1)
        return b[b.startIndex]
    }

    public mutating func readUInt16() throws -> UInt16 {
        let b = try readBytes(2)
        let i = b.startIndex
        return UInt16(b[i]) | (UInt16(b[b.index(i, offsetBy: 1)]) << 8)
    }

    public mutating func readUInt32() throws -> UInt32 {
        let b = try readBytes(4)
        let i = b.startIndex
        return UInt32(b[i]) | (UInt32(b[b.index(i, offsetBy: 1)]) << 8)
            | (UInt32(b[b.index(i, offsetBy: 2)]) << 16) | (UInt32(b[b.index(i, offsetBy: 3)]) << 24)
    }

    public mutating func readUInt64() throws -> UInt64 {
        let b = try readBytes(8)
        let i = b.startIndex
        var v: UInt64 = 0
        for k in 0..<8 {
            v |= UInt64(b[b.index(i, offsetBy: k)]) << UInt64(8 * k)
        }
        return v
    }
}

/// Bộ ghi little-endian.
public struct LittleEndianWriter {
    public private(set) var data = Data()

    public init() {}

    public mutating func writeBytes(_ bytes: Data) {
        data.append(bytes)
    }

    public mutating func writeBytes(_ bytes: [UInt8]) {
        data.append(contentsOf: bytes)
    }

    public mutating func writeUInt8(_ v: UInt8) {
        data.append(v)
    }

    public mutating func writeUInt16(_ v: UInt16) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
    }

    public mutating func writeUInt32(_ v: UInt32) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 24) & 0xFF))
    }

    public mutating func writeUInt64(_ v: UInt64) {
        for k in 0..<8 {
            data.append(UInt8((v >> UInt64(8 * k)) & 0xFF))
        }
    }

    /// Chép `bytes` vào vị trí tuyệt đối, tự nới đệm 0 nếu cần (giống Array.Copy vào mảng đã cấp phát).
    public mutating func writeBytes(at position: Int, _ bytes: Data) {
        if data.count < position {
            data.append(Data(count: position - data.count))
        }
        let end = position + bytes.count
        if data.count < end {
            data.append(Data(count: end - data.count))
        }
        data.replaceSubrange(position..<end, with: bytes)
    }
}

public extension Data {
    /// Đọc u16 little-endian tại offset tuyệt đối (không an toàn nếu thiếu byte — bên gọi tự đảm bảo).
    func leUInt16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    /// Đọc u32 little-endian tại offset tuyệt đối.
    func leUInt32(at offset: Int) -> UInt32 {
        UInt32(self[offset]) | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16) | (UInt32(self[offset + 3]) << 24)
    }

    /// Đọc u16 big-endian tại offset tuyệt đối.
    func beUInt16(at offset: Int) -> UInt16 {
        (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }
}
