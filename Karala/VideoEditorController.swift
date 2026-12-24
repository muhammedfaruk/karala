import AppKit
import AVFoundation
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Oynatma durumu.
@MainActor
final class VideoPlayback: ObservableObject {
    let asset: AVURLAsset
    let player: AVPlayer
    let model: EditorModel
    @Published private(set) var isPlaying = false
    /// Dışa aktarma sürerken 0...1.
    @Published var progress: Double?

    private var observer: Any?
    private var cancellable: AnyCancellable?
    private var seeking = false
    private var pendingSeek: Double?

    init(asset: AVURLAsset, model: EditorModel) {
        self.asset = asset
        self.model = model
        player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player.actionAtItemEnd = .pause
        cancellable = player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isPlaying = $0 != .paused }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.player.rate != 0 else { return }
                self.setTime(t.seconds)
            }
        }
    }

    private var duration: Double { model.duration ?? 0 }

    private func setTime(_ t: Double) {
        guard t.isFinite else { return }
        model.currentTime = min(max(t, 0), duration)
    }

    func toggle() { player.rate != 0 ? pause() : play() }

    func play() {
        if (model.currentTime ?? 0) >= duration - 0.05 { seek(to: 0) }
        player.play()
    }

    func pause() {
        guard player.rate != 0 else { return }
        player.pause()
        // Ekrandaki kare ile işaretlerin zamanı aynı olsun.
        setTime(player.currentTime().seconds)
    }

    /// Hızlı kaydırmada ara istekleri atlar, son konuma mutlaka gider.
    func seek(to t: Double) {
        setTime(t)
        if seeking { pendingSeek = t; return }
        seeking = true
        player.seek(to: CMTime(seconds: t, preferredTimescale: 6000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.seeking = false
                if let next = self.pendingSeek { self.pendingSeek = nil; self.seek(to: next) }
            }
        }
    }

    func close() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        player.replaceCurrentItem(with: nil)
    }
}

/// Videonun üzerinde, aynı koordinatlarla saydam bir çizim tuvali.
private final class VideoStage: NSView {
    init(player: AVPlayer, canvas: CanvasView) {
        super.init(frame: canvas.frame)
        let video = NSView(frame: bounds)
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resize
        layer.backgroundColor = .black
        video.layer = layer
        video.wantsLayer = true
        addSubview(video)
        canvas.wantsLayer = true
        addSubview(canvas)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
}

@MainActor
final class VideoEditorController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let model: EditorModel
    let canvas: CanvasView
    let playback: VideoPlayback
    let timeline: VideoTimelineView
    private let url: URL
    private let scrollView: CanvasScrollView
    private var exportTask: Task<Void, Never>?
    var onClose: ((VideoEditorController) -> Void)?

