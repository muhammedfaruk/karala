import AppKit
import Combine

final class CanvasView: NSView, NSTextViewDelegate {
    private enum Drag {
        case create
        case move(from: CGPoint, original: Annotation, before: Document)
        case handle(Int, original: Annotation, before: Document)
        case crop(from: CGPoint)
    }

    let model: EditorModel
    /// Fareyle işlem başlarken (ör. videoyu duraklatmak için).
    var onInteraction: (() -> Void)?
    /// `true` dönerse tuş işlenmiş sayılır.
    var keyHandler: ((NSEvent) -> Bool)?
    private var draft: Annotation?
    private var drag: Drag?
    private var textView: NSTextView?
    private var editing: Annotation?
    private var editingIsNew = false
    private var cancellables: Set<AnyCancellable> = []

    init(model: EditorModel) {
        self.model = model
        super.init(frame: model.doc.rect)
        // objectWillChange değişiklikten önce gelir; bir sonraki turda güncelle.
        model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.modelChanged() }
            .store(in: &cancellables)
        model.$tool.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            commitText()
            window?.makeFirstResponder(self)
            window?.invalidateCursorRects(for: self)
        }.store(in: &cancellables)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var zoom: CGFloat { max(enclosingScrollView?.magnification ?? 1, 0.01) }
    private var tolerance: CGFloat { 5 / zoom }

    private func modelChanged() {
        if frame.size != model.doc.size { setFrameSize(model.doc.size) }
        if let tv = textView { style(tv) }
        needsDisplay = true
    }

    // MARK: Çizim

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        Renderer.draw(model.doc, extra: draft, hiding: editing?.id, at: model.currentTime, in: ctx)
        if textView == nil, let a = model.selected, a.isVisible(at: model.currentTime) { drawSelection(a, ctx) }
        if let crop = model.pendingCrop { drawCrop(crop, ctx) }
    }

    private func drawSelection(_ a: Annotation, _ ctx: CGContext) {
        let accent = NSColor.controlAccentColor.cgColor
        if a.handles.isEmpty {
            let pad = (a.isFreehand ? a.strokeWidth / 2 : 0) + 4 / zoom
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1 / zoom)
            ctx.setLineDash(phase: 0, lengths: [4 / zoom, 3 / zoom])
            ctx.stroke(a.bounds.insetBy(dx: -pad, dy: -pad))
            ctx.setLineDash(phase: 0, lengths: [])
        }
        for h in a.handles {
            let r = CGRect(origin: h, size: .zero).insetBy(dx: -5 / zoom, dy: -5 / zoom)
            ctx.setFillColor(.white)
            ctx.fillEllipse(in: r)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(2 / zoom)
            ctx.strokeEllipse(in: r)
        }
    }

    private func drawCrop(_ r: CGRect, _ ctx: CGContext) {
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.5).cgColor)
        ctx.addRect(bounds)
        ctx.addRect(r)
        ctx.fillPath(using: .evenOdd)
        ctx.setStrokeColor(.white)
        ctx.setLineWidth(1.5 / zoom)
        ctx.stroke(r)
    }

    override func resetCursorRects() {
        let cursor: NSCursor = switch model.tool {
        case .select: .arrow
        case .text: .iBeam
        default: .crosshair
        }
        addCursorRect(visibleRect, cursor: cursor)
    }

    // MARK: Fare

    override func mouseDown(with event: NSEvent) {
        onInteraction?()
        let p = convert(event.locationInWindow, from: nil)
        if textView != nil {
            commitText()
            if model.tool == .text { return }
        }
        window?.makeFirstResponder(self)

        // Seçili şeklin tutamaçları her araçta çalışır.
        if let a = model.selected, a.isVisible(at: model.currentTime),
           let i = a.handles.firstIndex(where: { $0.distance(to: p) <= 9 / zoom }) {
            drag = .handle(i, original: a, before: model.doc)
            return
        }

        let tool = event.modifierFlags.contains(.command) ? .select : model.tool
        switch tool {
        case .select:
            let a = model.hit(p, tolerance: tolerance)
            model.select(a)
            guard let a else { return }
            if a.kind == .text, event.clickCount == 2 { beginText(a, isNew: false) } else {
                drag = .move(from: p, original: a, before: model.doc)
            }
        case .text:
            if let a = model.hit(p, tolerance: tolerance), a.kind == .text {
                model.select(a)
                beginText(a, isNew: false)
            } else {
                model.select(nil)
                var a = annotation(.text, at: p)
                // Tıklanan nokta ilk satırın ortasına gelsin.
                a.points[0].y -= Annotation.font(for: a.lineWidth).boundingRectForFont.height / 2
                beginText(a, isNew: true)
            }
        case .number:
            var a = annotation(.number, at: p)
            a.number = model.nextNumber
            let before = model.doc
            model.doc.annotations.append(a)
            model.select(a)
            drag = .move(from: p, original: a, before: before)
        case .crop:
            model.pendingCrop = nil
            drag = .crop(from: p)
        default:
            model.select(nil)
            draft = annotation(tool, at: p)
            drag = .create
        }
    }

    private func annotation(_ kind: Tool, at p: CGPoint) -> Annotation {
        Annotation(kind: kind, points: [p], color: model.color, lineWidth: model.lineWidth,
                   filled: model.filled && (kind == .rect || kind == .ellipse),
                   timeRange: model.newTimeRange)
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let shift = event.modifierFlags.contains(.shift)
        switch drag {
        case .create:
            guard var d = draft else { return }
            if d.isFreehand && !shift {
                if d.end.distance(to: p) >= 1.5 / zoom { d.points.append(p) }
            } else {
                d.points = [d.start, shift ? Annotation.constrain(p, anchor: d.start, square: d.isBox) : p]
            }
            draft = d
            needsDisplay = true
        case let .move(from, original, _):
            // Tıklarken elin hafif oynaması şekli kaydırmasın.
            if model.selected == original, from.distance(to: p) < 2 / zoom { return }
            model.replace(original.offset(by: CGSize(width: p.x - from.x, height: p.y - from.y)))
        case let .handle(i, original, _):
            model.replace(original.movingHandle(i, to: p, constrained: shift))
        case let .crop(from):
            let q = shift ? Annotation.constrain(p, anchor: from, square: true) : p
            let r = CGRect(from: from, to: q).intersection(model.doc.rect)
            model.pendingCrop = r.isNull ? nil : r
        case nil:
            break
        }
        autoscroll(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = nil; draft = nil; needsDisplay = true }
        switch drag {
        case .create:
            guard let d = draft else { return }
            let reach = d.points.map { $0.distance(to: d.start) }.max() ?? 0
            if reach < 4 / zoom {
                // Çizim değil tıklama: altındaki işareti seç.
                model.select(model.hit(d.start, tolerance: tolerance))
                return
            }
            model.perform { $0.annotations.append(d) }
            // Serbest çizimde peş peşe çizerken seçim çerçevesi araya girmesin.
            if !d.isFreehand { model.select(d) }
        case let .move(_, _, before), let .handle(_, _, before):
            model.finishDrag(from: before)
        case .crop:
            if let r = model.pendingCrop, r.width < 4 || r.height < 4 { model.pendingCrop = nil }
        case nil:
            break
        }
    }

    // MARK: Klavye

    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) == true { return }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 51, 117: model.deleteSelected()
        case 53: model.pendingCrop != nil ? (model.pendingCrop = nil) : model.select(nil)
        case 36, 76: model.applyCrop()
        case 123: model.nudgeSelected(by: CGSize(width: -step, height: 0))
        case 124: model.nudgeSelected(by: CGSize(width: step, height: 0))
        case 125: model.nudgeSelected(by: CGSize(width: 0, height: step))
        case 126: model.nudgeSelected(by: CGSize(width: 0, height: -step))
        default:
            let plain = event.modifierFlags.isDisjoint(with: [.command, .control, .option])
            if plain, let c = event.charactersIgnoringModifiers?.lowercased(),
               let t = model.tools.first(where: { $0.key == c }) {
                model.tool = t
            } else {
                super.keyDown(with: event)
            }
        }
    }

    // MARK: Metin

    var isEditingText: Bool { textView != nil }
    var textUndoManager: UndoManager? { textView?.undoManager }

    private func beginText(_ a: Annotation, isNew: Bool) {
        let tv = NSTextView(usingTextLayoutManager: false)
        tv.frame = CGRect(origin: a.start, size: CGSize(width: 20, height: 20))
        tv.isRichText = false
        tv.drawsBackground = false
        tv.allowsUndo = true
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = CGSize(width: 1e6, height: 1e6)
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true
        tv.minSize = CGSize(width: 20, height: 10)
        tv.maxSize = CGSize(width: 1e6, height: 1e6)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.string = a.text
        tv.delegate = self
        editing = a
        editingIsNew = isNew
        textView = tv
        style(tv)
        addSubview(tv)
        tv.sizeToFit()
        window?.makeFirstResponder(tv)
        tv.selectAll(nil)
        needsDisplay = true
    }

    private func style(_ tv: NSTextView) {
        tv.font = Annotation.font(for: model.lineWidth)
        tv.textColor = model.color
        tv.insertionPointColor = model.color
    }

    func commitText() {
        guard let tv = textView, var a = editing else { return }
        textView = nil
        editing = nil
        a.text = tv.string.trimmingCharacters(in: .whitespacesAndNewlines)
        a.color = model.color
        a.lineWidth = model.lineWidth
        tv.delegate = nil
        window?.makeFirstResponder(self)
        tv.removeFromSuperview()
        if a.text.isEmpty {
            if !editingIsNew { model.perform { $0.annotations.removeAll { $0.id == a.id } } }
            model.select(nil)
        } else {
            model.perform { d in
                if let i = d.annotations.firstIndex(where: { $0.id == a.id }) { d.annotations[i] = a }
                else { d.annotations.append(a) }
            }
            model.select(a)
        }
        needsDisplay = true
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
            commitText()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            commitText()
            return true
        default:
            return false
        }
    }
}
