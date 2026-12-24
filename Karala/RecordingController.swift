import AppKit
import SwiftUI

/// Alan seçimi → kayıt → önizleme akışı.
@MainActor
final class RecordingController: ObservableObject {
    enum State { case idle, selecting, starting, recording, stopping }

    @Published private(set) var state: State = .idle { didSet { onChange?() } }
    @Published private(set) var elapsed = 0
    var onChange: (() -> Void)?
    /// Kayıt bitince dosya; vazgeçme veya hatada `nil`.
    var onFinish: ((URL?) -> Void)?

    private let selector = RegionSelector()
    private var recorder: ScreenRecorder?
    private var url: URL?
    private var overlays: [OverlayPanel] = []
    private var timer: Timer?
    private var startedAt = Date()

    static var recordsAudio: Bool {
        get { UserDefaults.standard.bool(forKey: "recordsAudio") }
        set { UserDefaults.standard.set(newValue, forKey: "recordsAudio") }
    }

    var elapsedText: String {
        let h = elapsed / 3600, m = elapsed / 60 % 60, s = elapsed % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    func selectRegion() {
        guard state == .idle else { return }
        state = .selecting
        selector.begin { [weak self] result in
            guard let self else { return }
            if let (screen, rect) = result {
                Task { await self.start(screen, rect) }
            } else {
                self.finish(nil)
            }
        }
    }

    private func start(_ screen: NSScreen, _ rect: CGRect) async {
        state = .starting
        showOverlays(screen, rect)
        do {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            else { throw RecordingError.noDisplay }
            let url = try Self.newFile()
            self.url = url
            let recorder = ScreenRecorder()
            recorder.onInterrupted = { [weak self] in
                Task { @MainActor in await self?.stop() }
            }
            self.recorder = recorder
            try await recorder.start(display: id, rect: rect, audio: Self.recordsAudio, to: url)
        } catch {
            try? await recorder?.stop()
            if let url { try? FileManager.default.removeItem(at: url) }
            finish(nil)
            return report(error)
        }
        startedAt = Date()
        elapsed = 0
        state = .recording
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let s = Int(Date().timeIntervalSince(startedAt))
        guard s != elapsed else { return }
        elapsed = s
        onChange?()
    }

    func stop() async {
        guard state == .recording, let recorder, let url else { return }
        state = .stopping
        do {
            try await recorder.stop()
            finish(url)
        } catch {
            finish(nil)
            report(error)
        }
    }

    private func finish(_ result: URL?) {
        timer?.invalidate()
        timer = nil
        overlays.forEach { $0.close() }
        overlays = []
        recorder = nil
        url = nil
        state = .idle
        onFinish?(result)
    }

    private func report(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Video kaydedilemedi"
        alert.informativeText = error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Filmler/Karala içinde, var olan dosyanın üzerine yazmayan yeni bir ad.
    private static func newFile() throws -> URL {
        let movies = try FileManager.default.url(for: .moviesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = movies.appendingPathComponent("Karala", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = "Ekran Kaydı " + f.string(from: Date())
        var url = folder.appendingPathComponent(name + ".mp4")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) (\(n)).mp4")
            n += 1
        }
        return url
    }

    // MARK: Kayıt sırasında görünenler (videoya girmez)

    private func showOverlays(_ screen: NSScreen, _ rect: CGRect) {
        let area = CGRect(x: screen.frame.minX + rect.minX, y: screen.frame.maxY - rect.maxY,
                          width: rect.width, height: rect.height)
        let border = OverlayPanel(frame: area.insetBy(dx: -4, dy: -4), content: RecordingBorderView())
        border.ignoresMouseEvents = true

        let hud = NSHostingView(rootView: RecordingHUD(controller: self))
        let size = hud.fittingSize
        let visible = screen.visibleFrame
        var origin = CGPoint(x: area.midX - size.width / 2, y: area.minY - size.height - 14)
        if origin.y < visible.minY { origin.y = area.maxY + 14 }
        if origin.y + size.height > visible.maxY { origin.y = max(area.minY, visible.minY) + 14 }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        let panel = OverlayPanel(frame: CGRect(origin: origin, size: size), content: hud)
        panel.isMovableByWindowBackground = true

        overlays = [border, panel]
        overlays.forEach { $0.orderFrontRegardless() }
    }
}

final class RecordingBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemRed.setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        path.lineWidth = 3
        path.stroke()
    }
}

struct RecordingHUD: View {
    @ObservedObject var controller: RecordingController

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.red).frame(width: 10, height: 10)
                .opacity(controller.state == .recording ? 1 : 0.35)
            Text(controller.elapsedText).monospacedDigit().foregroundStyle(.white)
                .frame(minWidth: 58, alignment: .leading)
            Button { Task { await controller.stop() } } label: {
                Label("Durdur", systemImage: "stop.fill")
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.red, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Kaydı durdur (⌃⇧5)")
            .disabled(controller.state != .recording)
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
        .background(Color(white: 0.12), in: Capsule())
        .fixedSize()
    }
}
