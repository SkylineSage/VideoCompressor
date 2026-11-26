import Observation
import PhotosUI
import SwiftUI

@MainActor
@Observable
final class CompressionViewModel {
    enum Phase: Equatable {
        case empty
        case loading
        case ready
        case compressing
        case completed
    }

    enum ModeKind: String, CaseIterable, Identifiable {
        case preset
        case targetSize
        var id: String { rawValue }
    }

    static let maxBatchSize = 10
    static let minTrimLength: TimeInterval = 1
    static let targetSizeRangeMB: ClosedRange<Double> = 1...2000

    private(set) var phase: Phase = .empty
    private(set) var items: [VideoItem] = []
    private(set) var availablePresets: [CompressionPreset] = []
    private(set) var loadingDone = 0
    private(set) var loadingTotal = 0
    private(set) var currentIndex = 0
    private(set) var progress: Double = 0
    private(set) var isRefining = false
    private(set) var statusMessage: LocalizedStringResource?

    var modeKind: ModeKind = .preset
    var selectedPreset: CompressionPreset = .messaging
    var targetMB: Double = 25
    private(set) var trimStart: TimeInterval = 0
    private(set) var trimEnd: TimeInterval = 0
    var presentedError: AppError?
    var paywallReason: PaywallReason?

    let entitlements: EntitlementService
    let calibration: CalibrationStore

    private let metadata: VideoMetadataService
    private let compression: CompressionService
    private let repository: OutputRepository

    private var workTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var pendingStart = false
    private var wasBackgroundedWhileCompressing = false
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    init(
        metadata: VideoMetadataService = AVFoundationMetadataService(),
        compression: CompressionService? = nil,
        repository: OutputRepository = .shared,
        entitlements: EntitlementService? = nil,
        calibration: CalibrationStore = .shared
    ) {
        self.metadata = metadata
        self.compression = compression ?? AVFoundationCompressionService(metadata: metadata, repository: repository)
        self.repository = repository
        self.entitlements = entitlements ?? EntitlementService()
        self.calibration = calibration
    }

    // MARK: Derived state

    var isBatch: Bool { items.count > 1 }

    var targetBytes: Int64 {
        Int64(min(max(targetMB, Self.targetSizeRangeMB.lowerBound), Self.targetSizeRangeMB.upperBound) * 1_000_000)
    }

    var currentMode: CompressionMode {
        modeKind == .preset ? .preset(selectedPreset) : .targetSize(bytes: targetBytes)
    }

    /// Only a single video can be trimmed.
    var trimRange: ClosedRange<TimeInterval>? {
        guard items.count == 1, let asset = items.first?.asset else { return nil }
        guard trimStart > 0.05 || trimEnd < asset.duration - 0.05 else { return nil }
        return trimStart...trimEnd
    }

    var canTrim: Bool {
        guard items.count == 1, let asset = items.first?.asset else { return false }
        return asset.duration >= Self.minTrimLength * 2
    }

    var needsPro: Bool { items.count > 1 || modeKind == .targetSize }

    var results: [CompressionResult] { items.compactMap(\.result) }

    var exportItems: [ExportedMovie] { results.map { ExportedMovie(url: $0.outputURL) } }

    var overallProgress: Double {
        guard !items.isEmpty else { return 0 }
        return (Double(currentIndex) + progress) / Double(items.count)
    }

    func duration(for item: VideoItem) -> TimeInterval {
        items.count == 1 ? (trimRange.map { $0.upperBound - $0.lowerBound } ?? item.asset.duration) : item.asset.duration
    }

    func presetEstimate(_ item: VideoItem, _ preset: CompressionPreset) -> SizeEstimate {
        SizeEstimator.estimate(
            for: item.asset, preset: preset, duration: duration(for: item),
            calibration: calibration.multiplier(for: preset)
        )
    }

    func totalPresetEstimate(_ preset: CompressionPreset) -> Int64 {
        items.reduce(0) { $0 + presetEstimate($1, preset).expectedBytes }
    }

    func targetPlan(for item: VideoItem) -> TargetPlan {
        TargetSizePlanner.plan(for: item.asset, duration: duration(for: item), targetBytes: targetBytes)
    }

    /// The least favorable plan across all items, so one summary is honest for a batch.
    var worstTargetPlan: TargetPlan? {
        let plans = items.map(targetPlan(for:))
        if let tooSmall = plans.first(where: { $0.feasibility == .tooSmall }) { return tooSmall }
        return plans.min { $0.quality < $1.quality }
    }

    // MARK: Import