    static func open(_ url: URL) async throws -> VideoEditorController {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw RecordingError.noFrames }
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        let duration = try await asset.load(.duration).seconds
        let r = CGRect(origin: .zero, size: size).applying(transform)
        guard duration > 0, r.width >= 1, r.height >= 1 else { throw RecordingError.noFrames }
        return VideoEditorController(asset: asset, pixelSize: CGSize(width: r.width.rounded(), height: r.height.rounded()),
                                     duration: duration)
    }

    private init(asset: AVURLAsset, pixelSize: CGSize, duration: Double) {
        url = asset.url
        let screen = NSScreen.main ?? NSScreen.screens.first
        let doc = Document(videoSize: pixelSize, scale: screen?.backingScaleFactor ?? 2)
        model = EditorModel(doc: doc, videoDuration: duration)
        canvas = CanvasView(model: model)
        playback = VideoPlayback(asset: asset, model: model)
        timeline = VideoTimelineView(model: model)
        scrollView = CanvasScrollView(document: VideoStage(player: playback.player, canvas: canvas))
        scrollView.maxFit = 4

        // Rahat işaretlemek için ekranın kullanılabilir alanının tamamı.
        let frame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = asset.url.deletingPathExtension().lastPathComponent
        window.minSize = CGSize(width: 760, height: 460)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = .fullScreenPrimary
        super.init(window: window)
        window.delegate = self

        let toolbar = NSHostingView(rootView: ToolbarView(
            model: model,
            undo: { [weak self] in self?.undoEdit(nil) }, redo: { [weak self] in self?.redoEdit(nil) },
            copy: { [weak self] in self?.copy(nil) }, save: { [weak self] in self?.saveImage(nil) },
            fit: { [weak self] in self?.zoomToFit(nil) }))
        let transport = NSHostingView(rootView: VideoTransportView(
            playback: playback, model: model,
            reveal: { [weak self] in self?.reveal() }, trash: { [weak self] in self?.trash() },
            cancelExport: { [weak self] in self?.exportTask?.cancel() }))

        let content = NSView()
        let rows: [NSView] = [toolbar, scrollView, timeline, transport]
        for v in rows {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                                         v.trailingAnchor.constraint(equalTo: content.trailingAnchor)])
            if v !== scrollView { v.setContentHuggingPriority(.required, for: .vertical) }
        }
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: content.topAnchor),
            scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            timeline.topAnchor.constraint(equalTo: scrollView.bottomAnchor),
            transport.topAnchor.constraint(equalTo: timeline.bottomAnchor),
            transport.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        window.setFrame(frame, display: false)
        window.layoutIfNeeded()

        scrollView.onZoom = { [weak model] in if model?.zoom != $0 { model?.zoom = $0 } }
        scrollView.fit()
        timeline.onSeek = { [weak self] t in
            self?.playback.pause()
            self?.playback.seek(to: t)
        }
        canvas.onInteraction = { [weak self] in self?.playback.pause() }
        canvas.keyHandler = { [weak self] in self?.handleKey($0) ?? false }
        window.makeFirstResponder(canvas)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func handleKey(_ event: NSEvent) -> Bool {
        let step = event.modifierFlags.contains(.shift) ? 1.0 : 1.0 / 30
        switch event.keyCode {
        case 49:
            playback.toggle()
        case 123 where model.selection == nil, 124 where model.selection == nil:
            playback.pause()
            let t = (model.currentTime ?? 0) + (event.keyCode == 123 ? -step : step)
            playback.seek(to: min(max(t, 0), model.duration ?? 0))
        default:
            return false
        }
        return true
    }

    // MARK: Eylemler

    @objc func zoomToFit(_ sender: Any?) { scrollView.fit() }
    @objc func zoomInImage(_ sender: Any?) { scrollView.zoom(by: 1.25) }
    @objc func zoomOutImage(_ sender: Any?) { scrollView.zoom(by: 1 / 1.25) }

    @objc func undoEdit(_ sender: Any?) {
        canvas.isEditingText ? canvas.textUndoManager?.undo() : model.undo()
    }

    @objc func redoEdit(_ sender: Any?) {
        canvas.isEditingText ? canvas.textUndoManager?.redo() : model.redo()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undoEdit): canvas.isEditingText ? canvas.textUndoManager?.canUndo ?? false : model.canUndo
        case #selector(redoEdit): canvas.isEditingText ? canvas.textUndoManager?.canRedo ?? false : model.canRedo
        case #selector(saveImage), #selector(copy(_:)): exportTask == nil
        default: true
        }
    }

    /// İşaret yoksa özgün dosyayı, varsa işaretli bir kopyayı panoya koyar.
    @objc func copy(_ sender: Any?) {
        canvas.commitText()
        guard !model.doc.annotations.isEmpty else { return putOnPasteboard(url) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Karala-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(markedName)
        export(to: target, marksSaved: false) { [weak self] in self?.putOnPasteboard(target) }
    }

    private func putOnPasteboard(_ file: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([file as NSURL])
        flash("Kopyalandı")
    }

    private var markedName: String { url.deletingPathExtension().lastPathComponent + " (işaretli).mp4" }

    @objc func saveImage(_ sender: Any?) { save(then: nil) }

    private func save(then done: (() -> Void)?) {
        guard let window, exportTask == nil else { return }
        canvas.commitText()
        playback.pause()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.directoryURL = url.deletingLastPathComponent()
        panel.nameFieldStringValue = markedName
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let target = panel.url else { return }
            DispatchQueue.main.async {
                if target.resolvingSymlinksInPath() == self.url.resolvingSymlinksInPath() {
                    self.fail("Özgün videonun üzerine yazılamaz. Başka bir ad seç.")
                } else {
                    self.export(to: target, marksSaved: true, then: done)
                }
            }
        }
    }

    private func export(to target: URL, marksSaved: Bool, then done: (() -> Void)?) {
        guard exportTask == nil else { return }
        playback.pause()
        playback.progress = 0
        let doc = model.doc
        exportTask = Task { [self] in
            // Yarım kalan dışa aktarma var olan dosyayı bozmasın.
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("karala-\(UUID().uuidString).mp4")
            defer {
                try? FileManager.default.removeItem(at: temp)
                playback.progress = nil
                exportTask = nil
            }
            do {
                try await VideoExporter.export(playback.asset, marks: doc, to: temp) { [weak self] in
                    if self?.playback.progress != nil { self?.playback.progress = $0 }
                }
                if FileManager.default.fileExists(atPath: target.path) {
                    _ = try FileManager.default.replaceItemAt(target, withItemAt: temp)
                } else {
                    try FileManager.default.moveItem(at: temp, to: target)
                }
                if marksSaved {
                    model.markSaved(doc)
                    flash("Kaydedildi")
                }
                done?()
            } catch is CancellationError {
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    private func trash() {
        guard let window, exportTask == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Özgün video Çöp Sepeti'ne taşınsın mı?"
        alert.informativeText = "Bu pencere kapanır. Kaydetmediğin işaretler kaybolur."
        alert.addButton(withTitle: "Çöpe At").hasDestructiveAction = true
        alert.addButton(withTitle: "Vazgeç")
        alert.beginSheetModal(for: window) { [weak self] r in
            guard let self, r == .alertFirstButtonReturn else { return }
            do {
                try FileManager.default.trashItem(at: self.url, resultingItemURL: nil)
                DispatchQueue.main.async { self.close() }
            } catch {
                DispatchQueue.main.async { self.fail(error.localizedDescription) }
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

    // MARK: Kapanış

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        canvas.commitText()
        guard exportTask == nil else { NSSound.beep(); return false }
        guard model.isDirty else { return true }
        playback.pause()
        let alert = NSAlert()
        alert.messageText = "İşaretlediğin videoyu kaydetmek ister misin?"
        alert.informativeText = "Kaydetmezsen işaretlemeler kaybolur. Özgün video yerinde kalır."
        alert.addButton(withTitle: "Kaydet…")
        alert.addButton(withTitle: "Vazgeç")
        alert.addButton(withTitle: "Kaydetme").hasDestructiveAction = true
        alert.beginSheetModal(for: sender) { [weak self] r in
            DispatchQueue.main.async {
                if r == .alertFirstButtonReturn { self?.save { sender.close() } }
                if r == .alertThirdButtonReturn { sender.close() }
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        exportTask?.cancel()
        playback.close()
        onClose?(self)
    }
}

struct VideoTransportView: View {
    @ObservedObject var playback: VideoPlayback
    @ObservedObject var model: EditorModel
    var reveal: () -> Void
    var trash: () -> Void
    var cancelExport: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: playback.toggle) {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").frame(width: 22, height: 18)
            }
            .help("Oynat / duraklat (Boşluk)")
            .accessibilityLabel(playback.isPlaying ? "Duraklat" : "Oynat")
            Text("\(Self.format(model.currentTime ?? 0)) / \(Self.format(model.duration ?? 0))").monospacedDigit()
            Divider().frame(height: 18)
            if let a = model.selected, let r = a.timeRange {
                Text("İşaret: \(Self.format(r.lowerBound)) – \(Self.format(r.upperBound))").monospacedDigit()
                Button("Buradan başlat") { change { $0.setRange(of: a, start: $0.currentTime) } }
                Button("Burada bitir") { change { $0.setRange(of: a, end: $0.currentTime) } }
                Button("Tüm video") { change { $0.setRange(of: a, start: 0, end: $0.duration) } }
            } else {
                Text("Çizmeye başlayınca video durur. İşaretin görünme süresini yukarıdaki renkli çubuktan ayarla.")
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let p = playback.progress {
                ProgressView(value: p).frame(width: 120)
                Text("%\(Int(p * 100))").monospacedDigit()
                Button("İptal", action: cancelExport)
            } else {
                Button("Finder'da Göster", action: reveal)
                Button(action: trash) { Image(systemName: "trash") }
                    .help("Özgün videoyu çöpe at").accessibilityLabel("Özgün videoyu çöpe at")
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func change(_ body: (EditorModel) -> Void) {
        let before = model.doc
        body(model)
        model.finishDrag(from: before)
    }

    static func format(_ t: Double) -> String {
        let tenths = Int((t * 10).rounded())
        return String(format: "%02d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }
}
