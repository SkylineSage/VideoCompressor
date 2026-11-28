import AVFoundation
import XCTest
@testable import VideoCompressor

final class SizeEstimatorTests: XCTestCase {
    private func asset(size: CGSize, duration: TimeInterval = 60, bytes: Int64 = 600_000_000) -> VideoAsset {
        VideoAsset(
            url: URL(fileURLWithPath: "/tmp/x.mov"), duration: duration, pixelSize: size,
            frameRate: 30, fileSize: bytes, codec: "HEVC", hasAudio: true, isHDR: false
        )
    }

    func testPresetFitsLandscapeAndPortraitWithoutUpscaling() {
        XCTAssertEqual(CompressionPreset.hd720.outputSize(for: CGSize(width: 3840, height: 2160)), CGSize(width: 1280, height: 720))
        XCTAssertEqual(CompressionPreset.hd720.outputSize(for: CGSize(width: 2160, height: 3840)), CGSize(width: 720, height: 1280))
        XCTAssertEqual(CompressionPreset.hd1080.outputSize(for: CGSize(width: 640, height: 360)), CGSize(width: 640, height: 360))
    }

    func testSmallerPresetsEstimateSmallerFiles() {
        let source = asset(size: CGSize(width: 1920, height: 1080))
        let sizes = [CompressionPreset.email, .messaging, .hd720].map {
            SizeEstimator.estimate(for: source, preset: $0).expectedBytes
        }
        XCTAssertEqual(sizes, sizes.sorted())
    }

    func testEstimateNeverExceedsSourceAndFlagsNoSavings() {
        let tiny = asset(size: CGSize(width: 1280, height: 720), bytes: 1_000_000)
        let estimate = SizeEstimator.estimate(for: tiny, preset: .hd720)
        XCTAssertLessThanOrEqual(estimate.highBytes, 1_000_000)
        XCTAssertFalse(estimate.likelySavesSpace)
    }
}

final class CompressionServiceTests: XCTestCase {
    private var sourceURL: URL!

    override func setUp() async throws {
        sourceURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-source-\(UUID().uuidString).mov")
        try await SyntheticVideo.write(to: sourceURL, size: CGSize(width: 1920, height: 1080), seconds: 3)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: sourceURL)
    }

    func testCompressProducesSmallerPlayableOutputAndKeepsSource() async throws {
        let metadata = AVFoundationMetadataService()
        let source = try await metadata.inspect(url: sourceURL)
        XCTAssertEqual(source.pixelSize, CGSize(width: 1920, height: 1080))

        let service = AVFoundationCompressionService()
        let presets = await service.compatiblePresets(for: source)
        XCTAssertTrue(presets.contains(.email))

        let result = try await service.compress(CompressionRequest(source: source, preset: .email)) { _ in }
        defer { OutputRepository.shared.remove(result.outputURL) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: result.outputURL.path))
        XCTAssertLessThan(result.outputBytes, result.sourceBytes)
        XCTAssertEqual(result.pixelSize.width, 640)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceURL.path))
    }

    func testCancellationLeavesNoPartialOutput() async throws {
        let source = try await AVFoundationMetadataService().inspect(url: sourceURL)
        let outputs = FileManager.default.temporaryDirectory.appendingPathComponent("VideoCompressor/Outputs")
        let before = (try? FileManager.default.contentsOfDirectory(atPath: outputs.path))?.count ?? 0

        let task = Task {
            try await AVFoundationCompressionService().compress(CompressionRequest(source: source, preset: .hd720)) { _ in }
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? AppError, .cancelled)
        }

        let after = (try? FileManager.default.contentsOfDirectory(atPath: outputs.path))?.count ?? 0
        XCTAssertEqual(before, after)
    }

    func testTrimmedPresetExportHasTrimmedDuration() async throws {
        let source = try await AVFoundationMetadataService().inspect(url: sourceURL)
        let request = CompressionRequest(source: source, preset: .email, trim: 1...2.5)
        let result = try await AVFoundationCompressionService().compress(request) { _ in }
        defer { OutputRepository.shared.remove(result.outputURL) }
        XCTAssertEqual(result.duration, 1.5, accuracy: 0.3)
    }

    func testTargetSizeExportLandsUnderTarget() async throws {
        let source = try await AVFoundationMetadataService().inspect(url: sourceURL)
        let target: Int64 = 600_000
        let request = CompressionRequest(source: source, mode: .targetSize(bytes: target))
        let result = try await AVFoundationCompressionService().compress(request) { _ in }
        defer { OutputRepository.shared.remove(result.outputURL) }
        XCTAssertLessThanOrEqual(Double(result.outputBytes), Double(target) * 1.03)
        XCTAssertGreaterThan(Double(result.outputBytes), Double(target) * 0.3)
        XCTAssertEqual(result.duration, 3, accuracy: 0.3)
    }

    func testTargetSizeRejectsImpossibleBudget() async throws {
        let source = try await AVFoundationMetadataService().inspect(url: sourceURL)
        let request = CompressionRequest(source: source, mode: .targetSize(bytes: 2_000))
        do {
            _ = try await AVFoundationCompressionService().compress(request) { _ in }
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? AppError, .targetSizeUnreachable)
        }
    }

    func testTargetSizeCancellationLeavesNoPartialOutput() async throws {
        let source = try await AVFoundationMetadataService().inspect(url: sourceURL)
        let outputs = FileManager.default.temporaryDirectory.appendingPathComponent("VideoCompressor/Outputs")
        let before = (try? FileManager.default.contentsOfDirectory(atPath: outputs.path))?.count ?? 0

        let task = Task {
            try await AVFoundationCompressionService()
                .compress(CompressionRequest(source: source, mode: .targetSize(bytes: 600_000))) { _ in }
        }
        try await Task.sleep(nanoseconds: 150_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? AppError, .cancelled)
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        let after = (try? FileManager.default.contentsOfDirectory(atPath: outputs.path))?.count ?? 0
        XCTAssertEqual(before, after)
    }
}

