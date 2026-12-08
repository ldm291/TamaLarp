import SwiftUI
import AppKit

/// Trình sửa pixel dùng chung: canvas kích thước cố định = số pixel × mức zoom,
/// đặt trong ScrollView hai chiều, pixel vuông sắc nét (interpolation .none),
/// hỗ trợ 1×/2×/4×/8×/16× và Vừa khung.
struct PixelEditorView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var model: PixelEditorModel
    var title: String
    var canvasOutline: Color? = nil

    @State private var tool: PixelTool = .pencil
    @State private var zoom: Double = 4
    @State private var fitMode = true
    @State private var fitZoom: Double = 2
    @State private var showGrid = true
    @State private var hover: (x: Int, y: Int)?
    @State private var strokeActive = false
    @State private var lastPixel: (x: Int, y: Int)?
    @State private var addColorValue = Color(red: 0.2, green: 0.6, blue: 0.9)
    @State private var appliedDefaultPrefs = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            toolbarRow
            zoomRow
            HStack(alignment: .top, spacing: 10) {
                canvasArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                layerPanel
            }
            paletteRow
            selectedColorRow
        }
        .onAppear {
            guard !appliedDefaultPrefs else { return }
            appliedDefaultPrefs = true
            showGrid = state.defaultShowGrid
            if state.defaultStudioZoom == .fit {
                fitMode = true
            } else {
                fitMode = false
                zoom = Double(state.defaultStudioZoom.rawValue)
            }
        }
    }

    // MARK: - Hàng tiêu đề + toạ độ

    private var headerRow: some View {
        HStack {
            Text(title).font(.headline)
            Text(state.t("\(model.width)×\(model.height) · \(model.paletteCodes.count) màu",
                         "\(model.width)×\(model.height) · \(model.paletteCodes.count) colors"))
                .foregroundStyle(.secondary)
            Spacer()
            if let hover {
                Text("x \(hover.x), y \(hover.y)")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else {
                Text(state.t("Di chuột lên ảnh để xem toạ độ", "Hover image for coordinates"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Thanh công cụ

    private var toolbarRow: some View {
        HStack(spacing: 8) {
            Picker("", selection: $tool) {
                ForEach(PixelTool.allCases) { t in
                    Text(t.label(english: state.uiLanguage == .english)).tag(t)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 280)

            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.canUndo)
                .help(state.t("Hoàn tác", "Undo"))
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.canRedo)
                .help(state.t("Làm lại", "Redo"))

            Menu(state.t("Biến đổi", "Transform")) {
                Button(state.t("Lật ngang", "Flip Horizontal")) { model.flipHorizontal() }
                Button(state.t("Lật dọc", "Flip Vertical")) { model.flipVertical() }
                Button(state.t("Xoay 90°", "Rotate 90°")) { model.rotate90() }
                    .disabled(model.width != model.height)
                Divider()
                Button(state.t("Dịch ← 1px", "Shift ← 1px")) { model.shift(dx: -1, dy: 0) }
                Button(state.t("Dịch → 1px", "Shift → 1px")) { model.shift(dx: 1, dy: 0) }
                Button(state.t("Dịch ↑ 1px", "Shift ↑ 1px")) { model.shift(dx: 0, dy: -1) }
                Button(state.t("Dịch ↓ 1px", "Shift ↓ 1px")) { model.shift(dx: 0, dy: 1) }
                Divider()
                Button(state.t("Tô toàn bộ bằng màu đang chọn", "Fill All with Selected Color")) { model.fillAll() }
                Button(state.t("Xoá trắng (về trong suốt)", "Clear All (Transparent)")) { model.clearAll() }
            }
            .fixedSize()

            Toggle(state.t("Lưới", "Grid"), isOn: $showGrid)
                .toggleStyle(.checkbox)
            Spacer()
        }
    }

    // MARK: - Hàng thu phóng

    private var zoomRow: some View {
        HStack(spacing: 6) {
            Text(state.t("Thu phóng:", "Zoom:")).foregroundStyle(.secondary)
            Slider(
                value: Binding(
                    get: { fitMode ? fitZoom : zoom },
                    set: { newValue in
                        fitMode = false
                        zoom = newValue
                    }
                ),
                in: 1...24,
                step: 0.5
            )
            .frame(minWidth: 80, maxWidth: .infinity)
            Button(state.t("Vừa khung", "Fit")) { fitMode = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(fitMode ? .accentColor : nil)
                .disabled(fitMode)
            Text(fitMode
                 ? "\(Int(fitZoom))× (\(state.t("Vừa", "Fit")))"
                 : "\(Int(zoom))×")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 54, alignment: .leading)
        }
    }

    // MARK: - Panel Layer

    private var layerPanel: some View {
        let activeIdx = model.activeLayerIndex
        let activeLayer = activeIdx.map { model.layers[$0] }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Layers")
                    .font(.headline)
                Text("(\(model.layers.count))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle(state.t("Chỉ xem layer này", "Solo"), isOn: $model.soloActiveLayer)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .help(state.t("Chỉ hiển thị layer đang chọn để kiểm tra riêng",
                                  "Show only the active layer"))
            }

            HStack(spacing: 4) {
                Button { model.addLayer() } label: { Image(systemName: "plus") }
                    .help(state.t("Thêm layer mới", "Add New Layer"))
                Button { model.duplicateActiveLayer() } label: { Image(systemName: "doc.on.doc") }
                    .help(state.t("Nhân đôi layer đang chọn", "Duplicate Layer"))
                Button {
                    if let id = activeLayer?.id { model.moveLayerUp(id: id) }
                } label: { Image(systemName: "arrow.up") }
                    .disabled(activeIdx == nil || activeIdx == 0)
                    .help(state.t("Đưa layer lên trên", "Move Layer Up"))
                Button {
                    if let id = activeLayer?.id { model.moveLayerDown(id: id) }
                } label: { Image(systemName: "arrow.down") }
                    .disabled(activeIdx == nil || activeIdx == model.layers.count - 1)
                    .help(state.t("Đưa layer xuống dưới", "Move Layer Down"))
                Spacer()
                Button { model.deleteActiveLayer() } label: { Image(systemName: "trash") }
                    .disabled(model.layers.count <= 1)
                    .help(state.t("Xoá layer đang chọn", "Delete Layer"))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(model.layers) { layer in
                        layerRow(layer)
                    }
                }
                .padding(4)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))

            HStack(spacing: 6) {
                Button(state.t("Gộp xuống", "Merge Down")) {
                    model.mergeDownActiveLayer()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!model.canMergeDown)

                Button(state.t("Làm phẳng", "Flatten")) {
                    model.flattenAll()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.layers.count <= 1)
            }
        }
        .padding(10)
        .frame(width: 224)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
    }

    private func layerRow(_ layer: PixelLayer) -> some View {
        let isActive = layer.id == model.activeLayerID
        return HStack(spacing: 6) {
            Button {
                model.toggleVisibility(id: layer.id)
            } label: {
                Image(systemName: layer.isVisible ? "eye.fill" : "eye.slash")
                    .font(.caption)
                    .foregroundStyle(layer.isVisible ? Color.primary : Color.secondary)
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .help(state.t("Ẩn / hiện layer", "Toggle layer visibility"))

            ZStack {
                Color(white: 0.9)
                if let thumb = Imaging.nsImage(from: model.thumbnailImage(for: layer)) {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                }
            }
            .frame(width: 28, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            .opacity(layer.isVisible ? 1 : 0.4)

            Text(layer.name)
                .font(.caption)
                .fontWeight(isActive ? .semibold : .regular)
                .lineLimit(1)

            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(isActive ? Color.accentColor.opacity(0.18) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isActive ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.activeLayerID = layer.id
        }
    }

    // MARK: - Vùng vẽ

    private var canvasArea: some View {
        GeometryReader { geo in
            let availW = max(1, Double(geo.size.width) - 24)
            let availH = max(1, Double(geo.size.height) - 24)
            let fit = max(1, floor(min(availW / Double(max(1, model.width)),
                                       availH / Double(max(1, model.height)))))
            let pixelSize = fitMode ? fit : zoom
            let canvasW = CGFloat(Double(model.width) * pixelSize)
            let canvasH = CGFloat(Double(model.height) * pixelSize)

            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    canvas(pixelSize: pixelSize, width: canvasW, height: canvasH)
                }
                .padding(12)
                .frame(
                    minWidth: max(geo.size.width, canvasW + 24),
                    minHeight: max(geo.size.height, canvasH + 24),
                    alignment: .center
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.28)))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .onAppear { fitZoom = fit }
            .onChange(of: geo.size) { newSize in
                let w = max(1, Double(newSize.width) - 24)
                let h = max(1, Double(newSize.height) - 24)
                fitZoom = max(1, floor(min(w / Double(max(1, model.width)),
                                           h / Double(max(1, model.height)))))
            }
            .onChange(of: model.width) { _ in
                fitZoom = max(1, floor(min(availW / Double(max(1, model.width)),
                                           availH / Double(max(1, model.height)))))
            }
        }
        .frame(minHeight: 320)
    }

    private func canvas(pixelSize: Double, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            checkerboard(pixelSize: pixelSize)
                .frame(width: width, height: height)
            if let nsImage = Imaging.nsImage(from: model.displayImage()) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.none)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: width, height: height)
                    .overlay(Rectangle().stroke(canvasOutline ?? .clear, lineWidth: canvasOutline == nil ? 0 : 2))
            }
            if showGrid && pixelSize >= 4 {
                gridOverlay(pixelSize: pixelSize)
                    .frame(width: width, height: height)
            }
        }
        .frame(width: width, height: height)
        .fixedSize()
        .border(Color.secondary.opacity(0.45), width: 1)
        .contentShape(Rectangle())
        .gesture(drawGesture(pixelSize: pixelSize))
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                hover = pixel(at: location, pixelSize: pixelSize)
            case .ended:
                hover = nil
            }
        }
    }

    /// Nền caro cho vùng trong suốt (chỉ số palette 0), gộp thành 1 Path để mượt ở zoom 16×.
    private func checkerboard(pixelSize: Double) -> some View {
        Canvas { context, size in
            let light = Color(white: 0.92)
            let dark = Color(white: 0.74)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(light))

            let cell = max(4.0, pixelSize)
            var darkPath = Path()
            var y = 0.0
            var row = 0
            while y < size.height {
                var x = (row % 2 == 0) ? cell : 0.0
                while x < size.width {
                    darkPath.addRect(CGRect(
                        x: x,
                        y: y,
                        width: min(cell, size.width - x),
                        height: min(cell, size.height - y)
                    ))
                    x += cell * 2
                }
                y += cell
                row += 1
            }
            context.fill(darkPath, with: .color(dark))
        }
    }

    private func gridOverlay(pixelSize: Double) -> some View {
        Canvas { context, size in
            var path = Path()
            var x = pixelSize
            while x < size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += pixelSize
            }
            var y = pixelSize
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += pixelSize
            }
            context.stroke(path, with: .color(.black.opacity(0.15)), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Cử chỉ vẽ

    private func pixel(at location: CGPoint, pixelSize: Double) -> (x: Int, y: Int)? {
        let x = Int(floor(Double(location.x) / pixelSize))
        let y = Int(floor(Double(location.y) / pixelSize))
        guard x >= 0, x < model.width, y >= 0, y < model.height else { return nil }
        return (x, y)
    }

    private func drawGesture(pixelSize: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard let p = pixel(at: value.location, pixelSize: pixelSize) else { return }
                if !strokeActive {
                    strokeActive = true
                    model.beginStroke()
                    model.apply(tool: tool, x: p.x, y: p.y)
                    lastPixel = p
                } else if tool == .pencil || tool == .eraser {
                    if let last = lastPixel {
                        for point in linePoints(from: last, to: p) {
                            model.apply(tool: tool, x: point.x, y: point.y)
                        }
                    } else {
                        model.apply(tool: tool, x: p.x, y: p.y)
                    }
                    lastPixel = p
                }
            }
            .onEnded { _ in
                if strokeActive {
                    model.endStroke()
                    strokeActive = false
                    lastPixel = nil
                }
            }
    }

    private func linePoints(from a: (x: Int, y: Int), to b: (x: Int, y: Int)) -> [(x: Int, y: Int)] {
        let steps = max(abs(b.x - a.x), abs(b.y - a.y))
        guard steps > 0 else { return [b] }
        return (1...steps).map { i in
            (x: a.x + (b.x - a.x) * i / steps, y: a.y + (b.y - a.y) * i / steps)
        }
    }

    // MARK: - Palette

    private var paletteRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(model.paletteCodes.enumerated()), id: \.offset) { index, code in
                    swatch(index: index, code: code)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func swatch(index: Int, code: UInt16) -> some View {
        let selected = index == model.selectedIndex
        return ZStack {
            if index == 0 {
                checkerSwatch
            } else {
                Rectangle().fill(color(for: code))
            }
        }
        .frame(width: 22, height: 22)
        .overlay(RoundedRectangle(cornerRadius: 3)
            .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.4),
                    lineWidth: selected ? 2.5 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .onTapGesture { model.selectedIndex = index }
        .help(index == 0
              ? state.t("Khe 0 — trong suốt", "Slot 0 — transparent")
              : String(format: "RGB565 0x%04X", code))
    }

    private var checkerSwatch: some View {
        Canvas { context, size in
            let half = size.width / 2
            context.fill(Path(CGRect(x: 0, y: 0, width: half, height: half)), with: .color(Color(white: 0.9)))
            context.fill(Path(CGRect(x: half, y: half, width: half, height: half)), with: .color(Color(white: 0.9)))
            context.fill(Path(CGRect(x: half, y: 0, width: half, height: half)), with: .color(Color(white: 0.65)))
            context.fill(Path(CGRect(x: 0, y: half, width: half, height: half)), with: .color(Color(white: 0.65)))
        }
    }

    private var selectedColorRow: some View {
        HStack(spacing: 10) {
            if model.selectedIndex < model.paletteCodes.count {
                let code = model.paletteCodes[model.selectedIndex]
                Text(state.t("Khe \(model.selectedIndex):", "Slot \(model.selectedIndex):"))
                    .foregroundStyle(.secondary)
                ColorPicker("", selection: Binding(
                    get: { color(for: code) },
                    set: { model.setSelectedColor(code565(for: $0)) }
                ))
                .labelsHidden()
                .disabled(model.selectedIndex == 0)
                Text(String(format: "0x%04X", code))
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Divider().frame(height: 18)
            ColorPicker("", selection: $addColorValue).labelsHidden()
            Button(state.t("Thêm màu", "Add Color")) {
                model.addColor(code565(for: addColorValue))
            }
            .help(state.t("Thêm màu mới (tự lượng tử về RGB565) vào palette",
                          "Add new RGB565 color to palette"))
            Spacer()
            Text(state.t("Khe 0 = trong suốt", "Slot 0 = transparent"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Chuyển đổi Color ↔ RGB565

    private func color(for code: UInt16) -> Color {
        let c = TamagoImageData.rgb565To888(code)
        return Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    private func code565(for color: Color) -> UInt16 {
        guard let rgb = NSColor(color).usingColorSpace(.deviceRGB) else { return 0 }
        return TamagoImageData.rgb888To565((
            r: UInt8(max(0, min(1, rgb.redComponent)) * 255),
            g: UInt8(max(0, min(1, rgb.greenComponent)) * 255),
            b: UInt8(max(0, min(1, rgb.blueComponent)) * 255)))
    }
}
