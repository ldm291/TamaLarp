import SwiftUI
import AppKit
import CoreBluetooth
import UniformTypeIdentifiers

/// Tốc độ gửi BLE do người dùng chọn (học theo tuỳ chọn slowSend của Weddingotchi).
enum SendSpeed: Int, CaseIterable, Identifiable {
    case fast = 15
    var id: Int { rawValue }
    var label: String { "Fast — 15 ms (Original)" }
    func label(language: AppLanguage) -> String {
        language == .vietnamese ? "Nhanh — 15 ms (bản gốc)" : label
    }
}

struct TemplateWorkspaceSnapshot {
    var sheet: RGBAImage
    var geneID: Int
    var fixedColor: Bool
    var accessoryFront: Bool
}

/// Trạng thái dùng chung của app: thư viện vật phẩm + nhân vật nạp từ Assets đóng gói,
/// một thiết bị BLE, cấu hình người dùng và điều phối chuyển tab / nhập dữ liệu giữa các tab.
final class AppState: ObservableObject {
    let itemLibrary = TamagoManager()
    let characterLibrary = CharacterLibrary()
    lazy var renderer = CharacterRenderer(library: characterLibrary)
    let device = TmgcDevice()
    lazy var flows = TmgcFlows(device: device)
    /// Phiên visit dang dở (lưu/khôi phục — mục 5).
    let visitStore = VisitSessionStore()

    @Published private(set) var assetsLoaded = false
    @Published var assetsError: String?

    /// Tab đang hiển thị (dùng chung để chuyển tab từ Library sang Marriage/Studio/Catalogue).
    @Published var selectedTab: AppTab = .catalogue
    /// Chế độ bên trong tab Marriage (Ghép nhân vật / Tạo từ template).
    @Published var marriageMode: MarriageTabMode = .items
    @Published var composeSource: ComposeCharacterSource = .parts
    @Published var interfaceScale: InterfaceScale = .s100 {
        didSet { UserDefaults.standard.set(interfaceScale.rawValue, forKey: "interfaceScale") }
    }

    // MARK: - Dữ liệu chuyển tiếp giữa các tab (Library → Marriage / Studio / Custom / Catalogue)

    @Published var pendingMarriageCharacterID: Int?
    @Published var pendingStudioFile: TamagoFile?
    @Published var pendingCustomTemplate: (sheet: RGBAImage, geneID: Int, accessoryFront: Bool, name: String)?
    @Published var templateWorkspaceSnapshot: TemplateWorkspaceSnapshot?
    @Published var pendingCatalogueEntryURL: URL?
    @Published var pendingImportToken: Int = 0

    // MARK: - Cài đặt người dùng (lưu trong UserDefaults)

    @Published var uiLanguage: AppLanguage = .vietnamese {
        didSet { UserDefaults.standard.set(uiLanguage.rawValue, forKey: "uiLanguage") }
    }

    @Published var defaultContentLanguage: TamagoString.Language = .english {
        didSet { UserDefaults.standard.set(defaultContentLanguage.code, forKey: "defaultContentLanguage") }
    }

    /// Tốc độ gửi hiện tại; đổi là áp dụng ngay cho thiết bị và lưu vào UserDefaults.
    @Published var sendSpeed: SendSpeed = .fast {
        didSet {
            device.chunkDelayMilliseconds = sendSpeed.rawValue
            UserDefaults.standard.set(sendSpeed.rawValue, forKey: "sendSpeed")
        }
    }

    @Published var defaultStudioZoom: StudioZoomPreference = .fit {
        didSet { UserDefaults.standard.set(defaultStudioZoom.rawValue, forKey: "defaultStudioZoom") }
    }

    @Published var defaultShowGrid: Bool = true {
        didSet { UserDefaults.standard.set(defaultShowGrid, forKey: "defaultShowGrid") }
    }

    @Published var defaultImportFit: ImageImportFit = .contain {
        didSet { UserDefaults.standard.set(defaultImportFit.rawValue, forKey: "defaultImportFit") }
    }

    @Published var defaultImportSmoothing: Bool = false {
        didSet { UserDefaults.standard.set(defaultImportSmoothing, forKey: "defaultImportSmoothing") }
    }

    @Published var defaultCustomFixedColor: Bool = true {
        didSet { UserDefaults.standard.set(defaultCustomFixedColor, forKey: "defaultCustomFixedColor") }
    }

    @Published var defaultCustomAccessoryFront: Bool = true {
        didSet { UserDefaults.standard.set(defaultCustomAccessoryFront, forKey: "defaultCustomAccessoryFront") }
    }

