import SwiftUI
import AppKit

/// Ngôn ngữ giao diện ứng dụng.
enum AppLanguage: String, CaseIterable, Identifiable {
    case vietnamese = "vi"
    case english = "en"
    case japanese = "ja"
    case chineseSimplified = "zh-Hans"
    case korean = "ko"
    case spanish = "es"
    case french = "fr"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .vietnamese: return "Tiếng Việt"
        case .english: return "English"
        case .japanese: return "日本語"
        case .chineseSimplified: return "简体中文"
        case .korean: return "한국어"
        case .spanish: return "Español"
        case .french: return "Français"
        }
    }

    var hasFullTranslation: Bool { self == .vietnamese || self == .english }
}

/// Các tab chính của ứng dụng (Marriage gộp Ghép nhân vật & Tạo từ template).
enum AppTab: String, CaseIterable, Identifiable {
    case catalogue
    case studio
    case library
    case settings
    var id: String { rawValue }
}

/// Hai chế độ bên trong tab Marriage.
enum MarriageTabMode: String, CaseIterable, Identifiable {
    case items
    case compose
    var id: String { rawValue }

    func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.items, .vietnamese): return "Vật phẩm"
        case (.items, _): return "Items"
        case (.compose, .vietnamese): return "Ghép nhân vật"
        case (.compose, _): return "Compose Character"
        }
    }
}

enum ComposeCharacterSource: String, CaseIterable, Identifiable {
    case parts, template
    var id: String { rawValue }
}

enum InterfaceScale: Double, CaseIterable, Identifiable {
    case s90 = 0.9, s100 = 1.0, s110 = 1.1, s125 = 1.25, s150 = 1.5
    var id: Double { rawValue }
    var label: String { "\(Int(rawValue * 100))%" }
}

/// Mức thu phóng mặc định cho trình sửa pixel.
enum StudioZoomPreference: Int, CaseIterable, Identifiable {
    case fit = 0
    case x1 = 1
    case x2 = 2
    case x4 = 4
    case x8 = 8
    case x16 = 16
    var id: Int { rawValue }

    func label(language: AppLanguage) -> String {
        if self == .fit {
            return language == .vietnamese ? "Vừa khung" : "Fit"
        }
        return "\(rawValue)×"
    }
}

