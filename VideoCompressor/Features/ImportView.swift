import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    let viewModel: CompressionViewModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showsFileImporter = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "film.stack")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Shrink a video")
                    .font(.title.bold())
                Text("Pick a video, choose a size, and share it. Compression happens on your device, and your video is never uploaded.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            VStack(spacing: 12) {
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: CompressionViewModel.maxBatchSize,
                    matching: .videos,
                    photoLibrary: .shared()
                ) {
                    Label("Choose from Photos", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    showsFileImporter = true
                } label: {
                    Label("Choose from Files", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Text("Select several videos to compress them in one batch (Pro).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: 520)
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            viewModel.importPhotosItems(items)
            pickerItems = []
        }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.movie], allowsMultipleSelection: true) { selection in
            viewModel.importFiles(selection)
        }
    }
}