    @Published var defaultCustomGeneID: Int = 244 {
        didSet { UserDefaults.standard.set(defaultCustomGeneID, forKey: "defaultCustomGeneID") }
    }

    init() {
        let d = UserDefaults.standard
        if let rawLang = d.string(forKey: "uiLanguage"), let lang = AppLanguage(rawValue: rawLang) {
            uiLanguage = lang
        }
        if let rawScale = d.object(forKey: "interfaceScale") as? Double,
           let scale = InterfaceScale(rawValue: rawScale) { interfaceScale = scale }
        if let rawContent = d.string(forKey: "defaultContentLanguage") {
            defaultContentLanguage = rawContent == "JP" ? .japanese : .english
        }
        if let saved = d.object(forKey: "sendSpeed") as? Int, let speed = SendSpeed(rawValue: saved) {
            sendSpeed = speed
            device.chunkDelayMilliseconds = speed.rawValue
        }
        if let rawZoom = d.object(forKey: "defaultStudioZoom") as? Int,
           let z = StudioZoomPreference(rawValue: rawZoom) {
            defaultStudioZoom = z
        }
        if d.object(forKey: "defaultShowGrid") != nil {
            defaultShowGrid = d.bool(forKey: "defaultShowGrid")
        }
        if let rawFit = d.string(forKey: "defaultImportFit"), let fit = ImageImportFit(rawValue: rawFit) {
            defaultImportFit = fit
        }
        if d.object(forKey: "defaultImportSmoothing") != nil {
            defaultImportSmoothing = d.bool(forKey: "defaultImportSmoothing")
        }
        if d.object(forKey: "defaultCustomFixedColor") != nil {
            defaultCustomFixedColor = d.bool(forKey: "defaultCustomFixedColor")
        }
        if d.object(forKey: "defaultCustomAccessoryFront") != nil {
            defaultCustomAccessoryFront = d.bool(forKey: "defaultCustomAccessoryFront")
        }
        if let rawGene = d.object(forKey: "defaultCustomGeneID") as? Int, (220...250).contains(rawGene) {
            defaultCustomGeneID = rawGene
        }
    }

    func t(_ vi: String, _ en: String) -> String {
        uiLanguage == .vietnamese ? vi : en
    }

    func resetPreferences() {
        uiLanguage = .vietnamese
        defaultContentLanguage = .english
        sendSpeed = .fast
        defaultStudioZoom = .fit
        defaultShowGrid = true
        defaultImportFit = .contain
        defaultImportSmoothing = false
        defaultCustomFixedColor = true
        defaultCustomAccessoryFront = true
        defaultCustomGeneID = 244
        interfaceScale = .s100
    }

    // MARK: - Điều hướng & nhập liệu giữa các tab

    func openInMarriage(characterID: Int) {
        pendingMarriageCharacterID = characterID
        pendingImportToken &+= 1
        marriageMode = .compose
        composeSource = .parts
        selectedTab = .studio
    }

    func openInStudio(file: TamagoFile) {
        pendingStudioFile = file
        pendingImportToken &+= 1
        marriageMode = .items
        selectedTab = .studio
    }

    func openInCatalogue(entry: TamagoManager.Entry) {
        pendingCatalogueEntryURL = entry.url
        pendingImportToken &+= 1
        selectedTab = .catalogue
    }

    /// Xuất 51 pose của nhân vật từ Library thành sheet 1216×256 để chỉnh trong Custom Character.
    func openInCustomCharacter(characterID: Int) {
        guard let url = Bundle.module.url(forResource: "CustomTemplate_51_poses",
                                          withExtension: "png", subdirectory: "Template"),
              let ns = NSImage(contentsOf: url),
              var sheet = Imaging.rgbaImage(from: ns, width: TemplateLayout.sheetWidth,
                                            height: TemplateLayout.sheetHeight)
        else { return }

        for region in TemplateLayout.regions {
            guard let partData = characterLibrary.part(id: characterID, region.part),
                  partData.images.indices.contains(region.index) else { continue }
            let frame = partData.images[region.index]
            guard frame.width == region.width, frame.height == region.height else { continue }
            let rgba = frame.rgbaImage()
            let key = rgba.pixel(x: 0, y: 0)
            for y in 0..<region.height {
                for x in 0..<region.width {
                    let p = rgba.pixel(x: x, y: y)
                    let isBodyControl = region.part == .body && y == 0 && x >= 1 && x < 4
                    if !isBodyControl && p.r == key.r && p.g == key.g && p.b == key.b {
                        sheet.setPixel(x: region.x + x, y: region.y + y, r: 0, g: 0, b: 0, a: 0)
                    } else {
                        sheet.setPixel(x: region.x + x, y: region.y + y, r: p.r, g: p.g, b: p.b, a: 255)
                    }
                }
            }
        }
        let geneID = (220...250).contains(characterID) ? characterID : defaultCustomGeneID
        let front = characterLibrary.part(id: characterID, .back)?.accessoireOnFront ?? defaultCustomAccessoryFront
        pendingCustomTemplate = (sheet, geneID, front, "ID \(characterID)")
        pendingImportToken &+= 1
        marriageMode = .compose
        composeSource = .template
        selectedTab = .studio
    }

