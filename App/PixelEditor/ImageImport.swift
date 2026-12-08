import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Cách đặt ảnh nguồn vào khung đích — đúng 4 chế độ Image Fit của WebMeets.
enum ImageImportFit: String, CaseIterable, Identifiable {
    case contain = "Contain — vừa khung, giữ tỉ lệ"
    case cover = "Cover — phủ kín, cắt phần thừa"
    case fill = "Fill — kéo dãn đầy khung"
    case none = "None — kích thước gốc, căn giữa"
    var id: String { rawValue }

    func label(language: AppLanguage) -> String {
        guard language == .english else { return rawValue }
        switch self {
        case .contain: return "Contain — fit inside, keep aspect"
        case .cover: return "Cover — fill frame, crop excess"
        case .fill: return "Fill — stretch to fill frame"
        case .none: return "None — original size, centered"
        }
    }
}

/// Tuỳ chọn nhập ảnh kiểu WebMeets.
struct ImageImportOptions {
    var fit: ImageImportFit = .contain
    /// true = nội suy mượt (interpolation .high); false = nearest (.none), giữ cạnh pixel.
    var smoothing = false
    /// Màu nền: pixel trong suốt/bán trong suốt của ảnh nguồn được trộn lên màu này.
    var background: (r: UInt8, g: UInt8, b: UInt8) = (255, 255, 255)
    /// Lệch vị trí thủ công bằng 4 nút nudge (đơn vị pixel đích).
    var nudgeX = 0
    var nudgeY = 0
}

/// Bộ chuyển đổi ảnh ngoài (PNG/JPEG) → TamagoImageData.
///
/// Thuật toán đã chọn (ghi trong README mục "Nâng cấp v2"):
/// 1. Vẽ ảnh nguồn vào khung đích bằng CoreGraphics theo Fit + nudge;
///    smoothing bật → interpolationQuality .high, tắt → .none.
/// 2. Trộn alpha lên màu nền đã chọn (TamagoImage không có alpha ngoài khe 0).
/// 3. Lượng tử từng pixel về RGB565 rồi mở rộng lại 8-bit/kênh (màu sau bước này
///    biểu diễn chính xác được trên thiết bị).
/// 4. Nếu còn > 16 màu duy nhất: giảm còn 16 bằng `ImageFitter.reduceColors`
///    (cụm hoá theo ngưỡng, trọng số 0.3/0.59/0.11 — cùng thuật toán Meets Studio).
/// 5. Đóng gói bằng `TamagoImageData.encode(from:)` (gom màu theo thứ tự quét gốc).
enum ImageImporter {
    static func convert(source: NSImage, targetWidth: Int, targetHeight: Int,
                        options: ImageImportOptions) -> TamagoImageData? {
        guard let raster = rasterize(source: source, targetWidth: targetWidth,
                                     targetHeight: targetHeight, options: options) else {
            return nil
        }
        var rgba = raster
        // Bước 3: lượng tử RGB565.
        for i in stride(from: 0, to: rgba.pixels.count, by: 4) {
            let code = TamagoImageData.rgb888To565((rgba.pixels[i], rgba.pixels[i + 1], rgba.pixels[i + 2]))
            let c = TamagoImageData.rgb565To888(code)
            rgba.pixels[i] = c.r
            rgba.pixels[i + 1] = c.g
            rgba.pixels[i + 2] = c.b
            rgba.pixels[i + 3] = 255
        }
        // Bước 4: giảm màu nếu vượt 16.
        var unique = Set<UInt32>()
        for i in stride(from: 0, to: rgba.pixels.count, by: 4) {
            unique.insert(UInt32(rgba.pixels[i]) << 16 | UInt32(rgba.pixels[i + 1]) << 8 | UInt32(rgba.pixels[i + 2]))
        }
        if unique.count > 16 {
            rgba = ImageFitter.reduceColors(rgba, maxColors: 16)
        }
        return TamagoImageData.encode(from: rgba)
    }

