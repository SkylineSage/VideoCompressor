import AVFoundation
import CoreMedia
import Foundation
import UIKit

protocol VideoMetadataService: Sendable {
    func inspect(url: URL) async throws -> VideoAsset
    func thumbnail(for url: URL, maxDimension: CGFloat, at time: TimeInterval) async -> UIImage?
}

struct AVFoundationMetadataService: VideoMetadataService {
    func inspect(url: URL) async throws -> VideoAsset {
        let asset = AVURLAsset(url: url)
        do {
            guard try await asset.load(.isPlayable) else { throw AppError.unsupportedMedia }
            guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
                throw AppError.unsupportedMedia
            }
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            let duration = try await asset.load(.duration).seconds
            let (naturalSize, transform, frameRate, formats) = try await videoTrack.load(
                .naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions
            )

            let oriented = naturalSize.applying(transform)
            let pixelSize = CGSize(width: abs(oriented.width), height: abs(oriented.height))
            guard duration.isFinite, duration > 0, pixelSize.width > 0, pixelSize.height > 0 else {
                throw AppError.unsupportedMedia
            }

            let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }.map(Int64.init) ?? 0
            return VideoAsset(
                url: url,
                duration: duration,
                pixelSize: pixelSize,
                naturalSize: naturalSize,
                preferredTransform: transform,
                frameRate: Double(frameRate),
                fileSize: fileSize,
                codec: formats.first.map(Self.codecName) ?? "Unknown",
                hasAudio: !audioTracks.isEmpty,
                isHDR: formats.contains(where: Self.isHDR)
            )
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.unsupportedMedia
        }
    }

    func thumbnail(for url: URL, maxDimension: CGFloat, at time: TimeInterval) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        guard let result = try? await generator.image(at: CMTime(seconds: max(0, time), preferredTimescale: 600)) else {
            return nil
        }
        return UIImage(cgImage: result.image)
    }

    static func codecName(_ format: CMFormatDescription) -> String {
        switch format.mediaSubType {
        case .h264: "H.264"
        case .hevc: "HEVC"
        case .proRes422, .proRes422HQ, .proRes422LT, .proRes422Proxy, .proRes4444: "ProRes"
        default: format.mediaSubType.description.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
        }
    }

    static func isHDR(_ format: CMFormatDescription) -> Bool {
        guard let transfer = format.extensions[.transferFunction]?.propertyListRepresentation as? String else {
            return false
        }
        return transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
            || transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String)
    }
}
