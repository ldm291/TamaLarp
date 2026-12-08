import Foundation

/// Lượng tử hoá màu kiểu Weddingotchi (Hexmate) — chuyển nguyên văn `palette.js`.
///
/// Khác với cách giảm màu của Meets Studio (ImageFitter): bộ này làm việc trực tiếp
/// trên mã màu gốc RGB565 của thiết bị, bảo vệ các pixel điều khiển của part B
/// (4 pixel đầu + 3 điểm neo đỏ/vàng/xanh dương), khoá các màu "an toàn cố định"
/// và chọn palette bằng thuật toán farthest-first có trọng số tần suất.
///
/// Hai hàm giải mã cùng tồn tại như bản JS:
/// - `rgb` (Hexmate): R = (v & 31) × 8, G = ((v >> 5) & 63) × 4, B = (v >> 11) × 8.
/// - `display` (MyMeets gốc): mở rộng đủ dải 0…255 — chính là
///   `TamagoImageData.rgb565To888`.
public enum HexPalette {
    /// Giới hạn tổng số màu palette theo part (kể cả khe trong suốt 0x07E0).
    public static func limit(for part: CharacterPart) -> Int {
        switch part {
        case .body: return 16
        case .face: return 8
        case .head, .back: return 12
        }
    }

    /// 6 mã xám di truyền (GRAYS).
    public static let grays: [UInt16] = [0xC6DB, 0x9555, 0xDF7D, 0x21A6, 0x63AE, 0x08E3]
    /// 3 mã neo của part B theo thứ tự A (đỏ), M (vàng), K (xanh dương).
    public static let markers: [UInt16] = [0x001F, 0x07FF, 0xF800]
    /// Mã outline được thiết bị tô lại (0x6000).
    public static let outline: UInt16 = 0x6000
    /// Mã trong suốt.
    public static let transparent: UInt16 = 0x07E0

    // MARK: - Giải mã / mã hoá (rgb, display, code trong palette.js)

    /// Giải mã kiểu Hexmate: [(v & 31) × 8, ((v >> 5) & 63) × 4, (v >> 11) × 8].
    public static func rgb(_ v: UInt16) -> (r: Int, g: Int, b: Int) {
        (Int(v & 31) * 8, Int((v >> 5) & 63) * 4, Int((v >> 11) & 31) * 8)
    }

    /// Giải mã đủ dải (display) — dùng `TamagoImageData.rgb565To888`.
    public static func display(_ v: UInt16) -> (r: Int, g: Int, b: Int) {
        let c = TamagoImageData.rgb565To888(v)
        return (Int(c.r), Int(c.g), Int(c.b))
    }

    /// Mã hoá RGB 8-bit → mã gốc: ((b >> 3) << 11) | ((g >> 2) << 5) | (r >> 3).
    public static func code(r: Int, g: Int, b: Int) -> UInt16 {
        UInt16(((b >> 3) << 11) | ((g >> 2) << 5) | (r >> 3))
    }

    /// Sai số làm tròn của một pixel nguồn so với mã gốc gần nhất:
    /// min trên hai cách giải mã của max|chênh lệch kênh|; 0 = khớp tuyệt đối.
    public static func roundingError(_ c: UInt16, r: Int, g: Int, b: Int) -> Int {
        let a = rgb(c)
        let d = display(c)
        let e1 = max(abs(a.r - r), abs(a.g - g), abs(a.b - b))
        let e2 = max(abs(d.r - r), abs(d.g - g), abs(d.b - b))
        return min(e1, e2)
    }

    /// Khoảng cách màu trong không gian `rgb` (trọng số 2/4/1) — hàm `distance` của palette.js.
    public static func distance(_ a: UInt16, _ b: UInt16) -> Double {
        let x = rgb(a)
        let y = rgb(b)
        let dr = Double(x.r - y.r)
        let dg = Double(x.g - y.g)
        let db = Double(x.b - y.b)
        return 2 * dr * dr + 4 * dg * dg + db * db
    }

    /// Phần tử gần nhất trong danh sách (hoà → phần tử đầu tiên, như `reduce` của JS).
    public static func nearest(_ c: UInt16, in list: [UInt16]) -> UInt16 {
        var best = list[0]
        var bestDistance = distance(c, best)
        for candidate in list.dropFirst() {
            let d = distance(c, candidate)
            if d < bestDistance {
                bestDistance = d
                best = candidate
            }
        }
        return best
    }