    func importPhotosItems(_ pickerItems: [PhotosPickerItem]) {
        guard !pickerItems.isEmpty else { return }
        var chosen = Array(pickerItems.prefix(Self.maxBatchSize))
        if chosen.count > 1, !entitlements.isPro {
            chosen = [chosen[0]]
            paywallReason = .batch
        }
        let picked = chosen
        beginImport(count: picked.count) { index in
            guard let movie = try await picked[index].loadTransferable(type: PickedMovie.self) else {
                throw AppError.cloudOriginalUnavailable
            }
            return ImportedSource(url: movie.url, ownedURL: movie.url, scopedURL: nil)
        }
    }

    func importFiles(_ selection: Result<[URL], Error>) {
        switch selection {
        case let .failure(error):
            if (error as? CocoaError)?.code != .userCancelled { presentedError = .importFailed }
        case let .success(urls):
            guard !urls.isEmpty else { return }
            var chosen = Array(urls.prefix(Self.maxBatchSize))
            if chosen.count > 1, !entitlements.isPro {
                chosen = [chosen[0]]
                paywallReason = .batch
            }
            // Read in place for the lifetime of the session instead of duplicating large files.
            let sources = chosen.map { url in
                ImportedSource(url: url, ownedURL: nil, scopedURL: url.startAccessingSecurityScopedResource() ? url : nil)
            }
            beginImport(count: sources.count) { sources[$0] }
        }
    }

    private struct ImportedSource {
        let url: URL
        let ownedURL: URL?
        let scopedURL: URL?

        func release(using repository: OutputRepository) {
            repository.remove(ownedURL)
            scopedURL?.stopAccessingSecurityScopedResource()
        }
    }

    private func beginImport(count: Int, load: @escaping (Int) async throws -> ImportedSource) {
        workTask?.cancel()
        previewTask?.cancel()
        discardEverything()
        phase = .loading
        loadingDone = 0
        loadingTotal = count

        workTask = Task {
            var loaded: [VideoItem] = []
            var firstError: AppError?
            for index in 0..<count {
                loadingDone = index
                var source: ImportedSource?
                do {
                    let current = try await load(index)
                    source = current
                    try Task.checkCancellation()
                    let asset = try await metadata.inspect(url: current.url)
                    try Task.checkCancellation()
                    let thumbnail = await metadata.thumbnail(for: current.url, maxDimension: 900, at: 0)
                    loaded.append(VideoItem(
                        asset: asset, thumbnail: thumbnail, ownedURL: current.ownedURL, scopedURL: current.scopedURL
                    ))
                } catch {
                    source?.release(using: repository)
                    if Task.isCancelled {
                        loaded.forEach(release)
                        return
                    }
                    firstError = firstError ?? (error as? AppError ?? .importFailed)
                }
            }

            var presets = Set(CompressionPreset.allCases)
            for item in loaded {
                presets.formIntersection(await compression.compatiblePresets(for: item.asset))
            }
            if Task.isCancelled {
                loaded.forEach(release)
                return
            }
            guard !loaded.isEmpty, !presets.isEmpty else {
                loaded.forEach(release)
                presentedError = firstError ?? .unsupportedMedia
                phase = .empty
                return
            }

            items = loaded
            availablePresets = CompressionPreset.allCases.filter(presets.contains)
            if !presets.contains(selectedPreset) { selectedPreset = availablePresets[0] }
            trimStart = 0
            trimEnd = loaded.count == 1 ? loaded[0].asset.duration : 0
            phase = .ready
            if let firstError { presentedError = firstError }
        }
    }

    // MARK: Trim

    func setTrimStart(_ value: TimeInterval) {
        trimStart = min(max(0, value), trimEnd - Self.minTrimLength)
        refreshPreview(at: trimStart)
    }

    func setTrimEnd(_ value: TimeInterval) {
        guard let duration = items.first?.asset.duration else { return }
        trimEnd = min(max(value, trimStart + Self.minTrimLength), duration)
        refreshPreview(at: max(0, trimEnd - 0.1))
    }

    func resetTrim() {
        guard let duration = items.first?.asset.duration else { return }
        trimStart = 0
        trimEnd = duration
        refreshPreview(at: 0)
    }

