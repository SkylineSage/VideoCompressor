import AVFoundation
import CoreMedia
import VideoToolbox

/// Re-encodes a video with an explicit bitrate using `AVAssetReader` / `AVAssetWriter`.
/// System export presets can't target a byte budget; this path can.
struct TargetSizeEncoder: Sendable {
    func encode(
        source: VideoAsset,
        trim: ClosedRange<TimeInterval>?,
        plan: TargetPlan,
        outputURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: source.url)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw AppError.unsupportedMedia
        }
        var audioTrack: AVAssetTrack?
        var channels = 2
        if plan.audioBitrate > 0, let track = try await asset.loadTracks(withMediaType: .audio).first {
            audioTrack = track
            if let format = try await track.load(.formatDescriptions).first,
               let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                channels = max(1, min(2, Int(description.mChannelsPerFrame)))
            }
        }

        let job = try TranscodeJob(
            source: source, videoTrack: videoTrack, audioTrack: audioTrack, audioChannels: channels,
            asset: asset, trim: trim, plan: plan, outputURL: outputURL, progress: progress
        )
        try await job.run()
    }
}

/// One reader → writer pass. Thread-safe: `cancel()` may arrive from any thread at any time.
private final class TranscodeJob: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let videoOutput: AVAssetReaderTrackOutput
    private let videoInput: AVAssetWriterInput
    private let audioOutput: AVAssetReaderTrackOutput?
    private let audioInput: AVAssetWriterInput?
    private let startTime: CMTime
    private let startSeconds: Double
    private let duration: Double
    private let minFrameInterval: Double?
    private let progress: @Sendable (Double) -> Void
    private let queue = DispatchQueue(label: "VideoCompressor.transcode")

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var cancelled = false
    private var started = false
    private var finalizing = false
    private var finished = false
    private var lastKeptPTS = -Double.infinity
    private var lastReported = 0.0

    init(
        source: VideoAsset, videoTrack: AVAssetTrack, audioTrack: AVAssetTrack?, audioChannels: Int,
        asset: AVURLAsset, trim: ClosedRange<TimeInterval>?, plan: TargetPlan, outputURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) throws {
        self.progress = progress
        let lower = trim?.lowerBound ?? 0
        duration = trim.map { $0.upperBound - $0.lowerBound } ?? source.duration
        startSeconds = lower
        startTime = CMTime(seconds: lower, preferredTimescale: 600)
        minFrameInterval = source.frameRate > TargetSizePlanner.maxFrameRate + 1 ? 1 / TargetSizePlanner.maxFrameRate : nil

        reader = try AVAssetReader(asset: asset)
        if let trim {
            reader.timeRange = CMTimeRange(
                start: startTime,
                duration: CMTime(seconds: trim.upperBound - trim.lowerBound, preferredTimescale: 600)
            )
        }

        let pixelFormat = source.isHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        videoOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
        )
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw AppError.exportSessionUnavailable }
        reader.add(videoOutput)

        writer = try AVAssetWriter(outputURL: outputURL, fileType: plan.codec == .h264 ? .mp4 : .mov)
        writer.shouldOptimizeForNetworkUse = true

        // The writer scales stored (unrotated) frames, so un-rotate the oriented plan size.
        let rotated = abs(source.preferredTransform.b) > 0.5
        let size = rotated ? CGSize(width: plan.outputSize.height, height: plan.outputSize.width) : plan.outputSize
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: plan.videoBitrate,
            AVVideoExpectedSourceFrameRateKey: plan.frameRate,
            AVVideoMaxKeyFrameIntervalDurationKey: 2.0,
        ]
        if plan.codec == .h264 {
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        } else if source.isHDR {
            compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
        }
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: plan.codec == .h264 ? AVVideoCodecType.h264 : AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: compression,
        ]
        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
            throw AppError.exportSessionUnavailable
        }
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.transform = source.preferredTransform
        videoInput.expectsMediaDataInRealTime = false
        writer.add(videoInput)

        if let audioTrack {
            let pcm: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: audioChannels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
            let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: pcm)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { throw AppError.exportSessionUnavailable }
            reader.add(output)

            var aac: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: audioChannels,
                AVEncoderBitRateKey: plan.audioBitrate,
            ]
            if !writer.canApply(outputSettings: aac, forMediaType: .audio) {
                aac[AVEncoderBitRateKey] = 64_000 * audioChannels
            }
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: aac)
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            audioOutput = output
            audioInput = input
        } else {
            audioOutput = nil
            audioInput = nil
        }
    }

    func run() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if cancelled {
                    lock.unlock()
                    continuation.resume(throwing: AppError.cancelled)
                    return
                }
                self.continuation = continuation
                start()
                lock.unlock()
            }
        } onCancel: {
            cancel()
        }
    }

    /// Must be called with `lock` held.
    private func start() {
        guard reader.startReading() else {
            complete(.failure(reader.error ?? AppError.exportFailed), alreadyLocked: true)
            return
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            complete(.failure(writer.error ?? AppError.exportFailed), alreadyLocked: true)
            return
        }
        started = true
        writer.startSession(atSourceTime: startTime)

        let group = DispatchGroup()
        group.enter()
        videoInput.requestMediaDataWhenReady(on: queue) { [self] in
            pump(input: videoInput, output: videoOutput, isVideo: true, group: group)
        }
        if let audioInput, let audioOutput {
            group.enter()
            audioInput.requestMediaDataWhenReady(on: queue) { [self] in
                pump(input: audioInput, output: audioOutput, isVideo: false, group: group)
            }
        }
        group.notify(queue: queue) { [self] in finalize() }
    }

    private func pump(input: AVAssetWriterInput, output: AVAssetReaderTrackOutput, isVideo: Bool, group: DispatchGroup) {
        while input.isReadyForMoreMediaData {
            if isStopped { return }
            guard let sample = output.copyNextSampleBuffer() else {
                input.markAsFinished()
                group.leave()
                return
            }
            if isVideo {
                let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                if let interval = minFrameInterval, pts - lastKeptPTS < interval * 0.9 { continue }
                lastKeptPTS = pts
                report(pts)
            }
            if !input.append(sample) {
                fail(writer.error ?? reader.error ?? AppError.exportFailed)
                return
            }
        }
    }

    private func report(_ pts: Double) {
        let fraction = min(1, max(0, (pts - startSeconds) / max(duration, 0.1)))
        if fraction - lastReported >= 0.005 {
            lastReported = fraction
            progress(fraction)
        }
    }

    private func finalize() {
        lock.lock()
        if finished || cancelled {
            lock.unlock()
            return
        }
        if reader.status == .failed {
            lock.unlock()
            fail(reader.error ?? AppError.exportFailed)
            return
        }
        finalizing = true
        lock.unlock()
        writer.finishWriting { [self] in
            if writer.status == .completed {
                complete(.success(()))
            } else {
                complete(.failure(writer.error ?? AppError.exportFailed))
            }
        }
    }

    private var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished || cancelled
    }

    private func fail(_ error: Error) {
        reader.cancelReading()
        writer.cancelWriting()
        complete(.failure(error))
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let shouldTearDown = started && !finished && !finalizing
        let isFinalizing = finalizing
        lock.unlock()
        // A pass already flushing to disk is allowed to finish; the caller discards the file.
        if isFinalizing { return }
        if shouldTearDown {
            reader.cancelReading()
            writer.cancelWriting()
        }
        complete(.failure(AppError.cancelled))
    }

    private func complete(_ result: Result<Void, Error>, alreadyLocked: Bool = false) {
        if !alreadyLocked { lock.lock() }
        if finished {
            if !alreadyLocked { lock.unlock() }
            return
        }
        finished = true
        let continuation = continuation
        self.continuation = nil
        if !alreadyLocked { lock.unlock() }
        continuation?.resume(with: result)
    }
}