    /// Màu gần trung tính trong không gian `rgb`: max − min ≤ 12 và 16 < R < 248.
    public static func neutral(_ c: UInt16) -> Bool {
        let v = rgb(c)
        return max(v.r, v.g, v.b) - min(v.r, v.g, v.b) <= 12 && v.r > 16 && v.r < 248
    }

    /// Màu di truyền được: thuộc GRAYS hoặc gần trung tính.
    public static func inherited(_ c: UInt16) -> Bool {
        grays.contains(c) || neutral(c)
    }

    /// Có khớp một trong 8 sắc tham chiếu của bảng màu 12 (bảng MyMeets dùng để tô lại)
    /// hay không — khoảng cách trọng số 0.3/0.59/0.11 trong không gian `display`, ≤ 10.
    public static func referenceRecolors(_ c: UInt16) -> Bool {
        let d = display(c)
        for ref in CharacterRenderer.palettes[12] {
            let dr = Double(d.r) - Double(ref.r)
            let dg = Double(d.g) - Double(ref.g)
            let db = Double(d.b) - Double(ref.b)
            if 0.3 * dr * dr + 0.59 * dg * dg + 0.11 * db * db <= 100 {
                return true
            }
        }
        return false
    }

    /// Màu "không an toàn" cho Fixed Color: thiết bị có thể tô lại khi di truyền
    /// (outline, GRAYS, màu khớp bảng tham chiếu, hoặc gần trung tính theo `rgb`).
    /// 0 và 0xFFFF luôn an toàn.
    public static func fixedUnsafe(_ c: UInt16) -> Bool {
        guard c != 0, c != 0xFFFF else { return false }
        if c == outline || grays.contains(c) || referenceRecolors(c) { return true }
        let v = rgb(c)
        return max(v.r, v.g, v.b) - min(v.r, v.g, v.b) <= 12
    }

    private static var fixedCodeCache: [Int: UInt16] = [:]

    /// Mã an toàn gần nhất với `c` (tìm kiếm toàn không gian mã gốc như bản JS,
    /// có cache). Với part B, các mã neo cũng bị coi là không an toàn khi tìm kiếm.
    public static func fixedCode(_ c: UInt16, part: CharacterPart) -> UInt16 {
        func unsafe(_ v: UInt16) -> Bool {
            fixedUnsafe(v) || v == transparent || (part == .body && markers.contains(v))
        }
        if !unsafe(c) { return c }
        let key = (part.fileIndex << 16) | Int(c)
        if let cached = fixedCodeCache[key] { return cached }
        var best: UInt16 = 0
        var score = distance(c, 0)
        for value in 1..<65536 {
            let v = UInt16(value)
            let d = distance(c, v)
            if d < score && !unsafe(v) {
                best = v
                score = d
            }
        }
        fixedCodeCache[key] = best
        return best
    }

    // MARK: - Rebuild (chuyển nguyên văn HexPalette.rebuild)

    /// Cờ lý do một pixel khác với bản vẽ (WHY trong palette.js).
    public struct Why: OptionSet {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let rounded = Why(rawValue: 1)
        public static let reduced = Why(rawValue: 2)
        public static let avoided = Why(rawValue: 4)
        public static let alpha = Why(rawValue: 8)
        public static let control = Why(rawValue: 16)
    }

    public struct RebuildReport {
        public var fixedColor = false
        public var inputColors = 0
        public var outputColors = 0
        public var limit = 0
        public var reducedColors = 0
        public var reducedPixels = 0
        public var changedPixels = 0
        public var alphaChanges = 0
        public var semanticChanges = 0
        public var avoidedPixels = 0
        public var markerRestores = 0
        public var artPixels = 0
        public var exactPixels = 0
        public var roundedOnly = 0
        public var maxRounding = 0
    }

    public enum RebuildError: Error {
        case protectedColorsExceedLimit
        case noSafeSlot
    }

