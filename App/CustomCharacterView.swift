import SwiftUI
import AppKit

/// Tab Custom Character — nhân vật tuỳ chỉnh từ template PNG kiểu Weddingotchi:
/// nhập template 1216×256 (51 pose) → cắt pose, lượng tử màu Meets (Fixed Color),
/// kiểm tra từng pose hoặc duyệt Thư viện 51 pose → xem trước từng pose (1×/2×/4×)
/// hoặc trong khung máy giả lập → tạo bộ 13 file nhân vật (Char/Offset/Tbl) dùng ngay trong Marriage.
struct CustomCharacterView: View {
    var onUseForMarriage: ((Int) -> Void)? = nil
    private struct PoseSelection: Hashable {
        let part: CharacterPart
        let index: Int
    }


    @EnvironmentObject var state: AppState
    @State private var builder = TemplateCharacterBuilder()
    @State private var sheetImage: RGBAImage?
    @State private var sheetPreview: NSImage?
    @State private var geneID = 244
    @State private var fixedColor = true
    @State private var accessoryFront = true
    @State private var result: TemplateBuildResult?
    @State private var resultVersion: Int = 0
    @State private var composeOK: Bool?
    @State private var status = ""
    @State private var savedToCustom = false
    @State private var initialized = false

    @State private var selectedPose: PoseSelection?
    // 0 = fit, otherwise pixel-preserving integer zoom.
    @State private var poseZoom: Double = 2
    @State private var poseFit = true
    @State private var poseImageCache: [PoseSelection: NSImage] = [:]
    @State private var sheetZoom: Double = 1
    @State private var sheetFit = true
    @State private var hoveredSheetPose: PoseSelection?
    @State private var editedPoses: Set<PoseSelection> = []
    @State private var showPoseEditor = false
    @State private var poseEditorModel: PixelEditorModel?
    @State private var showPartBounds = true

    var body: some View {
        GeometryReader { geometry in
            let uiScale = CGFloat(state.interfaceScale.rawValue)
            let usableWidth = max(820, geometry.size.width - 32)
            let columnHeight = min(560, max(380, geometry.size.height * 0.62))
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            workflowStep(1, title: state.t("Tạo nhân vật", "Build your character"), detail: state.t("Nhập sheet và cấu hình template.", "Import a sheet and configure the template."))
                            ScrollView(.vertical) { controlColumn.padding(3) }
                                .frame(height: columnHeight)
                        }
                        .frame(width: usableWidth * 0.30)
                        VStack(alignment: .leading, spacing: 8) {
                            workflowStep(2, title: state.t("Xem trước", "Preview"), detail: state.t("Kiểm tra nhân vật và từng pose.", "Review the character and its poses."))
                            ScrollView(.vertical) { previewColumn.padding(3) }
                                .frame(height: columnHeight)
                        }
                        .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 8) {
                            workflowStep(3, title: state.t("Thư viện pose", "Pose library"), detail: state.t("Chọn pose để xem trước hoặc chỉnh sửa.", "Select a pose to preview or edit."))
                            poseLibraryColumn
                                .frame(height: columnHeight)
                        }
                        .frame(width: usableWidth * 0.30)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        workflowStep(4, title: state.t("Gửi đến Tamagotchi", "Send it to your Tamagotchi"), detail: state.t("Lưu nhân vật rồi mở bước gửi trong Marriage.", "Save this character and continue to the send flow in Marriage."))
                        HStack {
                            Text(state.t("Nhân vật sẽ được lưu vào Library trước khi chuyển sang bước gửi.", "The character is saved to your Library before continuing to the send flow."))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                useCharacterInMarriage()
                            } label: {
                                Label(state.t("Gửi đến Tamagotchi", "Send it to your Tamagotchi"), systemImage: "paperplane.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(result == nil || composeOK != true)
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .frame(maxWidth: 1600)
                .frame(maxWidth: .infinity)
                .padding(8 * uiScale)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if !initialized {
                initialized = true
                geneID = state.defaultCustomGeneID
                fixedColor = state.defaultCustomFixedColor
                accessoryFront = state.defaultCustomAccessoryFront
            }
            applyPendingTemplate()
        }
        .onChange(of: state.pendingImportToken) { _ in
            applyPendingTemplate()
        }
        .onChange(of: geneID) { _ in saveTemplateWorkspace() }
        .onChange(of: fixedColor) { _ in saveTemplateWorkspace() }
        .onChange(of: accessoryFront) { _ in saveTemplateWorkspace() }
        .onDisappear { saveTemplateWorkspace() }
        .sheet(isPresented: $showPoseEditor) {
            if let poseEditorModel, let selectedPose {
                PoseEditSheet(model: poseEditorModel,
                              title: "Pose \(selectedPose.index + 1)",
                              availableParts: poseEditorModel.layers.compactMap { CharacterPart(rawValue: $0.name) },
                              showPartBounds: $showPartBounds,
                              onApply: { editedModel in applyEditedPose(editedModel, selection: selectedPose) })
                    .environmentObject(state)
                    .frame(minWidth: 900, minHeight: 700)
            }
        }
    }

