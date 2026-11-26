import CoreTransferable
import UniformTypeIdentifiers

/// Receives a video from `PhotosPicker` as a private temporary copy owned by the app.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let destination = OutputRepository.shared.makeInputURL(fileExtension: received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedMovie(url: destination)
        }
    }
}

/// Hands the compressed file to the share sheet and the Files exporter without loading it into memory.
struct ExportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .movie) { movie in
            SentTransferredFile(movie.url)
        }
    }
}