    /// Bước 1+2: raster hoá ảnh nguồn vào khung đích, đã trộn nền.
    static func rasterize(source: NSImage, targetWidth: Int, targetHeight: Int,
                          options: ImageImportOptions) -> RGBAImage? {
        guard let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let srcW = Double(cg.width)
        let srcH = Double(cg.height)
        let dstW = Double(targetWidth)
        let dstH = Double(targetHeight)

        // Hình chữ nhật đích trong toạ độ hiển thị (gốc trên-trái).
        let rect: CGRect
        switch options.fit {
        case .fill:
            rect = CGRect(x: 0, y: 0, width: dstW, height: dstH)
        case .none:
            rect = CGRect(x: (dstW - srcW) / 2, y: (dstH - srcH) / 2, width: srcW, height: srcH)
        case .contain, .cover:
            let scale = options.fit == .contain
                ? min(dstW / srcW, dstH / srcH)
                : max(dstW / srcW, dstH / srcH)
            let w = srcW * scale
            let h = srcH * scale
            rect = CGRect(x: (dstW - w) / 2, y: (dstH - h) / 2, width: w, height: h)
        }
        let shifted = rect.offsetBy(dx: CGFloat(options.nudgeX), dy: CGFloat(options.nudgeY))

        let bytesPerRow = targetWidth * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * targetHeight)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: targetWidth, height: targetHeight,
                                      bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                      space: colorSpace, bitmapInfo: bitmapInfo) else { return false }
            // Nền đã chọn (alpha nguồn trộn lên nền này nhờ chế độ vẽ mặc định source-over).
            ctx.setFillColor(CGColor(red: CGFloat(options.background.r) / 255,
                                     green: CGFloat(options.background.g) / 255,
                                     blue: CGFloat(options.background.b) / 255, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
            ctx.interpolationQuality = options.smoothing ? .high : .none
            // CG gốc dưới-trái: đổi y từ toạ độ hiển thị sang toạ độ CG.
            let cgRect = CGRect(x: shifted.minX,
                                y: dstH - shifted.minY - shifted.height,
                                width: shifted.width, height: shifted.height)
            ctx.draw(cg, in: cgRect)
            return true
        }
        guard ok else { return nil }
        // Hàng của CGContext chạy từ dưới lên: lật dọc về raster trên-xuống
        // (cùng cách Imaging.rgbaImage xử lý).
        var flipped = [UInt8](repeating: 0, count: buffer.count)
        for row in 0..<targetHeight {
            let src = (targetHeight - 1 - row) * bytesPerRow
            flipped.replaceSubrange(row * bytesPerRow..<((row + 1) * bytesPerRow),
                                    with: buffer[src..<(src + bytesPerRow)])
        }
        return RGBAImage(width: targetWidth, height: targetHeight, pixels: flipped)
    }
}

/// Sheet nhập ảnh kiểu WebMeets: chọn Fit/Smoothing/màu nền/nudge, xem trước
/// kết quả ở kích thước đích (thu phóng 1×/2×/4×), rồi đổ vào PixelEditor để sửa tiếp bằng pixel.
struct ImageImportSheet: View {
    let targetWidth: Int
    let targetHeight: Int
    let onImport: (TamagoImageData) -> Void

    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var source: NSImage?
    @State private var sourceName = ""
    @State private var options = ImageImportOptions()
    @State private var backgroundColor = Color.white
    @State private var preview: NSImage?
    @State private var resultZoomPercent: Int = 100
    @State private var initializedDefaults = false

