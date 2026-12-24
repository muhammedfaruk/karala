import AppKit
import Combine

/// Üstte işaretlerin görünme süreleri, altta oynatma çizgisi.
final class VideoTimelineView: NSView {
    private enum Drag {
        case scrub
        case start(Annotation, Document), end(Annotation, Document), move(Annotation, Document, from: Double)
    }

    private let model: EditorModel
    var onSeek: ((Double) -> Void)?
    private var drag: Drag?
    private var cancellable: AnyCancellable?
    private let margin: CGFloat = 16
    private let lanesHeight: CGFloat = 36
    static let minLength = 0.2

    init(model: EditorModel) {
        self.model = model
        super.init(frame: .zero)
        cancellable = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.needsDisplay = true }
        setAccessibilityLabel("Zaman çizelgesi")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 64) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var duration: Double { max(model.duration ?? 0, 0.01) }
    private var trackWidth: CGFloat { max(bounds.width - margin * 2, 1) }
    func x(_ t: Double) -> CGFloat { margin + CGFloat(t / duration) * trackWidth }
    private func time(_ x: CGFloat) -> Double { min(max(Double((x - margin) / trackWidth) * duration, 0), duration) }

    /// Çakışan işaretleri ayrı satırlara dağıtır.
    private func bars() -> [(Annotation, CGRect)] {
        var ends: [Double] = []
        var lanes: [(Annotation, ClosedRange<Double>, Int)] = []
        for a in model.doc.annotations {
            guard let r = a.timeRange else { continue }
            let lane = ends.firstIndex { $0 <= r.lowerBound } ?? ends.count
            if lane == ends.count { ends.append(r.upperBound) } else { ends[lane] = r.upperBound }
            lanes.append((a, r, lane))
        }
        let h = min(14, lanesHeight / CGFloat(max(ends.count, 1)))
        return lanes.map { a, r, lane in
            (a, CGRect(x: x(r.lowerBound), y: 4 + CGFloat(lane) * h,
                       width: max(x(r.upperBound) - x(r.lowerBound), 4), height: max(h - 2, 2)))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        for (a, r) in bars() {
            a.color.withAlphaComponent(a.id == model.selection ? 1 : 0.55).setFill()
            let path = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3)
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.3).setStroke()
            path.stroke()
            if a.id == model.selection {
                for edge in [r.minX, r.maxX] {
                    let grip = NSBezierPath(roundedRect: CGRect(x: edge - 3, y: r.midY - 8, width: 6, height: 16), xRadius: 3, yRadius: 3)
                    NSColor.white.setFill()
                    grip.fill()
                    NSColor.controlAccentColor.setStroke()
                    grip.lineWidth = 1.5
                    grip.stroke()
                }
            }
        }
        let y: CGFloat = 50, now = x(model.currentTime ?? 0)
        NSColor.tertiaryLabelColor.setFill()
        NSBezierPath(roundedRect: CGRect(x: margin, y: y - 2, width: trackWidth, height: 4), xRadius: 2, yRadius: 2).fill()
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: CGRect(x: margin, y: y - 2, width: max(now - margin, 0), height: 4), xRadius: 2, yRadius: 2).fill()
        NSColor.labelColor.setFill()
        CGRect(x: now - 0.75, y: 2, width: 1.5, height: y).fill()
        NSBezierPath(ovalIn: CGRect(x: now - 7, y: y - 7, width: 14, height: 14)).fill()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if p.y < lanesHeight + 6 {
            let all = bars()
            if let (a, r) = all.first(where: { $0.0.id == model.selection }), abs(p.y - r.midY) <= 10 {
                if abs(p.x - r.maxX) <= 7 { drag = .end(a, model.doc); return }
                if abs(p.x - r.minX) <= 7 { drag = .start(a, model.doc); return }
            }
            if let (a, _) = all.first(where: { $0.1.insetBy(dx: -2, dy: -2).contains(p) }) {
                model.tool = .select
                model.select(a)
                if let range = a.timeRange, !range.contains(model.currentTime ?? 0) { onSeek?(range.lowerBound) }
                drag = .move(a, model.doc, from: time(p.x))
                return
            }
        }
        drag = .scrub
        onSeek?(time(p.x))
    }

    override func mouseDragged(with event: NSEvent) {
        let t = time(convert(event.locationInWindow, from: nil).x)
        switch drag {
        case .scrub: onSeek?(t)
        case let .start(a, _): model.setRange(of: a, start: t)
        case let .end(a, _): model.setRange(of: a, end: t)
        case let .move(a, _, from):
            guard let r = a.timeRange else { return }
            let length = r.upperBound - r.lowerBound
            let s = min(max(r.lowerBound + t - from, 0), max(duration - length, 0))
            var copy = a
            copy.timeRange = s...(s + length)
            model.replace(copy)
        case nil: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch drag {
        case let .start(_, before), let .end(_, before), let .move(_, before, _): model.finishDrag(from: before)
        default: break
        }
        drag = nil
    }
}
