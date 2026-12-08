import SwiftUI
import AppKit

/// Tab Studio (từ Meets Studio) — dùng PixelEditor dùng chung:
/// - Wallpaper: 1 ảnh 128×128 + xem trước nhân vật đứng trên nền.
/// - Food: pager 3 frame 24×24 (Chưa ăn / Cắn 1 / Cắn 2) + Destination + Hunger 0–6 + Happiness 0–100.
/// - Item: pager 5 ảnh 128×128 + Animation + Happiness.
struct StudioView: View {
    private enum Mode: String, CaseIterable {
        case wallpaper = "Wallpaper"
        case food = "Food"
        case item = "Item"
    }

    @EnvironmentObject var state: AppState
    @StateObject private var editor = PixelEditorModel(image: .blank(width: 128, height: 128))
    @State private var mode: Mode = .wallpaper
    @State private var activeSlot = 0
    @State private var slotDocuments: [Mode: [PixelDocumentSnapshot?]] = [
        .wallpaper: [nil], .food: [nil, nil, nil], .item: [nil, nil, nil, nil, nil],
    ]
    @State private var name = ""
    @State private var priceText = "1500"
    @State private var idText = "50000"
    @State private var foodDestination: TamagoDestination = .storageFood
    @State private var hunger = 0
    @State private var happiness = 0
    @State private var animation = 0
    @State private var status = ""
    @State private var showImport = false
    @State private var showCharacterPicker = false
    @State private var previewCharacterID = 16
    @State private var initialized = false
    @StateObject private var session = BLESessionViewModel()
    @State private var gotchiText = "0"

    private var gotchiPoints: UInt32 {
        UInt32(min(max(Int(gotchiText) ?? 0, 0), 99_999))
    }

    private var slotCount: Int {
        switch mode {
        case .wallpaper: return 1
        case .food: return 3
        case .item: return 5
        }
    }

    private var slotSize: Int { mode == .food ? 24 : 128 }

    private func slotLabel(_ index: Int) -> String {
        switch mode {
        case .wallpaper: return "Wallpaper"
        case .food:
            return state.uiLanguage == .vietnamese
                ? ["Chưa ăn", "Cắn 1", "Cắn 2"][index]
                : ["Whole", "Bite 1", "Bite 2"][index]
        case .item:
            return state.t("Ảnh \(index + 1)", "Frame \(index + 1)")
        }
    }

