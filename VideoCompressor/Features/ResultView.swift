import AVKit
import SwiftUI

struct ResultView: View {
    @Bindable var viewModel: CompressionViewModel
    @State private var player: AVPlayer?
    @State private var showsFileExporter = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !viewModel.isBatch, let item = viewModel.items.first, let result = item.result {
                    SingleResult(item: item, result: result, player: player)
                } else {
                    BatchResult(items: viewModel.items)
                }
                actions
                if let message = viewModel.statusMessage {
                    Label(String(localized: message), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if !viewModel.isBatch, let url = viewModel.results.first?.outputURL {
                player = AVPlayer(url: url)
            }
        }
        .onDisappear { player?.pause() }
        .fileExporter(
            isPresented: $showsFileExporter,
            items: viewModel.exportItems,
            contentTypes: [.movie]
        ) { outcome in
            viewModel.filesExportFinished(outcome)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                viewModel.saveToPhotos()
            } label: {
                Label("Save to Photos", systemImage: "photo.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                showsFileExporter = true
            } label: {
                Label("Save to Files", systemImage: "folder.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            ShareLink(items: viewModel.exportItems, preview: { _ in SharePreview("Compressed Video") }) {
                Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            HStack {
                Button("Try Other Settings") { viewModel.compressAgain() }
                Spacer()
                Button("Done", role: .destructive) { viewModel.reset() }
            }
            .font(.subheadline)
            .padding(.top, 4)
        }
        .controlSize(.large)
    }
}

private struct SingleResult: View {
    let item: VideoItem
    let result: CompressionResult
    let player: AVPlayer?

    var body: some View {
        VStack(spacing: 20) {
            VideoPlayer(player: player)
                .aspectRatio(result.pixelSize.width / max(result.pixelSize.height, 1), contentMode: .fit)
                .frame(maxHeight: 320)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(spacing: 12) {
                SavingsHeadline(savedBytes: result.savedBytes, savedFraction: result.savedFraction)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { cards }
                    VStack(spacing: 12) { cards }
                }
            }
        }
    }

    @ViewBuilder
    private var cards: some View {
        ComparisonCard(
            title: "Before", bytes: result.sourceBytes,
            detail: Format.dimensions(item.asset.pixelSize) + " · " + item.asset.codec
        )
        Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
        ComparisonCard(
            title: "After", bytes: result.outputBytes,
            detail: Format.dimensions(result.pixelSize) + " · " + result.codec
        )
    }
}

private struct BatchResult: View {
    let items: [VideoItem]

    var body: some View {
        let done = items.compactMap(\.result)
        let saved = max(0, done.reduce(0) { $0 + $1.sourceBytes } - done.reduce(0) { $0 + $1.outputBytes })
        let source = done.reduce(0) { $0 + $1.sourceBytes }

        VStack(spacing: 16) {
            SavingsHeadline(savedBytes: saved, savedFraction: source > 0 ? Double(saved) / Double(source) : 0)
            Text("\(done.count) of \(items.count) videos compressed")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            VStack(spacing: 8) {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        Thumbnail(image: item.thumbnail).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            switch item.state {
                            case let .done(result):
                                Text("\(Format.bytes(result.sourceBytes)) → \(Format.bytes(result.outputBytes))")
                                    .font(.subheadline.weight(.medium))
                                Text(Format.dimensions(result.pixelSize))
                                    .font(.caption).foregroundStyle(.secondary)
                            case let .failed(error):
                                Text("Failed").font(.subheadline.weight(.medium)).foregroundStyle(.red)
                                Text(error.errorDescription ?? "")
                                    .font(.caption).foregroundStyle(.secondary)
                            default:
                                Text("Not processed").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct SavingsHeadline: View {
    let savedBytes: Int64
    let savedFraction: Double

    var body: some View {
        if savedBytes > 0 {
            Text("You saved \(Format.bytes(savedBytes)) (\(Format.percent(savedFraction)))")
                .font(.title3.bold())
                .multilineTextAlignment(.center)
        } else {
            VStack(spacing: 4) {
                Text("This video didn't get smaller").font(.title3.bold())
                Text("It was already efficiently compressed. Keep the original or try a smaller preset.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

private struct ComparisonCard: View {
    let title: LocalizedStringKey
    let bytes: Int64
    let detail: String

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Format.bytes(bytes)).font(.headline)
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        .accessibilityElement(children: .combine)
    }
}