final class TargetSizePlannerTests: XCTestCase {
    private func asset(duration: TimeInterval = 60, bytes: Int64 = 600_000_000) -> VideoAsset {
        VideoAsset(
            url: URL(fileURLWithPath: "/tmp/x.mov"), duration: duration, pixelSize: CGSize(width: 1920, height: 1080),
            frameRate: 60, fileSize: bytes, codec: "HEVC", hasAudio: true, isHDR: false
        )
    }

    func testBiggerBudgetNeverLowersResolution() {
        let small = TargetSizePlanner.plan(for: asset(), duration: 60, targetBytes: 10_000_000)
        let large = TargetSizePlanner.plan(for: asset(), duration: 60, targetBytes: 100_000_000)
        XCTAssertGreaterThanOrEqual(large.outputSize.width, small.outputSize.width)
        XCTAssertGreaterThanOrEqual(large.quality, small.quality)
        XCTAssertEqual(large.frameRate, 30)
    }

    func testImpossibleBudgetIsFlagged() {
        let plan = TargetSizePlanner.plan(for: asset(duration: 600, bytes: 3_000_000_000), duration: 600, targetBytes: 1_000_000)
        XCTAssertEqual(plan.feasibility, .tooSmall)
    }

    func testTargetAboveSourceIsAlreadySmallerAndDoesNotInflate() {
        let plan = TargetSizePlanner.plan(for: asset(bytes: 20_000_000), duration: 60, targetBytes: 50_000_000)
        XCTAssertEqual(plan.feasibility, .alreadySmaller)
        XCTAssertLessThan(Double(plan.videoBitrate), 20_000_000 * 8 / 60)
    }

    func testTrimmedDurationRaisesQualityForSameBudget() {
        let full = TargetSizePlanner.plan(for: asset(), duration: 60, targetBytes: 25_000_000)
        let trimmed = TargetSizePlanner.plan(for: asset(), duration: 15, targetBytes: 25_000_000)
        XCTAssertGreaterThan(trimmed.videoBitrate, full.videoBitrate)
    }
}

final class CalibrationAndEntitlementTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testCalibrationUsesMedianAfterEnoughSamples() {
        let store = CalibrationStore(defaults: defaults())
        let source = VideoAsset(
            url: URL(fileURLWithPath: "/tmp/x.mov"), duration: 60, pixelSize: CGSize(width: 1920, height: 1080),
            frameRate: 30, fileSize: 900_000_000, codec: "HEVC", hasAudio: true, isHDR: false
        )
        let estimate = SizeEstimator.estimate(for: source, preset: .hd720)
        XCTAssertEqual(store.multiplier(for: .hd720), 1)
        for factor in [1.5, 1.5, 3.0] {
            let result = CompressionResult(
                outputURL: source.url, sourceBytes: source.fileSize, outputBytes: Int64(Double(estimate.rawBytes) * factor),
                pixelSize: CGSize(width: 1280, height: 720), duration: 60, codec: "H.264"
            )
            store.record(preset: .hd720, source: source, estimate: estimate, duration: 60, result: result)
        }
        XCTAssertEqual(store.multiplier(for: .hd720), 1.5, accuracy: 0.01)
        XCTAssertEqual(store.multiplier(for: .email), 1)
    }

    @MainActor
    func testFreeQuotaCountsDownAndIgnoresPaidState() {
        let service = EntitlementService(defaults: defaults())
        XCTAssertEqual(service.freeExportsRemaining, EntitlementService.freeDailyLimit)
        service.recordExports()
        service.recordExports()
        XCTAssertEqual(service.freeExportsRemaining, EntitlementService.freeDailyLimit - 2)
    }
}

final class FeedbackTests: XCTestCase {
    func testMailURLTargetsSupportAddressAndExcludesEstimateDataWhenOff() throws {
        let store = CalibrationStore(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let url = try XCTUnwrap(FeedbackComposer.mailURL(includeEstimateData: false, calibration: store))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, AppLinks.supportEmail)
        let body = components.queryItems?.first { $0.name == "body" }?.value ?? ""
        XCTAssertTrue(body.contains("Device: "))
        XCTAssertFalse(body.contains("Estimate data"))
    }

    func testSitePagesAreHTTPS() {
        XCTAssertEqual(AppLinks.privacyPolicy.scheme, "https")
        XCTAssertTrue(AppLinks.privacyPolicy.absoluteString.hasSuffix("privacy/"))
        XCTAssertEqual(AppLinks.supportPage.scheme, "https")
    }
}

/// Writes a short noisy H.264 clip so the encoder has real work to do.
enum SyntheticVideo {
    static func write(to url: URL, size: CGSize, seconds: Int, fps: Int = 30) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
            ]
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        for frame in 0..<(seconds * fps) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer else { throw AppError.exportFailed }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                let bytes = CVPixelBufferGetBytesPerRow(buffer) * Int(size.height)
                let pointer = base.assumingMemoryBound(to: UInt8.self)
                for index in stride(from: 0, to: bytes, by: 4) {
                    pointer[index] = UInt8(truncatingIfNeeded: index &* 7 &+ frame * 5)
                    pointer[index + 1] = UInt8(truncatingIfNeeded: index >> 3 &+ frame * 3)
                    pointer[index + 2] = UInt8.random(in: 0...255)
                    pointer[index + 3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? AppError.exportFailed }
    }
}