    var userLibraryDirectory: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyMeetsMac/Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    var customItemsDirectory: URL {
        let directory = userLibraryDirectory.appendingPathComponent("Items/en", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func reloadCustomItems() {
        itemLibrary.loadAdditionalItems(from: customItemsDirectory, language: .english)
    }

    /// Thư mục nhân vật tuỳ chỉnh của người dùng (Application Support/MyMeetsMac/CustomCharacters).
    var customCharactersDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyMeetsMac/CustomCharacters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Nạp lại thư mục nhân vật tuỳ chỉnh vào thư viện (sau khi tab Custom Character ghi file mới).
    func reloadCustomCharacters() {
        characterLibrary.loadAdditional(from: customCharactersDirectory)
    }

    func loadAssets() {
        guard !assetsLoaded else { return }
        guard let assets = Bundle.module.url(forResource: "Assets", withExtension: nil) else {
            assetsError = "Không tìm thấy thư mục Assets trong gói ứng dụng."
            return
        }
        itemLibrary.loadItems(from: assets.appendingPathComponent("items"))
        characterLibrary.load(from: assets.appendingPathComponent("characters"))
        reloadCustomCharacters()
        reloadCustomItems()
        assetsLoaded = true
    }

    /// Mở hộp thoại chọn file ảnh (Studio dùng để nhập ảnh).
    static func pickImageFile() -> NSImage? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .bmp]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Imaging.loadImage(at: url)
    }

    /// Lưu ảnh ra file (tương đương tính năng lưu ảnh nhân vật của bản gốc).
    static func saveImage(_ image: NSImage, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = suggestedName
        guard panel.runModal() == .OK, let url = panel.url,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }

    /// Lưu dữ liệu .tamago ra file .txt.
    static func saveData(_ data: Data, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
    }
}

/// Luồng BLE đang thao tác — dùng để làm nổi bật đúng hướng dẫn trên máy Tamagotchi.
enum BLEFlowKind {
    case download
    case visit
}

/// View model cho một phiên BLE: nhật ký + tiến độ + trạng thái bận + lỗi & làm mới,
/// dùng chung bởi Catalogue và Marriage.
@MainActor
final class BLESessionViewModel: ObservableObject {
    @Published var logLines: [String] = []
    @Published var progress: Int = 0
    @Published var isBusy = false
    @Published var statusText = ""
    @Published var errorMessage: String?
    @Published var activeFlow: BLEFlowKind?
    @Published var hoveredFlow: BLEFlowKind?

    /// Callback đặt lại trạng thái tầng tab (vd Visit/Marry/Send Back về ban đầu khi Refresh).
    var onResetSession: (() -> Void)?

    var highlightedFlow: BLEFlowKind? { hoveredFlow ?? activeFlow }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func appendStampedLog(_ message: String) {
        let stamped = "[\(Self.timeFormatter.string(from: Date()))] \(message)"
        logLines.append(stamped)
    }

    func bind(device: TmgcDevice) {
        device.onLog = { [weak self] line in
            let stamped = "[\(Self.timeFormatter.string(from: Date()))] \(line)"
            Task { @MainActor in self?.logLines.append(stamped) }
        }
        device.onProgress = { [weak self] value in
            Task { @MainActor in self?.progress = value }
        }
    }

    func run(flow: BLEFlowKind? = nil, _ operation: @escaping () async -> (status: String, error: String?)) {
        guard !isBusy else { return }
        if let flow { activeFlow = flow }
        isBusy = true
        statusText = ""
        errorMessage = nil
        Task {
            let outcome = await operation()
            statusText = outcome.status
            errorMessage = outcome.error
            isBusy = false
        }
    }

