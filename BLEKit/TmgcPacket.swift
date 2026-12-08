import Foundation

/// Gói tin BLETmgcPacket — tương đương `BLETmgcPacket.cs`.
/// Mọi số trong gói đều little-endian. Gói luôn zero-fill trước khi ghi;
/// checksum = tổng 16-bit của mọi byte trong gói, ghi LE ở 2 byte cuối.
public struct TmgcPacket {
    public enum Operand: UInt8 {
        case visit = 20
        case back = 21
        case marriage = 22
        case item = 23
    }

    public enum Command: UInt8 {
        case start = 0
        case visit = 52
        case back = 54
        case marriage = 56
        case item = 58
    }

    /// Dữ liệu riêng của gói Marriage (SetMarriage trong bản gốc).
    public struct MarriagePayload {
        public var visit: TamagoVisit
        /// Khối nhân vật 32.768 byte.
        public var characterData: Data
        /// 3 byte màu nhân vật (ghi tại offset 66).
        public var characterColors: [UInt8]
        /// Khối CharacterInformation 140 byte (TamagoVisit.createCharacterInformation).
        public var characterInformation: Data
        /// Khối ParentImages 6.156 byte (TamagoVisit.createParentImages).
        public var parentImages: Data
        /// Pattern DNA của chế độ người dùng chọn — ghi tại offset 165.
        public var dnaPattern: [UInt8]
        /// Giới tính nhân vật được tạo — ghi tại offset 161.
        public var sex: UInt8
        /// Giá trị DNA của chế độ người dùng chọn — ghi tại CẢ offset 160 và 173
        /// (chép đúng Compile() gốc: cả hai vị trí đều ghi _MarriageDNAValue;
        /// spec-ble §4.4 mô tả offset 160 là visitData.DNA nhưng code thực tế
        /// ghi _MarriageDNAValue — theo code).
        public var dnaValue: UInt8
        public var bKind: UInt8 = 0
        public var pKind: UInt8 = 0

        public init(visit: TamagoVisit, characterData: Data, characterColors: [UInt8],
                    characterInformation: Data, parentImages: Data,
                    dnaPattern: [UInt8], sex: UInt8, dnaValue: UInt8,
                    bKind: UInt8 = 0, pKind: UInt8 = 0) {
            self.visit = visit
            self.characterData = characterData
            self.characterColors = characterColors
            self.characterInformation = characterInformation
            self.parentImages = parentImages
            self.dnaPattern = dnaPattern
            self.sex = sex
            self.dnaValue = dnaValue
            self.bKind = bKind
            self.pKind = pKind
        }
    }

    public static let codeTamago: [UInt8] = [84, 65, 77, 65, 71, 79] // "TAMAGO"
    /// Khối bảo mật tĩnh 8 byte tại offset 82 — hằng số sao chép nguyên văn, ý nghĩa phía máy chưa rõ.
    public static let codeSecurity: [UInt8] = [124, 104, 72, 151, 117, 166, 78, 153]
    public static let codeFormat: [UInt8] = [0, 0, 0, 0, 16, 0, 1, 4]
    /// CodeVersion = 0x22 trong bản gốc chỉ khai báo, Compile() không ghi — offset 77 luôn là 0.

    public var operand: Operand
    public var command: Command
    public var gotchiPoints: UInt32 = 0
    public var itemData: Data?
    public var marriage: MarriagePayload?

    public init(operand: Operand, command: Command) {
        self.operand = operand
        self.command = command
    }

    /// Tổng độ dài gói: mặc định 258; có item = itemLength + 274; Marriage = 39.334.
    public var size: Int {
        if marriage != nil { return 39334 }
        if let itemData { return itemData.count + 274 }
        return 258
    }

