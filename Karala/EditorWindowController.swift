import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let model: EditorModel
    let canvas: CanvasView
    private let scrollView: CanvasScrollView
    private var cancellables: Set<AnyCancellable> = []
    var onClose: ((EditorWindowController) -> Void)?

    init(doc: Document, title: String) {
        model = EditorModel(doc: doc)
        canvas = CanvasView(model: model)
        scrollView = CanvasScrollView(document: canvas)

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
        scrollView.onZoom = { [weak model] in if model?.zoom != $0 { model?.zoom = $0 } }
        scrollView.fit()
        window.makeFirstResponder(canvas)

        model.$doc.map(\.size).removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.zoomToFit(nil) }.store(in: &cancellables)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Yakınlaştırma

    @objc func zoomToFit(_ sender: Any?) { scrollView.fit() }
    @objc func zoomInImage(_ sender: Any?) { scrollView.zoom(by: 1.25) }
    @objc func zoomOutImage(_ sender: Any?) { scrollView.zoom(by: 1 / 1.25) }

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
