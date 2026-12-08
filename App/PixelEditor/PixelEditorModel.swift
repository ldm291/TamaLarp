import Foundation
import Combine

/// Công cụ vẽ của PixelEditor.
public enum PixelTool: String, CaseIterable, Identifiable {
    case pencil = "Bút chì"
    case fill = "Đổ màu"
    case eraser = "Tẩy"
    case picker = "Hút màu"
    public var id: String { rawValue }

    func label(english: Bool) -> String {
        guard english else { return rawValue }
        switch self {
        case .pencil: return "Pencil"
        case .fill: return "Fill"
        case .eraser: return "Eraser"
        case .picker: return "Picker"
        }
    }
}

/// Một layer pixel trong tài liệu PixelEditor (chỉ số 0 = trong suốt).
public struct PixelLayer: Identifiable, Equatable {
    public let id: UUID
    public var name: String
    public var isVisible: Bool
    public var indices: [UInt8]

    public init(id: UUID = UUID(), name: String, isVisible: Bool = true, indices: [UInt8]) {
        self.id = id
        self.name = name
        self.isVisible = isVisible
        self.indices = indices
    }
}

/// Bản chụp trạng thái tài liệu đa layer (dùng để lưu từng slot trong Studio).
public struct PixelDocumentSnapshot: Equatable {
    public let width: Int
    public let height: Int
    public let paletteCodes: [UInt16]
    public let layers: [PixelLayer]
    public let activeLayerID: UUID
}

extension TamagoImageData {
    /// Dựng khối TamagoImage từ palette mã gốc RGB565 + chỉ số pixel cho trước,
    /// giữ nguyên thứ tự palette (khác `encode(from:)` vốn tự gom màu).
    public static func build(width: Int, height: Int, paletteCodes: [UInt16], indices: [UInt8]) -> TamagoImageData {
        let n = paletteCodes.count
        var bytes = Data()
        bytes.append(UInt8(width))
        bytes.append(UInt8(height))
        bytes.append(UInt8(n))
        if n <= 16 {
            bytes.append(0)
            bytes.append(1)
        } else {
            bytes.append(1)
            bytes.append(0)
        }
        bytes.append(0xFF)
        for code in paletteCodes {
            bytes.append(UInt8(code >> 8))
            bytes.append(UInt8(code & 0xFF))
        }
        if n <= 16 {
            for q in stride(from: 0, to: indices.count, by: 2) {
                let hi: UInt8 = q + 1 < indices.count ? indices[q + 1] : 0
                bytes.append(indices[q] | (hi << 4))
            }
        } else {
            bytes.append(contentsOf: indices)
        }
        let palette = paletteCodes.map { rgb565To888($0) }
        return TamagoImageData(width: width, height: height, palette: palette, indices: indices, imageBuffer: bytes)
    }

    /// Ảnh TamagoImage toàn màu trắng một khe palette — điểm bắt đầu trống cho Studio.
    public static func blank(width: Int, height: Int) -> TamagoImageData {
        build(width: width, height: height, paletteCodes: [0xFFFF],
              indices: [UInt8](repeating: 0, count: width * height))
    }
}

/// Mô hình sửa pixel đa layer dùng chung cho mọi trình sửa (Wallpaper/Food/Item).
///
/// - `layers[0]` là layer trên cùng, `layers.last` là layer dưới cùng.
/// - Mọi công cụ vẽ, Transform, Undo/Redo chỉ tác động lên layer đang chọn; khe 0 = trong suốt.
/// - Khi xuất (`image`), các layer đang bật được flatten thành một `TamagoImageData`
///   duy nhất và tự lượng tử về tối đa 16 màu bằng `ImageFitter.reduceColors` nếu vượt 16.
public final class PixelEditorModel: ObservableObject {
    public private(set) var width: Int
    public private(set) var height: Int
    @Published public private(set) var paletteCodes: [UInt16]
    @Published public private(set) var layers: [PixelLayer]
    @Published public var activeLayerID: UUID
    @Published public var soloActiveLayer: Bool = false
    @Published public var selectedIndex: Int = 0
    @Published public private(set) var canUndo = false
    @Published public private(set) var canRedo = false

