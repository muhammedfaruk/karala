import AVFoundation
import CoreImage

/// İşaretleri videonun üzerine işler.
enum VideoExporter {
    static func export(_ asset: AVAsset, marks: Document, to url: URL,
                       progress: @escaping @MainActor (Double) -> Void) async throws {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw RecordingError.noFrames }
        let rate = try await track.load(.nominalFrameRate)
        let cache = OverlayCache(marks)
        let composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            let frame = request.sourceImage
            let overlay = cache.image(at: request.compositionTime.seconds)
            request.finish(with: overlay.map { $0.composited(over: frame).cropped(to: frame.extent) } ?? frame, context: nil)
        }
        // Durağan ekranda kaynakta kare olmayabilir; işaretler yine de zamanında belirmeli.
        composition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
        composition.frameDuration = CMTime(value: 1, timescale: rate > 31 ? 60 : 30)

        let large = marks.pixelSize.width > 4096 || marks.pixelSize.height > 2304
        guard let session = AVAssetExportSession(
            asset: asset, presetName: large ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality)
        else { throw CocoaError(.fileWriteUnknown) }
        session.videoComposition = composition
        session.outputURL = url
        session.outputFileType = .mp4

        let ticker = Task { @MainActor in
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        defer { ticker.cancel() }
        await withTaskCancellationHandler { await session.export() } onCancel: { session.cancelExport() }
        if session.status == .cancelled { throw CancellationError() }
        guard session.status == .completed else { throw session.error ?? CocoaError(.fileWriteUnknown) }
    }
}

/// Aynı işaretler göründüğü sürece tek katman resmini yeniden kullanır.
private final class OverlayCache: @unchecked Sendable {
    private let doc: Document
    private let lock = NSLock()
    private var ids: [UUID] = []
    private var image: CIImage?

    init(_ doc: Document) { self.doc = doc }

    func image(at time: Double) -> CIImage? {
        lock.lock()
        defer { lock.unlock() }
        let visible = doc.annotations.filter { $0.isVisible(at: time) }
        let now = visible.map(\.id)
        if now != ids {
            ids = now
            var d = doc
            d.annotations = visible
            image = now.isEmpty ? nil : Renderer.export(d)?.cgImage.map { CIImage(cgImage: $0) }
        }
        return image
    }
}
