import AVFoundation

/// Gelen kareleri ve sesi MP4 dosyasına yazar. Tüm çağrılar aynı seri kuyruktan yapılmalıdır.
final class MovieWriter {
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private var lastFrame: CMSampleBuffer?
    private var startTime: CMTime?

    init(url: URL, width: Int, height: Int, withAudio: Bool) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // H.264 donanım kodlayıcısı 4096×2304 üstünü desteklemeyebilir.
        let large = width > 4096 || height > 2304
        let bitrate = min(max(width * height * 5, 2_000_000), 40_000_000)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: large ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate],
        ])
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        if withAudio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000,
            ])
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            audio = input
        } else {
            audio = nil
        }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    func appendVideo(_ buffer: CMSampleBuffer) {
        guard writer.status == .writing else { return }
        if startTime == nil {
            startTime = buffer.presentationTimeStamp
            writer.startSession(atSourceTime: buffer.presentationTimeStamp)
        }
        lastFrame = buffer
        if video.isReadyForMoreMediaData { video.append(buffer) }
    }

    func appendAudio(_ buffer: CMSampleBuffer) {
        guard writer.status == .writing, let audio, let startTime,
              buffer.presentationTimeStamp >= startTime, audio.isReadyForMoreMediaData else { return }
        audio.append(buffer)
    }

    /// Ekran değişmediğinde yeni kare gelmez; son kareyi bitiş anına kadar uzatır.
    func finish(at end: CMTime, completion: @escaping (Error?) -> Void) {
        guard writer.status == .writing, let last = lastFrame else {
            let error = writer.error ?? RecordingError.noFrames
            writer.cancelWriting()
            return completion(error)
        }
        var final = last.presentationTimeStamp
        if end > final, video.isReadyForMoreMediaData {
            var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: end, decodeTimeStamp: .invalid)
            var copy: CMSampleBuffer?
            CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: last, sampleTimingEntryCount: 1,
                                                  sampleTimingArray: &timing, sampleBufferOut: &copy)
            if let copy, video.append(copy) { final = end }
        }
        lastFrame = nil
        writer.endSession(atSourceTime: final + CMTime(value: 1, timescale: 60))
        video.markAsFinished()
        audio?.markAsFinished()
        writer.finishWriting { [writer] in completion(writer.status == .completed ? nil : writer.error) }
    }
}

enum RecordingError: LocalizedError {
    case noFrames, noDisplay

    var errorDescription: String? {
        switch self {
        case .noFrames: "Ekrandan görüntü alınamadı."
        case .noDisplay: "Seçilen ekran bulunamadı."
        }
    }
}
