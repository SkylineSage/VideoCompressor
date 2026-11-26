import CoreGraphics
import Foundation

enum CompressionMode: Equatable, Sendable {
    case preset(CompressionPreset)
    /// Aim for an output no larger than this many bytes.
    case targetSize(bytes: Int64)
}

struct CompressionRequest: Sendable {
    let source: VideoAsset
    let mode: CompressionMode
    /// Portion of the source to keep. `nil` keeps everything.
    let trim: ClosedRange<TimeInterval>?

    init(source: VideoAsset, mode: CompressionMode, trim: ClosedRange<TimeInterval>? = nil) {
        self.source = source
        self.mode = mode
        self.trim = trim
    }

    init(source: VideoAsset, preset: CompressionPreset, trim: ClosedRange<TimeInterval>? = nil) {
        self.init(source: source, mode: .preset(preset), trim: trim)
    }

    var effectiveDuration: TimeInterval {
        trim.map { $0.upperBound - $0.lowerBound } ?? source.duration
    }
}

struct CompressionProgress: Sendable, Equatable {
    var fraction: Double
    /// True while a second pass fine-tunes the size of a target-size export.
    var isRefining = false
}

struct CompressionResult: Equatable, Sendable {
    let outputURL: URL
    let sourceBytes: Int64
    let outputBytes: Int64
    let pixelSize: CGSize
    let duration: TimeInterval
    let codec: String

    var savedBytes: Int64 { max(0, sourceBytes - outputBytes) }

    /// Fraction of the source size that was saved, in 0...1.
    var savedFraction: Double {
        guard sourceBytes > 0 else { return 0 }
        return Double(savedBytes) / Double(sourceBytes)
    }
}
