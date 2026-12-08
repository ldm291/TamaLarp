import Foundation

/// Xem trước ghép hình cho nhân vật tuỳ chỉnh — extension của TemplateCharacterBuilder,
/// chuyển theo hàm `composite`/`parentImage` trong meets-protocol.js của Weddingotchi.
extension TemplateCharacterBuilder {
        // MARK: - Xem trước ghép hình (composite của meets-protocol.js)

        /// Ghép một pose xem trước từ nội dung file đã dựng — chuyển theo `composite`
        /// (bản nhỏ kiểu parentImage: B9/M15/A7/K6 trên khung 48×40, lệch (8,4);
        /// bản lớn: B0/M0/A0/K0 trên khung 64×64). Trả nil nếu thiếu điểm neo A/M.
        public static func previewImage(contents: [String: Data], large: Bool) -> RGBAImage? {
            var charData: [CharacterPart: Data] = [:]
            for part in CharacterPart.allCases {
                guard let data = contents["Char_\(part.rawValue)"] else { return nil }
                charData[part] = data
            }
            let front = (contents["Tbl_K"]?[6] ?? 0) != 0
            let pick: [CharacterPart: Int] = large
                ? [.body: 0, .face: 0, .head: 0, .back: 0]
                : [.body: 9, .face: 15, .head: 7, .back: 6]
            let width = large ? 64 : 48
            let height = large ? 64 : 40
            let ox = large ? 10 : 8
            let oy = large ? 7 : 4

            var frames: [CharacterPart: TamagoImageData] = [:]
            for part in CharacterPart.allCases {
                guard let parsed = try? parsePart(raw: charData[part]!, part: part),
                      pick[part]! < parsed.frames.count else { return nil }
                frames[part] = parsed.frames[pick[part]!].image
            }
            let body = frames[.body]!
            let bodyCodes = body.palette.map { TamagoImageData.rgb888To565($0) }
            let fill = (0..<4).map { bodyCodes[Int(body.indices[$0])] }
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
                    // Như bản JS: mọi pixel neo đều được thay bằng màu đệm, và điểm
                    // neo ghi nhận là lần xuất hiện CUỐI cùng của mã neo đó.
                    anchors[target] = (q % body.width, q / body.width)
                    let fillCode = fill[target == .head ? 1 : (target == .face ? 2 : 3)]
                    if let idx = bodyCodes.firstIndex(of: fillCode) {
                        bodyIndices[q] = UInt8(idx)
                    }
                }
            }
            guard anchors[.head] != nil, anchors[.face] != nil else { return nil }

            var canvas = [UInt16](repeating: HexPalette.transparent, count: width * height)
            let order: [CharacterPart] = front ? [.body, .head, .face, .back] : [.back, .body, .head, .face]
            for part in order {
                let image = frames[part]!
                let codes = image.palette.map { TamagoImageData.rgb888To565($0) }
                let originX: Int
                let originY: Int
                if part == .body {
                    originX = ox
                    originY = oy
                } else {
                    guard let anchor = anchors[part] else { continue }
                    originX = ox + anchor.x - image.width / 2
                    originY = oy + anchor.y - image.height / 2
                }
                let indices = part == .body ? bodyIndices : image.indices
                for q in 0..<indices.count {
                    let code = codes[Int(indices[q])]
                    guard code != HexPalette.transparent else { continue }
                    let xx = originX + q % image.width
                    let yy = originY + q / image.width
                    guard xx >= 0, xx < width, yy >= 0, yy < height else { continue }
                    canvas[yy * width + xx] = code
                }
            }
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            for (i, code) in canvas.enumerated() {
                guard code != HexPalette.transparent else { continue }
                let c = TamagoImageData.rgb565To888(code)
                pixels[i * 4] = c.r; pixels[i * 4 + 1] = c.g; pixels[i * 4 + 2] = c.b; pixels[i * 4 + 3] = 255
            }
            return RGBAImage(width: width, height: height, pixels: pixels)
        }
}
