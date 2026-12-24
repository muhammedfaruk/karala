import AppKit
import ScreenCaptureKit

/// Bir ekranın seçilen bölgesini kaydeder. Karala'nın kendi pencereleri videoya girmez.
/// `writer` yalnızca `queue` üzerinde kullanılır.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "karala.recorder")
    private var stream: SCStream?
    private var writer: MovieWriter?
    /// Kayıt dışarıdan (ör. sistem menüsünden) durdurulursa ana kuyrukta çağrılır.
    var onInterrupted: (() -> Void)?

    /// `rect`: ekranın sol üst köşesine göre, nokta cinsinden.
    func start(display id: CGDirectDisplayID, rect: CGRect, audio: Bool, to url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw RecordingError.noDisplay }
        let own = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let scale = CGFloat(filter.pointPixelScale)

        let config = SCStreamConfiguration()
        config.sourceRect = rect
        // Video kodlayıcılar çift sayılı boyut ister.
        config.width = max(2, Int(rect.width * scale) / 2 * 2)
        config.height = max(2, Int(rect.height * scale) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.colorSpaceName = CGColorSpace.itur_709
        config.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        config.queueDepth = 6
        config.showsCursor = true
        config.capturesAudio = audio
        config.sampleRate = 48_000
        config.channelCount = 2
        config.excludesCurrentProcessAudio = true

        let writer = try MovieWriter(url: url, width: config.width, height: config.height, withAudio: audio)
        queue.sync { self.writer = writer }
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if audio { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        self.stream = stream
        try await stream.startCapture()
    }

    func stop() async throws {
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        // Akış zaten durmuş olabilir; o ana kadarki kayıt yine de dosyaya yazılmalı.
        try? await stream?.stopCapture()
        stream = nil
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async {
                guard let writer = self.writer else { return c.resume(throwing: RecordingError.noFrames) }
                self.writer = nil
                writer.finish(at: end) { error in
                    if let error { c.resume(throwing: error) } else { c.resume() }
                }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard buffer.isValid else { return }
        switch type {
        case .screen:
            let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
            guard let raw = info?.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
            writer?.appendVideo(buffer)
        case .audio:
            writer?.appendAudio(buffer)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onInterrupted?() }
    }
}