    /// Dựng gói (Compile). Trình tự ghi chép đúng từng trường của bản gốc.
    public func compile() -> Data {
        var w = LittleEndianWriter()
        w.writeBytes(TmgcPacket.codeTamago)
        if let m = marriage {
            w.writeBytes([UInt8](repeating: 0, count: 60))
            w.writeBytes(Array(m.characterColors.prefix(3)))
            w.writeBytes([UInt8](repeating: 0, count: 3))
        } else {
            w.writeBytes([UInt8](repeating: 0, count: 66))
        }
        w.writeUInt32(UInt32(size))            // offset 72: tổng độ dài
        w.writeUInt8(operand.rawValue)         // offset 76
        w.writeUInt8(0)                        // offset 77 (Version — luôn 0)
        w.writeUInt32(0)                       // offset 78
        w.writeBytes(TmgcPacket.codeSecurity)  // offset 82
        w.writeUInt32(0)                       // offset 90
        w.writeUInt8(command.rawValue)         // offset 94

        if let m = marriage {
            writeVisitBlock(m, to: &w)
        } else {
            w.writeBytes([UInt8](repeating: 0, count: 92))
        }

        // Offset 187: Gotchi Points.
        if gotchiPoints != 0 {
            w.writeUInt8(3)
            w.writeUInt32(gotchiPoints)
        } else {
            w.writeBytes([UInt8](repeating: 0, count: 5))
        }
        // Offset 192.
        if marriage != nil {
            w.writeBytes([UInt8](repeating: 0, count: 12))
            w.writeUInt32(256)
            w.writeUInt32(33036)
        } else {
            w.writeBytes([UInt8](repeating: 0, count: 20))
        }
        // Offset 212.
        if itemData != nil {
            w.writeUInt32(256)
            w.writeBytes([UInt8](repeating: 0, count: 20))
        } else {
            w.writeBytes([UInt8](repeating: 0, count: 24))
        }
        // Offset 236.
        if marriage != nil {
            w.writeUInt32(33176)
            w.writeBytes([UInt8](repeating: 0, count: 8))
        } else {
            w.writeBytes([UInt8](repeating: 0, count: 12))
        }
        // Offset 248: CodeFormat.
        w.writeBytes(TmgcPacket.codeFormat)

        // Payload từ offset 256.
        if let itemData {
            w.writeUInt32(2)
            w.writeUInt32(1)
            w.writeUInt32(UInt32(itemData.count))
            w.writeBytes(itemData)
            w.writeUInt32(0)
        } else if let m = marriage {
            w.writeUInt32(0)
            w.writeUInt32(1)
            w.writeUInt32(32768)
            w.writeBytes(m.characterData.prefix(32768))
            w.writeBytes(m.characterInformation)
            w.writeBytes(m.parentImages)
        }

        var packet = w.data
        // Đệm 0 cho đủ kích thước khai báo (gói gốc được cấp phát trước rồi ghi đè).
        if packet.count < size { packet.append(Data(count: size - packet.count)) }
        let checksum = TmgcPacket.checksum16(of: packet)
        packet[size - 2] = UInt8(checksum & 0xFF)
        packet[size - 1] = UInt8((checksum >> 8) & 0xFF)
        return packet
    }

    private func writeVisitBlock(_ m: MarriagePayload, to w: inout LittleEndianWriter) {
        let v = m.visit
        w.writeUInt8(v.sex)                                            // 95
        var name = Data(v.username.mojis.prefix(16))
        if name.count < 16 { name.append(Data(count: 16 - name.count)) }
        w.writeBytes(name)                                             // 96–111
        w.writeUInt16(0)                                               // 112
        w.writeUInt16(v.randomID1)                                     // 114
        w.writeUInt16(v.id)                                            // 116
        w.writeBytes([UInt8](repeating: 0, count: 3))                  // 118
        w.writeUInt8(0)                                                // 121
        w.writeUInt16(v.generation)                                    // 122
        w.writeUInt8(v.growth)                                         // 124
        w.writeBytes([UInt8](repeating: 0, count: 6))                  // 125
        w.writeUInt8(v.twins)                                          // 131
        w.writeUInt16(v.unknown1)                                      // 132
        w.writeUInt16(v.unknown2)                                      // 134
        w.writeUInt8(m.bKind)                                          // 136
        w.writeUInt8(m.pKind)                                          // 137
        w.writeUInt16(v.birthday)                                      // 138
        w.writeUInt16(0)                                               // 140
        w.writeUInt16(v.randomID2)                                     // 142
        w.writeBytes([UInt8](repeating: 0, count: 8))                  // 144
        w.writeBytes(Array(v.dnaPattern.prefix(8)))                    // 152: pattern "Marry" của visit
        w.writeUInt8(m.dnaValue)                                       // 160
        w.writeUInt8(m.sex)                                            // 161
        w.writeBytes(Array(v.paletteColor.prefix(3)))                  // 162
        w.writeBytes(Array(m.dnaPattern.prefix(8)))                    // 165: pattern chế độ người dùng chọn
        w.writeUInt8(m.dnaValue)                                       // 173
        w.writeBytes([UInt8](repeating: 0, count: 13))                 // 174
    }

    /// Checksum gói: tổng cộng dồn 16-bit của mọi byte (khi tính, 2 byte cuối đang bằng 0).
    public static func checksum16(of data: Data) -> UInt16 {
        var sum: UInt16 = 0
        for b in data { sum = sum &+ UInt16(b) }
        return sum
    }
}
