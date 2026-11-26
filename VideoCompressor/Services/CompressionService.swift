import AVFoundation
import Foundation

protocol CompressionService: Sendable {
    /// Presets that can actually be exported for this asset on this device.
    func compatiblePresets(for asset: VideoAsset) async -> [CompressionPreset]

    /// Exports to a unique temporary file. Throws `AppError.cancelled` on cancellation and
    /// removes any partial output on every failure path.
    func compress(
        _ request: CompressionRequest,
        progress: @escaping @Sendable (CompressionProgress) -> Void
    ) async throws -> CompressionResult
}

struct AVFoundationCompressionService: CompressionService {
    let metadata: VideoMetadataService
    let repository: OutputRepository
    private let encoder = TargetSizeEncoder()

    /// How much a target-size output may overshoot the target after the refinement pass.
    private static let overshootTolerance = 1.03

    init(
        metadata: VideoMetadataService = AVFoundationMetadataService(),
        repository: OutputRepository = .shared
    ) {
        self.metadata = metadata
        self.repository = repository
    }

    func compatiblePresets(for asset: VideoAsset) async -> [CompressionPreset] {
        let avAsset = AVURLAsset(url: asset.url)
        var presets: [CompressionPreset] = []
        for preset in CompressionPreset.allCases where await fileType(for: preset, asset: avAsset) != nil {
            presets.append(preset)
        }
        return presets
    }

    func compress(
        _ request: CompressionRequest,
        progress: @escaping @Sendable (CompressionProgress) -> Void
    ) async throws -> CompressionResult {
        switch request.mode {
        case let .preset(preset):
            try await compress(request, preset: preset, progress: progress)
        case let .targetSize(bytes):
            try await compress(request, targetBytes: bytes, progress: progress)
        }
    }

    // MARK: Preset path (AVAssetExportSession)

    private func compress(
        _ request: CompressionRequest,
        preset: CompressionPreset,
        progress: @escaping @Sendable (CompressionProgress) -> Void
    ) async throws -> CompressionResult {
        let avAsset = AVURLAsset(url: request.source.url)
        guard let fileType = await fileType(for: preset, asset: avAsset) else {
            throw AppError.unsupportedMedia
        }

        let estimate = SizeEstimator.estimate(for: request.source, preset: preset, duration: request.effectiveDuration)
        try repository.ensureCapacity(for: estimate.highBytes)

        guard let session = AVAssetExportSession(asset: avAsset, presetName: preset.exportPresetName) else {
            throw AppError.exportSessionUnavailable
        }
        session.shouldOptimizeForNetworkUse = true
        if let trim = request.trim {
            session.timeRange = CMTimeRange(
                start: CMTime(seconds: trim.lowerBound, preferredTimescale: 600),
                duration: CMTime(seconds: trim.upperBound - trim.lowerBound, preferredTimescale: 600)
            )
        }

        let outputURL = repository.makeOutputURL(fileExtension: fileType == .mp4 ? "mp4" : "mov")
        let box = SessionBox(session: session)
        let progressTask = Task {
            for await state in box.session.states(updateInterval: 0.2) {
                if case let .exporting(exportProgress) = state {
                    progress(CompressionProgress(fraction: min(1, max(0, exportProgress.fractionCompleted))))
                }
            }
        }
        defer { progressTask.cancel() }

        do {
            try Task.checkCancellation()
            // The async export honors task cancellation itself. Calling `cancelExport()` from a
            // cancellation handler can race ahead of the export start and trap.
            try await box.session.export(to: outputURL, as: fileType)
            try Task.checkCancellation()
            progress(CompressionProgress(fraction: 1))
            return try await validate(outputURL: outputURL, request: request)
        } catch {
            repository.remove(outputURL)
            throw Self.map(error)
        }
    }

    // MARK: Target-size path (AVAssetReader/Writer)

