import Foundation

/// Các luồng tính năng ở mức gói tin — tương đương `BLETmgcDevice.SendItem /
/// SendVisit / SendTamagotchiBack / SendMarriage` và phần dựng dữ liệu kết hôn
/// của `BLEMarriageForm.TamaMarry`. Không có retry ở tầng luồng (giống bản gốc):
/// lỗi bước nào thì toàn luồng trả thất bại.
public final class TmgcFlows {
    public let device: TmgcDevice

    public init(device: TmgcDevice) {
        self.device = device
    }

    private func log(_ message: String) {
        device.onLog?(message)
    }

    // MARK: - Gửi vật phẩm + điểm Gotchi (spec-ble §6.1, §6.2)

    public func sendItem(itemData: Data, gotchiPoints: UInt32) async -> Bool {
        log("Sending start message...")
        let start = TmgcPacket(operand: .item, command: .start)
        guard await device.sendFramedMessage(start.compile()) else {
            log("Wasn't able to send start message...")
            return false
        }
        log("Done!")
        log("Waiting for response...")
        guard await device.getResponse() != nil else {
            log("Wasn't able to receive response from the tamagotchi.")
            return false
        }
        log("Received response!")
        log("Sending item data...")
        var packet = TmgcPacket(operand: .item, command: .item)
        packet.itemData = itemData
        packet.gotchiPoints = gotchiPoints
        guard await device.sendFramedMessage(packet.compile()) else {
            log("Wasn't able to send item message...")
            return false
        }
        log("Done!")
        log("Waiting for response...")
        // Bản gốc chỉ chờ cố định 200 ms, KHÔNG chờ xác nhận cuối từ thiết bị.
        try? await Task.sleep(nanoseconds: 200_000_000)
        log("Done!")
        return true
    }

    // MARK: - Thăm (spec-ble §6.3)

    /// Trả về buffer dữ liệu tama khách (buffer trả lời thứ hai), đồng thời đặt device.visitorID.
    public func sendVisit() async -> Data? {
        log("Sending start message...")
        let start = TmgcPacket(operand: .visit, command: .start)
        guard await device.sendFramedMessage(start.compile()) else {
            log("Wasn't able to send start message...")
            return nil
        }
        log("Done!")
        log("Waiting for response...")
        guard let first = await device.getResponse() else {
            log("Wasn't able to receive response from the tamagotchi.")
            return nil
        }
        device.visitorID = TmgcFlows.calculateVisitorID(first)
        log("Received response!")
        log("Sending visit data...")
        let visit = TmgcPacket(operand: .visit, command: .visit)
        guard await device.sendFramedMessage(visit.compile()) else {
            log("Wasn't able to send visit message...")
            return nil
        }
        log("Done!")
        log("Waiting for response...")
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard let second = await device.getResponse() else {
            log("Wasn't able to receive response from the tamagotchi.")
            return nil
        }
        log("Done!")
        return second
    }

    // MARK: - Đưa tama về (spec-ble §6.5)

    public func sendTamagotchiBack() async -> Bool {
        log("Sending start message...")
        let start = TmgcPacket(operand: .back, command: .start)
        guard await device.sendFramedMessage(start.compile()) else {
            log("Wasn't able to send start message...")
            return false
        }
        log("Done!")
        log("Waiting for response...")
        guard await device.getResponse() != nil else {
            log("Wasn't able to receive response from the tamagotchi.")
            return false
        }
        log("Received response!")
        log("Sending back data...")
        let back = TmgcPacket(operand: .back, command: .back)
        guard await device.sendFramedMessage(back.compile()) else {
            log("Wasn't able to send back message...")
            return false
        }
        log("Done!")
        log("Waiting for response...")
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard await device.getResponse() != nil else {
            log("Wasn't able to receive response from the tamagotchi.")
            return false
        }
        log("Done!")
        return true
    }

    // MARK: - Kết hôn (spec-ble §6.4)

    public func sendMarriage(visitorID: UInt64, payload: TmgcPacket.MarriagePayload) async -> Bool {
        log("Sending start message...")
        let start = TmgcPacket(operand: .marriage, command: .start)
        guard await device.sendFramedMessage(start.compile()) else {
            log("Wasn't able to send start message...")
            return false
        }
        log("Done!")
        log("Waiting for response...")
        guard let response = await device.getResponse() else {
            log("Wasn't able to receive response from the tamagotchi.")
            return false
        }
        // Đối chiếu VisitorID — chép đúng điều kiện gốc (CompareTo chỉ trả −1/0/1
        // nên điều kiện hủy < −1 hoặc > 1 không bao giờ kích hoạt; giữ nguyên hành vi).
        let comparison = TmgcFlows.compare(TmgcFlows.calculateVisitorID(response), visitorID)
        if comparison < -1 || comparison > 1 {
            log("The tama you are trying to marry off is not the same you connected with.")
            return false
        }
        log("Sending Marriage data!")
        var packet = TmgcPacket(operand: .marriage, command: .marriage)
        packet.marriage = payload
        guard await device.sendFramedMessage(packet.compile()) else {
            log("Wasn't able to send marriage message...")
            return false
        }
        guard await device.getResponse() != nil else {
            log("Wasn't able to receive response from the tamagotchi.")
            return false
        }
        return true
    }

