import AppKit

enum Tool: String, CaseIterable, Identifiable {
    case select, arrow, line, rect, ellipse, pen, highlighter, text, number, pixelate, crop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: "Seç / Taşı"
        case .arrow: "Ok"
        case .line: "Çizgi"
        case .rect: "Dikdörtgen"
        case .ellipse: "Yuvarlak"
        case .pen: "Serbest çizim"
        case .highlighter: "Fosforlu kalem"
        case .text: "Metin"
        case .number: "Numara"
        case .pixelate: "Mozaikle gizle"
        case .crop: "Kırp"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rect: "rectangle"
        case .ellipse: "circle"
        case .pen: "scribble"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .number: "1.circle"
        case .pixelate: "mosaic"
        case .crop: "crop"
        }
    }

    /// Tek tuşluk kısayol.
    var key: String {
        switch self {
        case .select: "v"
        case .arrow: "a"
        case .line: "l"
        case .rect: "r"
        case .ellipse: "o"
        case .pen: "p"
        case .highlighter: "h"
        case .text: "t"
        case .number: "n"
        case .pixelate: "b"
        case .crop: "c"
        }
    }
}

/// Resmin üzerindeki tek bir işaret. Koordinatlar sol üst köşeden, nokta (point) cinsindendir.
struct Annotation: Identifiable, Equatable {
    var id = UUID()
    var kind: Tool
    var points: [CGPoint]
    var color: NSColor
    var lineWidth: CGFloat
    var filled = false
    var text = ""
    var number = 0
    /// Videoda görünme aralığı (saniye). Resimlerde `nil`.
    var timeRange: ClosedRange<Double>?

    func isVisible(at time: Double?) -> Bool {
        guard let time, let timeRange else { return true }
        return timeRange.contains(time)
    }

    var isFreehand: Bool { kind == .pen || kind == .highlighter }
    var isBox: Bool { kind == .rect || kind == .ellipse || kind == .pixelate }
    var isSegment: Bool { kind == .arrow || kind == .line }

    var start: CGPoint { points.first ?? .zero }
    var end: CGPoint { points.last ?? .zero }
    var box: CGRect { CGRect(from: start, to: end) }

    var strokeWidth: CGFloat { kind == .highlighter ? lineWidth * 4 : lineWidth }
    var badgeRadius: CGFloat { 9 + lineWidth * 1.5 }

    static func font(for lineWidth: CGFloat) -> NSFont {
        .systemFont(ofSize: 12 + lineWidth * 2.5, weight: .semibold)
    }

    var attributedText: NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: Self.font(for: lineWidth), .foregroundColor: color,
        ])
    }

    var bounds: CGRect {
        switch kind {
        case .text:
            return CGRect(origin: start, size: attributedText.size())
        case .number:
            return CGRect(x: start.x, y: start.y, width: 0, height: 0).insetBy(dx: -badgeRadius, dy: -badgeRadius)
        case .rect, .ellipse, .pixelate:
            return box
        default:
            return path.boundingBox
        }
    }

    /// Şeklin orta çizgisi (ok için gövde).
    var path: CGPath {
        let p = CGMutablePath()
        switch kind {
        case .rect, .pixelate: p.addRect(box)
        case .ellipse: p.addEllipse(in: box)
        case .pen, .highlighter:
            guard let first = points.first else { return p }
            p.move(to: first)
            if points.count < 3 {
                p.addLine(to: end)
            } else {
                for i in 1..<(points.count - 1) {
                    let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
                    p.addQuadCurve(to: mid, control: points[i])
                }
                p.addLine(to: end)
            }
        default:
            p.move(to: start)
            p.addLine(to: end)
        }
        return p
    }

    /// Ucu dolgun, kuyruğu incelen ok.
    var arrowPath: CGPath {
        let length = start.distance(to: end)
        let p = CGMutablePath()
        guard length > 0.5 else { return p }
        let head = min(max(lineWidth * 5.5, 16), length)
        let half = head * 0.45
        let shaft = min(lineWidth * 0.75, half * 0.6)
        let neck = length - head * 0.85
        p.move(to: CGPoint(x: 0, y: -shaft * 0.4))
        p.addLine(to: CGPoint(x: neck, y: -shaft))
        p.addLine(to: CGPoint(x: length - head, y: -half))
        p.addLine(to: CGPoint(x: length, y: 0))
        p.addLine(to: CGPoint(x: length - head, y: half))
        p.addLine(to: CGPoint(x: neck, y: shaft))
        p.addLine(to: CGPoint(x: 0, y: shaft * 0.4))
        p.closeSubpath()
        var t = CGAffineTransform(translationX: start.x, y: start.y)
            .rotated(by: atan2(end.y - start.y, end.x - start.x))
        return p.copy(using: &t) ?? p
    }

    func contains(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch kind {
        case .text, .number:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        case .pixelate:
            return box.contains(p)
        default:
            if filled, kind == .rect || kind == .ellipse, path.contains(p) { return true }
            if kind == .arrow, arrowPath.contains(p) { return true }
            return path.copy(strokingWithWidth: strokeWidth + tolerance * 2, lineCap: .round, lineJoin: .round, miterLimit: 10)
                .contains(p)
        }
    }

    /// Boyutlandırma tutamaçları.
    var handles: [CGPoint] {
        if isSegment { return [start, end] }
        if isBox {
            let b = box
            return [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.minY),
                    CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.minX, y: b.maxY)]
        }
        return []
    }

    /// `original` üzerinden, verilen tutamacı `p` noktasına taşır.
    func movingHandle(_ index: Int, to p: CGPoint, constrained: Bool) -> Annotation {
        var copy = self
        let anchor = isSegment ? points[1 - index] : handles[(index + 2) % 4]
        let q = constrained ? Self.constrain(p, anchor: anchor, square: isBox) : p
        copy.points = (isSegment && index == 0) ? [q, anchor] : [anchor, q]
        return copy
    }

    func offset(by d: CGSize) -> Annotation {
        var copy = self
        copy.points = points.map { CGPoint(x: $0.x + d.width, y: $0.y + d.height) }
        return copy
    }

    /// Shift basılıyken: kutular kareye, çizgiler 45° açılara oturur.
    static func constrain(_ p: CGPoint, anchor: CGPoint, square: Bool) -> CGPoint {
        let dx = p.x - anchor.x, dy = p.y - anchor.y
        if square {
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: anchor.x + (dx < 0 ? -side : side), y: anchor.y + (dy < 0 ? -side : side))
        }
        let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
        let length = hypot(dx, dy)
        return CGPoint(x: anchor.x + cos(angle) * length, y: anchor.y + sin(angle) * length)
    }
}

extension CGPoint {
    func distance(to o: CGPoint) -> CGFloat { hypot(x - o.x, y - o.y) }
}

extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

extension NSColor {
    /// Bu rengin üzerinde okunabilir yazı rengi.
    var contrasting: NSColor {
        guard let c = usingColorSpace(.sRGB) else { return .white }
        let l = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return l > 0.65 ? .black : .white
    }
}
