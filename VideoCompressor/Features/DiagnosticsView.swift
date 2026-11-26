import SwiftUI

/// Shows how far the size model was from real exports. Only coarse numbers are stored.
struct DiagnosticsView: View {
    let store: CalibrationStore

    @Environment(\.dismiss) private var dismiss
    @State private var samples: [CalibrationSample] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("The app compares each preset's estimated size with the real result and gradually corrects its estimates. Nothing here includes video names, locations, or content, and nothing is uploaded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if samples.isEmpty {
                    Section { Text("No exports recorded yet.") }
                } else {
                    Section("Recent exports") {
                        ForEach(samples.reversed()) { sample in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(sample.preset) · \(sample.width) × \(sample.height) · \(sample.durationSeconds) s")
                                    .font(.subheadline)
                                Text("\(Format.bytes(sample.rawEstimateBytes)) → \(Format.bytes(sample.actualBytes)) (×\(sample.ratio.formatted(.number.precision(.fractionLength(2)))))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Section {
                        ShareLink(item: store.report()) {
                            Label("Share Data", systemImage: "square.and.arrow.up")
                        }
                        Button("Reset Estimate Corrections", role: .destructive) {
                            store.reset()
                            samples = store.samples
                        }
                    }
                }
            }
            .navigationTitle("Estimate Accuracy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .onAppear { samples = store.samples }
        }
    }
}