    /// VisitorID = 8 byte ghép từ các offset 114, 120, 138, 142 của buffer trả lời, đọc LE.
    public static func calculateVisitorID(_ data: Data) -> UInt64 {
        guard data.count >= 144 else { return 0 }
        var value: UInt64 = 0
        for (i, offset) in [114, 120, 138, 142].enumerated() {
            value |= UInt64(data[offset]) << UInt64(16 * i)
            value |= UInt64(data[offset + 1]) << UInt64(16 * i + 8)
        }
        return value
    }

    private static func compare(_ a: UInt64, _ b: UInt64) -> Int {
        a == b ? 0 : (a < b ? -1 : 1)
    }

    // MARK: - Kiểm tra đủ tuổi + dựng payload kết hôn (BLEMarriageForm)

    /// IsCharacterAdult: buffer ≥ 1536 byte; con trỏ u32 tại 204 → u16 tại +14 là ID mặt,
    /// ảnh mặt phải tồn tại và không rỗng; con trỏ u32 tại 208 → u16 tại +14 (tăng trưởng) ≥ 2.
    public static func isCharacterAdult(visitData: Data, library: CharacterLibrary) -> Bool {
        guard visitData.count >= 1536 else { return false }
        let pointer1 = Int(visitData.leUInt32(at: 204))
        guard pointer1 + 16 <= visitData.count else { return false }
        let faceID = Int(visitData.leUInt16(at: pointer1 + 14))
        guard let face = library.part(id: faceID, .face)?.validImage(at: 0) else { return false }
        if CharacterLibrary.isImageEmpty(face) { return false }
        let pointer2 = Int(visitData.leUInt32(at: 208))
        guard pointer2 + 16 <= visitData.count else { return false }
        let growth = visitData.leUInt16(at: pointer2 + 14)
        return growth >= 2
    }

    /// Dựng toàn bộ payload kết hôn từ lựa chọn của người dùng (TamaMarry):
    /// giới tính đối tác = 1 − visitData[95]; pattern chế độ người dùng chọn
    /// (xoá về 0 nếu giới tính đối tác = 0); pattern "Marry" riêng cho visit block;
    /// 2 cha mẹ giả trộn bổ sung (x và 100 − x).
    public static func buildMarriagePayload(
        visitData: Data,
        selection: [CharacterPart: (id: Int, palette: Int)],
        characterColors: [UInt8],
        sex: UInt8,
        language: TamagoString.Language,
        dnaType: CharacterDNA.DNAType,
        library: CharacterLibrary,
        renderer: CharacterRenderer,
        rng: inout TamaRNG
    ) -> TmgcPacket.MarriagePayload? {
        guard visitData.count > 142 else { return nil }
        let partnerSex = UInt8(1 - visitData[95])
        var userDNA = CharacterDNA.dnaFromType(dnaType, dna: 0, rng: &rng)
        if partnerSex == 0 {
            userDNA.pattern = [UInt8](repeating: 0, count: 8)
        }
        let marryDNA = CharacterDNA.dnaFromType(.marry, dna: 0, rng: &rng)
        guard let bodyID = selection[.body]?.id,
              let characterData = CharacterBuilder.composeCharacterData(
                library: library, sex: sex,
                bodyID: bodyID,
                faceID: selection[.face]?.id ?? 0,
                headID: selection[.head]?.id ?? 0,
                backID: selection[.back]?.id ?? 0,
                language: language)
        else { return nil }

        // 7 số ngẫu nhiên cho tỉ lệ trộn cha mẹ — thứ tự rút chép đúng TamaMarry.
        let n1 = rng.next(0..<100), n2 = rng.next(0..<100), n3 = rng.next(0..<100)
        let n4 = rng.next(0..<100), n5 = rng.next(0..<100), n6 = rng.next(0..<100)
        let n7 = rng.next(0..<100)
        let chances1: [CharacterPart: (id: Int, palette: Int)] = [
            .body: (n1, n5), .face: (n3, 0), .head: (n2, n6), .back: (n4, n7),
        ]
        let chances2: [CharacterPart: (id: Int, palette: Int)] = [
            .body: (100 - n1, 100 - n5), .face: (100 - n3, 0),
            .head: (100 - n2, 100 - n6), .back: (100 - n4, 100 - n7),
        ]
        guard let leftParent = renderer.createFakeParent(base: selection, chances: chances1, rng: &rng),
              let rightParent = renderer.createFakeParent(base: selection, chances: chances2, rng: &rng)
        else { return nil }

        let visit = TamagoVisit(
            sex: partnerSex,
            id: UInt16(bodyID & 0xFF),
            randomID1: visitData.leUInt16(at: 114),
            randomID2: visitData.leUInt16(at: 142),
            dnaValue: marryDNA.value,
            dnaPattern: marryDNA.pattern,
            paletteColor: characterColors)
        return TmgcPacket.MarriagePayload(
            visit: visit,
            characterData: characterData,
            characterColors: characterColors,
            characterInformation: visit.createCharacterInformation(),
            parentImages: TamagoVisit.createParentImages(left: leftParent, right: rightParent),
            dnaPattern: userDNA.pattern,
            sex: sex,
            dnaValue: userDNA.value,
            bKind: 0, pKind: 0)
    }
}
