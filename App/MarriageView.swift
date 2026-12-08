import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Tab Kết hôn (gộp "Ghép nhân vật" của MyMeets + "Tạo từ template" của Custom Character).
struct MarriageView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var session = BLESessionViewModel()
    @State private var selection: [CharacterPart: (id: Int, palette: Int)] = [
        .body: (16, 0), .face: (16, 0), .head: (16, 0), .back: (16, 0),
    ]
    /// Màu tuỳ chỉnh (R, G, B gốc) cho từng bộ phận; khi nil thì dùng chỉ số palette 0–11 trong `selection`.
    @State private var customColors: [CharacterPart: RGBColor] = [:]
    @State private var customPickerColor: [CharacterPart: Color] = [:]
    @State private var customTones: [CharacterPart: CustomTones] = [:]
    @State private var customEyeColor: RGBColor?
    @State private var eyePickerColor: Color = Color(red: 0.05, green: 0.05, blue: 0.45)

    @State private var sex: UInt8 = 0
    @State private var randomSex = false
    @State private var language: TamagoString.Language = .english
    @State private var dnaType: CharacterDNA.DNAType = .marry
    @State private var applyIDText = "16"

    @State private var partPickerTarget: PartPickerTarget?
    @State private var partSearchText = ""
    @State private var colorPickerPart: CharacterPart?
    @State private var colorVariantCache: [PartColorCacheKey: NSImage] = [:]
    @State private var composedPartCache: [ComposedPartCacheKey: NSImage] = [:]

    @State private var visitData: Data?
    @State private var partnerAdult: Bool?
    @State private var rng = TamaRNG()
    @State private var initializedDefaults = false

    private struct RGBColor: Hashable {
        let r: UInt8
        let g: UInt8
        let b: UInt8
    }

    private struct CustomTones: Hashable {
        var light: RGBColor
        var mid: RGBColor
        var dark: RGBColor

        static func derived(from base: RGBColor) -> CustomTones {
            let tones = MarriageView.threeTonePalette(from: base)
            return CustomTones(
                light: RGBColor(r: tones[0].r, g: tones[0].g, b: tones[0].b),
                mid: RGBColor(r: tones[3].r, g: tones[3].g, b: tones[3].b),
                dark: RGBColor(r: tones[5].r, g: tones[5].g, b: tones[5].b)
            )
        }
    }

    private enum PartPickerTarget: Equatable {
        case all
        case part(CharacterPart)
    }

    private struct PartColorCacheKey: Hashable {
        let part: CharacterPart
        let id: Int
        let palette: Int
    }

    private struct ComposedPartCacheKey: Hashable {
        let target: CharacterPart?
        let candidateID: Int
        let bodyID: Int
        let bodyPal: Int
        let bodyCustom: RGBColor?
        let faceID: Int
        let facePal: Int
        let faceCustom: RGBColor?
        let headID: Int
        let headPal: Int
        let headCustom: RGBColor?
        let backID: Int
        let backPal: Int
        let backCustom: RGBColor?
        let eyeColor: RGBColor?
    }

    /// UI density adapts to the display while respecting the user's persisted size preference.
    private var responsiveFactor: CGFloat {
        let screenWidth = NSScreen.main?.visibleFrame.width ?? 1280
        let displayFactor = min(1.35, max(1.0, screenWidth / 1400))
        return min(1.5, displayFactor * CGFloat(state.interfaceScale.rawValue))
    }

    private var labelColumnWidth: CGFloat { 68 * responsiveFactor }

    /// Bảng màu gửi qua Bluetooth (chỉ hỗ trợ 0–11 cho B, A, K; màu tuỳ chỉnh tự ánh xạ về palette gần nhất).
    private var characterColors: [UInt8] {
        [
            effectiveBluetoothPalette(for: .body),
            effectiveBluetoothPalette(for: .head),
            effectiveBluetoothPalette(for: .back),
        ]
    }

    private func effectiveBluetoothPalette(for part: CharacterPart) -> UInt8 {
        if let custom = customColors[part] {
            return UInt8(Self.nearestPaletteIndex(for: custom))
        }
        let palette = selection[part]?.palette ?? 0
        return UInt8(palette < 12 ? palette : 0)
    }

    private var preview: NSImage? {
        guard let rgba = composePreviewWithCustomColors(selection: selection, customColors: customColors,
                                                        customTones: customTones, eyeColor: customEyeColor) else {
            return nil
        }
        return Imaging.nsImage(from: rgba, chromaKeyGreen: true)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Ba chế độ trong Studio.
            HStack {
                Picker("", selection: $state.marriageMode) {
                    ForEach(MarriageTabMode.allCases) { mode in
                        Text(mode.title(state.uiLanguage)).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 520)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            Divider()

            switch state.marriageMode {
            case .items:
                StudioView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .compose:
                composeTabBody
            }
        }
        .onAppear {
            if !initializedDefaults {
                initializedDefaults = true
                language = state.defaultContentLanguage
            }
            session.onResetSession = {
                visitData = nil
                partnerAdult = nil
            }
            applyPendingCharacterIfNeeded()
            restoreVisit()
        }
        .onChange(of: state.pendingImportToken) { _ in
            applyPendingCharacterIfNeeded()
        }
    }

    // MARK: - Chế độ "Ghép nhân vật"

    private var composeTabBody: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $state.composeSource) {
                    Text(state.t("Từ bộ phận", "From Parts")).tag(ComposeCharacterSource.parts)
                    Text(state.t("Từ template", "From Template")).tag(ComposeCharacterSource.template)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Group {
                if state.composeSource == .template {
                    CustomCharacterView(onUseForMarriage: useTemplateCharacter)
                } else {
                    partsComposeLayout
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                visitRecoveryBanner
                BLEPanel(session: session, defaultFlow: .visit)
                HStack(spacing: 10) {
                    Button(state.t("Thăm (Visit)", "Visit")) { visit() }
                        .disabled(!state.device.isConnected || session.isBusy)
                        .onHover { session.hoveredFlow = $0 ? .visit : nil }
                    Button(state.t("Kết hôn (Marry)", "Marry")) { marry() }
                        .buttonStyle(.borderedProminent)
                        .disabled(visitData == nil || partnerAdult != true || session.isBusy)
                        .onHover { session.hoveredFlow = $0 ? .visit : nil }
                    Button(state.t("Đưa về (Send Back)", "Send Back")) { sendBack() }
                        .disabled(visitData == nil || session.isBusy)
                        .onHover { session.hoveredFlow = $0 ? .visit : nil }
                    if let partnerAdult {
                        Label(
                            partnerAdult
                                ? state.t("Đã trưởng thành — có thể kết hôn.", "Your tama is an adult and can marry.")
                                : state.t("Chưa đủ tuổi kết hôn.", "Your tama is not old enough to marry yet."),
                            systemImage: partnerAdult ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.callout)
                        .foregroundStyle(partnerAdult ? .green : .orange)
                    }
                    Spacer()
                }
            }
            .padding(14)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var partsComposeLayout: some View {
        GeometryReader { geometry in
            // Parts chiếm khoảng 2/3; Preview giữ 1/3 và nới theo cửa sổ.
            let leftWidth = max(300, geometry.size.width * (2.0 / 3.0))
            HStack(alignment: .top, spacing: 12) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        partsCard
                        optionsCard
                    }
                    .frame(width: leftWidth - 12, alignment: .leading)
                    .padding(6)
                }
                .frame(width: leftWidth)
                .clipped()

                previewColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(6)
            }
            .padding(8)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private func useTemplateCharacter(_ id: Int) {
        applyIDText = "\(id)"
        for part in CharacterPart.allCases { selection[part] = (id, 12) }
        customColors.removeAll()
        customTones.removeAll()
        customEyeColor = nil
        state.composeSource = .parts
        visitData = nil
        partnerAdult = nil
    }

    private func sendPartsToTemplate() {
        guard let url = Bundle.module.url(forResource: "CustomTemplate_51_poses", withExtension: "png", subdirectory: "Template"),
              let image = NSImage(contentsOf: url),
              var sheet = Imaging.rgbaImage(from: image, width: TemplateLayout.sheetWidth, height: TemplateLayout.sheetHeight) else { return }
        for region in TemplateLayout.regions {
            guard let choice = selection[region.part],
                  let source = state.characterLibrary.part(id: choice.id, region.part),
                  source.images.indices.contains(region.index) else { continue }
            var raw = source.images[region.index].rgbaImage()
            if region.part == .body { _ = state.renderer.partAnchors(mutateBody: &raw) }
            let colored: RGBAImage
            if let custom = customColors[region.part] {
                colored = colorizeWithTarget(raw, targetPalette: Self.threeTonePalette(from: custom, overrides: customTones[region.part]))
            } else {
                colored = state.renderer.colorize(rgba: raw, paletteIndex: choice.palette)
            }
            guard colored.width == region.width, colored.height == region.height else { continue }
            for y in 0..<region.height {
                for x in 0..<region.width {
                    let pixel = colored.pixel(x: x, y: y)
                    let bodyControl = region.part == .body && y == 0 && x >= 1 && x < 4
                    if pixel.a == 0 && !bodyControl {
                        sheet.setPixel(x: region.x + x, y: region.y + y, r: 0, g: 0, b: 0, a: 0)
                    } else {
                        sheet.setPixel(x: region.x + x, y: region.y + y, r: pixel.r, g: pixel.g, b: pixel.b, a: 255)
                    }
                }
            }
        }
        let accessoryFront = selection[.back].flatMap { state.characterLibrary.part(id: $0.id, .back)?.accessoireOnFront } ?? true
        state.pendingCustomTemplate = (sheet, state.defaultCustomGeneID, accessoryFront, "From Parts")
        state.pendingImportToken &+= 1
        state.marriageMode = .compose
        state.composeSource = .template
        state.selectedTab = .studio
    }

    // MARK: - Thẻ chọn 4 bộ phận (gọn, các cụm nằm kề nhau)

    private var partsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(state.t("Tuỳ chỉnh bộ phận nhân vật", "Character Parts"))
                    .font(.headline)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button(state.t("Ngẫu nhiên nhân vật", "Random Character")) {
                    let random = CharacterBuilder.createRandomCharacter(
                        library: state.characterLibrary, rng: &rng)
                    selection = random
                    customColors.removeAll()
                    customTones.removeAll()
                    customEyeColor = nil
                }
                .controlSize(.small)
                Button(state.t("Ngẫu nhiên màu", "Random Colors")) {
                    customColors.removeAll()
                    customTones.removeAll()
                    customEyeColor = nil
                    for part in CharacterPart.allCases {
                        if let current = selection[part] {
                            selection[part] = (current.id, rng.next(0..<12))
                        }
                    }
                }
                .controlSize(.small)
                Button {
                    sendPartsToTemplate()
                } label: {
                    Label(state.t("Sửa chi tiết trong Template", "Edit in Template"), systemImage: "square.grid.3x3")
                }
                .controlSize(.small)
            }

            // Hàng áp dụng nhanh ID cho cả 4 bộ phận
            HStack(spacing: 10) {
                Text(state.t("Chọn nhanh", "Quick ID"))
                    .foregroundStyle(.secondary)
                    .frame(width: labelColumnWidth, alignment: .leading)
                idStepperControl(
                    currentID: Int(applyIDText) ?? 16,
                    target: .all
                )
            }

            Divider()

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 120 * responsiveFactor), spacing: 8 * responsiveFactor), count: 4),
                      spacing: 10 * responsiveFactor) {
                ForEach(CharacterPart.allCases, id: \.self) { part in
                    partRow(part)
                }
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    private func partRow(_ part: CharacterPart) -> some View {
        let currentID = selection[part]?.id ?? 16
        let currentPalette = selection[part]?.palette ?? 0
        let customRGB = customColors[part]

        return VStack(alignment: .leading, spacing: 8 * responsiveFactor) {
            partNameLabel(part)
            idStepperControl(currentID: currentID, target: .part(part),
                             palette: currentPalette, custom: customRGB)
            partColorControl(part, currentID: currentID, currentPalette: currentPalette, customRGB: customRGB)
            if let customRGB {
                let nearest = Self.nearestPaletteIndex(for: customRGB)
                Text(state.t(
                        "Màu tuỳ chỉnh sẽ gửi sang máy dưới dạng palette gần nhất #\(nearest)",
                        "Custom color will be sent to device as nearest palette #\(nearest)"
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func partNameLabel(_ part: CharacterPart) -> some View {
        Text(part.displayName)
            .font(.system(size: 15 * responsiveFactor, weight: .medium))
            .frame(width: labelColumnWidth, alignment: .leading)
    }

    private func partColorControl(_ part: CharacterPart, currentID: Int,
                                  currentPalette: Int, customRGB: RGBColor?) -> some View {
        Button {
            if customPickerColor[part] == nil {
                if let customRGB {
                    customPickerColor[part] = Self.swiftColor(customRGB)
                } else {
                    let pal = CharacterRenderer.palettes[currentPalette]
                    customPickerColor[part] = Self.swiftColor(RGBColor(r: pal[3].r, g: pal[3].g, b: pal[3].b))
                }
            }
            if part == .face, let customEyeColor {
                eyePickerColor = Self.swiftColor(customEyeColor)
            }
            colorPickerPart = part
        } label: {
            HStack(spacing: 6) {
                if let customRGB {
                    customPaletteDots(base: customRGB, overrides: customTones[part])
                    Text(state.t("Tuỳ chỉnh", "Custom"))
                        .font(.caption)
                        .frame(minWidth: 46, alignment: .leading)
                } else {
                    paletteDots(paletteIndex: currentPalette)
                    Text("#\(currentPalette)")
                        .font(.system(.callout, design: .monospaced))
                        .frame(minWidth: 28, alignment: .leading)
                }
                Image(systemName: "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10 * responsiveFactor)
            .padding(.vertical, 6 * responsiveFactor)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
        }
        .buttonStyle(.plain)
        .help(part == .face
              ? state.t("Mở bảng màu #0–#11 hoặc Tuỳ chỉnh (gói Marry gửi màu B/A/K)",
                        "Open color grid #0–#11 or Custom (Marriage packet sends B/A/K)")
              : state.t("Mở bảng chọn màu #0–#11 hoặc Custom...",
                        "Open color grid #0–#11 or Custom..."))
        .popover(
            isPresented: Binding(
                get: { colorPickerPart == part },
                set: { if !$0 && colorPickerPart == part { colorPickerPart = nil } }
            ),
            arrowEdge: .trailing
        ) {
            colorGridPopover(part: part, characterID: currentID, selectedPalette: currentPalette)
        }
    }

    private func idStepperControl(
        currentID: Int,
        target: PartPickerTarget,
        palette: Int = 0,
        custom: RGBColor? = nil
    ) -> some View {
        Button {
                partSearchText = ""
                partPickerTarget = target
        } label: {
            HStack(spacing: 8) {
                Group {
                    if case .part(let part) = target,
                       let rgba = renderSinglePartPreview(part, id: currentID, palette: palette, custom: custom,
                                                         customTones: customTones[part],
                                                         eyeColor: part == .face ? customEyeColor : nil),
                       let image = Imaging.nsImage(from: rgba) {
                        Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                    } else {
                        let id = currentID
                        let selected: [CharacterPart: (id: Int, palette: Int)] = Dictionary(
                            uniqueKeysWithValues: CharacterPart.allCases.map { part in
                                let old = selection[part] ?? (16, 0)
                                if case .all = target { return (part, (id, old.palette)) }
                                return (part, old)
                            }
                        )
                        if let rgba = composePreviewWithCustomColors(selection: selected, customColors: customColors,
                                                                     customTones: customTones, eyeColor: customEyeColor,
                                                                     small: true),
                           let image = Imaging.nsImage(from: rgba, chromaKeyGreen: true) {
                            Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                        }
                    }
                }
            .frame(width: 52 * responsiveFactor, height: 52 * responsiveFactor)
                Text("#\(currentID)")
                    .font(.system(size: 16 * responsiveFactor, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10 * responsiveFactor)
            .padding(.vertical, 7 * responsiveFactor)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary.opacity(0.30)))
        }
        .buttonStyle(.plain)
        .help(state.t("Chọn bộ phận theo hình hoặc nhập ID", "Choose a character part by preview or enter an ID"))
        .popover(
                isPresented: Binding(
                    get: { partPickerTarget == target },
                    set: { if !$0 && partPickerTarget == target { partPickerTarget = nil } }
                ),
                arrowEdge: .trailing
        ) {
            partGridPopover(target: target, currentID: currentID)
        }
    }

    // MARK: - Popover lưới chọn bộ phận (xem riêng bộ phận đang chọn)

    private func partGridPopover(target: PartPickerTarget, currentID: Int) -> some View {
        let filteredIDs = state.characterLibrary.ids.filter {
            partSearchText.isEmpty || "\($0)".contains(partSearchText)
        }
        let title: String
        let targetPart: CharacterPart?
        switch target {
        case .all:
            title = state.t("Chọn nhân vật (4 phần)", "Choose Character (All Parts)")
            targetPart = nil
        case .part(let p):
            title = state.t("Chọn \(p.displayName)", "Choose \(p.displayName)")
            targetPart = p
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(state.t("Đi tới ID", "Go to ID")).font(.caption).foregroundStyle(.secondary)
                CharacterIDField(text: $partSearchText, onSubmit: { raw in
                    guard let id = resolvedLibraryID(from: raw) else { return }
                    switch target {
                    case .all: applyIDToAllParts(id)
                    case .part(let part): setPartID(part, id: id)
                    }
                    partPickerTarget = nil
                }, onStep: { delta in
                    guard let next = adjacentID(from: currentID, delta: delta) else { return }
                    switch target {
                    case .all: applyIDToAllParts(next)
                    case .part(let part): setPartID(part, id: next)
                    }
                    partSearchText = "\(next)"
                })
                .frame(width: 72, height: 25)
                .textFieldStyle(.roundedBorder)
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                    ForEach(filteredIDs, id: \.self) { candidateID in
                        let isSelected = candidateID == currentID
                        let cacheKey = makeComposedCacheKey(targetPart: targetPart, candidateID: candidateID)
                        Button {
                            switch target {
                            case .all:
                                applyIDToAllParts(candidateID)
                            case .part(let p):
                                setPartID(p, id: candidateID)
                            }
                            partPickerTarget = nil
                        } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(nsColor: .textBackgroundColor))
                                    if let cached = composedPartCache[cacheKey] {
                                        Image(nsImage: cached)
                                            .resizable()
                                            .interpolation(.none)
                                            .aspectRatio(contentMode: .fit)
                                            .padding(4)
                                    } else {
                                        ProgressView().controlSize(.mini)
                                    }
                                }
                                .frame(width: 60, height: 60)

                                Text("#\(candidateID)")
                                    .font(.system(.caption, design: .monospaced))
                                    .fontWeight(isSelected ? .bold : .regular)
                            }
                            .padding(5)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isSelected ? Color.purple : Color.gray.opacity(0.25),
                                            lineWidth: isSelected ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if composedPartCache[cacheKey] == nil {
                                let rgba: RGBAImage?
                                if let targetPart {
                                    let current = selection[targetPart]
                                    rgba = renderSinglePartPreview(
                                        targetPart,
                                        id: candidateID,
                                        palette: current?.palette ?? 0,
                                        custom: customColors[targetPart],
                                        customTones: customTones[targetPart],
                                        eyeColor: targetPart == .face ? customEyeColor : nil
                                    )
                                } else {
                                    var testSel = selection
                                    for p in CharacterPart.allCases {
                                        testSel[p] = (candidateID, selection[p]?.palette ?? 0)
                                    }
                                    rgba = composePreviewWithCustomColors(selection: testSel, customColors: customColors,
                                                                          customTones: customTones, eyeColor: customEyeColor,
                                                                          small: true)
                                }
                                if let rgba,
                                   let ns = Imaging.nsImage(from: rgba, chromaKeyGreen: true) {
                                    composedPartCache[cacheKey] = ns
                                }
                            }
                        }
                    }
                }
                .padding(4)
            }
            .frame(height: 330)
        }
        .padding(14)
        .frame(width: 390)
    }

    private func makeComposedCacheKey(targetPart: CharacterPart?, candidateID: Int) -> ComposedPartCacheKey {
        func idFor(_ p: CharacterPart) -> Int {
            if targetPart == nil || targetPart == p { return candidateID }
            return selection[p]?.id ?? 16
        }
        return ComposedPartCacheKey(
            target: targetPart,
            candidateID: candidateID,
            bodyID: idFor(.body),
            bodyPal: selection[.body]?.palette ?? 0,
            bodyCustom: customColors[.body],
            faceID: idFor(.face),
            facePal: selection[.face]?.palette ?? 0,
            faceCustom: customColors[.face],
            headID: idFor(.head),
            headPal: selection[.head]?.palette ?? 0,
            headCustom: customColors[.head],
            backID: idFor(.back),
            backPal: selection[.back]?.palette ?? 0,
            backCustom: customColors[.back],
            eyeColor: customEyeColor
        )
    }

    // MARK: - Popover chọn màu (#0–#11 + ô thứ 13 Custom...)

    private func colorGridPopover(part: CharacterPart, characterID: Int, selectedPalette: Int) -> some View {
        let isCustomActive = customColors[part] != nil
        let columns = [GridItem(.adaptive(minimum: 74), spacing: 8)]
        let currentCustom = customColors[part] ?? RGBColor(r: 120, g: 180, b: 255)
        let customBinding = Binding<Color>(
            get: { customPickerColor[part] ?? Self.swiftColor(currentCustom) },
            set: { newColor in
                customPickerColor[part] = newColor
                let rgb = Self.rgbColor(from: newColor)
                customColors[part] = rgb
                customTones[part] = .derived(from: rgb)
                composedPartCache.removeAll()
            }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(state.t("Chọn màu \(part.displayName) (#\(characterID))",
                             "Choose \(part.displayName) Color (#\(characterID))"))
                    .font(.headline)
                Spacer()
                if part == .face {
                    Text(state.t("Face gửi #0 khi Marry", "Face sends #0 in Marry"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(0..<12, id: \.self) { paletteIndex in
                    let isSelected = !isCustomActive && paletteIndex == selectedPalette
                    let key = PartColorCacheKey(part: part, id: characterID, palette: paletteIndex)
                    Button {
                        customColors[part] = nil
                        customTones[part] = nil
                        if part == .face {
                            customEyeColor = nil
                            eyePickerColor = Self.swiftColor(detectedFaceEyeColor(id: characterID,
                                                                                  palette: paletteIndex))
                        }
                        selection[part] = (characterID, paletteIndex)
                        composedPartCache.removeAll()
                        colorPickerPart = nil
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                if let cached = colorVariantCache[key] {
                                    Image(nsImage: cached)
                                        .resizable()
                                        .interpolation(.none)
                                        .aspectRatio(contentMode: .fit)
                                        .padding(4)
                                } else {
                                    Text("None")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 58, height: 58)

                            HStack(spacing: 4) {
                                paletteDots(paletteIndex: paletteIndex)
                                Text("#\(paletteIndex)")
                                    .font(.system(.caption, design: .monospaced))
                                    .fontWeight(isSelected ? .bold : .regular)
                            }
                        }
                        .padding(6)
                        .background(isSelected ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                                        lineWidth: isSelected ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if colorVariantCache[key] == nil,
                           let rgba = renderSinglePartPreview(part, id: characterID, palette: paletteIndex,
                                                             custom: nil),
                           let ns = Imaging.nsImage(from: rgba) {
                            colorVariantCache[key] = ns
                        }
                    }
                }

                // Ô thứ 13: Custom...
                VStack(spacing: 4) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                        if let rgba = renderSinglePartPreview(part, id: characterID, palette: selectedPalette,
                                                              custom: currentCustom, customTones: customTones[part],
                                                              eyeColor: part == .face ? customEyeColor : nil),
                           let ns = Imaging.nsImage(from: rgba) {
                            Image(nsImage: ns)
                                .resizable()
                                .interpolation(.none)
                                .aspectRatio(contentMode: .fit)
                                .padding(4)
                        } else {
                            Image(systemName: "paintpalette")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 58, height: 58)

                    HStack(spacing: 4) {
                        customPaletteDots(base: currentCustom, overrides: customTones[part])
                        Text("Custom...")
                            .font(.caption2)
                            .fontWeight(isCustomActive ? .bold : .regular)
                    }
                }
                .padding(6)
                .background(isCustomActive ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isCustomActive ? Color.accentColor : Color.secondary.opacity(0.25),
                                lineWidth: isCustomActive ? 2 : 1)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    let chosen = Self.rgbColor(from: customBinding.wrappedValue)
                    customColors[part] = chosen
                    customTones[part] = .derived(from: chosen)
                    if part == .face, let customEyeColor {
                        eyePickerColor = Self.swiftColor(customEyeColor)
                    }
                    composedPartCache.removeAll()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(state.t("Màu bảng tuỳ chỉnh:", "Custom palette:"))
                        .font(.caption)
                    toneColorControl(part: part, tone: .light, title: state.t("Sáng", "Light"))
                    toneColorControl(part: part, tone: .mid, title: state.t("Gốc", "Mid"))
                    toneColorControl(part: part, tone: .dark, title: state.t("Đậm", "Dark"))
                }
                HStack {
                    Spacer()
                    Button(state.t("Áp dụng", "Apply")) {
                        let base = Self.rgbColor(from: customBinding.wrappedValue)
                        customColors[part] = base
                        customTones[part] = customTones[part] ?? .derived(from: base)
                        composedPartCache.removeAll()
                        colorPickerPart = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .frame(width: 360)
    }

    private func paletteDots(paletteIndex: Int) -> some View {
        let pal = CharacterRenderer.palettes[min(max(paletteIndex, 0), CharacterRenderer.palettes.count - 1)]
        return HStack(spacing: 1) {
            ForEach([0, 3, 5], id: \.self) { idx in
                let c = pal[idx]
                Rectangle()
                    .fill(Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255))
                    .frame(width: 8 * responsiveFactor, height: 16 * responsiveFactor)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.secondary.opacity(0.35), lineWidth: 0.5))
    }

    private func customPaletteDots(base: RGBColor, overrides: CustomTones? = nil) -> some View {
        let tones = Self.threeTonePalette(from: base, overrides: overrides)
        return HStack(spacing: 1) {
            ForEach([0, 3, 5], id: \.self) { idx in
                let c = tones[idx]
                Rectangle()
                    .fill(Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255))
                    .frame(width: 8 * responsiveFactor, height: 16 * responsiveFactor)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.secondary.opacity(0.35), lineWidth: 0.5))
    }

    private enum PaletteTone { case light, mid, dark }

    private func toneColorControl(part: CharacterPart, tone: PaletteTone, title: String) -> some View {
        let base = customColors[part] ?? RGBColor(r: 120, g: 180, b: 255)
        let tones = customTones[part] ?? .derived(from: base)
        let rgb: RGBColor
        switch tone {
        case .light: rgb = tones.light
        case .mid: rgb = tones.mid
        case .dark: rgb = tones.dark
        }
        return HStack(spacing: 2) {
            ColorPicker(title, selection: Binding(
                get: { Self.swiftColor(rgb) },
                set: { color in
                    var updated = customTones[part] ?? .derived(from: customColors[part] ?? base)
                    let value = Self.rgbColor(from: color)
                    switch tone {
                    case .light: updated.light = value
                    case .mid: updated.mid = value
                    case .dark: updated.dark = value
                    }
                    customTones[part] = updated
                    customColors[part] = updated.mid
                    customPickerColor[part] = Self.swiftColor(updated.mid)
                    composedPartCache.removeAll()
                }
            ), supportsOpacity: false)
            .labelsHidden()
            .help(title)
            Text(title.prefix(1))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Thẻ tuỳ chọn nhân vật

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(state.t("Thông số nhân vật", "Character Options"))
                .font(.headline)

            HStack(spacing: 10) {
                Text(state.t("Giới tính", "Sex"))
                    .frame(width: labelColumnWidth, alignment: .leading)
                Picker("", selection: Binding(
                    get: { randomSex ? 2 : Int(sex) },
                    set: { value in
                        randomSex = value == 2
                        if value < 2 { sex = UInt8(value) }
                    }
                )) {
                    Text(state.t("Nam", "Male")).tag(0)
                    Text(state.t("Nữ", "Female")).tag(1)
                    Text(state.t("Ngẫu nhiên", "Random")).tag(2)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
            }

            HStack(spacing: 10) {
                Text(state.t("Ngôn ngữ", "Language"))
                    .frame(width: labelColumnWidth, alignment: .leading)
                Picker("", selection: $language) {
                    Text("Japanese").tag(TamagoString.Language.japanese)
                    Text("English").tag(TamagoString.Language.english)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }

            HStack(spacing: 10) {
                Text("DNA")
                    .frame(width: labelColumnWidth, alignment: .leading)
                Picker("", selection: $dnaType) {
                    Text("Marry").tag(CharacterDNA.DNAType.marry)
                    Text("Get Character").tag(CharacterDNA.DNAType.getCharacter)
                    Text("Random DNA").tag(CharacterDNA.DNAType.randomDNA)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 340)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    // MARK: - Cột xem trước bên phải (nằm ngay sát panel bộ phận)

    private var previewColumn: some View {
        VStack(spacing: 10) {
            Text(state.t("Xem trước ghép hình", "Preview"))
                .font(.headline)
            GeometryReader { geometry in
                ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(nsColor: .controlBackgroundColor))
                if let preview {
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.none)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    Text(state.t("Không có bản xem trước", "No preview"))
                        .foregroundStyle(.secondary)
                }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.25)))

            Text("B #\(selection[.body]?.id ?? 0) · M #\(selection[.face]?.id ?? 0) · A #\(selection[.head]?.id ?? 0) · K #\(selection[.back]?.id ?? 0)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)

            Button {
                if let preview {
                    AppState.saveImage(preview, suggestedName: "character.png")
                }
            } label: {
                Label(state.t("Lưu ảnh PNG…", "Save Image…"), systemImage: "square.and.arrow.down")
            }
            .disabled(preview == nil)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    // MARK: - Render màu tuỳ chỉnh (chỉ dùng cho hiển thị & xuất PNG)

    private static func threeTonePalette(from base: RGBColor, overrides: CustomTones? = nil) -> [(r: UInt8, g: UInt8, b: UInt8)] {
        func blend(_ a: RGBColor, _ b: RGBColor, t: Double) -> (r: UInt8, g: UInt8, b: UInt8) {
            let r = Int((Double(a.r) * (1 - t) + Double(b.r) * t).rounded())
            let g = Int((Double(a.g) * (1 - t) + Double(b.g) * t).rounded())
            let bl = Int((Double(a.b) * (1 - t) + Double(b.b) * t).rounded())
            return (UInt8(min(max(r, 0), 255)), UInt8(min(max(g, 0), 255)), UInt8(min(max(bl, 0), 255)))
        }
        let derivedLight = blend(base, RGBColor(r: 255, g: 255, b: 255), t: 0.45)
        let derivedDark = blend(base, RGBColor(r: 0, g: 0, b: 0), t: 0.42)
        let light = overrides.map { (r: $0.light.r, g: $0.light.g, b: $0.light.b) } ?? derivedLight
        let mid = overrides.map { (r: $0.mid.r, g: $0.mid.g, b: $0.mid.b) } ?? (r: base.r, g: base.g, b: base.b)
        let dark = overrides.map { (r: $0.dark.r, g: $0.dark.g, b: $0.dark.b) } ?? derivedDark
        return [light, light, light, mid, mid, dark, dark, dark]
    }

    private static func nearestPaletteIndex(for base: RGBColor) -> Int {
        let tones = threeTonePalette(from: base)
        var bestIdx = 0
        var bestScore = Double.greatestFiniteMagnitude
        for idx in 0..<12 {
            let pal = CharacterRenderer.palettes[idx]
            let dLight = CharacterRenderer.colorDistance(tones[0], pal[1])
            let dBase = CharacterRenderer.colorDistance(tones[3], pal[3])
            let dDark = CharacterRenderer.colorDistance(tones[5], pal[6])
            let score = dBase * 2.0 + dLight + dDark
            if score < bestScore {
                bestScore = score
                bestIdx = idx
            }
        }
        return bestIdx
    }

    private static func swiftColor(_ rgb: RGBColor) -> Color {
        Color(red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255)
    }

    private static func rgbColor(from color: Color) -> RGBColor {
        guard let ns = NSColor(color).usingColorSpace(.deviceRGB) else {
            return RGBColor(r: 120, g: 180, b: 255)
        }
        return RGBColor(
            r: UInt8(max(0, min(1, ns.redComponent)) * 255),
            g: UInt8(max(0, min(1, ns.greenComponent)) * 255),
            b: UInt8(max(0, min(1, ns.blueComponent)) * 255)
        )
    }

    /// Match only the documented recolorable reference shades. Accent colors unique to an
    /// item (for example green/orange decorations) remain untouched.
    private func colorizeWithTarget(_ rgba: RGBAImage, targetPalette: [(r: UInt8, g: UInt8, b: UInt8)]) -> RGBAImage {
        let reference = CharacterRenderer.palettes[12]
        guard rgba.width > 0, rgba.height > 0, !targetPalette.isEmpty else { return rgba }
        var out = rgba
        let key = rgba.pixel(x: 0, y: 0)
        for y in 0..<rgba.height {
            for x in 0..<rgba.width {
                let p = rgba.pixel(x: x, y: y)
                var rgb = (r: p.r, g: p.g, b: p.b)
                for index in reference.indices where CharacterRenderer.colorDistance(reference[index], rgb) <= CharacterRenderer.colorDelta {
                    let slot = index * (targetPalette.count - 1) / max(1, reference.count - 1)
                    rgb = targetPalette[min(slot, targetPalette.count - 1)]
                    break
                }
                let transparent = p.r == key.r && p.g == key.g && p.b == key.b
                out.setPixel(x: x, y: y, r: rgb.r, g: rgb.g, b: rgb.b, a: transparent ? 0 : p.a)
            }
        }
        return out
    }

    private func renderSinglePartPreview(_ part: CharacterPart, id: Int, palette: Int, custom: RGBColor?,
                                         customTones: CustomTones? = nil, eyeColor: RGBColor? = nil) -> RGBAImage? {
        if part == .face {
            guard let partData = state.characterLibrary.part(id: id, .face),
                  let source = partData.validImage(at: 0) ?? partData.images.first,
                  !CharacterLibrary.isImageEmpty(source) else { return nil }
            let target: [(r: UInt8, g: UInt8, b: UInt8)] = custom.map {
                Self.threeTonePalette(from: $0, overrides: customTones)
            } ?? CharacterRenderer.palettes[min(max(palette, 0), 11)]
            return recolorFace(source.rgbaImage(), targetPalette: target, eyeColor: eyeColor)
        }
        guard let partData = state.characterLibrary.part(id: id, part),
              let source = partData.validImage(at: 0) ?? partData.images.first,
              !CharacterLibrary.isImageEmpty(source) else { return nil }
        var raw = source.rgbaImage()
        if part == .body { _ = state.renderer.partAnchors(mutateBody: &raw) }
        let target = custom.map { Self.threeTonePalette(from: $0, overrides: customTones) }
            ?? CharacterRenderer.palettes[min(max(palette, 0), CharacterRenderer.palettes.count - 1)]
        return colorizeWithTarget(raw, targetPalette: target)
    }

    /// Recolor only the standard reference shades; preserve all face-specific colors such
    /// as eye whites, iris/ink, blush and mouth unless they are part of that reference ramp.
    private func recolorFace(
        _ source: RGBAImage,
        targetPalette: [(r: UInt8, g: UInt8, b: UInt8)],
        eyeColor: RGBColor?
    ) -> RGBAImage {
        colorizeWithTarget(source, targetPalette: targetPalette)
    }

    private static func paletteEyeColor(_ palette: Int) -> RGBColor {
        let slot = CharacterRenderer.palettes[min(max(palette, 0), 11)][7]
        return RGBColor(r: slot.r, g: slot.g, b: slot.b)
    }

    private func detectedFaceEyeColor(id: Int, palette: Int) -> RGBColor {
        guard let image = state.renderer.renderPartPreview(.face, id: id, palette: palette) else {
            return Self.paletteEyeColor(palette)
        }
        var counts: [UInt32: Int] = [:]
        for y in 0..<image.height {
            for x in 0..<image.width {
                let p = image.pixel(x: x, y: y)
                guard p.a > 0 else { continue }
                // Face frames contain eyes in the upper-middle band. Exclude cheeks, mouth/beard and outer contour.
                guard x >= image.width / 6, x < image.width * 5 / 6,
                      y >= image.height / 8, y < image.height * 3 / 4 else { continue }
                let luminance = (Int(p.r) * 30 + Int(p.g) * 59 + Int(p.b) * 11) / 100
                guard luminance < 100 else { continue }
                let key = UInt32(p.r) << 16 | UInt32(p.g) << 8 | UInt32(p.b)
                counts[key, default: 0] += 1
            }
        }
        guard let mostCommon = counts.max(by: { $0.value < $1.value })?.key else {
            return Self.paletteEyeColor(palette)
        }
        return RGBColor(r: UInt8((mostCommon >> 16) & 0xFF),
                        g: UInt8((mostCommon >> 8) & 0xFF),
                        b: UInt8(mostCommon & 0xFF))
    }

    private func composePreviewWithCustomColors(
        selection: [CharacterPart: (id: Int, palette: Int)],
        customColors: [CharacterPart: RGBColor],
        customTones: [CharacterPart: CustomTones] = [:],
        eyeColor: RGBColor? = nil,
        small: Bool = false
    ) -> RGBAImage? {
        var layers: [CharacterPart: TamagoImageData] = [:]
        for part in CharacterPart.allCases {
            let idx = small ? part.smallImageIndex : 0
            guard let choice = selection[part],
                  let partData = state.characterLibrary.part(id: choice.id, part),
                  let image = partData.validImage(at: idx)
                    ?? (partData.images.indices.contains(idx) ? partData.images[idx] : nil)
            else { continue }
            layers[part] = image
        }
        guard !layers.isEmpty else { return nil }

        let width = small ? 48 : 64
        let height = small ? 40 : 64
        let offsetX = 8
        let offsetY = small ? 4 : 6
        var canvas = RGBAImage(width: width, height: height, fill: (0, 255, 0, 255))

        var bodyRaw: RGBAImage?
        let anchors: [CharacterPart: (x: Int, y: Int)]
        if let bodyImage = layers[.body] {
            var raw = bodyImage.rgbaImage()
            anchors = state.renderer.partAnchors(mutateBody: &raw)
            bodyRaw = raw
        } else {
            anchors = small
                ? [.head: (15, 14), .face: (15, 20), .back: (15, 27)]
                : [.head: (22, 19), .face: (22, 28), .back: (22, 37)]
        }
        let onFront = selection[.back].flatMap { state.characterLibrary.part(id: $0.id, .back)?.accessoireOnFront } ?? false
        let order: [CharacterPart] = onFront ? [.body, .head, .face, .back] : [.back, .body, .head, .face]

        for part in order {
            guard let choice = selection[part], let source = layers[part] else { continue }
            let raw = (part == .body ? bodyRaw : nil) ?? source.rgbaImage()
            let layer: RGBAImage
            if part == .face {
                let target: [(r: UInt8, g: UInt8, b: UInt8)] = customColors[.face].map {
                    Self.threeTonePalette(from: $0, overrides: customTones[.face])
                } ?? CharacterRenderer.palettes[min(max(choice.palette, 0), 11)]
                layer = recolorFace(raw, targetPalette: target, eyeColor: eyeColor)
            } else if let custom = customColors[part] {
                layer = colorizeWithTarget(raw, targetPalette: Self.threeTonePalette(from: custom, overrides: customTones[part]))
            } else {
                let palette = CharacterRenderer.palettes[min(max(choice.palette, 0), CharacterRenderer.palettes.count - 1)]
                layer = colorizeWithTarget(raw, targetPalette: palette)
            }
            let finalLayer = layer
            let originX: Int
            let originY: Int
            if part == .body {
                originX = offsetX
                originY = offsetY
            } else {
                let anchor = anchors[part] ?? (0, 0)
                originX = offsetX + anchor.x - source.width / 2
                originY = offsetY + anchor.y - source.height / 2
            }
            for y in 0..<finalLayer.height {
                for x in 0..<finalLayer.width {
                    let p = finalLayer.pixel(x: x, y: y)
                    guard p.a == 255 else { continue }
                    let cx = originX + x
                    let cy = originY + y
                    guard cx >= 0, cy >= 0, cx < canvas.width, cy < canvas.height else { continue }
                    canvas.setPixel(x: cx, y: cy, r: p.r, g: p.g, b: p.b, a: 255)
                }
            }
        }
        return canvas
    }

    // MARK: - Hỗ trợ ID

    private func adjacentID(from current: Int, delta: Int) -> Int? {
        let ids = state.characterLibrary.ids
        guard !ids.isEmpty else { return nil }
        if let idx = ids.firstIndex(of: current) {
            let next = min(max(0, idx + delta), ids.count - 1)
            return ids[next]
        }
        return delta > 0 ? (ids.first { $0 > current } ?? ids.last) : (ids.last { $0 < current } ?? ids.first)
    }

    private func resolvedLibraryID(from raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let num = Int(trimmed) else { return nil }
        let ids = state.characterLibrary.ids
        if ids.contains(num) { return num }
        return nil
    }

    private func isValidCharacterID(_ raw: String) -> Bool {
        guard let id = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return state.characterLibrary.ids.contains(id)
    }

    private func setPartID(_ part: CharacterPart, id: Int) {
        let palette = selection[part]?.palette ?? 0
        selection[part] = (id, palette)
    }

    private func applyIDToAllParts(_ id: Int) {
        applyIDText = "\(id)"
        for part in CharacterPart.allCases {
            setPartID(part, id: id)
        }
    }

    private func applyPendingCharacterIfNeeded() {
        guard let pending = state.pendingMarriageCharacterID else { return }
        applyIDText = "\(pending)"
        customColors.removeAll()
        for part in CharacterPart.allCases {
            selection[part] = (pending, 12) // Reference palette keeps the stored character colors intact.
        }
        state.pendingMarriageCharacterID = nil
    }

    // MARK: - Khôi phục phiên visit (học theo Weddingotchi)

    @ViewBuilder
    private var visitRecoveryBanner: some View {
        if let saved = state.visitStore.session {
            HStack(spacing: 8) {
                Image(systemName: saved.uncertain ? "exclamationmark.triangle.fill" : "clock.arrow.circlepath")
                    .foregroundStyle(saved.uncertain ? Color.orange : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(saved.uncertain
                         ? state.t("Phiên visit chưa chắc chắn — lần gửi Marriage trước chưa rõ kết quả",
                                   "Uncertain visit session — previous Marriage result unclear")
                         : state.t("Có phiên visit đã lưu", "Saved visit session available"))
                        .font(.callout).bold()
                    Text("\(saved.created.formatted(date: .abbreviated, time: .shortened)) · VisitorID \(saved.visitorID)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if saved.uncertain {
                    Button(state.t("Đã kiểm tra — không kết hôn", "Checked — not married")) {
                        state.visitStore.update(uncertain: false, ineligible: true)
                        partnerAdult = false
                        session.statusText = state.t(
                            "Đã đánh dấu phiên visit là không kết hôn được — dùng Send Back để đưa tama về.",
                            "Marked visit session as ineligible — use Send Back to return your tama."
                        )
                    }
                }
                Button(state.t("Xuất khôi phục…", "Export Recovery…")) {
                    if let data = state.visitStore.exportData() {
                        AppState.saveData(data, suggestedName: "MyMeets-visit-recovery.json")
                    }
                }
                Button(state.t("Nhập khôi phục…", "Import Recovery…")) { importRecovery() }
                Button(state.t("Xoá phiên", "Clear")) {
                    state.visitStore.clear()
                    visitData = nil
                    partnerAdult = nil
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func restoreVisit() {
        guard visitData == nil, let saved = state.visitStore.session,
              let data = saved.visitData else { return }
        visitData = data
        partnerAdult = TmgcFlows.isCharacterAdult(visitData: data, library: state.characterLibrary)
        session.statusText = saved.uncertain
            ? state.t("Đã khôi phục phiên visit dang dở (kết quả lần gửi Marriage trước chưa rõ).",
                      "Restored uncertain visit session.")
            : state.t("Đã khôi phục phiên visit đã lưu.", "Restored saved visit session.")
    }

    private func importRecovery() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        if state.visitStore.importData(data) {
            visitData = nil
            partnerAdult = nil
            restoreVisit()
        } else {
            session.statusText = state.t("File khôi phục không hợp lệ.", "Invalid recovery file.")
        }
    }

    // MARK: - BLE Visit / Marry / Send Back

    private func visit() {
        session.run(flow: .visit) {
            guard let data = await state.flows.sendVisit() else {
                let err = state.t(
                    "Không nhận được dữ liệu Visit — kiểm tra kết nối BLE và đặt máy ở Connection → App → Visit rồi bấm Thử lại.",
                    "Visit failed — check BLE connection and place Tamagotchi at Connection → App → Visit, then Retry."
                )
                return ("Visit failed.", err)
            }
            visitData = data
            partnerAdult = TmgcFlows.isCharacterAdult(visitData: data, library: state.characterLibrary)
            state.visitStore.save(VisitSession(
                created: Date(),
                visitorID: state.device.visitorID,
                visitDataBase64: data.base64EncodedString(),
                uncertain: false,
                ineligible: partnerAdult != true,
                incomplete: false))
            return (
                partnerAdult == true
                    ? state.t("Visit xong — tama đã trưởng thành, có thể kết hôn.",
                              "Visit complete — your tama can marry.")
                    : state.t("Visit xong — tama chưa đủ tuổi kết hôn.",
                              "Visit complete — your tama is too young to marry."),
                nil
            )
        }
    }

    private func marry() {
        guard let data = visitData else { return }
        let chosenSex: UInt8 = randomSex ? UInt8(rng.next(0..<2)) : sex
        var rngCopy = rng
        var bluetoothSelection = selection
        for part in CharacterPart.allCases {
            if let custom = customColors[part], let cur = bluetoothSelection[part] {
                bluetoothSelection[part] = (cur.id, Self.nearestPaletteIndex(for: custom))
            }
        }
        guard let payload = TmgcFlows.buildMarriagePayload(
            visitData: data,
            selection: bluetoothSelection,
            characterColors: characterColors,
            sex: chosenSex,
            language: language,
            dnaType: dnaType,
            library: state.characterLibrary,
            renderer: state.renderer,
            rng: &rngCopy) else {
            session.statusText = state.t("Không dựng được dữ liệu kết hôn.", "Could not build the marriage data.")
            return
        }
        rng = rngCopy
        let visitorID = state.device.visitorID
        state.visitStore.update(uncertain: true)
        session.run(flow: .visit) {
            let ok = await state.flows.sendMarriage(visitorID: visitorID, payload: payload)
            if ok {
                state.visitStore.update(uncertain: false)
                return (state.t("Đã gửi kết hôn thành công!", "Marriage sent!"), nil)
            }
            let err = state.t(
                "Gửi Marriage thất bại — kiểm tra máy Tamagotchi; phiên visit vẫn được giữ để khôi phục hoặc Thử lại (Refresh).",
                "Marriage failed — check your Tamagotchi; visit session kept for recovery or Retry (Refresh)."
            )
            return ("Marriage failed.", err)
        }
    }

    private func sendBack() {
        session.run(flow: .visit) {
            let ok = await state.flows.sendTamagotchiBack()
            if ok {
                visitData = nil
                partnerAdult = nil
                state.visitStore.clear()
                return (state.t("Đã đưa tama về máy.", "Your tama was sent back."), nil)
            }
            let err = state.t(
                "Đưa tama về (Send Back) thất bại — kiểm tra kết nối BLE và thử lại.",
                "Send back failed — check BLE connection and Retry."
            )
            return ("Send back failed.", err)
        }
    }
}

/// Text field for character IDs. NSTextField repeats keyDown while an arrow key is held,
/// so keyboard stepping works on the app's macOS 13 deployment target too.
private struct CharacterIDField: NSViewRepresentable {
    @Binding var text: String
    let onSubmit: (String) -> Void
    let onStep: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> ArrowTextField {
        let field = ArrowTextField()
        field.delegate = context.coordinator
        field.bezelStyle = .roundedBezel
        field.isBordered = true
        field.isEditable = true
        field.isSelectable = true
        field.alignment = .right
        field.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        field.stringValue = text
        field.onStep = onStep
        return field
    }

    func updateNSView(_ field: ArrowTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.onStep = onStep
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CharacterIDField
        init(_ parent: CharacterIDField) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.onSubmit((control as? NSTextField)?.stringValue ?? parent.text)
            return true
        }
    }

    final class ArrowTextField: NSTextField {
        var onStep: (Int) -> Void = { _ in }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 126 { onStep(1); return }
            if event.keyCode == 125 { onStep(-1); return }
            super.keyDown(with: event)
        }
    }
}

/// Lưới chọn nhân vật trực quan (dùng cho Studio Wallpaper preview).
struct CharacterGridPickerSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    let part: CharacterPart?
    let currentID: Int
    let onSelect: (Int) -> Void

    @State private var search = ""
    @State private var previewFullCharacter: Bool = false
    @State private var thumbs: [Int: NSImage] = [:]

    private var filteredIDs: [Int] {
        state.characterLibrary.ids.filter {
            search.isEmpty || "\($0)".contains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(part.map { state.t("Chọn \($0.displayName)", "Choose \($0.displayName)") }
                     ?? state.t("Chọn nhân vật", "Choose Character"))
                    .font(.headline)
                Spacer()
                if part != nil {
                    Toggle(state.t("Hiện cả nhân vật", "Show full character"), isOn: $previewFullCharacter)
                        .toggleStyle(.checkbox)
                        .onChange(of: previewFullCharacter) { _ in thumbs.removeAll() }
                }
                TextField(state.t("Tìm ID…", "Search ID…"), text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 10) {
                    ForEach(filteredIDs, id: \.self) { id in
                        let isSelected = id == currentID
                        Button {
                            onSelect(id)
                            dismiss()
                        } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                    if let img = thumbs[id] {
                                        Image(nsImage: img)
                                            .resizable()
                                            .interpolation(.none)
                                            .aspectRatio(contentMode: .fit)
                                            .padding(4)
                                    } else {
                                        Text("None").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 60, height: 60)
                                Text("#\(id)")
                                    .font(.system(.caption, design: .monospaced))
                            }
                            .padding(6)
                            .background(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                                        lineWidth: isSelected ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .task(id: "\(id)-\(previewFullCharacter)") {
                            if thumbs[id] == nil {
                                if let part, !previewFullCharacter {
                                    if let rgba = state.renderer.renderPartPreview(part, id: id, palette: 0) {
                                        thumbs[id] = Imaging.nsImage(from: rgba)
                                    }
                                } else {
                                    let sel: [CharacterPart: (id: Int, palette: Int)] = [
                                        .body: (id, 0), .face: (id, 0), .head: (id, 0), .back: (id, 0),
                                    ]
                                    if let rgba = state.renderer.compose(selection: sel, small: true) {
                                        thumbs[id] = Imaging.nsImage(from: rgba, chromaKeyGreen: true)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(4)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))

            HStack {
                Text(state.t("\(filteredIDs.count) nhân vật", "\(filteredIDs.count) characters"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(state.t("Đóng", "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 580, height: 480)
    }
}