    private func workflowStep(_ number: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.accentColor, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Cột điều khiển

    private var controlColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Text(state.t("Template nhân vật (51 pose)", "Character Template (51 poses)"))
                    .font(.headline)

                templateSheetViewer

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        templateFileButtons
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        templateFileButtons
                    }
                }
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))

            VStack(alignment: .leading, spacing: 10) {
                Text(state.t("Cấu hình nhân vật", "Character Configuration"))
                    .font(.headline)

                HStack(spacing: 8) {
                    Text("Gene ID (220–250)")
                        .fixedSize(horizontal: false, vertical: true)
                    TextField("ID", value: $geneID, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                        .font(.system(.body, design: .monospaced))
                    Stepper("", value: $geneID, in: 220...250)
                        .labelsHidden()
                    Spacer(minLength: 0)
                }

                Toggle(state.t("Fixed Color — giữ màu đã vẽ (như Weddingotchi)",
                               "Fixed Color — preserve drawn colors (Weddingotchi)"),
                       isOn: $fixedColor)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Text("Accessory (K)")
                        .fixedSize(horizontal: false, vertical: true)
                    Picker("", selection: $accessoryFront) {
                        Text(state.t("Sau thân", "Behind body")).tag(false)
                        Text(state.t("Trước thân", "In front of body")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))
            .onChange(of: geneID) { _ in rebuildIfPossible() }
            .onChange(of: fixedColor) { _ in rebuildIfPossible() }
            .onChange(of: accessoryFront) { _ in rebuildIfPossible() }

            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { buildFileButtons }
                    VStack(alignment: .leading, spacing: 8) { buildFileButtons }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { libraryAndMarriageButtons }
                    VStack(alignment: .leading, spacing: 8) { libraryAndMarriageButtons }
                }

                if let result {
                    Text(state.t(
                        "Đã dựng \(result.files.count) file · \(result.changedPoses) pose dựng lại, \(51 - result.changedPoses) pose giữ nguyên byte gốc.",
                        "Built \(result.files.count) files · \(result.changedPoses) poses rebuilt, \(51 - result.changedPoses) kept native."
                    ))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if let composeOK {
                    Text(composeOK
                         ? state.t("✓ Ghép được khối nhân vật 32 KB (đủ điều kiện gửi Marriage).",
                                   "✓ Valid 32 KB character block (ready for Marriage).")
                         : state.t("✗ Chưa ghép được khối nhân vật — kiểm tra danh sách pose.",
                                   "✗ Failed to compose character block — check pose checklist."))
                        .font(.callout)
                        .foregroundStyle(composeOK ? .green : .red)
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))
        }
        .padding(2)
    }

    @ViewBuilder
    private var templateFileButtons: some View {
        Button(state.t("Nhập template PNG…", "Import PNG…")) { importTemplate() }
        Button(state.t("Template trắng…", "Blank Template…")) { saveBlankTemplate() }
        if let sheetImage {
            Button(state.t("Xuất sheet PNG…", "Export Sheet…")) {
                if let ns = Imaging.nsImage(from: sheetImage) {
                    AppState.saveImage(ns, suggestedName: "Character_\(geneID)_51_poses.png")
                }
            }
        }
    }

    @ViewBuilder
    private var buildFileButtons: some View {
        Button(state.t("Dựng bộ file nhân vật", "Build Character Files")) { rebuild() }
            .buttonStyle(.borderedProminent)
            .disabled(sheetImage == nil)
        Button(state.t("Xuất ZIP…", "Export ZIP…")) {
            if let result {
                AppState.saveData(result.zipData(), suggestedName: "MyMeets-Custom-\(geneID).zip")
            }
        }
        .disabled(result == nil)
        Button(state.t("Xuất 13 file vào thư mục…", "Export 13 Files to Folder…")) {
            exportCharacterFilesToFolder()
        }
        .disabled(result == nil)
    }

    private func exportCharacterFilesToFolder() {
        guard let result else { return }
        let panel = NSOpenPanel()
        panel.title = state.t("Chọn thư mục xuất nhân vật", "Choose Character Export Folder")
        panel.prompt = state.t("Xuất", "Export")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let destination = folder.appendingPathComponent("assets/characters", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            for file in result.files {
                try file.data.write(to: destination.appendingPathComponent(file.name), options: .atomic)
            }
            status = state.t("Đã xuất 13 file vào assets/characters.", "Exported 13 files to assets/characters.")
        } catch {
            status = state.t("Lỗi khi xuất file: ", "Export failed: ") + error.localizedDescription
        }
    }

    @ViewBuilder
    private var libraryAndMarriageButtons: some View {
        Button(state.t("Lưu vào Custom Characters", "Save to Custom Characters")) {
            saveToCustomCharacters()
        }
        .disabled(result == nil)

    }

    private var templateSheetViewer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(state.t("Sheet", "Sheet")).font(.caption.bold())
                Spacer(minLength: 2)
                Button(state.t("Vừa khung", "Fit")) { sheetFit = true }
                    .buttonStyle(.bordered).controlSize(.mini)
                    .tint(sheetFit ? .accentColor : nil)
                Slider(value: $sheetZoom, in: 0.25...4) { editing in
                    if editing { sheetFit = false }
                }
                .help(state.t("Thu phóng sheet", "Sheet zoom"))
                Text(sheetFit ? "Fit" : String(format: "%.2g×", sheetZoom))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)
                Toggle(state.t("Khung", "Bounds"), isOn: $showPartBounds)
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
            }

            GeometryReader { geometry in
                let fit = min(geometry.size.width / CGFloat(TemplateLayout.sheetWidth),
                              geometry.size.height / CGFloat(TemplateLayout.sheetHeight))
                let scale = sheetFit ? fit : sheetZoom
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        if let sheetPreview {
                            Image(nsImage: sheetPreview)
                                .resizable()
                                .interpolation(.none)
                                .frame(width: CGFloat(TemplateLayout.sheetWidth) * scale,
                                       height: CGFloat(TemplateLayout.sheetHeight) * scale)
                        } else {
                            Color(nsColor: .textBackgroundColor)
                            Text(state.t("Nhập sheet PNG 1216×256 để bắt đầu.",
                                         "Import a 1216×256 PNG sheet to begin."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }

                        ForEach(Array(TemplateLayout.regions.enumerated()), id: \.offset) { _, region in
                            let pose = PoseSelection(part: region.part, index: region.index)
                            let selected = selectedPose == pose
                            let hovered = hoveredSheetPose == pose
                            Button {
                                selectedPose = pose
                            } label: {
                                Rectangle()
                                    .fill((selected ? Color.purple : (hovered ? Color.accentColor : Color.clear)).opacity(selected || hovered ? 0.16 : 0))
                                    .overlay(Rectangle().stroke(selected ? Color.purple : (showPartBounds ? Color.green : (hovered ? Color.accentColor : Color.white.opacity(0.45))),
                                                               lineWidth: selected ? 2 : (showPartBounds ? 1.5 : 1)))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { inside in hoveredSheetPose = inside ? pose : (hoveredSheetPose == pose ? nil : hoveredSheetPose) }
                            .frame(width: max(12, CGFloat(region.width) * scale),
                                   height: max(12, CGFloat(region.height) * scale))
                            .position(x: (CGFloat(region.x) + CGFloat(region.width) / 2) * scale,
                                      y: (CGFloat(region.y) + CGFloat(region.height) / 2) * scale)
                        }
                    }
                    .frame(width: CGFloat(TemplateLayout.sheetWidth) * scale,
                           height: CGFloat(TemplateLayout.sheetHeight) * scale)
                }
            }
            .frame(minHeight: 300, idealHeight: 380, maxHeight: 460)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
        }
    }

    // MARK: - Xem trước (Mặc định khung máy hoặc Pose đang chọn 1×/2×/4×)

    private var previewColumn: some View {
        VStack(spacing: 10) {
            HStack {
                Text(state.t("Xem trước", "Preview")).font(.headline)
                Spacer()
                if selectedPose != nil {
                    Button {
                        selectedPose = nil
                    } label: {
                        Label(state.t("Mặc định", "Default"), systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(state.t("Quay về preview mặc định (B0/M0/A0/K0 và B9/M15/A7/K6)",
                                  "Return to default preview (B0/M0/A0/K0 & B9/M15/A7/K6)"))
                }
            }

            if let selected = selectedPose {
                selectedPosePreview(selected)
            } else {
                defaultDevicePreview
            }

            Spacer()
        }
        .frame(minWidth: 280, maxWidth: .infinity)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    @ViewBuilder
    private func selectedPosePreview(_ selected: PoseSelection) -> some View {
        let mapping = poseMapping(part: selected.part, index: selected.index)
        let rgba = result.flatMap { Self.composeTemplatePose(contents: $0.contents, part: selected.part, index: selected.index) }

        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("\(selected.part.displayName) · Pose \(selected.index + 1)")
                    .font(.callout.bold())
                Spacer()
                Button(state.t("Vừa khung", "Fit")) { poseFit = true }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(poseFit ? .accentColor : nil)
                Slider(value: $poseZoom, in: 0.25...4) { editing in
                    if editing { poseFit = false }
                }
                .frame(maxWidth: 180)
                Text(poseFit ? "Fit" : String(format: "%.2g×", poseZoom))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geometry in
                let imageWidth = CGFloat(rgba?.width ?? 64)
                let imageHeight = CGFloat(rgba?.height ?? 64)
                let fitScale = min((geometry.size.width - 24) / imageWidth,
                                   (geometry.size.height - 24) / imageHeight)
                let scale = poseFit ? max(0.25, fitScale) : CGFloat(poseZoom)
                let displayWidth = imageWidth * scale
                let displayHeight = imageHeight * scale
                ScrollView([.horizontal, .vertical]) {
                    Group {
                        if let rgba, let ns = Imaging.nsImage(from: rgba) {
                            Image(nsImage: ns)
                                .resizable()
                                .interpolation(.none)
                                .frame(width: displayWidth, height: displayHeight)
                                .border(Color.secondary.opacity(0.35), width: 1)
                        } else {
                            Text(state.t("Chưa dựng pose này", "Pose unavailable"))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                    }
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                    .frame(width: max(geometry.size.width, displayWidth),
                           height: max(geometry.size.height, displayHeight), alignment: .center)
                }
            }
            .frame(minWidth: 250, maxWidth: .infinity, minHeight: 320, maxHeight: 520)
            .background(Color(red: 0.82, green: 0.90, blue: 0.78))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.3)))

            let kLabel = mapping.k.map { "K\($0)" } ?? "—"
            Text("B\(mapping.b) + M\(mapping.m) + A\(mapping.a) + \(kLabel) (\(mapping.width)×\(mapping.height))")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)

            Button {
                beginPoseEdit(selected)
            } label: {
                Label(state.t("Sửa pose này", "Edit This Pose"), systemImage: "pencil")
            }
            .buttonStyle(.borderedProminent)
            .disabled(sheetImage == nil)

            HStack {
                Button(state.t("Xuất pose PNG…", "Export Pose PNG…")) {
                    if let rgba, let image = Imaging.nsImage(from: rgba) {
                        AppState.saveImage(image, suggestedName: "Character_\(geneID)_\(selected.part.rawValue)\(selected.index).png")
                    }
                }
                .disabled(rgba == nil)
                Button(state.t("Quay về xem trước mặc định", "Back to Default Preview")) { selectedPose = nil }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private var defaultDevicePreview: some View {
        GeometryReader { geometry in
            let availableWidth = max(1, geometry.size.width - 24)
            let availableHeight = max(1, geometry.size.height - 72)
            VStack(spacing: 10) {
                if let result,
                   let preview = TemplateCharacterBuilder.previewImage(contents: result.contents, large: true),
                   let ns = Imaging.nsImage(from: preview) {
                    let scale = min(availableWidth / CGFloat(preview.width),
                                    availableHeight / CGFloat(preview.height))
                    Image(nsImage: ns)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: CGFloat(preview.width) * scale,
                               height: CGFloat(preview.height) * scale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text(state.t("Chưa có nhân vật", "No character"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text(state.t("Pose lớn · B0/M0/A0/K0", "Large pose · B0/M0/A0/K0"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let result,
                   let small = TemplateCharacterBuilder.previewImage(contents: result.contents, large: false),
                   let ns = Imaging.nsImage(from: small) {
                    HStack(spacing: 8) {
                        Image(nsImage: ns)
                            .resizable()
                            .interpolation(.none)
                            .frame(width: 48, height: 48)
                        Text(state.t("Pose nhỏ · B9/M15/A7/K6", "Small pose · B9/M15/A7/K6"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(8)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(minHeight: 360, maxHeight: .infinity)
    }

    // MARK: - Pose Library

    private var poseLibraryColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(state.t("Thư viện pose (51)", "Pose Library (51)"))
                .font(.headline)
            if let result {
                poseLibraryGrid(result: result)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.t(
                        "Dựng nhân vật để xem và chọn trong 51 pose.",
                        "Build the character to browse and select its 51 poses."
                    ))
                    .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))
            }
        }
        .frame(minWidth: 230, maxWidth: .infinity)
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    private func poseLibraryGrid(result: TemplateBuildResult) -> some View {
        let allPoses = CharacterPart.allCases.flatMap { part in
            (0..<part.requiredImageCount).map { PoseSelection(part: part, index: $0) }
        }
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: 8) {
                ForEach(Array(allPoses.enumerated()), id: \.offset) { offset, pose in
                    let isSelected = selectedPose == pose
                    Button {
                        selectedPose = pose
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(red: 0.82, green: 0.90, blue: 0.78))
                                if let thumb = poseImageCache[pose] {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .interpolation(.none)
                                        .aspectRatio(contentMode: .fit)
                                        .padding(4)
                                } else {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            .frame(width: 64, height: 64)

                            Text("#\(offset + 1) · \(pose.part.displayName)")
                                .font(.caption2.bold())
                                .lineLimit(1)
                            Text("Pose \(pose.index + 1) (\(pose.part.rawValue)\(pose.index))")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity)
                        .background(isSelected ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                                        lineWidth: isSelected ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .task(id: "\(resultVersion)-\(pose.part.rawValue)-\(pose.index)") {
                        if poseImageCache[pose] == nil,
                           let rgba = Self.composeTemplatePose(contents: result.contents, part: pose.part, index: pose.index),
                           let ns = Imaging.nsImage(from: rgba) {
                            poseImageCache[pose] = ns
                        }
                    }
                }
            }
            .padding(8)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
    }

    private func checkRow(_ check: TemplatePoseCheck) -> some View {
        let pose = PoseSelection(part: check.part, index: check.index)
        let isSelected = selectedPose == pose
        return HStack(spacing: 6) {
            Text("Pose \(check.index + 1)")
                .font(.system(.body, design: .monospaced))
                .frame(width: 62, alignment: .leading)
            Text(check.rebuilt ? state.t("Dựng lại", "Rebuilt") : state.t("Giữ gốc", "Native"))
                .foregroundStyle(check.rebuilt ? .primary : .secondary)
            if editedPoses.contains(pose) {
                Text(state.t("Đã sửa", "Edited"))
                    .foregroundStyle(.purple)
                    .fontWeight(.semibold)
            }
            Spacer()
            Text(check.sizeOK ? state.t("✓ cỡ", "✓ size") : state.t("✗ cỡ", "✗ size"))
                .foregroundStyle(check.sizeOK ? .green : .red)
            if let anchors = check.anchorsOK {
                Text(anchors ? state.t("✓ neo", "✓ anchors") : state.t("✗ neo", "✗ anchors"))
                    .foregroundStyle(anchors ? .green : .red)
            }
            if check.solidBorder {
                Text(state.t("⚠ nền đặc", "⚠ solid"))
                    .foregroundStyle(.orange)
            } else if check.touchesBorder {
                Text(state.t("⚠ chạm biên", "⚠ edge"))
                    .foregroundStyle(.orange)
            }
            Text("\(check.paletteCount)/\(check.paletteLimit)")
                .foregroundStyle(check.paletteCount <= check.paletteLimit ? Color.secondary : Color.red)
                .font(.system(.body, design: .monospaced))
        }
        .font(.callout)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture {
            selectedPose = pose
        }
    }

    // MARK: - Ánh xạ & ghép từng pose từ dữ liệu template đã dựng

    private struct PoseMapping {
        let b: Int
        let m: Int
        let a: Int
        let k: Int?
        let width: Int
        let height: Int
        let ox: Int
        let oy: Int
    }

    private func poseMapping(part: CharacterPart, index: Int) -> PoseMapping {
        Self.mapping(part: part, index: index)
    }

    private static func mapping(part: CharacterPart, index: Int) -> PoseMapping {
        switch part {
        case .body:
            if index <= 8 { return PoseMapping(b: index, m: 0, a: 0, k: 0, width: 64, height: 64, ox: 10, oy: 7) }
            if index <= 12 { return PoseMapping(b: index, m: 15, a: 7, k: 6, width: 48, height: 40, ox: 8, oy: 4) }
            return PoseMapping(b: 13, m: 18, a: 10, k: nil, width: 64, height: 64, ox: 14, oy: 17)
        case .face:
            if index <= 14 { return PoseMapping(b: 0, m: index, a: 0, k: 0, width: 64, height: 64, ox: 10, oy: 7) }
            if index <= 17 { return PoseMapping(b: 9, m: index, a: 7, k: 6, width: 48, height: 40, ox: 8, oy: 4) }
            return PoseMapping(b: 13, m: 18, a: 10, k: nil, width: 64, height: 64, ox: 14, oy: 17)
        case .head:
            if index <= 6 { return PoseMapping(b: 0, m: 0, a: index, k: 0, width: 64, height: 64, ox: 10, oy: 7) }
            if index <= 9 { return PoseMapping(b: 9, m: 15, a: index, k: 6, width: 48, height: 40, ox: 8, oy: 4) }
            return PoseMapping(b: 13, m: 18, a: 10, k: nil, width: 64, height: 64, ox: 14, oy: 17)
        case .back:
            if index <= 3 { return PoseMapping(b: 0, m: 0, a: 0, k: index, width: 64, height: 64, ox: 10, oy: 7) }
            return PoseMapping(b: 9, m: 15, a: 7, k: index, width: 48, height: 40, ox: 8, oy: 4)
        }
    }

    /// Ghép bất kỳ pose nào trong 51 pose từ `result.contents`, dùng cùng quy tắc neo và thứ tự lớp như `TemplatePreview`.
    private static func composeTemplatePose(contents: [String: Data], part: CharacterPart, index: Int) -> RGBAImage? {
        if part == .body && index == 0 {
            return TemplateCharacterBuilder.previewImage(contents: contents, large: true)
        }
        let m = mapping(part: part, index: index)
        var parsedParts: [CharacterPart: TemplateCharacterBuilder.BasePart] = [:]
        for p in CharacterPart.allCases {
            guard let raw = contents["Char_\(p.rawValue)"],
                  let parsed = try? TemplateCharacterBuilder.parsePart(raw: raw, part: p) else { return nil }
            parsedParts[p] = parsed
        }
        guard m.b < parsedParts[.body]!.frames.count,
              m.m < parsedParts[.face]!.frames.count,
              m.a < parsedParts[.head]!.frames.count else { return nil }

        var frames: [CharacterPart: TamagoImageData] = [
            .body: parsedParts[.body]!.frames[m.b].image,
            .face: parsedParts[.face]!.frames[m.m].image,
            .head: parsedParts[.head]!.frames[m.a].image,
        ]
        if let kIdx = m.k, kIdx < parsedParts[.back]!.frames.count {
            frames[.back] = parsedParts[.back]!.frames[kIdx].image
        }

        let body = frames[.body]!
        let bodyCodes = body.palette.map { TamagoImageData.rgb888To565($0) }
        let fill = (0..<min(4, body.indices.count)).map { bodyCodes[Int(body.indices[$0])] }
        var anchors: [CharacterPart: (x: Int, y: Int)] = [:]
        var bodyIndices = body.indices
        for q in 0..<bodyIndices.count {
            if q < 4 {
                bodyIndices[q] = 0
                continue
            }
            let code = bodyCodes[Int(bodyIndices[q])]
            let target: CharacterPart?
            switch code {
            case HexPalette.markers[0]: target = .head
            case HexPalette.markers[1]: target = .face
            case HexPalette.markers[2]: target = .back
            default: target = nil
            }
            if let target {
                anchors[target] = (q % body.width, q / body.width)
                let fillIdx = target == .head ? 1 : (target == .face ? 2 : 3)
                let fillCode = fillIdx < fill.count ? fill[fillIdx] : HexPalette.transparent
                if let idx = bodyCodes.firstIndex(of: fillCode) {
                    bodyIndices[q] = UInt8(idx)
                }
            }
        }
        guard anchors[.head] != nil, anchors[.face] != nil else { return nil }

        let front = (contents["Tbl_K"]?[6] ?? 0) != 0
        var canvas = [UInt16](repeating: HexPalette.transparent, count: m.width * m.height)
        let order: [CharacterPart] = front ? [.body, .head, .face, .back] : [.back, .body, .head, .face]
        for layerPart in order {
            guard let image = frames[layerPart] else { continue }
            let codes = image.palette.map { TamagoImageData.rgb888To565($0) }
            let originX: Int
            let originY: Int
            if layerPart == .body {
                originX = m.ox
                originY = m.oy
            } else {
                guard let anchor = anchors[layerPart] else { continue }
                originX = m.ox + anchor.x - image.width / 2
                originY = m.oy + anchor.y - image.height / 2
            }
            let indices = layerPart == .body ? bodyIndices : image.indices
            for q in 0..<indices.count {
                let code = codes[Int(indices[q])]
                guard code != HexPalette.transparent else { continue }
                let xx = originX + q % image.width
                let yy = originY + q / image.width
                guard xx >= 0, xx < m.width, yy >= 0, yy < m.height else { continue }
                canvas[yy * m.width + xx] = code
            }
        }

        var pixels = [UInt8](repeating: 0, count: m.width * m.height * 4)
        for (i, code) in canvas.enumerated() {
            guard code != HexPalette.transparent else { continue }
            let c = TamagoImageData.rgb565To888(code)
            pixels[i * 4] = c.r; pixels[i * 4 + 1] = c.g; pixels[i * 4 + 2] = c.b; pixels[i * 4 + 3] = 255
        }
        return RGBAImage(width: m.width, height: m.height, pixels: pixels)
    }

    // MARK: - Hành động

    private func applyPendingTemplate() {
        guard let pending = state.pendingCustomTemplate else {
            guard sheetImage == nil, let saved = state.templateWorkspaceSnapshot else { return }
            sheetImage = saved.sheet
            sheetPreview = Imaging.nsImage(from: saved.sheet)
            geneID = saved.geneID
            fixedColor = saved.fixedColor
            accessoryFront = saved.accessoryFront
            rebuild()
            return
        }
        state.pendingCustomTemplate = nil
        let cleaned = cleanTemplateSheet(pending.sheet)
        sheetImage = cleaned
        sheetPreview = Imaging.nsImage(from: cleaned)
        geneID = pending.geneID
        accessoryFront = pending.accessoryFront
        savedToCustom = false
        selectedPose = nil
        rebuild()
        status = state.t("Đã nhập template từ nhân vật \(pending.name).",
                         "Imported template from character \(pending.name).")
    }

    private func importTemplate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let image = NSImage(contentsOf: url) else { return }
        let rep = image.representations.first
        let w = rep?.pixelsWide ?? Int(image.size.width)
        let h = rep?.pixelsHigh ?? Int(image.size.height)
        guard let rgba = Imaging.rgbaImage(from: image, width: w, height: h) else {
            status = state.t("Không đọc được ảnh.", "Could not read image.")
            return
        }
        let cleaned = cleanTemplateSheet(rgba)
        sheetImage = cleaned
        sheetPreview = Imaging.nsImage(from: cleaned)
        savedToCustom = false
        selectedPose = nil
        rebuild()
        saveTemplateWorkspace()
    }

    private func saveBlankTemplate() {
        guard let url = Bundle.module.url(forResource: "CustomTemplate_51_poses",
                                          withExtension: "png", subdirectory: "Template"),
              let data = try? Data(contentsOf: url) else {
            status = state.t("Không tìm thấy template trắng trong gói ứng dụng.",
                             "Blank template not found in app bundle.")
            return
        }
        guard let image = NSImage(data: data),
              let rgba = Imaging.rgbaImage(from: image, width: TemplateLayout.sheetWidth, height: TemplateLayout.sheetHeight),
              let cleaned = Imaging.nsImage(from: cleanTemplateSheet(rgba)) else { return }
        AppState.saveImage(cleaned, suggestedName: "CustomTemplate_51_poses.png")
    }

    private func cleanTemplateSheet(_ source: RGBAImage) -> RGBAImage {
        guard source.width == TemplateLayout.sheetWidth, source.height == TemplateLayout.sheetHeight else { return source }
        var cleaned = source
        for y in 0..<source.height {
            for x in 0..<source.width {
                let pixel = source.pixel(x: x, y: y)
                let insidePose = TemplateLayout.regions.contains {
                    x >= $0.x && x < $0.x + $0.width && y >= $0.y && y < $0.y + $0.height
                }
                let guideGreen = pixel.r < 40 && pixel.g > 210 && pixel.b < 40
                if !insidePose || guideGreen {
                    cleaned.setPixel(x: x, y: y, r: 0, g: 0, b: 0, a: 0)
                }
            }
        }
        return cleaned
    }

    private func saveTemplateWorkspace() {
        guard let sheetImage else { return }
        state.templateWorkspaceSnapshot = TemplateWorkspaceSnapshot(
            sheet: sheetImage, geneID: geneID, fixedColor: fixedColor, accessoryFront: accessoryFront)
    }

    private func rebuildIfPossible() {
        savedToCustom = false
        if sheetImage != nil && result != nil { rebuild() }
    }

    private func beginPoseEdit(_ pose: PoseSelection) {
        if result == nil { rebuild() }
        guard let contents = result?.contents else { return }
        let mapping = Self.mapping(part: pose.part, index: pose.index)
        let partIndices: [CharacterPart: Int] = [.body: mapping.b, .face: mapping.m, .head: mapping.a]
            .merging(mapping.k.map { [.back: $0] } ?? [:]) { _, new in new }
        var model: PixelEditorModel?
        for part in [CharacterPart.body, .face, .head, .back] {
            guard let index = partIndices[part] else { continue }
            let source: TamagoImageData
            if let raw = contents["Char_\(part.rawValue)"],
               let parsed = try? TemplateCharacterBuilder.parsePart(raw: raw, part: part),
               parsed.frames.indices.contains(index) {
                source = parsed.frames[index].image
            } else {
                source = TamagoImageData.blank(width: mapping.width, height: mapping.height)
            }
            let layerImage = editorLayerImage(source, width: mapping.width, height: mapping.height)
            if model == nil {
                model = PixelEditorModel(image: layerImage, layerName: part.rawValue)
            } else {
                model?.importAsNewLayer(layerImage, name: part.rawValue, slot0IsTransparent: true)
            }
        }
        selectedPose = pose
        poseEditorModel = model
        showPoseEditor = true
    }

    private func editorLayerImage(_ source: TamagoImageData, width: Int, height: Int) -> TamagoImageData {
        let codes = [UInt16(0x07E0)] + source.palette.dropFirst().map { TamagoImageData.rgb888To565($0) }
        var indices = [UInt8](repeating: 0, count: width * height)
        for y in 0..<min(height, source.height) {
            for x in 0..<min(width, source.width) {
                indices[y * width + x] = source.indices[y * source.width + x]
            }
        }
        return TamagoImageData.build(width: width, height: height, paletteCodes: codes, indices: indices)
    }

    private func applyEditedPose(_ model: PixelEditorModel, selection pose: PoseSelection) {
        guard var sheet = sheetImage else { return }
        let mapping = Self.mapping(part: pose.part, index: pose.index)
        let partIndices: [CharacterPart: Int] = [.body: mapping.b, .face: mapping.m, .head: mapping.a]
            .merging(mapping.k.map { [.back: $0] } ?? [:]) { _, new in new }
        for layer in model.layers {
            guard let part = CharacterPart(rawValue: layer.name), let index = partIndices[part] else { continue }
            let region = TemplateLayout.region(part: part, index: index)
            let edited = model.thumbnailImage(for: layer)
            for y in 0..<min(region.height, edited.height) {
                for x in 0..<min(region.width, edited.width) {
                    let pixel = edited.pixel(x: x, y: y)
                    sheet.setPixel(x: region.x + x, y: region.y + y,
                                   r: pixel.r, g: pixel.g, b: pixel.b, a: pixel.a)
                }
            }
        }
        sheetImage = sheet
        sheetPreview = Imaging.nsImage(from: sheet)
        editedPoses.insert(pose)
        rebuild()
        selectedPose = pose
        status = state.t("Đã áp dụng pose và dựng lại bộ file.", "Pose applied and character files rebuilt.")
        saveTemplateWorkspace()
    }

    private func rebuild() {
        guard let sheetImage else { return }
        geneID = min(250, max(220, geneID))
        poseImageCache.removeAll()
        resultVersion &+= 1
        do {
            let built = try builder.build(sheet: sheetImage, geneID: geneID,
                                          fixedColor: fixedColor, accessoryFront: accessoryFront)
            result = built
            composeOK = validateCompose(built)
            status = ""
            saveTemplateWorkspace()
        } catch {
            result = nil
            composeOK = nil
            status = "\(error)"
        }
    }

    private func validateCompose(_ built: TemplateBuildResult) -> Bool {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MyMeetsMac-validate-\(geneID)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        for file in built.files {
            try? file.data.write(to: temp.appendingPathComponent(file.name))
        }
        let library = CharacterLibrary()
        library.load(from: temp)
        let block = CharacterBuilder.composeCharacterData(
            library: library, sex: 0,
            bodyID: geneID, faceID: geneID, headID: geneID, backID: geneID,
            language: .english)
        return block != nil
    }

    private func saveToCustomCharacters() {
        guard let result else { return }
        let dir = state.customCharactersDirectory
        do {
            for file in result.files {
                try file.data.write(to: dir.appendingPathComponent(file.name), options: [.atomic])
            }
            state.reloadCustomCharacters()
            savedToCustom = true
            status = state.t(
                "Đã lưu 13 file — nhân vật #\(geneID) đã sẵn sàng trong Marriage và Library.",
                "Saved 13 files — character #\(geneID) is ready in Marriage and Library."
            )
        } catch {
            status = state.t("Lỗi khi lưu: \(error)", "Save failed: \(error)")
        }
    }

    private func useCharacterInMarriage() {
        saveToCustomCharacters()
        guard savedToCustom else { return }
        if let onUseForMarriage { onUseForMarriage(geneID) }
        else { state.openInMarriage(characterID: geneID) }
    }
}

private struct PoseEditSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: PixelEditorModel
    let title: String
    let availableParts: [CharacterPart]
    @Binding var showPartBounds: Bool
    let onApply: (PixelEditorModel) -> Void
    @State private var selectedPart: CharacterPart = .body

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text(title).font(.headline)
                Spacer()
                Picker(state.t("Đang sửa", "Editing"), selection: $selectedPart) {
                    ForEach(availableParts, id: \.self) { part in
                        Text(part.displayName).tag(part)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 520)
            }

            HStack(alignment: .top, spacing: 12) {
                PixelEditorView(model: model, title: "\(selectedPart.displayName) · \(title)", canvasOutline: showPartBounds ? .green : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 8) {
                    Text(state.t("Xem trước pose", "Pose Preview")).font(.headline)
                    if let image = Imaging.nsImage(from: model.displayImage()) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .frame(minWidth: 220, maxWidth: 320, maxHeight: .infinity)
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Spacer()
                Button(state.t("Huỷ", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(state.t("Áp dụng vào template", "Apply to Template")) {
                    onApply(model)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .onAppear {
            if !availableParts.contains(selectedPart), let first = availableParts.first { selectedPart = first }
            activateLayer(for: selectedPart)
        }
        .onChange(of: selectedPart) { part in activateLayer(for: part) }
    }

    private func activateLayer(for part: CharacterPart) {
        guard let layer = model.layers.first(where: { $0.name == part.rawValue }) else { return }
        for candidate in model.layers {
            model.setLayerVisibility(id: candidate.id, isVisible: candidate.id == layer.id)
        }
        model.activeLayerID = layer.id
    }
}