    /// Dựng lại một frame gốc từ bản vẽ RGBA — tương đương `HexPalette.rebuild`.
    /// - Parameters:
    ///   - frame: frame gốc đã giải mã (palette + chỉ số pixel).
    ///   - art: ảnh vẽ có cùng kích thước với frame.
    ///   - fixedColor: true = giữ màu người dùng (Fixed Color ON như Weddingotchi).
    /// - Returns: palette mã gốc mới (phần tử 0 luôn là 0x07E0), chỉ số pixel mới, báo cáo.
    public static func rebuild(
        part: CharacterPart,
        frame: TamagoImageData,
        art: RGBAImage,
        fixedColor: Bool
    ) throws -> (palette: [UInt16], pixels: [UInt8], report: RebuildReport) {
        precondition(art.width == frame.width && art.height == frame.height)
        let original = frame.palette.map { TamagoImageData.rgb888To565($0) }
        let native = frame.indices
        let count = native.count

        // Pixel điều khiển của B: 4 pixel đầu + mọi pixel mang mã neo.
        var keep = Set<Int>()
        if part == .body {
            for q in 0..<count where q < 4 || markers.contains(original[Int(native[q])]) {
                keep.insert(q)
            }
        }

        var desired = [Int](repeating: -1, count: count) // -1 = trong suốt, còn lại là mã gốc
        var freq: [UInt16: Int] = [:]
        var locked = Set<UInt16>()
        var why = [Why](repeating: [], count: count)
        var report = RebuildReport()
        report.fixedColor = fixedColor
        report.limit = limit(for: part)

        for q in 0..<count {
            let p = art.pixel(x: q % art.width, y: q / art.width)
            let r = Int(p.r), g = Int(p.g), b = Int(p.b), a = Int(p.a)
            let old = Int(native[q])
            let oldCode = original[old]
            var c = -1
            if keep.contains(q) {
                c = old == 0 ? -1 : Int(oldCode)
                // Pixel đầu hàng 1…3 là màu đệm của neo: giữ vai trò/vị trí,
                // nhưng bản thân màu đệm cũng phải là màu cố định khi Fixed Color bật.
                if fixedColor, q > 0, q < 4, c >= 0, !markers.contains(UInt16(c)) {
                    let next = Int(fixedCode(UInt16(c), part: part))
                    if next != c {
                        report.semanticChanges += 1
                        why[q].insert(.avoided)
                    }
                    c = next
                }
                if a != (c < 0 ? 0 : 255) || (c >= 0 && roundingError(UInt16(c), r: r, g: g, b: b) != 0) {
                    report.markerRestores += 1
                    why[q].insert(.control)
                }
            } else if a >= 128 && !(r == 1 && g == 255 && b == 1) {
                // Xanh lá dẫn (1,255,1) của template được coi là trong suốt.
                var code = Int(HexPalette.code(r: r, g: g, b: b))
                let err = roundingError(UInt16(code), r: r, g: g, b: b)
                if err != 0 {
                    why[q].insert(.rounded)
                    report.maxRounding = max(report.maxRounding, err)
                }
                let asDrawn = code
                if !fixedColor, part != .face, !original.contains(UInt16(code)),
                   !grays.contains(UInt16(code)), UInt16(code) != outline, neutral(UInt16(code)) {
                    code = Int(nearest(UInt16(code), in: grays))
                    report.semanticChanges += 1
                }
                if !fixedColor, part == .face, inherited(UInt16(code)) {
                    code = Int(nearest(UInt16(code), in: [0, 0xFFFF, outline]))
                    report.semanticChanges += 1
                }
                if fixedColor {
                    let next = Int(fixedCode(UInt16(code), part: part))
                    if next != code { report.semanticChanges += 1 }
                    code = next
                }
                // Màu dự trữ không bao giờ được tạo điểm neo mới hay điểm trong suốt mới.
                if UInt16(code) == transparent || (part == .body && markers.contains(UInt16(code))) {
                    code ^= 0x20
                    report.semanticChanges += 1
                }
                if code != asDrawn { why[q].insert(.avoided) }
                c = code
            }
            if a != 0 && a != 255 {
                report.alphaChanges += 1
                if !keep.contains(q) { why[q].insert(.alpha) }
            }
            desired[q] = c
        }

        // Thiết bị tô điểm neo bằng màu đệm 1…3: lấy màu vẽ xung quanh điểm neo
        // để điểm neo hoà vào hình mới thay vì hiện màu đệm của template.
        if part == .body, frame.width > 0 {
            for (i, marker) in markers.enumerated() {
                guard let at = (4..<count).first(where: { desired[$0] == Int(marker) }) else { continue }
                let x = at % frame.width
                let y = at / frame.width
                var votes: [UInt16: Int] = [:]
                for dy in -1...1 {
                    for dx in -1...1 {
                        let xx = x + dx, yy = y + dy
                        guard (dx != 0 || dy != 0), xx >= 0, xx < frame.width,
                              yy >= 0, yy < frame.height else { continue }
                        let n = yy * frame.width + xx
                        if !keep.contains(n), desired[n] >= 0 {
                            votes[UInt16(desired[n]), default: 0] += 1
                        }
                    }
                }
                guard !votes.isEmpty else { continue }
                let fill = votes.sorted { a, b in
                    a.value != b.value ? a.value > b.value : a.key < b.key
                }[0].key
                if why[i + 1].contains(.control) { report.markerRestores -= 1 }
                why[i + 1].subtract([.control, .avoided])
                desired[i + 1] = Int(fill)
            }
        }

        for q in 0..<count {
            let c = desired[q]
            guard c >= 0 else { continue }
            let code = UInt16(c)
            freq[code, default: 0] += 1
            if keep.contains(q) || (!fixedColor && (inherited(code) || code == outline))
                || code == 0 || code == 0xFFFF {
                locked.insert(code)
            }
        }
        report.inputColors = freq.count

        let capacity = limit(for: part) - 1
        guard locked.count <= capacity else { throw RebuildError.protectedColorsExceedLimit }
        let ordinary = freq.keys
            .filter { !locked.contains($0) }
            .sorted { a, b in
                freq[a]! != freq[b]! ? freq[a]! > freq[b]! : a < b
            }
        let slots = capacity - locked.count
        var selected: [UInt16] = []
        if ordinary.count <= slots {
            selected = ordinary
        } else if slots > 0 {
            selected.append(ordinary[0])
            while selected.count < slots {
                var best: UInt16?
                var score = -1.0
                for candidate in ordinary where !selected.contains(candidate) {
                    let s = distance(candidate, nearest(candidate, in: selected)) * Double(freq[candidate]!)
                    if s > score {
                        score = s
                        best = candidate
                    }
                }
                guard let chosen = best else { break }
                selected.append(chosen)
            }
        }
        report.reducedColors = max(0, ordinary.count - slots)

        var palette: [UInt16] = [transparent] + (locked.union(selected)).sorted()
        if palette.count < 2 { palette.append(0) }
        var indexOf: [UInt16: UInt8] = [:]
        for (i, code) in palette.enumerated() where i > 0 {
            indexOf[code] = UInt8(i)
        }
        // Khi các sắc được bảo vệ chiếm hết palette, màu cố định chỉ còn
        // đen/trắng/outline cố định để rơi vào.
        let fallback: [UInt16] = Array(locked.filter { !inherited($0) && !markers.contains($0) })
        let targets = selected.isEmpty ? fallback : selected

        var pixels = [UInt8](repeating: 0, count: count)
        for q in 0..<count {
            var c = desired[q]
            guard c >= 0 else { continue }
            if indexOf[UInt16(c)] == nil {
                guard !targets.isEmpty else { throw RebuildError.noSafeSlot }
                c = Int(nearest(UInt16(c), in: targets))
                report.reducedPixels += 1
                why[q].insert(.reduced)
            }
            pixels[q] = indexOf[UInt16(c)]!
        }
        report.outputColors = Set(pixels).count - (pixels.contains(0) ? 1 : 0)

        for q in 0..<count {
            if keep.contains(q) {
                if !why[q].isEmpty { report.changedPixels += 1 }
                continue
            }
            report.artPixels += 1
            if why[q].isEmpty {
                report.exactPixels += 1
            } else if why[q] == .rounded {
                report.roundedOnly += 1
            } else {
                report.changedPixels += 1
            }
            if why[q].contains(.avoided) { report.avoidedPixels += 1 }
        }
        return (palette, pixels, report)
    }
}
