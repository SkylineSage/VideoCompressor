import CoreGraphics
import Foundation

struct TargetPlan: Equatable, Sendable {
    enum Feasibility: Equatable, Sendable {
        case ok
        /// The source is already about as small as the target; the encode will only trim it slightly.
        case alreadySmaller
        /// Not enough bitrate for a watchable result.
        case tooSmall
    }

    enum Quality: Int, Comparable, Sendable {
        case low, fair, good
        static func < (lhs: Quality, rhs: Quality) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let feasibility: Feasibility
    let quality: Quality
    let codec: OutputCodec
    /// Orientation-aware output size.
    let outputSize: CGSize
    let frameRate: Double
    let videoBitrate: Int
    let audioBitrate: Int
    let targetBytes: Int64
}

/// Chooses bitrate, resolution, and codec so the output lands under a byte budget.
enum TargetSizePlanner {
    static let minVideoBitrate = 80_000
    /// Share of the target spent on video+audio payload; the rest absorbs VBR drift and container overhead.
    static let defaultBudgetFactor = 0.93
    static let maxFrameRate: Double = 30
    private static let ladder: [CGFloat] = [1920, 1280, 960, 640, 480, 320]

    static func codec(for asset: VideoAsset) -> OutputCodec {
        asset.isHDR || asset.codec == "HEVC" ? .hevc : .h264
    }

    static func plan(
        for asset: VideoAsset,
        duration: TimeInterval,
        targetBytes: Int64,
        budgetFactor: Double = defaultBudgetFactor
    ) -> TargetPlan {
        let codec = codec(for: asset)
        let frameRate = min(max(asset.frameRate, 1), maxFrameRate)
        let totalBps = Double(targetBytes) * budgetFactor * 8 / max(duration, 0.1)
        let audioBps = audioBitrate(forTotal: totalBps, hasAudio: asset.hasAudio)

        var videoBps = totalBps - Double(audioBps)
        let sourceBytes = asset.bytes(forDuration: duration)
        var alreadySmaller = false
        if sourceBytes > 0 {
            let sourceVideoBps = Double(sourceBytes) * 8 / max(duration, 0.1) - Double(audioBps)
            if targetBytes >= Int64(Double(sourceBytes) * 0.95) {
                alreadySmaller = true
                // Don't inflate a file that is already below the budget.
                videoBps = min(videoBps, max(sourceVideoBps * 0.9, Double(minVideoBitrate)))
            }
        }

        let tooSmall = videoBps < Double(minVideoBitrate)
        videoBps = max(videoBps, Double(minVideoBitrate))

        let threshold = codec.minimumBitsPerPixel
        let longEdge = max(asset.pixelSize.width, asset.pixelSize.height)
        var edges = ladder.filter { $0 < longEdge }
        edges.insert(longEdge, at: 0)

        var chosen = scaled(asset.pixelSize, toLongEdge: edges.last ?? longEdge)
        var chosenBpp = bitsPerPixel(videoBps, chosen, frameRate)
        for edge in edges {
            let size = scaled(asset.pixelSize, toLongEdge: edge)
            let bpp = bitsPerPixel(videoBps, size, frameRate)
            if bpp >= threshold {
                chosen = size
                chosenBpp = bpp
                break
            }
        }

        let quality: TargetPlan.Quality =
            chosenBpp >= threshold * 1.5 ? .good : (chosenBpp >= threshold ? .fair : .low)
        let feasibility: TargetPlan.Feasibility = tooSmall ? .tooSmall : (alreadySmaller ? .alreadySmaller : .ok)
        return TargetPlan(
            feasibility: feasibility,
            quality: quality,
            codec: codec,
            outputSize: chosen,
            frameRate: frameRate,
            videoBitrate: Int(videoBps),
            audioBitrate: audioBps,
            targetBytes: targetBytes
        )
    }

    static func audioBitrate(forTotal totalBps: Double, hasAudio: Bool) -> Int {
        guard hasAudio else { return 0 }
        if totalBps < 400_000 { return 48_000 }
        if totalBps < 1_000_000 { return 96_000 }
        return 128_000
    }

    private static func bitsPerPixel(_ videoBps: Double, _ size: CGSize, _ frameRate: Double) -> Double {
        videoBps / max(Double(size.width * size.height) * frameRate, 1)
    }

    static func scaled(_ size: CGSize, toLongEdge edge: CGFloat) -> CGSize {
        let longEdge = max(size.width, size.height)
        guard longEdge > 0 else { return .zero }
        let scale = min(1, edge / longEdge)
        func even(_ value: CGFloat) -> CGFloat { max(2, (value / 2).rounded() * 2) }
        return CGSize(width: even(size.width * scale), height: even(size.height * scale))
    }
}