    private func compress(
        _ request: CompressionRequest,
        targetBytes: Int64,
        progress: @escaping @Sendable (CompressionProgress) -> Void
    ) async throws -> CompressionResult {
        let duration = request.effectiveDuration
        var factor = TargetSizePlanner.defaultBudgetFactor
        var plan = TargetSizePlanner.plan(for: request.source, duration: duration, targetBytes: targetBytes, budgetFactor: factor)
        guard plan.feasibility != .tooSmall else { throw AppError.targetSizeUnreachable }
        try repository.ensureCapacity(for: Int64(Double(targetBytes) * 1.3))

        var outputURL = repository.makeOutputURL(fileExtension: plan.codec == .h264 ? "mp4" : "mov")
        do {
            try await encode(request, plan: plan, to: outputURL, refining: false, progress: progress)
            var size = repository.fileSize(of: outputURL)

            if size > targetBytes {
                // One corrective pass: scale the budget by how far the first pass overshot.
                factor *= Double(targetBytes) * 0.97 / Double(size)
                plan = TargetSizePlanner.plan(for: request.source, duration: duration, targetBytes: targetBytes, budgetFactor: factor)
                guard plan.feasibility != .tooSmall else { throw AppError.targetSizeUnreachable }
                repository.remove(outputURL)
                outputURL = repository.makeOutputURL(fileExtension: plan.codec == .h264 ? "mp4" : "mov")
                try await encode(request, plan: plan, to: outputURL, refining: true, progress: progress)
                size = repository.fileSize(of: outputURL)
                if Double(size) > Double(targetBytes) * Self.overshootTolerance {
                    throw AppError.targetSizeUnreachable
                }
            }
            progress(CompressionProgress(fraction: 1))
            return try await validate(outputURL: outputURL, request: request)
        } catch {
            repository.remove(outputURL)
            throw Self.map(error)
        }
    }

    private func encode(
        _ request: CompressionRequest,
        plan: TargetPlan,
        to outputURL: URL,
        refining: Bool,
        progress: @escaping @Sendable (CompressionProgress) -> Void
    ) async throws {
        try Task.checkCancellation()
        try await encoder.encode(source: request.source, trim: request.trim, plan: plan, outputURL: outputURL) {
            progress(CompressionProgress(fraction: $0, isRefining: refining))
        }
        try Task.checkCancellation()
    }

    // MARK: Shared

    private func fileType(for preset: CompressionPreset, asset: AVAsset) async -> AVFileType? {
        for type in preset.preferredFileTypes {
            if await AVAssetExportSession.compatibility(
                ofExportPreset: preset.exportPresetName, with: asset, outputFileType: type
            ) {
                return type
            }
        }
        return nil
    }

    /// Confirms the output is playable, non-empty, and matches the expected duration.
    private func validate(outputURL: URL, request: CompressionRequest) async throws -> CompressionResult {
        guard let output = try? await metadata.inspect(url: outputURL), output.fileSize > 0 else {
            throw AppError.outputValidationFailed
        }
        let expected = request.effectiveDuration
        guard abs(output.duration - expected) <= max(1, expected * 0.05) else {
            throw AppError.outputValidationFailed
        }
        return CompressionResult(
            outputURL: outputURL,
            sourceBytes: request.source.fileSize,
            outputBytes: output.fileSize,
            pixelSize: output.pixelSize,
            duration: output.duration,
            codec: output.codec
        )
    }

    private static func map(_ error: Error) -> AppError {
        if let appError = error as? AppError { return appError }
        if Task.isCancelled || error is CancellationError { return .cancelled }
        if (error as NSError).code == NSUserCancelledError { return .cancelled }
        switch (error as? AVError)?.code {
        case .diskFull: return .diskFull
        case .operationInterrupted, .sessionWasInterrupted: return .interrupted
        default: return .exportFailed
        }
    }
}

/// `AVAssetExportSession` is thread-safe for the operations used here (export, states).
private final class SessionBox: @unchecked Sendable {
    let session: AVAssetExportSession
    init(session: AVAssetExportSession) { self.session = session }
}
