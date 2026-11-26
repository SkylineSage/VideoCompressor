import Foundation

struct SizeEstimate: Equatable, Sendable {
    let outputPixelSize: CGSize
    let expectedBytes: Int64
    let lowBytes: Int64
    let highBytes: Int64
    /// Uncapped, uncalibrated model output. Used as the calibration baseline.
    let rawBytes: Int64
    /// False when the preset is not expected to make the file meaningfully smaller.
    let likelySavesSpace: Bool
    /// True when the source's own size capped the model (so the sample says little about the encoder).
    let cappedBySource: Bool
}

/// Rough bitrate-model estimate. Real sizes depend on content complexity, so the UI must
/// present these numbers as approximations. `calibration` scales the model with measured results.
enum SizeEstimator {
    static let audioBitsPerSecond: Double = 128_000
    static let maxFrameRate: Double = 30
    static let uncertainty: Double = 0.3

    static func estimate(
        for asset: VideoAsset,
        preset: CompressionPreset,
        duration: TimeInterval? = nil,
        calibration: Double = 1
    ) -> SizeEstimate {
        let duration = duration ?? asset.duration
        let outputSize = preset.outputSize(for: asset.pixelSize)
        let frameRate = min(max(asset.frameRate, 1), maxFrameRate)
        let videoBits = Double(outputSize.width * outputSize.height) * frameRate * preset.codec.bitsPerPixel
        let audioBits = asset.hasAudio ? audioBitsPerSecond : 0
        let rawBytes = Int64(((videoBits + audioBits) * duration) / 8)
        let modelBytes = Int64(Double(rawBytes) * calibration)

        // The encoder rarely produces more data than the source.
        let sourceBytes = asset.bytes(forDuration: duration)
        let ceiling = sourceBytes > 0 ? sourceBytes : modelBytes
        let expected = min(modelBytes, ceiling)
        let low = Int64(Double(expected) * (1 - uncertainty))
        let high = min(Int64(Double(modelBytes) * (1 + uncertainty)), ceiling)
        let saves = sourceBytes == 0 || Double(expected) < Double(sourceBytes) * 0.9
        return SizeEstimate(
            outputPixelSize: outputSize,
            expectedBytes: expected,
            lowBytes: low,
            highBytes: max(high, expected),
            rawBytes: rawBytes,
            likelySavesSpace: saves,
            cappedBySource: modelBytes > ceiling
        )
    }
}
