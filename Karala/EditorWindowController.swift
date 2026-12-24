import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Resim pencereden küçükse ortalar.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        guard let d = documentView?.frame else { return r }
        if r.width > d.width { r.origin.x = (d.width - r.width) / 2 }
        if r.height > d.height { r.origin.y = (d.height - r.height) / 2 }
        return r
    }
}

final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let model: EditorModel
    let canvas: CanvasView
    private let scrollView = NSScrollView()
    private var autoFit = true
    private var cancellables: Set<AnyCancellable> = []
    var onClose: ((EditorWindowController) -> Void)?

    init(doc: Document, title: String) {
        model = EditorModel(doc: doc)
        canvas = CanvasView(model: model)

        let screen = (NSScreen.main?.visibleFrame.size) ?? CGSize(width: 1280, height: 800)
        let size = CGSize(width: min(max(doc.size.width + 48, 760), screen.width * 0.9),
                          height: min(max(doc.size.height + 150, 480), screen.height * 0.9))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.minSize = CGSize(width: 720, height: 360)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()
        super.init(window: window)
        window.delegate = self

        let toolbar = NSHostingView(rootView: ToolbarView(
            model: model,
            undo: { [weak self] in self?.undoEdit(nil) }, redo: { [weak self] in self?.redoEdit(nil) },
            copy: { [weak self] in self?.copy(nil) }, save: { [weak self] in self?.saveImage(nil) },
            fit: { [weak self] in self?.zoomToFit(nil) }))

        scrollView.contentView = CenteringClipView()
        scrollView.documentView = canvas
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.05
        scrollView.maxMagnification = 8
        scrollView.backgroundColor = .underPageBackgroundColor
        scrollView.contentView.backgroundColor = .underPageBackgroundColor

        let content = NSView()
        for v in [toolbar, scrollView] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        toolbar.setContentHuggingPriority(.required, for: .vertical)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: content.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        window.setContentSize(size)
        window.center()
        window.layoutIfNeeded()
        fitIfNeeded()
        window.makeFirstResponder(canvas)

        let nc = NotificationCenter.default
        scrollView.postsFrameChangedNotifications = true
        nc.addObserver(self, selector: #selector(fitIfNeeded), name: NSView.frameDidChangeNotification, object: scrollView)
        nc.addObserver(self, selector: #selector(userMagnified), name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
        model.$doc.map(\.size).removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.zoomToFit(nil) }.store(in: &cancellables)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Yakınlaştırma

    @objc private func fitIfNeeded() {
        guard autoFit else { return }
        let area = scrollView.frame.size, size = model.doc.size
        guard area.width > 40, area.height > 40 else { return }
        setZoom(min(1, (area.width - 24) / size.width, (area.height - 24) / size.height))
    }

    @objc private func userMagnified() {
        autoFit = false
        setZoom(scrollView.magnification)
    }

    private func setZoom(_ z: CGFloat) {
        scrollView.magnification = z
        if model.zoom != scrollView.magnification { model.zoom = scrollView.magnification }
    }

    @objc func zoomToFit(_ sender: Any?) { autoFit = true; fitIfNeeded() }
    @objc func zoomInImage(_ sender: Any?) { autoFit = false; setZoom(scrollView.magnification * 1.25) }
    @objc func zoomOutImage(_ sender: Any?) { autoFit = false; setZoom(scrollView.magnification / 1.25) }

    // MARK: Eylemler

    @objc func undoEdit(_ sender: Any?) {
        canvas.isEditingText ? canvas.textUndoManager?.undo() : model.undo()
    }

    @objc func redoEdit(_ sender: Any?) {
        canvas.isEditingText ? canvas.textUndoManager?.redo() : model.redo()
    }

    @objc func copy(_ sender: Any?) {
        canvas.commitText()
        guard let rep = Renderer.export(model.doc), let png = rep.representation(using: .png, properties: [:]) else {
            return fail("Resim kopyalanamadı.")
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        if let tiff = rep.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        model.markSaved()
        flash("Kopyalandı")
    }

    @objc func saveImage(_ sender: Any?) { save(then: nil) }

    private func save(then done: (() -> Void)?) {
        guard let window else { return }
        canvas.commitText()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.nameFieldStringValue = window.title + ".png"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            let jpeg = ["jpg", "jpeg"].contains(url.pathExtension.lowercased())
            do {
                guard let data = Renderer.export(self.model.doc)?
                    .representation(using: jpeg ? .jpeg : .png, properties: jpeg ? [.compressionFactor: 0.92] : [:])
                else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: url, options: .atomic)
                self.model.markSaved()
                self.flash("Kaydedildi")
                done?()
            } catch {
                self.fail(error.localizedDescription)
            }
        }
    }

    private func flash(_ text: String) {
        model.notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.model.notice = nil }
    }

    private func fail(_ text: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "İşlem tamamlanamadı"
        alert.informativeText = text
        if let window { alert.beginSheetModal(for: window) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undoEdit): canvas.isEditingText ? canvas.textUndoManager?.canUndo ?? false : model.canUndo
        case #selector(redoEdit): canvas.isEditingText ? canvas.textUndoManager?.canRedo ?? false : model.canRedo
        default: true
        }
    }

    // MARK: Kapanış

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        canvas.commitText()
        guard model.isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "İşaretlediğin resmi kaydetmek ister misin?"
        alert.informativeText = "Kaydetmezsen yaptığın işaretlemeler kaybolur."
        alert.addButton(withTitle: "Kaydet…")
        alert.addButton(withTitle: "Vazgeç")
        alert.addButton(withTitle: "Kaydetme").hasDestructiveAction = true
        alert.beginSheetModal(for: sender) { [weak self] r in
            // Uyarı sayfası kapandıktan sonra devam et.
            DispatchQueue.main.async {
                if r == .alertFirstButtonReturn { self?.save { sender.close() } }
                if r == .alertThirdButtonReturn { sender.close() }
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) { onClose?(self) }
}
