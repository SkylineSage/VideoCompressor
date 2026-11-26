import UIKit

/// One video moving through the import → compress → result pipeline.
struct VideoItem: Identifiable {
    enum State {
        case pending
        case compressing
        case done(CompressionResult)
        case failed(AppError)
    }

    let id = UUID()
    let asset: VideoAsset
    var thumbnail: UIImage?
    var state: State = .pending
    /// Temporary copy made by the app (Photos imports); deleted on release.
    let ownedURL: URL?
    /// Security-scoped Files URL kept open while the item is in use.
    let scopedURL: URL?

    var result: CompressionResult? {
        if case let .done(result) = state { return result }
        return nil
    }

    var failure: AppError? {
        if case let .failed(error) = state { return error }
        return nil
    }
}
