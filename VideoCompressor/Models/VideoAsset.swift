import CoreGraphics
import Foundation

/// Metadata about a locally available source video.
struct VideoAsset: Equatable, Sendable {
    let url: URL
    let duration: TimeInterval
    /// Display size after applying the track's preferred transform (orientation-aware).
    let pixelSize: CGSize
    /// Stored (unrotated) size of the video track.
    let naturalSize: CGSize
    let preferredTransform: CGAffineTransform
    let frameRate: Double
    let fileSize: Int64
    let codec: String
    let hasAudio: Bool
    let isHDR: Bool

    init(
        url: URL, duration: TimeInterval, pixelSize: CGSize, naturalSize: CGSize? = nil,
        preferredTransform: CGAffineTransform = .identity, frameRate: Double, fileSize: Int64,
        codec: String, hasAudio: Bool, isHDR: Bool
    ) {
        self.url = url
        self.duration = duration
        self.pixelSize = pixelSize
        self.naturalSize = naturalSize ?? pixelSize
        self.preferredTransform = preferredTransform
        self.frameRate = frameRate
        self.fileSize = fileSize
        self.codec = codec
        self.hasAudio = hasAudio
        self.isHDR = isHDR
    }

    /// Approximate source bytes for a clip of `duration` seconds.
    func bytes(forDuration duration: TimeInterval) -> Int64 {
        guard self.duration > 0 else { return fileSize }
        return Int64(Double(fileSize) * min(1, duration / self.duration))
    }
}
