import Foundation

/// Recoverable failures. None of them ever modify the source media.
enum AppError: LocalizedError, Equatable {
    case cloudOriginalUnavailable
    case unsupportedMedia
    case insufficientDiskSpace(required: Int64, available: Int64)
    case diskFull
    case exportSessionUnavailable
    case cancelled
    case interrupted
    case targetSizeUnreachable
    case outputValidationFailed
    case photosAccessDenied
    case photosSaveFailed
    case importFailed
    case exportFailed

    var errorDescription: String? {
        switch self {
        case .cloudOriginalUnavailable:
            String(localized: "The original video could not be downloaded. Check your connection and that the video is available in Photos, then try again.")
        case .unsupportedMedia:
            String(localized: "This video can't be compressed with the selected settings. Try another preset or another video.")
        case let .insufficientDiskSpace(required, available):
            String(localized: "Not enough free storage. About \(Format.bytes(required)) is needed but only \(Format.bytes(available)) is available. Free up space and try again.")
        case .diskFull:
            String(localized: "The device ran out of storage during compression. Free up space and try again.")
        case .exportSessionUnavailable:
            String(localized: "Compression isn't available for this video on this device.")
        case .cancelled:
            String(localized: "Compression was cancelled. Your original video is untouched.")
        case .interrupted:
            String(localized: "Compression was interrupted because the app left the foreground. Keep the app open and try again. Your original video is untouched.")
        case .targetSizeUnreachable:
            String(localized: "This video can't be made small enough for the chosen size. Choose a larger size or trim the video.")
        case .outputValidationFailed:
            String(localized: "The compressed video could not be verified, so it was discarded. Your original video is untouched.")
        case .photosAccessDenied:
            String(localized: "Photos access is needed to save the video. Allow “Add Photos Only” access in Settings, or use Save to Files instead.")
        case .photosSaveFailed:
            String(localized: "The video could not be saved to Photos. Try Save to Files instead.")
        case .importFailed:
            String(localized: "The selected video could not be opened.")
        case .exportFailed:
            String(localized: "Compression failed unexpectedly. Your original video is untouched. Please try again.")
        }
    }
}
