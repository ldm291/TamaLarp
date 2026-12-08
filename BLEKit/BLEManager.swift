import Foundation
import CoreBluetooth

/// Thiết bị BLE TMGC — tương đương `BLEDevice.cs` + `BLEManager.cs` + phần truyền tải
/// của `BLETmgcDevice.cs`, viết lại trên CoreBluetooth.
///
/// Giao thức (spec-ble): quét quảng bá không lọc service, khớp tên chính xác
/// "TMGC_meets"; service FFF0; FFF1 = notify (bật qua CCCD), FFF2 = ghi Write With Response;
/// ghi chia mảnh 20 byte; không đàm phán MTU, không ghép đôi.
public final class TmgcDevice: NSObject {
    public static let deviceName = "TMGC_meets"
    public static let serviceUUID = CBUUID(string: "0000fff0-0000-1000-8000-00805f9b34fb")
    public static let notifyUUID = CBUUID(string: "0000fff1-0000-1000-8000-00805f9b34fb")
    public static let writeUUID = CBUUID(string: "0000fff2-0000-1000-8000-00805f9b34fb")

    public static let messageStart: [UInt8] = [240, 141]        // F0 8D
    public static let messageEnd: [UInt8] = [240, 205]          // F0 CD
    public static let messageReadRequest: [UInt8] = [240, 142, 13] // F0 8E 0D

    public enum ConnectError: Equatable {
        case poweredOff
        case unauthorized
        case unsupported
        case notFound
        case connectionFailed
    }

    public var onLog: ((String) -> Void)?
    public var onProgress: ((Int) -> Void)?
    /// Lỗi kết nối gần nhất (tầng phiên/UI dùng để hiển thị hướng dẫn cụ thể).
    public private(set) var lastConnectError: ConnectError?
    /// VisitorID tính từ buffer trả lời (CalculateVisitorID) — do Flows cập nhật.
    public var visitorID: UInt64 = 0
    /// Trễ giữa các mảnh 20 byte khi gửi gói (ms).
    /// Mặc định 15 ms = bản MyMeets gốc (spec-ble-protocol). Chế độ gửi chậm của
    /// Weddingotchi (slowSend, `timing.chunk = 40`) dùng 40 ms — gói Marriage
    /// ~39 KB mất ~80 giây thay vì ~45 giây nhưng ít rớt phiên hơn; app cho
    /// người dùng chọn ở BLEPanel và tự bật chậm sau khi một lần truyền bị mất
    /// (hành vi của Weddingotchi — ở đây người dùng tự bật lại theo lựa chọn đã lưu).
    public var chunkDelayMilliseconds: Int = 15

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    public private(set) var connected = false

    // Cờ bất đồng bộ do delegate đặt, vòng thăm dò đọc (phong cách vòng lặp chờ của bản gốc).
    private let lock = NSLock()
    private var bluetoothPoweredOn = false
    private var foundPeripheral: CBPeripheral?
    private var connectOutcome: Bool?
    private var servicesOutcome: Bool?
    private var characteristicsOutcome: Bool?
    private var notifyOutcome: Bool?
    private var writeOutcome: Bool?

    // Trạng thái nhận trả lời (máy trạng thái spec-ble §3.3).
    private var answerBuffer: [UInt8]?
    private var answerOffset = 0
    private var answerFinished = false
    private var receivedData = false
    private var notificationSerial = 0

    private enum AnswerType: UInt16 {
        case answerStart = 3312   // F0 0C
        case bufferStart = 3568   // F0 0D
        case bufferEnd = 19952    // F0 4D
        case answerEnd = 23792    // F0 5C
    }

    // MARK: - Kết nối

