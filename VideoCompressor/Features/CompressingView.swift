import SwiftUI

struct CompressingView: View {
    let viewModel: CompressionViewModel

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            if viewModel.isBatch {
                Text("Video \(viewModel.currentIndex + 1) of \(viewModel.items.count)")
                    .font(.headline.monospacedDigit())
            }
            ProgressView(value: viewModel.isBatch ? viewModel.overallProgress : viewModel.progress)
                .progressViewStyle(.linear)
                .accessibilityLabel("Compression progress")
                .accessibilityValue(Format.percent(viewModel.isBatch ? viewModel.overallProgress : viewModel.progress))
            Text("Compressing… \(Format.percent(viewModel.isBatch ? viewModel.overallProgress : viewModel.progress))")
                .font(.headline)
                .monospacedDigit()
            if viewModel.isRefining {
                Text("Fine-tuning to fit your size…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text("Keep the app open until compression finishes. Longer videos take more time and battery.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button("Cancel", role: .destructive) {
                viewModel.cancelCompression()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: 520)
    }
}
