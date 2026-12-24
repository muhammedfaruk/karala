import AppKit

/// Uygulamayı öne getirmeden klavye alabilen, her şeyin üstünde duran çerçevesiz pencere.
final class OverlayPanel: NSPanel {
    var takesKeyboard = false
    override var canBecomeKey: Bool { takesKeyboard }

    init(frame: CGRect, content: NSView) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = content
        setFrame(frame, display: true)
    }
}

/// Her ekranı karartıp kullanıcıya bir dikdörtgen seçtirir.
final class RegionSelector {
    private var panels: [OverlayPanel] = []

    /// Sonuç: ekran ve o ekranın sol üst köşesine göre alan. Esc ile `nil`.
    func begin(completion: @escaping ((NSScreen, CGRect)?) -> Void) {
        for screen in NSScreen.screens {
            let view = RegionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onFinish = { [weak self] rect in
                guard let self, !self.panels.isEmpty else { return }
                self.close()
                completion(rect.map { (screen, $0) })
            }
            let panel = OverlayPanel(frame: screen.frame, content: view)
            panel.takesKeyboard = true
            panel.acceptsMouseMovedEvents = true
            panel.orderFrontRegardless()
            panel.makeFirstResponder(view)
            panels.append(panel)
        }
        let active = panels.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? panels.first
        active?.makeKey()
        NSCursor.crosshair.set()
    }

    func close() {
        panels.forEach { $0.close() }
        panels = []
        NSCursor.arrow.set()
    }
}

final class RegionView: NSView {
    var onFinish: ((CGRect?) -> Void)?
    private var start: CGPoint?
    private var rect: CGRect?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set() }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        rect = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let p = convert(event.locationInWindow, from: nil)
        rect = CGRect(from: start, to: p).intersection(bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        start = nil
        guard let r = rect, r.width > 4 || r.height > 4 else { return onFinish?(bounds) ?? () }
        if r.width >= 32, r.height >= 32 {
            onFinish?(r.integral.intersection(bounds))
        } else {
            // Yanlışlıkla çok küçük seçim: yeniden denensin.
            rect = nil
            needsDisplay = true
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(nil) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.4).cgColor)
        ctx.addRect(bounds)
        if let rect { ctx.addRect(rect) }
        ctx.fillPath(using: .evenOdd)
        guard let rect else {
            label("Kaydedilecek alanı sürükleyerek seç\nTüm ekran için tıkla · Vazgeçmek için Esc", size: 20,
                  center: CGPoint(x: bounds.midX, y: bounds.midY))
            return
        }
        ctx.setStrokeColor(.white)
        ctx.setLineWidth(1.5)
        ctx.stroke(rect)
        label("\(Int(rect.width)) × \(Int(rect.height))", size: 13,
              center: CGPoint(x: rect.midX, y: rect.maxY + 40 < bounds.maxY ? rect.maxY + 20 : rect.maxY - 20))
    }

    private func label(_ text: String, size: CGFloat, center: CGPoint) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 6
        let s = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: NSColor.white, .paragraphStyle: style,
        ])
        let b = s.size()
        let r = CGRect(x: center.x - b.width / 2, y: center.y - b.height / 2, width: b.width, height: b.height)
        NSColor.black.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: r.insetBy(dx: -size * 0.8, dy: -size * 0.4), xRadius: 8, yRadius: 8).fill()
        s.draw(in: r)
    }
}