    private typealias Snapshot = (palette: [UInt16], layers: [PixelLayer], activeLayerID: UUID)
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private var strokeSnapshot: Snapshot?
    private let undoLimit = 100
    private var nextLayerNumber = 2

    public init(image: TamagoImageData, layerName: String = "Layer 1") {
        self.width = image.width
        self.height = image.height
        self.paletteCodes = image.palette.map { TamagoImageData.rgb888To565($0) }
        let baseLayer = PixelLayer(name: layerName, isVisible: true, indices: image.indices)
        self.layers = [baseLayer]
        self.activeLayerID = baseLayer.id
    }

    public var activeLayerIndex: Int? {
        layers.firstIndex { $0.id == activeLayerID }
    }

    /// Nạp ảnh đơn vào editor (xoá lịch sử undo và tạo 1 layer gốc).
    public func load(image: TamagoImageData) {
        width = image.width
        height = image.height
        paletteCodes = image.palette.map { TamagoImageData.rgb888To565($0) }
        let baseLayer = PixelLayer(name: "Layer 1", isVisible: true, indices: image.indices)
        layers = [baseLayer]
        activeLayerID = baseLayer.id
        soloActiveLayer = false
        selectedIndex = 0
        nextLayerNumber = 2
        undoStack.removeAll()
        redoStack.removeAll()
        strokeSnapshot = nil
        refreshUndoFlags()
    }

    /// Lưu toàn bộ chồng layer hiện tại (để Studio chuyển qua lại giữa các slot không mất layer).
    public func snapshotDocument() -> PixelDocumentSnapshot {
        PixelDocumentSnapshot(
            width: width,
            height: height,
            paletteCodes: paletteCodes,
            layers: layers,
            activeLayerID: activeLayerID
        )
    }

    /// Khôi phục chồng layer từ snapshot đã lưu của một slot.
    public func load(document: PixelDocumentSnapshot) {
        width = document.width
        height = document.height
        paletteCodes = document.paletteCodes
        layers = document.layers.isEmpty
            ? [PixelLayer(name: "Layer 1", isVisible: true, indices: [UInt8](repeating: 0, count: width * height))]
            : document.layers
        activeLayerID = layers.contains(where: { $0.id == document.activeLayerID })
            ? document.activeLayerID
            : layers[0].id
        soloActiveLayer = false
        selectedIndex = min(selectedIndex, max(0, paletteCodes.count - 1))
        nextLayerNumber = layers.count + 1
        undoStack.removeAll()
        redoStack.removeAll()
        strokeSnapshot = nil
        refreshUndoFlags()
    }

    // MARK: - Nhập ảnh thành layer mới trên cùng

    /// Đưa ảnh đã nhập (WebMeets hoặc sprite) vào một layer mới nằm trên cùng (`layers[0]`).
    /// Khi `slot0IsTransparent == false` (ảnh WebMeets đã trộn nền), mọi pixel của ảnh đều giữ nguyên độ đục.
    public func importAsNewLayer(_ imported: TamagoImageData, name: String = "Imported", slot0IsTransparent: Bool = false) {
        guard imported.width == width, imported.height == height else { return }
        recordChange {
            var newIndices = [UInt8](repeating: 0, count: width * height)
            for (i, srcIdx) in imported.indices.enumerated() {
                if slot0IsTransparent && srcIdx == 0 {
                    newIndices[i] = 0
                    continue
                }
                guard Int(srcIdx) < imported.palette.count else { continue }
                let code = TamagoImageData.rgb888To565(imported.palette[Int(srcIdx)])
                newIndices[i] = resolveOrAddOpaqueSlot(for: code)
            }
            let layer = PixelLayer(name: name, isVisible: true, indices: newIndices)
            layers.insert(layer, at: 0)
            activeLayerID = layer.id
        }
    }

