import AVFoundation
import Foundation
import Photos

/// App-controlled temporary storage plus Photos hand-off. Never touches source media
/// except for temporary copies it created itself.
struct OutputRepository: Sendable {
    static let shared = OutputRepository()

    private var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("VideoCompressor", isDirectory: true)
    }

    private var inputsDirectory: URL { root.appendingPathComponent("Inputs", isDirectory: true) }
    private var outputsDirectory: URL { root.appendingPathComponent("Outputs", isDirectory: true) }

    func makeInputURL(fileExtension: String) -> URL {
        makeURL(in: inputsDirectory, prefix: "Source", fileExtension: fileExtension)
    }

    func makeOutputURL(fileExtension: String) -> URL {
        makeURL(in: outputsDirectory, prefix: "Compressed", fileExtension: fileExtension)
    }

    private func makeURL(in directory: URL, prefix: String, fileExtension: String) -> URL {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ext = fileExtension.isEmpty ? "mov" : fileExtension
        let token = UUID().uuidString.prefix(8)
        return directory.appendingPathComponent("\(prefix)-\(token).\(ext)")
    }

    /// Removes a file only if app-controlled temporary storage owns it.
    func remove(_ url: URL?) {
        guard let url, isOwned(url) else { return }
        try? FileManager.default.removeItem(at: url)
        // AVAssetWriter stages data in "<name>.sb-…" files that can outlive a cancelled write.
        let directory = url.deletingLastPathComponent()
        let staged = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in staged where name.hasPrefix(url.lastPathComponent + ".sb-") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    func isOwned(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/")
    }

    /// Bounded retention: drop leftovers from earlier launches or interrupted sessions.
    func purgeStaleFiles(olderThan age: TimeInterval = 24 * 60 * 60) {
        let cutoff = Date().addingTimeInterval(-age)
        for directory in [inputsDirectory, outputsDirectory] {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey]
            )) ?? []
            for file in files {
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if modified == nil || modified! < cutoff {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
    }

    func fileSize(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    func availableCapacity() -> Int64? {
        let values = try? FileManager.default.temporaryDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Requires the estimated worst case plus a 10% / 50 MB safety margin.
    func ensureCapacity(for estimatedBytes: Int64) throws {
        let required = estimatedBytes + max(estimatedBytes / 10, 50_000_000)
        guard let available = availableCapacity() else { return }
        if available < required {
            throw AppError.insufficientDiskSpace(required: required, available: available)
        }
    }

    /// Requests add-only access, which is the least privilege needed to save.
    func saveToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw AppError.photosAccessDenied
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
        } catch {
            throw AppError.photosSaveFailed
        }
    }
}
