import Foundation

struct CalibrationSample: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var preset: String
    var width: Int
    var height: Int
    var durationSeconds: Int
    var sourceCodec: String
    var rawEstimateBytes: Int64
    var actualBytes: Int64

    var ratio: Double { Double(actualBytes) / Double(max(rawEstimateBytes, 1)) }
}

/// Learns how far the bitrate model is from real encoder output and corrects future estimates.
/// Stores only coarse numbers (preset, resolution, duration, sizes), never names, paths, or content.
final class CalibrationStore: @unchecked Sendable {
    static let shared = CalibrationStore()

    static let minSamples = 2
    static let recentWindow = 8
    static let maxStored = 60

    private let defaults: UserDefaults
    private let key = "calibration.samples.v1"
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var samples: [CalibrationSample] {
        lock.lock()
        defer { lock.unlock() }
        return load()
    }

    func record(
        preset: CompressionPreset, source: VideoAsset, estimate: SizeEstimate, duration: TimeInterval, result: CompressionResult
    ) {
        // Samples limited by the source's own size say nothing about encoder efficiency.
        guard !estimate.cappedBySource, estimate.rawBytes > 0, result.outputBytes > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        var all = load()
        all.append(CalibrationSample(
            preset: preset.rawValue,
            width: Int(source.pixelSize.width),
            height: Int(source.pixelSize.height),
            durationSeconds: Int(duration.rounded()),
            sourceCodec: source.codec,
            rawEstimateBytes: estimate.rawBytes,
            actualBytes: result.outputBytes
        ))
        save(Array(all.suffix(Self.maxStored)))
    }

    /// Median actual/estimated ratio over recent samples; 1 until enough data exists.
    func multiplier(for preset: CompressionPreset) -> Double {
        let ratios = samples.filter { $0.preset == preset.rawValue }.suffix(Self.recentWindow).map(\.ratio).sorted()
        guard ratios.count >= Self.minSamples else { return 1 }
        let median = ratios.count.isMultiple(of: 2)
            ? (ratios[ratios.count / 2 - 1] + ratios[ratios.count / 2]) / 2
            : ratios[ratios.count / 2]
        return min(3, max(0.25, median))
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: key)
    }

    /// Plain-text report that can be shared to help tune the model.
    func report() -> String {
        var lines = ["preset,resolution,duration_s,source_codec,estimated_bytes,actual_bytes,ratio"]
        for sample in samples {
            lines.append([
                sample.preset, "\(sample.width)x\(sample.height)", "\(sample.durationSeconds)", sample.sourceCodec,
                "\(sample.rawEstimateBytes)", "\(sample.actualBytes)", String(format: "%.2f", sample.ratio),
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private func load() -> [CalibrationSample] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([CalibrationSample].self, from: data)) ?? []
    }

    private func save(_ samples: [CalibrationSample]) {
        if let data = try? JSONEncoder().encode(samples) {
            defaults.set(data, forKey: key)
        }
    }
}
