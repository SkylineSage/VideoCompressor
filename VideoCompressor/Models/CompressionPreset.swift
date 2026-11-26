import AVFoundation
import CoreGraphics

enum OutputCodec: Sendable {
    case h264
    case hevc

    var displayName: String {
        switch self {
        case .h264: "H.264"
        case .hevc: "HEVC"
        }
    }

    /// Calibration constant for the size estimator: bits per pixel per frame.
    var bitsPerPixel: Double {
        switch self {
        case .h264: 0.12
        case .hevc: 0.07
        }
    }

    /// Lowest bits per pixel per frame that still looks acceptable; used when planning target-size exports.
    var minimumBitsPerPixel: Double {
        switch self {
        case .h264: 0.07
        case .hevc: 0.045
        }
    }
}

/// Task-first export presets, each backed by a system `AVAssetExportSession` preset.
enum CompressionPreset: String, CaseIterable, Identifiable, Sendable {
    case email
    case messaging
    case hd720
    case hd1080

    var id: String { rawValue }

    var title: String {
        switch self {
        case .email: String(localized: "Email")
        case .messaging: String(localized: "Messaging")
        case .hd720: "720p"
        case .hd1080: "1080p"
        }
    }

    var subtitle: String {
        switch self {
        case .email: String(localized: "Smallest file, up to 640 × 480")
        case .messaging: String(localized: "Small and sharp enough for chats, up to 960 × 540")
        case .hd720: String(localized: "Balanced quality, up to 1280 × 720")
        case .hd1080: String(localized: "Best quality in a smaller HEVC file, up to 1920 × 1080")
        }
    }

    var systemImage: String {
        switch self {
        case .email: "envelope"
        case .messaging: "message"
        case .hd720: "play.rectangle"
        case .hd1080: "sparkles.tv"
        }
    }

    var exportPresetName: String {
        switch self {
        case .email: AVAssetExportPreset640x480
        case .messaging: AVAssetExportPreset960x540
        case .hd720: AVAssetExportPreset1280x720
        case .hd1080: AVAssetExportPresetHEVC1920x1080
        }
    }

    var codec: OutputCodec {
        self == .hd1080 ? .hevc : .h264
    }

    /// Bounding box as (long edge, short edge); orientation follows the source.
    var maxEdges: (long: CGFloat, short: CGFloat) {
        switch self {
        case .email: (640, 480)
        case .messaging: (960, 540)
        case .hd720: (1280, 720)
        case .hd1080: (1920, 1080)
        }
    }

    /// Container candidates in order of preference; compatibility is verified at export time.
    var preferredFileTypes: [AVFileType] {
        codec == .hevc ? [.mov, .mp4] : [.mp4, .mov]
    }

    /// Output size when fitting `source` inside the preset box. Presets never upscale.
    func outputSize(for source: CGSize) -> CGSize {
        let longEdge = max(source.width, source.height)
        let shortEdge = min(source.width, source.height)
        guard longEdge > 0, shortEdge > 0 else { return .zero }
        let scale = min(1, maxEdges.long / longEdge, maxEdges.short / shortEdge)
        func even(_ value: CGFloat) -> CGFloat { max(2, (value / 2).rounded() * 2) }
        return CGSize(width: even(source.width * scale), height: even(source.height * scale))
    }
}