    private let zoomPresets: [(label: String, percent: Int)] = [
        ("1×", 100), ("2×", 200), ("4×", 400),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(state.t("Nhập ảnh (kiểu WebMeets) — đích \(targetWidth)×\(targetHeight)",
                         "Import Image (WebMeets) — target \(targetWidth)×\(targetHeight)"))
                .font(.headline)

            HStack {
                Button(state.t("Chọn ảnh PNG/JPEG…", "Choose PNG/JPEG…")) { pickImage() }
                Text(sourceName.isEmpty ? state.t("Chưa chọn ảnh", "No image selected") : sourceName)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Picker("Image Fit", selection: $options.fit) {
                ForEach(ImageImportFit.allCases) { fit in
                    Text(fit.label(language: state.uiLanguage)).tag(fit)
                }
            }
            .pickerStyle(.radioGroup)

            HStack(spacing: 16) {
                Toggle(state.t("Smoothing (làm mượt khi co/giãn)", "Smoothing (smooth scaling)"),
                       isOn: $options.smoothing)
                ColorPicker(state.t("Màu nền", "Background"), selection: $backgroundColor)
                    .fixedSize()
            }

            HStack(spacing: 6) {
                Text("Nudge:").foregroundStyle(.secondary)
                Button("←") { options.nudgeX -= 1 }
                Button("→") { options.nudgeX += 1 }
                Button("↑") { options.nudgeY -= 1 }
                Button("↓") { options.nudgeY += 1 }
                Text("(\(options.nudgeX), \(options.nudgeY))")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button(state.t("Về giữa", "Center")) { options.nudgeX = 0; options.nudgeY = 0 }
            }

            HStack(alignment: .top, spacing: 16) {
                sourcePreviewBox
                resultPreviewBox
            }

            HStack {
                Spacer()
                Button(state.t("Huỷ", "Cancel")) { dismiss() }
                Button(state.t("Nhập vào trình sửa pixel", "Import into Pixel Editor")) {
                    if let source,
                       let converted = ImageImporter.convert(source: source, targetWidth: targetWidth,
                                                             targetHeight: targetHeight, options: syncedOptions) {
                        onImport(converted)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(source == nil)
            }
        }
        .padding(18)
        .frame(width: 640)
        .onAppear {
            guard !initializedDefaults else { return }
            initializedDefaults = true
            options.fit = state.defaultImportFit
            options.smoothing = state.defaultImportSmoothing
            resultZoomPercent = 100
        }
        .onChange(of: options.fit) { _ in refreshPreview() }
        .onChange(of: options.smoothing) { _ in refreshPreview() }
        .onChange(of: options.nudgeX) { _ in refreshPreview() }
        .onChange(of: options.nudgeY) { _ in refreshPreview() }
        .onChange(of: backgroundColor) { _ in refreshPreview() }
    }

    private var syncedOptions: ImageImportOptions {
        var o = options
        if let rgb = NSColor(backgroundColor).usingColorSpace(.deviceRGB) {
            o.background = (UInt8(max(0, min(1, rgb.redComponent)) * 255),
                            UInt8(max(0, min(1, rgb.greenComponent)) * 255),
                            UInt8(max(0, min(1, rgb.blueComponent)) * 255))
        }
        return o
    }

    private var sourcePreviewBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(state.t("Ảnh nguồn", "Source Image"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(height: 22)
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.92))
                if let source {
                    Image(nsImage: source)
                        .resizable()
                        .interpolation(.none)
                        .aspectRatio(contentMode: .fit)
                        .padding(6)
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            .frame(width: 240, height: 240)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.28)))
        }
    }

    private var resultPreviewBox: some View {
        let scale = CGFloat(resultZoomPercent) / 100.0
        let w = CGFloat(targetWidth) * scale
        let h = CGFloat(targetHeight) * scale
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(state.t("Kết quả (\(targetWidth)×\(targetHeight))",
                             "Result (\(targetWidth)×\(targetHeight))"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("−") {
                    resultZoomPercent = max(50, resultZoomPercent - 25)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(resultZoomPercent <= 50)

                Text("\(resultZoomPercent)%")
                    .font(.system(.caption, design: .monospaced))
                    .frame(minWidth: 40, alignment: .center)

                Button("+") {
                    resultZoomPercent = min(800, resultZoomPercent + 25)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(resultZoomPercent >= 800)

                ForEach(zoomPresets, id: \.percent) { preset in
                    Button(preset.label) { resultZoomPercent = preset.percent }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(resultZoomPercent == preset.percent ? .accentColor : nil)
                }
            }
            .frame(width: 320, height: 22)

            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    if let preview {
                        Image(nsImage: preview)
                            .resizable()
                            .interpolation(.none)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: w, height: h)
                            .fixedSize()
                            .border(Color.secondary.opacity(0.4), width: 1)
                    } else {
                        Text("—").foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(
                    minWidth: max(320, w + 16),
                    minHeight: max(240, h + 16),
                    alignment: .center
                )
            }
            .frame(width: 320, height: 240)
            .background(Color(white: 0.92))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.28)))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) {
            source = image
            sourceName = url.lastPathComponent
            refreshPreview()
        }
    }

    private func refreshPreview() {
        guard let source else {
            preview = nil
            return
        }
        if let converted = ImageImporter.convert(source: source, targetWidth: targetWidth,
                                                 targetHeight: targetHeight, options: syncedOptions) {
            preview = Imaging.nsImage(from: converted.rgbaImage())
        }
    }
}