    private func resolveOrAddOpaqueSlot(for code: UInt16) -> UInt8 {
        if paletteCodes.count > 1,
           let existing = paletteCodes[1...].firstIndex(of: code) {
            return UInt8(existing)
        }
        if paletteCodes.count < 255 {
            paletteCodes.append(code)
            return UInt8(paletteCodes.count - 1)
        }
        // Palette đã đầy 255 màu: ánh xạ về màu gần nhất trong các khe >= 1.
        let target = TamagoImageData.rgb565To888(code)
        var bestIdx = 1
        var bestDist = Double.greatestFiniteMagnitude
        for idx in 1..<paletteCodes.count {
            let candidate = TamagoImageData.rgb565To888(paletteCodes[idx])
            let d = CharacterRenderer.colorDistance(target, candidate)
            if d < bestDist {
                bestDist = d
                bestIdx = idx
            }
        }
        return UInt8(bestIdx)
    }

    // MARK: - Ảnh ghép & xuất TamagoImage

    /// Ghép các layer đang bật (từ dưới lên trên); nếu `ignoreSolo == false` và `soloActiveLayer == true`
    /// thì chỉ trả về layer đang chọn để kiểm tra riêng.
    public func compositedIndices(ignoreSolo: Bool = false) -> [UInt8] {
        let count = width * height
        if !ignoreSolo && soloActiveLayer, let idx = activeLayerIndex {
            return layers[idx].indices
        }
        var out = [UInt8](repeating: 0, count: count)
        for layer in layers.reversed() where layer.isVisible {
            let src = layer.indices
            for i in 0..<min(count, src.count) where src[i] != 0 {
                out[i] = src[i]
            }
        }
        return out
    }

    /// Ảnh hiển thị trên canvas: khe 0 có alpha 0 (trong suốt), còn lại alpha 255.
    public func displayImage() -> RGBAImage {
        rgbaImage(for: compositedIndices(ignoreSolo: false))
    }

    /// Thumbnail riêng của một layer.
    public func thumbnailImage(for layer: PixelLayer) -> RGBAImage {
        rgbaImage(for: layer.indices)
    }

