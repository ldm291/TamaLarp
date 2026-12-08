import Foundation

/// Ghép và tô màu ảnh nhân vật — tương đương `CharacterImage.cs`.
public final class CharacterRenderer {
    public let library: CharacterLibrary

    public init(library: CharacterLibrary) {
        self.library = library
    }

    /// 13 bảng màu hệ thống × 8 màu RGB — chép nguyên văn từ `CharacterImage.ColorPallets`.
    /// Bảng cuối (index 12) là bảng tham chiếu be/xám đất.
    public static let palettes: [[(r: UInt8, g: UInt8, b: UInt8)]] = [
        [(255, 255, 209), (255, 255, 109), (224, 224, 0), (255, 255, 99), (255, 219, 0), (255, 191, 0), (244, 234, 76), (214, 204, 0)],
        [(255, 142, 153), (255, 119, 130), (242, 58, 73), (255, 89, 102), (229, 0, 17), (183, 0, 15), (135, 0, 0), (104, 0, 0)],
        [(155, 204, 255), (107, 165, 232), (73, 130, 193), (73, 96, 255), (63, 84, 224), (25, 45, 186), (0, 20, 160), (0, 17, 132)],
        [(198, 198, 198), (160, 160, 160), (132, 132, 132), (119, 119, 119), (102, 102, 102), (79, 79, 79), (73, 56, 56), (33, 33, 33)],
        [(255, 255, 255), (255, 255, 255), (244, 242, 242), (255, 255, 255), (242, 239, 239), (219, 216, 216), (211, 209, 209), (219, 214, 191)],
        [(255, 255, 255), (255, 219, 239), (244, 186, 209), (249, 193, 219), (255, 170, 204), (239, 124, 175), (255, 130, 165), (224, 84, 119)],
        [(255, 234, 127), (255, 186, 0), (255, 135, 0), (255, 193, 0), (255, 145, 0), (229, 112, 0), (158, 91, 0), (127, 73, 0)],
        [(255, 255, 237), (255, 249, 198), (242, 234, 135), (255, 255, 229), (255, 249, 186), (221, 211, 89), (252, 247, 201), (249, 242, 114)],
        [(175, 244, 68), (140, 209, 35), (99, 170, 0), (122, 170, 79), (102, 142, 68), (40, 112, 25), (84, 142, 0), (66, 114, 0)],
        [(242, 249, 255), (206, 234, 249), (153, 198, 226), (214, 244, 255), (130, 209, 255), (94, 175, 214), (107, 158, 211), (61, 114, 173)],
        [(255, 234, 255), (229, 191, 214), (198, 145, 186), (229, 165, 214), (191, 104, 165), (147, 68, 124), (209, 68, 170), (191, 51, 140)],
        [(255, 255, 249), (224, 224, 224), (175, 170, 173), (255, 255, 255), (211, 211, 211), (188, 188, 188), (237, 237, 237), (214, 214, 214)],
        [(239, 239, 219), (216, 216, 196), (170, 170, 150), (142, 142, 124), (117, 117, 96), (73, 73, 53), (53, 53, 33), (30, 30, 10)],
    ]

    /// Ngưỡng khoảng cách màu khi tô màu lại (ColorDelta).
    public static let colorDelta = 10.0

    /// Khoảng cách màu Euclid có trọng số 0.3 / 0.59 / 0.11 (GetColorDistance).
    public static func colorDistance(
        _ a: (r: UInt8, g: UInt8, b: UInt8), _ b: (r: UInt8, g: UInt8, b: UInt8)
    ) -> Double {
        let dr = Double(a.r) - Double(b.r)
        let dg = Double(a.g) - Double(b.g)
        let db = Double(a.b) - Double(b.b)
        return (0.3 * dr * dr + 0.59 * dg * dg + 0.11 * db * db).squareRoot()
    }

    /// Tô màu lại một ảnh part theo bảng màu `paletteIndex` (ColorizeImage):
    /// pixel nào khớp một màu của bảng tham chiếu 12 (khoảng cách ≤ 10)
    /// thì thay bằng màu cùng chỉ số trong bảng đã chọn; còn lại giữ nguyên.
    /// Kênh alpha: pixel trùng màu pixel (0,0) của ảnh gốc → trong suốt (tương đương MakeTransparent).
    public func colorize(_ image: TamagoImageData, paletteIndex: Int) -> RGBAImage {
        colorize(rgba: image.rgbaImage(), paletteIndex: paletteIndex)
    }