    var body: some View {
        GeometryReader { geometry in
        VStack(alignment: .leading, spacing: 10) {
            BLEPanel(session: session, defaultFlow: .download)
            sendBar

            HStack(spacing: 12) {
                Picker("", selection: Binding(get: { mode }, set: { selectMode($0) })) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)

                Button {
                    openExisting()
                } label: {
                    Label(state.t("Mở .tamago…", "Open .tamago…"), systemImage: "folder")
                }

                Button {
                    showImport = true
                } label: {
                    Label(state.t("Nhập ảnh (WebMeets)…", "Import Image (WebMeets)…"), systemImage: "photo")
                }

                Spacer()
                if !status.isEmpty {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                // Cột trái: Pager + PixelEditor chiếm toàn bộ chiều cao còn lại
                VStack(alignment: .leading, spacing: 8) {
                    if slotCount > 1 {
                        slotPager
                    }
                    PixelEditorView(model: editor, title: slotLabel(activeSlot))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

                // Cột phải: thuộc tính + compile + xem trước wallpaper (cuộn được)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        formCard
                        if mode == .wallpaper {
                            wallpaperPreviewCard
                        }
                    }
                }
                .frame(width: min(max(300, geometry.size.width * 0.40),
                                  480 * state.interfaceScale.rawValue))
            }
            .frame(maxHeight: .infinity)
        }
        .padding(14)
        .frame(width: geometry.size.width, height: geometry.size.height)
        .onAppear {
            if !initialized {
                initialized = true
                if let doc = storedDocument(0, in: .wallpaper) {
                    editor.load(document: doc)
                } else {
                    editor.load(image: .blank(width: 128, height: 128))
                }
                suggestNextID()
                if state.characterLibrary.ids.contains(16) { previewCharacterID = 16 }
                else if let first = state.characterLibrary.ids.first { previewCharacterID = first }
            }
            applyPendingImports()
        }
        .onChange(of: state.pendingImportToken) { _ in applyPendingImports() }
        .sheet(isPresented: $showImport) {
            ImageImportSheet(targetWidth: slotSize, targetHeight: slotSize) { converted in
                editor.importAsNewLayer(converted, name: state.t("Ảnh nhập", "Imported"), slot0IsTransparent: false)
                commitEditor()
            }
            .environmentObject(state)
        }
        .sheet(isPresented: $showCharacterPicker) {
            CharacterGridPickerSheet(part: nil, currentID: previewCharacterID) { chosenID in
                previewCharacterID = chosenID
            }
            .environmentObject(state)
        }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Gửi thẳng lên máy (tích hợp vào khung Connect)

    private var sendBar: some View {
        HStack(spacing: 8) {
            Text(state.t("Gửi vật phẩm đang sửa:", "Send current item:"))
                .font(.callout.bold())
            Text("Gotchi Points").foregroundStyle(.secondary)
            TextField("0", text: $gotchiText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 76)
                .multilineTextAlignment(.trailing)
                .font(.system(.body, design: .monospaced))
            ForEach(["0", "1000", "10000", "99999"], id: \.self) { preset in
                Button(preset) { gotchiText = preset }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Spacer(minLength: 8)
            Button {
                sendCurrentItem()
            } label: {
                Label(state.t("Gửi lên máy", "Send to Device"), systemImage: "paperplane.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(!state.device.isConnected || session.isBusy)
            .onHover { hovering in
                session.hoveredFlow = hovering ? .download : nil
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary.opacity(0.18)))
    }

    private func sendCurrentItem() {
        guard let file = makeTamagoFile() else { return }
        let data = file.compile()
        let points = gotchiPoints
        session.run(flow: .download) {
            let ok = await state.flows.sendItem(itemData: data, gotchiPoints: points)
            if ok {
                return (state.t("Đã gửi vật phẩm!", "Item sent successfully!"), nil)
            }
            let msg = state.t(
                "Không gửi được vật phẩm — kiểm tra kết nối BLE và đặt máy ở Connection → App → Download rồi bấm Thử lại.",
                "Failed to send item — check BLE connection and keep Tamagotchi at Connection → App → Download, then Retry."
            )
            return (state.t("Gửi vật phẩm thất bại.", "Failed to send the item."), msg)
        }
    }

    // MARK: - Pager các slot

    private var slotPager: some View {
        HStack(spacing: 10) {
            ForEach(0..<slotCount, id: \.self) { index in
                Button { selectSlot(index) } label: {
                    VStack(spacing: 3) {
                        ZStack {
                            Color(nsColor: .textBackgroundColor)
                            if let thumb = thumbnail(for: index) {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .interpolation(.none)
                                    .scaledToFit()
                                    .padding(3)
                            } else {
                                Text(state.t("Trống", "Empty"))
                                    .foregroundStyle(.secondary)
                                    .font(.caption2)
                            }
                        }
                        .frame(width: 54, height: 54)
                        .overlay(RoundedRectangle(cornerRadius: 6)
                            .stroke(index == activeSlot ? Color.accentColor : Color.secondary.opacity(0.3),
                                    lineWidth: index == activeSlot ? 2.5 : 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        Text(slotLabel(index)).font(.caption2)
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private func storedDocument(_ index: Int, in targetMode: Mode) -> PixelDocumentSnapshot? {
        guard let slots = slotDocuments[targetMode], index < slots.count else { return nil }
        return slots[index]
    }

    private func flattenedImage(for index: Int, in targetMode: Mode, compileForExport: Bool = false) -> TamagoImageData? {
        if targetMode == mode && index == activeSlot {
            return compileForExport ? editor.compiledTamagoImage() : editor.image
        }
        guard let doc = storedDocument(index, in: targetMode) else { return nil }
        let temp = PixelEditorModel(image: .blank(width: doc.width, height: doc.height))
        temp.load(document: doc)
        return compileForExport ? temp.compiledTamagoImage() : temp.image
    }

    private func thumbnail(for index: Int) -> NSImage? {
        guard let image = flattenedImage(for: index, in: mode, compileForExport: false) else { return nil }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        for (i, idx) in image.indices.enumerated() {
            guard idx != 0, Int(idx) < image.palette.count else { continue }
            let c = image.palette[Int(idx)]
            pixels[i * 4] = c.r; pixels[i * 4 + 1] = c.g; pixels[i * 4 + 2] = c.b; pixels[i * 4 + 3] = 255
        }
        return Imaging.nsImage(from: RGBAImage(width: image.width, height: image.height, pixels: pixels))
    }

    // MARK: - Thẻ biểu mẫu

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(state.t("Thông tin vật phẩm", "Item Properties"))
                .font(.headline)

            labeledField(state.t("Tên", "Name")) {
                TextField(state.t("Tên vật phẩm", "Item name"), text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            labeledInlineField(state.t("Giá", "Price")) {
                TextField("1500", text: $priceText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
            }
            labeledInlineField("ID") {
                TextField("50000", text: $idText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
            }

            if mode == .food {
                Divider()
                labeledInlineField(state.t("Nơi lưu", "Destination")) {
                    Picker("", selection: $foodDestination) {
                        Text("Meal — Storage").tag(TamagoDestination.storageFood)
                        Text("Snack — Storage").tag(TamagoDestination.storageDessert)
                        Text("Meal — Restaurant").tag(TamagoDestination.restaurantFood)
                        Text("Snack — Restaurant").tag(TamagoDestination.restaurantDessert)
                    }
                    .labelsHidden()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hunger: \(hunger) (0–6)").font(.callout)
                    Slider(value: Binding(get: { Double(hunger) },
                                          set: { hunger = Int($0.rounded()) }),
                           in: 0...6, step: 1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Happiness: \(happiness) (0–100)").font(.callout)
                    Slider(value: Binding(get: { Double(happiness) },
                                          set: { happiness = Int($0.rounded()) }),
                           in: 0...100, step: 1)
                }
            }

            if mode == .item {
                Divider()
                HStack {
                    Text("Animation: \(animation)")
                    Spacer()
                    Stepper("", value: $animation, in: 0...255).labelsHidden()
                }
                HStack {
                    Text("Happiness: \(happiness)")
                    Spacer()
                    Stepper("", value: $happiness, in: 0...5).labelsHidden()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    showImport = true
                } label: {
                    Label(state.t("Nhập ảnh…", "Import Image…"), systemImage: "photo")
                }
                Button {
                    compile()
                } label: {
                    Label(state.t("Xuất .txt", "Compile (.txt)"), systemImage: "arrow.down.doc.fill")
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text(state.t(
                "Vẽ trực tiếp bằng pixel ở khung bên trái (thu phóng 1×–16× hoặc Vừa khung), hoặc nhập PNG/JPEG rồi chỉnh lại trước khi xuất.",
                "Edit pixels directly on the left canvas (1×–16× or Fit), or import PNG/JPEG before compiling."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    private func labeledField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .foregroundStyle(.secondary)
            content()
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func labeledInlineField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            content()
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Xem trước wallpaper

    private var wallpaperPreviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(state.t("Xem trước trên máy", "Preview with Character"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geometry in
                    ZStack {
                        Color(nsColor: .textBackgroundColor)
                        if let bg = thumbnail(for: 0) {
                            Image(nsImage: bg)
                                .resizable()
                                .interpolation(.none)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                        if let character = previewCharacterImage() {
                            VStack {
                                Spacer()
                                Image(nsImage: character)
                                    .resizable()
                                    .interpolation(.none)
                                    .frame(width: geometry.size.width * 0.52, height: geometry.size.height * 0.52)
                            }
                            .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 300)

                HStack(spacing: 10) {
                    Text(state.t("Nhân vật đứng thử:", "Preview character:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("#\(previewCharacterID)")
                        .font(.system(.body, design: .monospaced))
                    Stepper(
                        "",
                        onIncrement: { stepPreviewCharacter(delta: 1) },
                        onDecrement: { stepPreviewCharacter(delta: -1) }
                    )
                    .labelsHidden()
                    Button {
                        showCharacterPicker = true
                    } label: {
                        Label(state.t("Chọn…", "Pick…"), systemImage: "square.grid.2x2")
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    private func stepPreviewCharacter(delta: Int) {
        let ids = state.characterLibrary.ids
        guard !ids.isEmpty else { return }
        if let idx = ids.firstIndex(of: previewCharacterID) {
            previewCharacterID = ids[min(max(0, idx + delta), ids.count - 1)]
        } else {
            previewCharacterID = ids.first ?? 16
        }
    }

    private func previewCharacterImage() -> NSImage? {
        let selection: [CharacterPart: (id: Int, palette: Int)] = [
            .body: (previewCharacterID, 0), .face: (previewCharacterID, 0),
            .head: (previewCharacterID, 0), .back: (previewCharacterID, 0),
        ]
        guard let rgba = state.renderer.compose(selection: selection) else { return nil }
        return Imaging.nsImage(from: rgba, chromaKeyGreen: true)
    }

    // MARK: - Nhập từ Library

    private func applyPendingImports() {
        if let file = state.pendingStudioFile {
            state.pendingStudioFile = nil
            loadTamagoFile(file, sourceName: file.suggestedExportFileName)
        }
    }

    // MARK: - Điều hướng slot/mode

    private func commitEditor() {
        slotDocuments[mode]?[activeSlot] = editor.snapshotDocument()
    }

    private func selectSlot(_ index: Int) {
        guard index != activeSlot else { return }
        commitEditor()
        activeSlot = index
        if let doc = storedDocument(index, in: mode) {
            editor.load(document: doc)
        } else {
            editor.load(image: .blank(width: slotSize, height: slotSize))
        }
    }

    private func selectMode(_ newMode: Mode) {
        guard newMode != mode else { return }
        commitEditor()
        mode = newMode
        activeSlot = 0
        if newMode == .item { happiness = min(happiness, 5) }
        if let doc = storedDocument(0, in: newMode) {
            editor.load(document: doc)
        } else {
            editor.load(image: .blank(width: newMode == .food ? 24 : 128,
                                      height: newMode == .food ? 24 : 128))
        }
    }

    private func suggestNextID() {
        let maxID = state.itemLibrary.entries.map { Int($0.file.id) }.max() ?? 0
        idText = "\(max(50000, maxID + 1))"
    }

    // MARK: - Mở file có sẵn / Compile

    private func openExisting() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let file = TamagoFile.parse(data) else {
            status = state.t("Không đọc được file này.", "Could not read that file.")
            return
        }
        loadTamagoFile(file, sourceName: url.lastPathComponent)
    }

    private func loadTamagoFile(_ file: TamagoFile, sourceName: String) {
        name = file.itemName.ascii
        priceText = "\(file.itemPrice)"
        idText = "\(file.id)"
        hunger = min(Int(file.effectHunger), 6)
        animation = Int(file.animationID)
        switch file.itemType {
        case .wallpaper:
            mode = .wallpaper
            happiness = Int(file.effectHappiness)
        case .food:
            mode = .food
            foodDestination = file.destination
            happiness = Int(file.effectHappiness)
        case .item:
            mode = .item
            happiness = min(Int(file.effectHappiness), 5)
        default:
            status = state.t("Loại file này chưa hỗ trợ sửa trong Studio.",
                             "This file type is not editable in Studio.")
            return
        }
        activeSlot = 0
        var images = file.images
        while images.count < slotCount { images.append(.blank(width: slotSize, height: slotSize)) }
        let docs: [PixelDocumentSnapshot?] = images.prefix(slotCount).map { img in
            let temp = PixelEditorModel(image: img)
            return temp.snapshotDocument()
        }
        slotDocuments[mode] = docs
        if let first = docs.first ?? nil {
            editor.load(document: first)
        }
        status = state.t("Đã nạp \(sourceName).", "Loaded \(sourceName).")
    }

    private func compile() {
        guard let file = makeTamagoFile() else { return }
        let fileName = file.suggestedExportFileName
        AppState.saveData(file.compile(), suggestedName: fileName)
        status = state.t("Đã xuất \(fileName).", "Compiled \(fileName).")
    }

    private func makeTamagoFile() -> TamagoFile? {
        commitEditor()
        var file = TamagoFile()
        file.id = UInt16(clamping: Int(idText) ?? 50000)
        file.itemName = TamagoString(ascii: name)
        file.itemPrice = UInt16(clamping: Int(priceText) ?? 1500)
        file.romVersion = 0x0301
        switch mode {
        case .wallpaper:
            file.destination = .wallpaper
            file.itemType = .wallpaper
        case .food:
            file.destination = foodDestination
            file.itemType = .food
            file.effectHunger = UInt8(clamping: hunger)
            file.effectHappiness = UInt8(clamping: happiness)
        case .item:
            file.destination = .item
            file.itemType = .item
            file.animationID = UInt8(clamping: animation)
            file.effectHappiness = UInt8(clamping: happiness)
        }
        file.images = (0..<slotCount).map { index in
            flattenedImage(for: index, in: mode, compileForExport: true)
                ?? .blank(width: slotSize, height: slotSize)
        }
        let fileName = file.suggestedExportFileName
        file.realFileName = fileName
        file.tamagoFileName = fileName
        return file
    }

    private func saveToLibrary() {
        guard let file = makeTamagoFile() else { return }
        let fileName = file.suggestedExportFileName
        do {
            let url = state.customItemsDirectory.appendingPathComponent(fileName)
            try file.compile().write(to: url, options: .atomic)
            state.reloadCustomItems()
            status = state.t("Đã lưu vật phẩm custom vào Library.", "Custom item saved to Library.")
        } catch {
            status = state.t("Lỗi khi lưu vào Library: ", "Could not save to Library: ") + error.localizedDescription
        }
    }
}