    /// Quét + kết nối GATT + bật notify. `scanRounds` khớp bản gốc: tối đa 100 vòng quét,
    /// mỗi vòng chờ tối đa ~1 giây (ở đây gộp thành một lần quét liên tục cùng thời lượng).
    public func connect(scanRounds: Int = 100) async -> Bool {
        disconnect()
        lastConnectError = nil
        let manager = CBCentralManager(delegate: self, queue: .main)
        central = manager
        let stateReady = await waitUntil(timeoutSeconds: 10) {
            manager.state != .unknown
        }
        if !stateReady || manager.state != .poweredOn {
            switch manager.state {
            case .poweredOff:
                lastConnectError = .poweredOff
                log("Bluetooth is powered off.")
            case .unauthorized:
                lastConnectError = .unauthorized
                log("Bluetooth permission is not granted.")
            case .unsupported:
                lastConnectError = .unsupported
                log("Bluetooth LE is not supported on this Mac.")
            default:
                lastConnectError = .poweredOff
                log("Bluetooth is not available or not powered on.")
            }
            return false
        }
        lock.withLock { foundPeripheral = nil }
        manager.scanForPeripherals(withServices: nil, options: nil)
        let deadline = Date().addingTimeInterval(Double(scanRounds))
        var found: CBPeripheral?
        while Date() < deadline {
            found = lock.withLock { foundPeripheral }
            if found != nil { break }
            if Task.isCancelled { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        manager.stopScan()
        guard let target = found else {
            lastConnectError = .notFound
            log("Wasn't able to find the tamagotchi device!")
            return false
        }
        peripheral = target
        target.delegate = self
        lock.withLock { connectOutcome = nil }
        manager.connect(target, options: nil)
        let connectWaited = await waitUntil(timeoutSeconds: 15) { self.connectOutcome != nil }
        guard connectWaited,
              connectOutcome == true else {
            lastConnectError = .connectionFailed
            log("Wasn't able to connect to the tamagotchi device!")
            disconnect()
            return false
        }
        lock.withLock { servicesOutcome = nil }
        target.discoverServices([TmgcDevice.serviceUUID])
        let servicesWaited = await waitUntil(timeoutSeconds: 15) { self.servicesOutcome != nil }
        guard servicesWaited,
              servicesOutcome == true,
              let service = target.services?.first(where: { $0.uuid == TmgcDevice.serviceUUID }) else {
            lastConnectError = .connectionFailed
            log("Wasn't able to find the tamagotchi service!")
            disconnect()
            return false
        }
        lock.withLock { characteristicsOutcome = nil }
        target.discoverCharacteristics([TmgcDevice.notifyUUID, TmgcDevice.writeUUID], for: service)
        let characteristicsWaited = await waitUntil(timeoutSeconds: 15) { self.characteristicsOutcome != nil }
        guard characteristicsWaited,
              characteristicsOutcome == true,
              let notify = service.characteristics?.first(where: { $0.uuid == TmgcDevice.notifyUUID }),
              let write = service.characteristics?.first(where: { $0.uuid == TmgcDevice.writeUUID }) else {
            lastConnectError = .connectionFailed
            log("Wasn't able to find the tamagotchi characteristics!")
            disconnect()
            return false
        }
        notifyCharacteristic = notify
        writeCharacteristic = write
        lock.withLock { notifyOutcome = nil }
        target.setNotifyValue(true, for: notify) // ghi CCCD = Notify
        let notifyWaited = await waitUntil(timeoutSeconds: 15) { self.notifyOutcome != nil }
        guard notifyWaited,
              notifyOutcome == true else {
            lastConnectError = .connectionFailed
            log("Wasn't able to enable notifications!")
            disconnect()
            return false
        }
        connected = true
        return true
    }

    public func disconnect() {
        central?.stopScan()
        if let central, let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        connected = false
        peripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
    }

    /// Làm mới toàn bộ trạng thái phiên BLE: dừng quét, huỷ kết nối đang treo,
    /// xoá các cờ outcome và buffer trả lời rồi đặt lại tiến độ về 0.
    public func refreshSession() {
        disconnect()
        visitorID = 0
        lastConnectError = nil
        lock.withLock {
            foundPeripheral = nil
            connectOutcome = nil
            servicesOutcome = nil
            characteristicsOutcome = nil
            notifyOutcome = nil
            writeOutcome = nil
            answerBuffer = nil
            answerOffset = 0
            answerFinished = false
            receivedData = false
            notificationSerial = 0
        }
        onProgress?(0)
    }

    /// Kiểm tra nhanh trạng thái CBCentralManager trước khi Refresh/quét lại.
    public func checkBluetoothState() async -> CBManagerState {
        if let central, central.state != .unknown {
            return central.state
        }
        let mgr = CBCentralManager(delegate: self, queue: .main)
        central = mgr
        _ = await waitUntil(timeoutSeconds: 2.0) { mgr.state != .unknown }
        return mgr.state
    }

    public var isConnected: Bool { connected && peripheral != nil }

    // MARK: - Ghi chia mảnh (BLEDevice.SendBuffer)

    /// Ghi toàn bộ buffer vào FFF2, cắt mảnh 20 byte, Write With Response,
    /// trễ `delayMilliseconds` sau mỗi mảnh. Lỗi một mảnh → trả false ngay.
    public func sendRaw(_ buffer: [UInt8], delayMilliseconds: Int = 0) async -> Bool {
        guard isConnected, let peripheral, let writeCharacteristic else { return false }
        var sent = 0
        while sent < buffer.count {
            let chunk = Array(buffer[sent..<min(sent + 20, buffer.count)])
            lock.withLock { writeOutcome = nil }
            peripheral.writeValue(Data(chunk), for: writeCharacteristic, type: .withResponse)
            let writeWaited = await waitUntil(timeoutSeconds: 10) { self.writeOutcome != nil }
            guard writeWaited,
                  writeOutcome == true else { return false }
            sent += chunk.count
            onProgress?(buffer.isEmpty ? 0 : sent * 100 / buffer.count)
            if delayMilliseconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delayMilliseconds) * 1_000_000)
            }
        }
        return true
    }

    /// Gửi một thông điệp theo khung của BLETmgcDevice.SendBuffer:
    /// chờ 500 ms → F0 8D → 60 ms → gói (mảnh 20 byte, trễ `chunkDelayMilliseconds`)
    /// → 60 ms → F0 CD.
    public func sendFramedMessage(_ packet: Data) async -> Bool {
        guard isConnected else {
            log("Cannot send buffer because there is no connection.")
            return false
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard await sendRaw(TmgcDevice.messageStart) else {
            log("Wasn't able to send start of the packet.")
            return false
        }
        try? await Task.sleep(nanoseconds: 60_000_000)
        guard await sendRaw([UInt8](packet), delayMilliseconds: chunkDelayMilliseconds) else {
            log("Wasn't able to send buffer")
            return false
        }
        try? await Task.sleep(nanoseconds: 60_000_000)
        guard await sendRaw(TmgcDevice.messageEnd) else {
            log("Wasn't able to send end of the packet.")
            return false
        }
        return true
    }

    /// Gửi thúc đọc F0 8E 0D.
    @discardableResult
    public func sendReadRequest() async -> Bool {
        await sendRaw(TmgcDevice.messageReadRequest)
    }

    // MARK: - Nhận trả lời (GetResponse + BLEReadHandler)

    private func resetAnswer() {
        lock.withLock {
            answerBuffer = nil
            answerOffset = 0
            answerFinished = false
            receivedData = false
        }
    }

    /// Chờ trả lời: tối đa 1,5 s cho notification đầu tiên, gửi thúc đọc,
    /// rồi tối đa 1,5 s không hoạt động (mỗi notification mới reset bộ đếm).
    /// Trả nil khi hết giờ hoặc thiết bị không cấp phát buffer.
    public func getResponse(timeoutTicks: Int = 150) async -> Data? {
        resetAnswer()
        var ticks = 0
        while snapshot().received == false && ticks < timeoutTicks {
            ticks += 1
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        log("Trying to send read request...")
        await sendReadRequest()
        guard snapshot().received else { return nil }
        var idle = 0
        var lastSerial = snapshot().serial
        while true {
            let s = snapshot()
            if s.finished { break }
            if idle >= timeoutTicks {
                log("Answer data timeout.")
                return nil
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
            let now = snapshot()
            if now.serial != lastSerial {
                lastSerial = now.serial
                idle = 0
            } else {
                idle += 1
            }
        }
        onProgress?(0)
        let s = snapshot()
        return s.buffer.map { Data($0) }
    }

    private func snapshot() -> (received: Bool, finished: Bool, serial: Int, buffer: [UInt8]?) {
        lock.withLock { (receivedData, answerFinished, notificationSerial, answerBuffer) }
    }

    private func handleNotification(_ data: Data) {
        let bytes = [UInt8](data)
        enum Action {
            case none
            case progressZero
            case sendReadRequest
            case progress(Int)
        }
        // Toàn bộ thao tác trên trạng thái trả lời chạy trong một lần khoá;
        // hành động phụ (báo tiến độ, gửi thúc đọc) thực hiện sau khi nhả khoá.
        let action: Action = lock.withLock {
            notificationSerial += 1
            receivedData = true
            guard bytes.count >= 2 else { return .none }
            let type = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
            let second: UInt16 = bytes.count >= 4 ? UInt16(bytes[2]) | (UInt16(bytes[3]) << 8) : 0
            switch AnswerType(rawValue: type) {
            case .answerStart:
                if second == 512 {
                    answerFinished = true
                    return .progressZero
                }
                return .sendReadRequest
            case .bufferStart:
                if second > 0 {
                    answerBuffer = [UInt8](repeating: 0, count: Int(second))
                    answerOffset = 0
                }
                return .none
            case .bufferEnd, .answerEnd:
                answerFinished = true
                return .progressZero
            case nil:
                break
            }
            // Notification còn lại = mảnh dữ liệu: nối toàn bộ vào buffer trả lời.
            if var buffer = answerBuffer, answerOffset + bytes.count <= buffer.count {
                for (i, b) in bytes.enumerated() { buffer[answerOffset + i] = b }
                answerOffset += bytes.count
                answerBuffer = buffer
                let total = buffer.count
                if total > 0 { return .progress(answerOffset * 100 / total) }
            }
            return .none
        }
        switch action {
        case .none:
            break
        case .progressZero:
            onProgress?(0)
        case .sendReadRequest:
            Task { await self.sendReadRequest() }
        case .progress(let percent):
            onProgress?(percent)
        }
    }

    // MARK: - Tiện ích

    private func waitUntil(timeoutSeconds: TimeInterval, _ condition: @escaping () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if condition() { return true }
            if Task.isCancelled { return false }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    private func log(_ message: String) {
        onLog?(message)
    }
}

// MARK: - CoreBluetooth delegates

extension TmgcDevice: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        lock.withLock { bluetoothPoweredOn = central.state == .poweredOn }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = localName ?? peripheral.name ?? ""
        guard !name.isEmpty, name == TmgcDevice.deviceName else { return }
        lock.withLock { if foundPeripheral == nil { foundPeripheral = peripheral } }
        central.stopScan()
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        lock.withLock { connectOutcome = true }
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        lock.withLock { connectOutcome = false }
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connected = false
    }
}

extension TmgcDevice: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        lock.withLock { servicesOutcome = error == nil && (peripheral.services?.isEmpty == false) }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        lock.withLock { characteristicsOutcome = error == nil && (service.characteristics?.isEmpty == false) }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        lock.withLock { notifyOutcome = error == nil && characteristic.isNotifying }
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        lock.withLock { writeOutcome = error == nil }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }
        handleNotification(value)
    }
}