    /// Bản colorize trên ảnh RGBA đã giải mã (dùng cho ảnh B đã bị mutate bởi partAnchors,
    /// đúng thứ tự của bản gốc: SetLayerImage tính neo và ghi đè pixel trên chính bitmap
    /// sẽ được ColorizeImage xử lý tiếp).
    public func colorize(rgba image: RGBAImage, paletteIndex: Int) -> RGBAImage {
        if paletteIndex == 12, image.width > 0, image.height > 0 {
            var native = image
            let key = image.pixel(x: 0, y: 0)
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let pixel = image.pixel(x: x, y: y)
                    native.setPixel(x: x, y: y, r: pixel.r, g: pixel.g, b: pixel.b,
                                    a: pixel.r == key.r && pixel.g == key.g && pixel.b == key.b ? 0 : 255)
                }
            }
            return native
        }
        let reference = CharacterRenderer.palettes[12]
        let target = CharacterRenderer.palettes[paletteIndex]
        var out = image
        guard image.width > 0, image.height > 0 else { return out }
        let key = image.pixel(x: 0, y: 0)
        for y in 0..<image.height {
            for x in 0..<image.width {
                let p = out.pixel(x: x, y: y)
                var rgb = (r: p.r, g: p.g, b: p.b)
                for i in 0..<reference.count
                where CharacterRenderer.colorDistance(reference[i], rgb) <= CharacterRenderer.colorDelta {
                    rgb = target[i]
                    break
                }
                let alpha: UInt8 = (p.r == key.r && p.g == key.g && p.b == key.b) ? 0 : 255
                out.setPixel(x: x, y: y, r: rgb.r, g: rgb.g, b: rgb.b, a: alpha)
            }
        }
        return out
    }

    /// Tìm điểm neo trong ảnh B và áp các ghi đè pixel của bản gốc (GetPartOffsets):
    /// đỏ thuần → neo A (thay bằng màu pixel (1,0)), vàng thuần → neo M (màu (2,0)),
    /// xanh dương thuần → neo K (màu (3,0)) rồi dừng quét; 4 pixel đầu hàng 0 ← màu (0,0).
    public func partAnchors(mutateBody body: inout RGBAImage) -> [CharacterPart: (x: Int, y: Int)] {
        // Many special bodies (for example Santa #205) have no colored anchor pixels.
        // Zero anchors placed their Face/Head/Back overlays at the canvas origin and clipped them.
        // Use stable centerline defaults, then replace each value when a real marker is found.
        var anchors: [CharacterPart: (x: Int, y: Int)] = [
            .head: (body.width / 2, Int(Double(body.height) * 0.38)),
            .face: (body.width / 2, Int(Double(body.height) * 0.56)),
            .back: (body.width / 2, Int(Double(body.height) * 0.74)),
        ]
        guard body.width >= 4, body.height >= 1 else { return anchors }
        let c0 = body.pixel(x: 0, y: 0)
        let c1 = body.pixel(x: 1, y: 0)
        let c2 = body.pixel(x: 2, y: 0)
        let c3 = body.pixel(x: 3, y: 0)
        for i in 0..<4 {
            body.setPixel(x: i, y: 0, r: c0.r, g: c0.g, b: c0.b, a: c0.a)
        }
        for y in 0..<body.height {
            for x in 0..<body.width {
                let p = body.pixel(x: x, y: y)
                if p.r == 255, p.g == 0, p.b == 0 {
                    anchors[.head] = (x, y)
                    body.setPixel(x: x, y: y, r: c1.r, g: c1.g, b: c1.b, a: c1.a)
                } else if p.r == 255, p.g == 255, p.b == 0 {
                    anchors[.face] = (x, y)
                    body.setPixel(x: x, y: y, r: c2.r, g: c2.g, b: c2.b, a: c2.a)
                } else if p.r == 0, p.g == 0, p.b == 255 {
                    anchors[.back] = (x, y)
                    body.setPixel(x: x, y: y, r: c3.r, g: c3.g, b: c3.b, a: c3.a)
                    return anchors
                }
            }
        }
        return anchors
    }

    /// Ghép ảnh nhân vật (ComposeCharacterImage / ComposeCharacter).
    /// Khung thường 64×64 tại offset (8,6); khung nhỏ 48×40 tại offset (8,4); nền xanh lá thuần.
    /// Thứ tự lớp sau→trước: K, B, A, M — hoặc B, A, M, K nếu phụ kiện K ở trước.
    /// Bỏ qua các lớp phụ bị thiếu/rỗng (vd ID 55, 56, 59, 60 thiếu B; ID 63 thiếu M);
    /// chỉ trả nil nếu không có bất kỳ lớp nào hợp lệ.
    public func compose(
        selection: [CharacterPart: (id: Int, palette: Int)], small: Bool = false
    ) -> RGBAImage? {
        var layers: [CharacterPart: TamagoImageData] = [:]
        for part in CharacterPart.allCases {
            let idx = small ? part.smallImageIndex : 0
            guard let choice = selection[part],
                  let partData = library.part(id: choice.id, part),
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

        // Ảnh B: nếu có thì tính neo trên bản chưa tô màu, sau đó mới tô màu để vẽ;
        // nếu thiếu B thì dùng điểm neo mặc định giữa khung để vẫn hiển thị được M/A/K.
        var bodyRaw: RGBAImage?
        let anchors: [CharacterPart: (x: Int, y: Int)]
        if let bodyImage = layers[.body] {
            var raw = bodyImage.rgbaImage()
            anchors = partAnchors(mutateBody: &raw)
            bodyRaw = raw
        } else {
            anchors = small
                ? [.head: (15, 14), .face: (15, 20), .back: (15, 27)]
                : [.head: (22, 19), .face: (22, 28), .back: (22, 37)]
        }
        let onFront = selection[.back].flatMap { library.part(id: $0.id, .back)?.accessoireOnFront } ?? false
        let order: [CharacterPart] = onFront ? [.body, .head, .face, .back] : [.back, .body, .head, .face]

        for part in order {
            guard let choice = selection[part], let source = layers[part] else { continue }
            // Ảnh B dùng bản đã mutate bởi partAnchors (đúng bản gốc); các part khác tô màu trực tiếp.
            let layer: RGBAImage
            if part == .body, let bodyRaw {
                layer = colorize(rgba: bodyRaw, paletteIndex: choice.palette)
            } else {
                layer = colorize(source, paletteIndex: choice.palette)
            }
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
            draw(layer, onto: &canvas, originX: originX, originY: originY)
        }
        return canvas
    }

    /// Render xem trước một bộ phận riêng lẻ (dùng cho ô xem trước từng part trong Marriage).
    /// Trả nil nếu ảnh part rỗng (toàn pixel màu khoá trong suốt, vd Back của ID 16).
    public func renderPartPreview(_ part: CharacterPart, id: Int, palette: Int, small: Bool = false) -> RGBAImage? {
        let idx = small ? part.smallImageIndex : 0
        guard let partData = library.part(id: id, part),
              let source = partData.validImage(at: idx)
                ?? (partData.images.indices.contains(idx) ? partData.images[idx] : nil),
              !CharacterLibrary.isImageEmpty(source)
        else { return nil }
        if part == .body {
            var raw = source.rgbaImage()
            _ = partAnchors(mutateBody: &raw)
            return colorize(rgba: raw, paletteIndex: palette)
        }
        return colorize(source, paletteIndex: palette)
    }

    private func draw(_ layer: RGBAImage, onto canvas: inout RGBAImage, originX: Int, originY: Int) {
        for y in 0..<layer.height {
            for x in 0..<layer.width {
                let p = layer.pixel(x: x, y: y)
                guard p.a == 255 else { continue }
                let cx = originX + x
                let cy = originY + y
                guard cx >= 0, cy >= 0, cx < canvas.width, cy < canvas.height else { continue }
                canvas.setPixel(x: cx, y: cy, r: p.r, g: p.g, b: p.b, a: 255)
            }
        }
    }

    /// Tạo "cha mẹ giả" (CreateFakeParent): trộn bán ngẫu nhiên từ nhân vật cơ sở,
    /// ghép ảnh nhỏ 48×40 rồi đóng thành TamagoImage.
    public func createFakeParent(
        base: [CharacterPart: (id: Int, palette: Int)],
        chances: [CharacterPart: (id: Int, palette: Int)],
        rng: inout TamaRNG
    ) -> TamagoImageData? {
        let mixed = CharacterBuilder.createSemiRandomCharacter(
            base: base, chances: chances, library: library, rng: &rng)
        guard let composed = compose(selection: mixed, small: true) else { return nil }
        return TamagoImageData.encode(from: composed)
    }
}