    /// Huỷ kết nối/quét đang treo, reset trạng thái phiên + Visit/Marry, giữ log cũ,
    /// kiểm tra trạng thái Bluetooth và quét kết nối lại từ đầu.
    func refreshAndConnect(device: TmgcDevice, language: AppLanguage) {
        guard !isBusy else { return }
        isBusy = true
        statusText = ""
        errorMessage = nil
        progress = 0

        device.refreshSession()
        onResetSession?()
        appendStampedLog(language == .vietnamese
                         ? "Đã làm mới kết nối, quét lại..."
                         : "Connection refreshed, scanning again...")

        Task {
            let btState = await device.checkBluetoothState()
            switch btState {
            case .poweredOff:
                let msg = language == .vietnamese
                    ? "Bluetooth đang tắt — hãy bật Bluetooth trong Cài đặt hệ thống rồi thử lại."
                    : "Bluetooth is turned off — please turn on Bluetooth in System Settings and try again."
                appendStampedLog(msg)
                errorMessage = msg
                isBusy = false
                return
            case .unauthorized:
                let msg = language == .vietnamese
                    ? "Chưa có quyền Bluetooth — hãy cấp quyền trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Bluetooth."
                    : "Bluetooth permission denied — grant permission in System Settings → Privacy & Security → Bluetooth."
                appendStampedLog(msg)
                errorMessage = msg
                isBusy = false
                return
            case .unsupported:
                let msg = language == .vietnamese
                    ? "Thiết bị Mac này không hỗ trợ Bluetooth Low Energy."
                    : "Bluetooth Low Energy is not supported on this Mac."
                appendStampedLog(msg)
                errorMessage = msg
                isBusy = false
                return
            default:
                break
            }

            let ok = await device.connect()
            if ok {
                statusText = language == .vietnamese ? "Đã kết nối!" : "Connected!"
                errorMessage = nil
            } else {
                let errText = Self.connectFailureMessage(device.lastConnectError, language: language)
                statusText = language == .vietnamese ? "Kết nối thất bại." : "Connection failed."
                errorMessage = errText
            }
            isBusy = false
        }
    }

    static func connectFailureMessage(_ error: TmgcDevice.ConnectError?, language: AppLanguage) -> String {
        switch error {
        case .poweredOff:
            return language == .vietnamese
                ? "Bluetooth đang tắt — hãy bật Bluetooth trong Cài đặt hệ thống."
                : "Bluetooth is turned off — enable Bluetooth in System Settings."
        case .unauthorized:
            return language == .vietnamese
                ? "Ứng dụng chưa được cấp quyền Bluetooth trong Cài đặt hệ thống."
                : "Bluetooth permission is not granted in System Settings."
        case .unsupported:
            return language == .vietnamese
                ? "Máy Mac không hỗ trợ Bluetooth LE."
                : "Bluetooth LE is unsupported on this Mac."
        case .notFound:
            return language == .vietnamese
                ? "Không tìm thấy máy Tamagotchi (TMGC_meets). Kiểm tra máy đang ở chế độ App rồi bấm Thử lại."
                : "Could not find Tamagotchi (TMGC_meets). Check the device is in App mode and press Retry."
        case .connectionFailed, nil:
            return language == .vietnamese
                ? "Kết nối BLE bị gián đoạn hoặc không đọc được dịch vụ từ máy Tamagotchi."
                : "BLE connection failed or could not communicate with the Tamagotchi."
        }
    }
}

/// Cửa sổ chính: Catalogue, Studio, Library và Settings.
@main
struct MyMeetsMacApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup("TamaLarp") {
            TabView(selection: $state.selectedTab) {
                CatalogueView()
                    .tabItem { Label(state.t("Danh mục", "Catalogue"), systemImage: "shippingbox") }
                    .tag(AppTab.catalogue)
                MarriageView()
                    .tabItem { Label("Studio", systemImage: "paintbrush") }
                    .tag(AppTab.studio)
                LibraryView()
                    .tabItem { Label(state.t("Thư viện", "Library"), systemImage: "books.vertical") }
                    .tag(AppTab.library)
                SettingsView()
                    .tabItem { Label(state.t("Cài đặt", "Settings"), systemImage: "gearshape") }
                    .tag(AppTab.settings)
            }
            .environmentObject(state)
            .font(.system(size: 13 * state.interfaceScale.rawValue))
            .controlSize(state.interfaceScale.rawValue >= 1.5 ? .large : (state.interfaceScale.rawValue <= 0.9 ? .small : .regular))
            .frame(minWidth: 1140, minHeight: 740)
            .onAppear { state.loadAssets() }
        }
        Settings {
            SettingsView()
                .environmentObject(state)
                .font(.system(size: 13 * state.interfaceScale.rawValue))
                .controlSize(state.interfaceScale.rawValue >= 1.5 ? .large : (state.interfaceScale.rawValue <= 0.9 ? .small : .regular))
                .frame(minWidth: 760, minHeight: 540)
        }
    }
}