/// Màn hình Cài đặt & Tham chiếu (theo tình huống: ngôn ngữ, BLE, Studio, Custom Character, bảng tham chiếu).
struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var selectedSection: SettingsSection = .general

    private enum SettingsSection: String, CaseIterable, Identifiable {
        case general
        case ble
        case studio
        case customCharacter
        case reference
        var id: String { rawValue }

        func title(_ lang: AppLanguage) -> String {
            switch self {
            case .general: return lang == .vietnamese ? "Chung & Ngôn ngữ" : "General & Language"
            case .ble: return lang == .vietnamese ? "Kết nối BLE" : "BLE & Transfer"
            case .studio: return lang == .vietnamese ? "Studio & Nhập ảnh" : "Studio & Import"
            case .customCharacter: return lang == .vietnamese ? "Custom Character" : "Custom Character"
            case .reference: return lang == .vietnamese ? "Tham chiếu (Reference)" : "Reference"
            }
        }

        var icon: String {
            switch self {
            case .general: return "globe"
            case .ble: return "antenna.radiowaves.left.and.right"
            case .studio: return "paintbrush"
            case .customCharacter: return "person.crop.rectangle"
            case .reference: return "book.closed"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            List(SettingsSection.allCases, selection: $selectedSection) { section in
                Label(section.title(state.uiLanguage), systemImage: section.icon)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .frame(minWidth: 180, idealWidth: 220, maxWidth: 280)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch selectedSection {
                    case .general: generalSection
                    case .ble: bleSection
                    case .studio: studioSection
                    case .customCharacter: customCharacterSection
                    case .reference: referenceSection
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Chung & Ngôn ngữ

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                state.t("Chung & Ngôn ngữ", "General & Language"),
                subtitle: state.t("Chỉnh ngôn ngữ hiển thị ứng dụng và ngôn ngữ ROM Tamagotchi mặc định.",
                                  "Configure app UI language and default Tamagotchi content language.")
            )
            settingsCard {
                settingRow(state.t("Ngôn ngữ giao diện", "App UI Language")) {
                    Picker("", selection: $state.uiLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.hasFullTranslation ? lang.label : "\(lang.label) · English UI").tag(lang)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 250)
                }
                Divider()
                settingRow(state.t("Ngôn ngữ nội dung mặc định", "Default Tamagotchi Language")) {
                    Picker("", selection: $state.defaultContentLanguage) {
                        Text("English (EN)").tag(TamagoString.Language.english)
                        Text("Japanese (JP)").tag(TamagoString.Language.japanese)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                Divider()
                settingRow(state.t("Kích thước giao diện", "Interface Size")) {
                    Picker("", selection: $state.interfaceScale) {
                        ForEach(InterfaceScale.allCases) { scale in
                            Text(scale.label).tag(scale)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 300)
                }
                Text(state.t(
                    "Cỡ giao diện áp dụng cho chữ và các điều khiển có hỗ trợ co giãn. Ngôn ngữ nội dung hiện chỉ hỗ trợ EN/JP; bản dịch giao diện đầy đủ hiện có Tiếng Việt và English.",
                    "Interface size updates text and controls that support resizing. Tamagotchi content supports EN/JP; full app UI translations are currently Vietnamese and English."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            settingsCard {
                settingRow(state.t("Khôi phục mặc định", "Reset Preferences")) {
                    Button(state.t("Đặt lại toàn bộ cài đặt", "Reset All Settings")) {
                        state.resetPreferences()
                    }
                }
            }
        }
    }

    // MARK: - BLE & Transfer

    private var bleSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                state.t("Kết nối Bluetooth LE", "Bluetooth LE Transfer"),
                subtitle: state.t("Tốc độ truyền dùng cấu hình gốc 15 ms.", "Transfer uses the original 15 ms timing.")
            )
            settingsCard {
                settingRow(state.t("Tốc độ gửi gói tin", "Packet Send Speed")) {
                    Text(state.t("Nhanh — 15 ms (bản gốc)", "Fast — 15 ms (Original)"))
                }
                Text(state.t("Giữ màn hình Tamagotchi sáng ở chế độ App (Menu → スマホ → アプリ) và đặt gần máy Mac.",
                              "Keep your Tamagotchi screen awake in App mode (Menu → スマホ → アプリ) close to your Mac."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsCard {
                settingRow(state.t("Phiên Visit đang lưu", "Saved Visit Session")) {
                    if let session = state.visitStore.session {
                        HStack(spacing: 8) {
                            Text("VisitorID \(session.visitorID)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Button(state.t("Xoá phiên", "Clear Session")) {
                                state.visitStore.clear()
                            }
                        }
                    } else {
                        Text(state.t("Không có phiên nào", "No active session"))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Studio & Nhập ảnh

    private var studioSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                state.t("Studio & Nhập ảnh (WebMeets)", "Studio & Image Import"),
                subtitle: state.t("Mức phóng đại, lưới pixel và chế độ co/giãn mặc định khi mở Studio.",
                                  "Default zoom, pixel grid, and image fit options when opening Studio.")
            )
            settingsCard {
                settingRow(state.t("Thu phóng mặc định", "Default Canvas Zoom")) {
                    Picker("", selection: $state.defaultStudioZoom) {
                        ForEach(StudioZoomPreference.allCases) { opt in
                            Text(opt.label(language: state.uiLanguage)).tag(opt)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }
                Divider()
                settingRow(state.t("Hiện lưới pixel (từ 4× trở lên)", "Show Pixel Grid (at ≥ 4×)")) {
                    Toggle("", isOn: $state.defaultShowGrid).labelsHidden()
                }
                Divider()
                settingRow(state.t("Chế độ Image Fit mặc định", "Default Image Fit")) {
                    Picker("", selection: $state.defaultImportFit) {
                        ForEach(ImageImportFit.allCases) { fit in
                            Text(fit.label(language: state.uiLanguage)).tag(fit)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 280)
                }
                Divider()
                settingRow(state.t("Smoothing mặc định khi nhập ảnh", "Default Smoothing on Import")) {
                    Toggle("", isOn: $state.defaultImportSmoothing).labelsHidden()
                }
                Text(state.t("Tắt Smoothing giữ cạnh pixel sắc nét cho pixel-art; bật cho ảnh chụp/minh hoạ.",
                             "Turn off Smoothing for crisp pixel art; turn on for photos or illustrations."))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Custom Character

    private var customCharacterSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                "Custom Character",
                subtitle: state.t("Tuỳ chọn mặc định khi tạo nhân vật 51 pose từ template PNG.",
                                  "Default settings when building 51-pose characters from a PNG template.")
            )
            settingsCard {
                settingRow(state.t("Gene ID mặc định (220–250)", "Default Gene ID (220–250)")) {
                    HStack {
                        Text("\(state.defaultCustomGeneID)")
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 40, alignment: .trailing)
                        Stepper("", value: $state.defaultCustomGeneID, in: 220...250)
                            .labelsHidden()
                    }
                }
                Divider()
                settingRow(state.t("Fixed Color mặc định", "Default Fixed Color")) {
                    Toggle("", isOn: $state.defaultCustomFixedColor).labelsHidden()
                }
                Divider()
                settingRow(state.t("Vị trí Accessory (part K)", "Accessory Placement (Part K)")) {
                    Picker("", selection: $state.defaultCustomAccessoryFront) {
                        Text(state.t("Sau thân", "Behind body")).tag(false)
                        Text(state.t("Trước thân", "In front of body")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
            }

            settingsCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.t("Thư mục Custom Characters", "Custom Characters Folder"))
                        .font(.callout.bold())
                    Text(state.customCharactersDirectory.path)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    HStack {
                        Button(state.t("Mở trong Finder", "Open in Finder")) {
                            NSWorkspace.shared.open(state.customCharactersDirectory)
                        }
                        Button(state.t("Nạp lại nhân vật tuỳ chỉnh", "Reload Custom Characters")) {
                            state.reloadCustomCharacters()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tham chiếu (Reference)

    private var referenceSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                state.t("Tham chiếu kỹ thuật (Reference)", "Technical Reference"),
                subtitle: state.t("Bảng màu nhân vật, giới hạn bộ phận, thông số ảnh TamagoImage và hướng dẫn BLE.",
                                  "Character color palettes, part limits, TamagoImage specs, and BLE guide.")
            )

            // 13 Character Palettes
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.t("13 Bảng màu nhân vật (0–11 dùng cho Marriage, #12 là bảng tham chiếu gốc)",
                                 "13 Character Color Palettes (0–11 for Marriage, #12 Reference Base Palette)"))
                    .font(.callout.bold())
                    ForEach(0..<CharacterRenderer.palettes.count, id: \.self) { index in
                        HStack(spacing: 8) {
                            Text(index == 12
                                 ? state.t("#12 (Gốc)", "#12 (Ref)")
                                 : String(format: "#%02d", index))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 66, alignment: .leading)
                            .foregroundStyle(index == 12 ? .primary : .secondary)
                            ForEach(0..<CharacterRenderer.palettes[index].count, id: \.self) { cIdx in
                                let c = CharacterRenderer.palettes[index][cIdx]
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(red: Double(c.r) / 255,
                                                green: Double(c.g) / 255,
                                                blue: Double(c.b) / 255))
                                    .frame(width: 24, height: 18)
                                    .overlay(RoundedRectangle(cornerRadius: 3)
                                        .stroke(Color.secondary.opacity(0.35), lineWidth: 0.5))
                                    .help("RGB(\(c.r), \(c.g), \(c.b))")
                            }
                            Spacer()
                        }
                    }
                }
            }

            // Body Anchor Markers
            settingsCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.t("Điểm neo trên part Body (B)", "Body (B) Anchor Markers"))
                        .font(.callout.bold())
                    HStack(spacing: 18) {
                        anchorBadge(color: .red, label: state.t("Đỏ (255,0,0) → Head (A)", "Red (255,0,0) → Head (A)"))
                        anchorBadge(color: .yellow, label: state.t("Vàng (255,255,0) → Face (M)", "Yellow (255,255,0) → Face (M)"))
                        anchorBadge(color: .blue, label: state.t("Xanh dương (0,0,255) → Back (K)", "Blue (0,0,255) → Back (K)"))
                    }
                    Text(state.t("4 pixel đầu hàng 0 của part B lưu màu nền/đệm cho các điểm neo; pixel (0,0) là màu trong suốt.",
                                 "First 4 pixels of row 0 in part B store padding colors for anchors; pixel (0,0) is transparency key."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            // Part Limits & Offsets
            settingsCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.t("Cấu trúc khối nhân vật 32 KiB", "32 KiB Character Block Specs"))
                        .font(.callout.bold())
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                        GridRow {
                            Text("Part").bold()
                            Text(state.t("Số pose", "Frames")).bold()
                            Text(state.t("Pose nhỏ", "Small idx")).bold()
                            Text(state.t("Giới hạn màu", "Max palette")).bold()
                            Text(state.t("Dung lượng Char", "Char capacity")).bold()
                            Text("Offset 32K").bold()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Divider()
                        partSpecRow(.body, capacity: 13392, limit: 16, offset: 1024)
                        partSpecRow(.face, capacity: 6832, limit: 8, offset: 14416)
                        partSpecRow(.head, capacity: 7936, limit: 12, offset: 21248)
                        partSpecRow(.back, capacity: 3584, limit: 12, offset: 29184)
                    }
                    .font(.system(.caption, design: .monospaced))
                }
            }

            // TamagoImage & BLE Reference
            settingsCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text(state.t("Định dạng Studio & Kết nối BLE", "Studio Formats & BLE Steps"))
                        .font(.callout.bold())
                    Text(state.t("• Wallpaper / Item: 128×128 px (Item có 5 frame); Food: 24×24 px (3 frame: Chưa ăn / Cắn 1 / Cắn 2).",
                                 "• Wallpaper / Item: 128×128 px (Item has 5 frames); Food: 24×24 px (3 frames: Whole / Bite 1 / Bite 2)."))
                    Text(state.t("• TamagoImage: RGB565 (≤16 màu dùng 4bpp; >16 màu dùng 8bpp). Khe palette 0 là trong suốt.",
                                 "• TamagoImage: RGB565 (≤16 colors use 4bpp; >16 colors use 8bpp). Palette slot 0 is transparent."))
                    Text(state.t("• Tamagotchi Meets/On BLE: Menu → スマホ (Smartphone) → アプリ (App) → Download (vật phẩm) hoặc Visit (kết hôn).",
                                 "• Tamagotchi Meets/On BLE: Menu → スマホ (Smartphone) → アプリ (App) → Download (items) or Visit (marriage)."))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func anchorBadge(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 14, height: 14)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.4), lineWidth: 0.5))
            Text(label).font(.caption)
        }
    }

    private func partSpecRow(_ part: CharacterPart, capacity: Int, limit: Int, offset: Int) -> some View {
        GridRow {
            Text("\(part.displayName) (\(part.rawValue))")
            Text("\(part.requiredImageCount)")
            Text("\(part.smallImageIndex)")
            Text("\(limit)")
            Text("\(capacity) B")
            Text("\(offset)")
        }
    }

    private func sectionHeader(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title2.bold())
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    private func settingRow<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label)
            Spacer()
            control()
        }
    }
}