    private func rgbaImage(for layerIndices: [UInt8]) -> RGBAImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for (i, idx) in layerIndices.enumerated() {
            guard idx != 0, Int(idx) < paletteCodes.count else { continue }
            let c = TamagoImageData.rgb565To888(paletteCodes[Int(idx)])
            pixels[i * 4] = c.r
            pixels[i * 4 + 1] = c.g
            pixels[i * 4 + 2] = c.b
            pixels[i * 4 + 3] = 255
        }
        return RGBAImage(width: width, height: height, pixels: pixels)
    }

    /// Ảnh ghép hiện tại dạng `TamagoImageData` (dùng cho xem trước Wallpaper/slot).
    public var image: TamagoImageData {
        let flat = compositedIndices(ignoreSolo: true)
        return TamagoImageData.build(width: width, height: height, paletteCodes: paletteCodes, indices: flat)
    }

    /// Flatten toàn bộ các layer đang bật để Compile/xuất file `.txt`:
    /// nếu ảnh ghép vượt quá 16 màu, tự động lượng tử về tối đa 16 màu bằng `ImageFitter.reduceColors`.
    public func compiledTamagoImage() -> TamagoImageData {
        let flat = compositedIndices(ignoreSolo: true)
        if paletteCodes.count <= 16 {
            return TamagoImageData.build(width: width, height: height, paletteCodes: paletteCodes, indices: flat)
        }

        // Thu gọn chỉ các khe màu thực sự dùng trong ảnh ghép.
        let hasZero = flat.contains(0)
        var usedSlots: [UInt8] = hasZero ? [0] : []
        var seenSlots = Set<UInt8>(usedSlots)
        for idx in flat where idx != 0 && Int(idx) < paletteCodes.count {
            if seenSlots.insert(idx).inserted {
                usedSlots.append(idx)
            }
        }
        if usedSlots.count <= 16 {
            var remap = [UInt8](repeating: 0, count: 256)
            var compactPalette: [UInt16] = []
            for (newIdx, oldIdx) in usedSlots.enumerated() {
                remap[Int(oldIdx)] = UInt8(newIdx)
                let code = Int(oldIdx) < paletteCodes.count ? paletteCodes[Int(oldIdx)] : 0xFFFF
                compactPalette.append(code)
            }
            let remapped = flat.map { remap[Int($0)] }
            return TamagoImageData.build(width: width, height: height, paletteCodes: compactPalette, indices: remapped)
        }

        // Vượt 16 màu thực dùng: lượng tử bằng ImageFitter.reduceColors như ImageImport.
        var rgba = RGBAImage(width: width, height: height, fill: (0, 0, 0, 255))
        for (i, idx) in flat.enumerated() {
            let code = Int(idx) < paletteCodes.count ? paletteCodes[Int(idx)] : paletteCodes[0]
            let c = TamagoImageData.rgb565To888(code)
            rgba.pixels[i * 4] = c.r
            rgba.pixels[i * 4 + 1] = c.g
            rgba.pixels[i * 4 + 2] = c.b
            rgba.pixels[i * 4 + 3] = 255
        }
        if !hasZero {
            let reduced = ImageFitter.reduceColors(rgba, maxColors: 16)
            return TamagoImageData.encode(from: reduced) ?? image
        }

        // Bảo toàn khe 0 trong suốt, giảm các màu đục về tối đa 15 màu (tổng <= 16 màu).
        let opaqueReduced = ImageFitter.reduceColors(rgba, maxColors: 15)
        var outPalette: [UInt16] = [paletteCodes.first ?? 0x07E0]
        var colorToSlot: [UInt16: UInt8] = [:]
        var outIndices = [UInt8](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            if flat[i] == 0 {
                outIndices[i] = 0
                continue
            }
            let r = opaqueReduced.pixels[i * 4]
            let g = opaqueReduced.pixels[i * 4 + 1]
            let b = opaqueReduced.pixels[i * 4 + 2]
            let code = TamagoImageData.rgb888To565((r, g, b))
            if let existing = colorToSlot[code] {
                outIndices[i] = existing
            } else if outPalette.count < 16 {
                let slot = UInt8(outPalette.count)
                outPalette.append(code)
                colorToSlot[code] = slot
                outIndices[i] = slot
            } else {
                // Fallback hiếm: chọn khe gần nhất trong 1..15.
                outIndices[i] = 1
            }
        }
        return TamagoImageData.build(width: width, height: height, paletteCodes: outPalette, indices: outIndices)
    }

    // MARK: - Quản lý Layer

    public func addLayer(name: String? = nil) {
        recordChange {
            let layerName = name ?? "Layer \(nextLayerNumber)"
            nextLayerNumber += 1
            let newLayer = PixelLayer(
                name: layerName,
                isVisible: true,
                indices: [UInt8](repeating: 0, count: width * height)
            )
            let insertAt = activeLayerIndex ?? 0
            layers.insert(newLayer, at: insertAt)
            activeLayerID = newLayer.id
        }
    }

    public func duplicateActiveLayer() {
        guard let idx = activeLayerIndex else { return }
        recordChange {
            let source = layers[idx]
            let copy = PixelLayer(
                name: "\(source.name) Copy",
                isVisible: source.isVisible,
                indices: source.indices
            )
            layers.insert(copy, at: idx)
            activeLayerID = copy.id
        }
    }

    public func deleteActiveLayer() {
        guard layers.count > 1, let idx = activeLayerIndex else { return }
        recordChange {
            layers.remove(at: idx)
            let nextIdx = min(idx, layers.count - 1)
            activeLayerID = layers[nextIdx].id
        }
    }

    /// Sets layer visibility without adding an undo step (used for editor focus modes).
    public func setLayerVisibility(id: UUID, isVisible: Bool) {
        guard let idx = layers.firstIndex(where: { $0.id == id }), layers[idx].isVisible != isVisible else { return }
        layers[idx].isVisible = isVisible
    }

    public func toggleVisibility(id: UUID) {
        guard let idx = layers.firstIndex(where: { $0.id == id }) else { return }
        recordChange {
            layers[idx].isVisible.toggle()
        }
    }

    public func moveLayerUp(id: UUID) {
        guard let idx = layers.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        recordChange {
            layers.swapAt(idx, idx - 1)
        }
    }

    public func moveLayerDown(id: UUID) {
        guard let idx = layers.firstIndex(where: { $0.id == id }), idx < layers.count - 1 else { return }
        recordChange {
            layers.swapAt(idx, idx + 1)
        }
    }

    public var canMergeDown: Bool {
        guard let idx = activeLayerIndex else { return false }
        return idx < layers.count - 1
    }

    public func mergeDownActiveLayer() {
        guard let idx = activeLayerIndex, idx < layers.count - 1 else { return }
        recordChange {
            let upper = layers[idx]
            var lower = layers[idx + 1]
            let count = width * height
            for i in 0..<count {
                if upper.isVisible && upper.indices[i] != 0 {
                    lower.indices[i] = upper.indices[i]
                } else if !lower.isVisible {
                    lower.indices[i] = 0
                }
            }
            lower.isVisible = upper.isVisible || lower.isVisible
            layers[idx + 1] = lower
            layers.remove(at: idx)
            activeLayerID = lower.id
        }
    }

    public func flattenAll() {
        guard layers.count > 1 else { return }
        recordChange {
            let flat = compositedIndices(ignoreSolo: true)
            let merged = PixelLayer(name: "Layer 1", isVisible: true, indices: flat)
            layers = [merged]
            activeLayerID = merged.id
            soloActiveLayer = false
            nextLayerNumber = 2
        }
    }

    // MARK: - Undo/redo

    private func refreshUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func pushUndo(_ snapshot: Snapshot) {
        undoStack.append(snapshot)
        if undoStack.count > undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        refreshUndoFlags()
    }

    private func recordChange(_ mutate: () -> Void) {
        let before: Snapshot = (paletteCodes, layers, activeLayerID)
        mutate()
        if before.palette != paletteCodes || before.layers != layers || before.activeLayerID != activeLayerID {
            pushUndo(before)
        }
    }

    public func undo() {
        guard let snapshot = undoStack.popLast() else { return }
        redoStack.append((paletteCodes, layers, activeLayerID))
        paletteCodes = snapshot.palette
        layers = snapshot.layers
        activeLayerID = layers.contains(where: { $0.id == snapshot.activeLayerID })
            ? snapshot.activeLayerID
            : (layers.first?.id ?? snapshot.activeLayerID)
        if selectedIndex >= paletteCodes.count { selectedIndex = 0 }
        refreshUndoFlags()
    }

    public func redo() {
        guard let snapshot = redoStack.popLast() else { return }
        undoStack.append((paletteCodes, layers, activeLayerID))
        paletteCodes = snapshot.palette
        layers = snapshot.layers
        activeLayerID = layers.contains(where: { $0.id == snapshot.activeLayerID })
            ? snapshot.activeLayerID
            : (layers.first?.id ?? snapshot.activeLayerID)
        if selectedIndex >= paletteCodes.count { selectedIndex = 0 }
        refreshUndoFlags()
    }

    // MARK: - Vẽ theo nét (chỉ trên layer đang chọn)

    public func beginStroke() {
        if strokeSnapshot == nil {
            strokeSnapshot = (paletteCodes, layers, activeLayerID)
        }
    }

    public func endStroke() {
        guard let snapshot = strokeSnapshot else { return }
        strokeSnapshot = nil
        if snapshot.palette != paletteCodes || snapshot.layers != layers || snapshot.activeLayerID != activeLayerID {
            pushUndo(snapshot)
        }
    }

    public func apply(tool: PixelTool, x: Int, y: Int) {
        guard x >= 0, x < width, y >= 0, y < height,
              let layerIdx = activeLayerIndex else { return }
        let i = y * width + x
        switch tool {
        case .pencil:
            layers[layerIdx].indices[i] = UInt8(selectedIndex)
        case .eraser:
            layers[layerIdx].indices[i] = 0
        case .picker:
            selectedIndex = Int(layers[layerIdx].indices[i])
        case .fill:
            floodFill(layerIndex: layerIdx, x: x, y: y, with: UInt8(selectedIndex))
        }
    }

    private func floodFill(layerIndex: Int, x: Int, y: Int, with replacement: UInt8) {
        let target = layers[layerIndex].indices[y * width + x]
        guard target != replacement else { return }
        var stack = [(x, y)]
        while let (cx, cy) = stack.popLast() {
            guard cx >= 0, cx < width, cy >= 0, cy < height else { continue }
            let i = cy * width + cx
            guard layers[layerIndex].indices[i] == target else { continue }
            layers[layerIndex].indices[i] = replacement
            stack.append((cx + 1, cy))
            stack.append((cx - 1, cy))
            stack.append((cx, cy + 1))
            stack.append((cx, cy - 1))
        }
    }

    // MARK: - Palette

    @discardableResult
    public func addColor(_ code: UInt16) -> Int {
        if let existing = paletteCodes.firstIndex(of: code) {
            selectedIndex = existing
            return existing
        }
        guard paletteCodes.count < 255 else { return selectedIndex }
        recordChange {
            paletteCodes.append(code)
        }
        selectedIndex = paletteCodes.count - 1
        return selectedIndex
    }

    public func setSelectedColor(_ code: UInt16) {
        guard selectedIndex < paletteCodes.count else { return }
        recordChange {
            paletteCodes[selectedIndex] = code
        }
    }

    // MARK: - Biến đổi toàn layer đang chọn

    public func flipHorizontal() {
        guard let idx = activeLayerIndex else { return }
        recordChange {
            let src = layers[idx].indices
            var out = src
            for y in 0..<height {
                for x in 0..<width {
                    out[y * width + (width - 1 - x)] = src[y * width + x]
                }
            }
            layers[idx].indices = out
        }
    }

    public func flipVertical() {
        guard let idx = activeLayerIndex else { return }
        recordChange {
            let src = layers[idx].indices
            var out = src
            for y in 0..<height {
                for x in 0..<width {
                    out[(height - 1 - y) * width + x] = src[y * width + x]
                }
            }
            layers[idx].indices = out
        }
    }

    public func rotate90() {
        guard width == height, let idx = activeLayerIndex else { return }
        recordChange {
            let src = layers[idx].indices
            var out = src
            for y in 0..<height {
                for x in 0..<width {
                    out[x * width + (width - 1 - y)] = src[y * width + x]
                }
            }
            layers[idx].indices = out
        }
    }

    public func shift(dx: Int, dy: Int) {
        guard let idx = activeLayerIndex else { return }
        recordChange {
            let src = layers[idx].indices
            var out = src
            for y in 0..<height {
                for x in 0..<width {
                    let sx = ((x - dx) % width + width) % width
                    let sy = ((y - dy) % height + height) % height
                    out[y * width + x] = src[sy * width + sx]
                }
            }
            layers[idx].indices = out
        }
    }

    public func clearAll() {
        guard let idx = activeLayerIndex else { return }
        recordChange {
            layers[idx].indices = [UInt8](repeating: 0, count: width * height)
        }
    }

    public func fillAll() {
        guard let idx = activeLayerIndex else { return }
        recordChange {
            layers[idx].indices = [UInt8](repeating: UInt8(selectedIndex), count: width * height)
        }
    }
}
