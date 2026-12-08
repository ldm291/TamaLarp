import Foundation

/// Phiên visit đang dang dở được lưu để khôi phục — học theo cơ chế visit
/// recovery của Weddingotchi (khoá `mmw-visit-v1`, xuất/nhập file
/// "MyMeets-visit-recovery.json").
///
/// Khác biệt: Weddingotchi lưu trong localStorage của trình duyệt và đối chiếu
/// visitor bằng ID hex suy từ các byte ổn định của buffer trả lời; ở đây app
/// lưu file JSON trong Application Support và giữ visitorID dạng số mà
/// `TmgcFlows.calculateVisitorID` của chính app này tính (theo spec-ble).
/// Cờ `incomplete` giữ cho tương thích định dạng: luồng Visit của app này là
/// nguyên tử (start + visit trong một lần gọi) nên không có trạng thái dở dang
/// từng phần để ghi — luôn lưu false.
struct VisitSession: Codable {
    var format = "mymeetsmac-visit-v1"
    var created: Date
    var visitorID: UInt64
    /// Dữ liệu visit (buffer trả lời thứ hai) mã hoá base64.
    var visitDataBase64: String
    /// Đã bấm gửi Marriage nhưng chưa biết kết quả chắc chắn (mất kết nối giữa chừng…).
    var uncertain = false
    /// Đối tác không đủ điều kiện kết hôn (chưa trưởng thành / đã đánh dấu hết hiệu lực).
    var ineligible = false
    var incomplete = false

    var visitData: Data? { Data(base64Encoded: visitDataBase64) }
}

/// Kho lưu phiên visit: ghi xuống đĩa ngay khi Visit thành công, cập nhật cờ
/// uncertain quanh lần gửi Marriage, xoá khi Send Back thành công.
final class VisitSessionStore: ObservableObject {
    @Published private(set) var session: VisitSession?

    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyMeetsMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("visit-session.json")
        if let data = try? Data(contentsOf: fileURL) {
            session = try? Self.decoder.decode(VisitSession.self, from: data)
        }
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    func save(_ newSession: VisitSession) {
        session = newSession
        if let data = try? Self.encoder.encode(newSession) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    /// Cập nhật các cờ của phiên đang lưu (vd uncertain trước/sau khi gửi Marriage).
    func update(uncertain: Bool? = nil, ineligible: Bool? = nil) {
        guard var current = session else { return }
        if let uncertain { current.uncertain = uncertain }
        if let ineligible { current.ineligible = ineligible }
        save(current)
    }

    func clear() {
        session = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Xuất file khôi phục (định dạng JSON như Weddingotchi) để người dùng tự lưu.
    func exportData() -> Data? {
        guard let session else { return nil }
        return try? Self.encoder.encode(session)
    }

    /// Nhập file khôi phục đã xuất trước đó. Trả false nếu file không hợp lệ.
    @discardableResult
    func importData(_ data: Data) -> Bool {
        guard let decoded = try? Self.decoder.decode(VisitSession.self, from: data),
              decoded.visitData != nil else { return false }
        save(decoded)
        return true
    }
}