    private func refreshPreview(at time: TimeInterval) {
        previewTask?.cancel()
        guard items.count == 1 else { return }
        let id = items[0].id
        let url = items[0].asset.url
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let image = await metadata.thumbnail(for: url, maxDimension: 900, at: time)
            guard !Task.isCancelled, let image, let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].thumbnail = image
        }
    }

    // MARK: Compression

    func startCompression() {
        guard phase == .ready, !items.isEmpty else { return }
        if let reason = paywallReasonBeforeStart() {
            pendingStart = true
            paywallReason = reason
            return
        }

        let requests = items.map { CompressionRequest(source: $0.asset, mode: currentMode, trim: trimRange) }
        for index in items.indices { items[index].state = .pending }
        currentIndex = 0
        progress = 0
        isRefining = false
        statusMessage = nil
        wasBackgroundedWhileCompressing = false
        phase = .compressing
        UIApplication.shared.isIdleTimerDisabled = true

        workTask = Task {
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                endBackgroundTask()
            }
            for (index, request) in requests.enumerated() {
                if Task.isCancelled { break }
                currentIndex = index
                progress = 0
                isRefining = false
                items[index].state = .compressing
                do {
                    let result = try await compression.compress(request) { [weak self] update in
                        Task { @MainActor in self?.apply(update, forIndex: index) }
                    }
                    items[index].state = .done(result)
                    entitlements.recordExports()
                    recordCalibration(request, result)
                } catch AppError.cancelled {
                    items[index].state = .pending
                    break
                } catch {
                    let appError = mapped(error)
                    items[index].state = .failed(appError)
                    if appError == .interrupted { break }
                }
            }
            finishRun()
        }
    }

    private func apply(_ update: CompressionProgress, forIndex index: Int) {
        guard phase == .compressing, index == currentIndex else { return }
        progress = update.fraction
        isRefining = update.isRefining
    }

    private func finishRun() {
        if items.contains(where: { $0.result != nil }) {
            phase = .completed
            return
        }
        if let error = items.compactMap(\.failure).first { presentedError = error }
        for index in items.indices { items[index].state = .pending }
        phase = .ready
    }

    private func mapped(_ error: Error) -> AppError {
        let appError = error as? AppError ?? .exportFailed
        return appError == .exportFailed && wasBackgroundedWhileCompressing ? .interrupted : appError
    }

    private func recordCalibration(_ request: CompressionRequest, _ result: CompressionResult) {
        guard case let .preset(preset) = request.mode else { return }
        let estimate = SizeEstimator.estimate(for: request.source, preset: preset, duration: request.effectiveDuration)
        calibration.record(
            preset: preset, source: request.source, estimate: estimate, duration: request.effectiveDuration, result: result
        )
    }

    func cancelCompression() {
        guard phase == .compressing else { return }
        workTask?.cancel()
    }

    private func paywallReasonBeforeStart() -> PaywallReason? {
        guard !entitlements.isPro else { return nil }
        if items.count > 1 { return .batch }
        if modeKind == .targetSize { return .targetSize }
        if entitlements.freeExportsRemaining < 1 { return .dailyLimit }
        return nil
    }

    /// Resumes the export the user asked for once a purchase unlocks it.
    func paywallDismissed() {
        let shouldResume = pendingStart && entitlements.isPro
        pendingStart = false
        paywallReason = nil
        if shouldResume { startCompression() }
    }

    // MARK: Scene handling

    func scenePhaseChanged(_ scenePhase: ScenePhase) {
        guard phase == .compressing else { return }
        switch scenePhase {
        case .background:
            wasBackgroundedWhileCompressing = true
            if backgroundTaskID == .invalid {
                backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "Compression") { [weak self] in
                    Task { @MainActor in self?.endBackgroundTask() }
                }
            }
        case .active:
            endBackgroundTask()
        default:
            break
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }

    // MARK: Output

    func saveToPhotos() {
        let urls = results.map(\.outputURL)
        guard !urls.isEmpty else { return }
        Task {
            do {
                for url in urls { try await repository.saveToPhotos(url) }
                statusMessage = "Saved to Photos"
            } catch {
                presentedError = error as? AppError ?? .photosSaveFailed
            }
        }
    }

    func filesExportFinished(_ outcome: Result<[URL], Error>) {
        switch outcome {
        case .success: statusMessage = "Saved to Files"
        case let .failure(error) where (error as? CocoaError)?.code == .userCancelled: break
        case .failure: presentedError = .exportFailed
        }
    }

    /// Discards outputs and source copies, and returns to the start.
    func reset() {
        workTask?.cancel()
        previewTask?.cancel()
        discardEverything()
        phase = .empty
    }

    /// Returns from the results to settings, discarding only the outputs.
    func compressAgain() {
        for index in items.indices {
            repository.remove(items[index].result?.outputURL)
            items[index].state = .pending
        }
        statusMessage = nil
        phase = .ready
    }

    private func discardEverything() {
        for item in items {
            repository.remove(item.result?.outputURL)
            release(item)
        }
        items = []
        availablePresets = []
        statusMessage = nil
        trimStart = 0
        trimEnd = 0
    }

    private func release(_ item: VideoItem) {
        repository.remove(item.ownedURL)
        item.scopedURL?.stopAccessingSecurityScopedResource()
    }
}
