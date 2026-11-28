import SwiftUI

struct RootView: View {
    @Bindable var viewModel: CompressionViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.phase {
                case .empty:
                    ImportView(viewModel: viewModel)
                case .loading:
                    LoadingView(viewModel: viewModel)
                case .ready:
                    ConfigureView(viewModel: viewModel)
                case .compressing:
                    CompressingView(viewModel: viewModel)
                case .completed:
                    ResultView(viewModel: viewModel)
                }
            }
            .navigationTitle("Video Compressor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showsSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.paywallReason = .upgrade
                    } label: {
                        if viewModel.entitlements.isPro {
                            Label("Pro", systemImage: "checkmark.seal.fill")
                        } else {
                            Label("Go Pro", systemImage: "crown")
                        }
                    }
                    .disabled(viewModel.phase == .compressing)
                }
            }
        }
        .task { await viewModel.entitlements.refresh() }
        .onChange(of: scenePhase) { _, newPhase in viewModel.scenePhaseChanged(newPhase) }
        .sheet(item: $viewModel.paywallReason, onDismiss: viewModel.paywallDismissed) { reason in
            PaywallView(reason: reason, entitlements: viewModel.entitlements)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(entitlements: viewModel.entitlements, calibration: viewModel.calibration)
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { viewModel.presentedError != nil },
                set: { if !$0 { viewModel.presentedError = nil } }
            ),
            presenting: viewModel.presentedError
        ) { error in
            if error == .photosAccessDenied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.errorDescription ?? "")
        }
    }
}

private struct LoadingView: View {
    let viewModel: CompressionViewModel

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Preparing video…")
                .foregroundStyle(.secondary)
            if viewModel.loadingTotal > 1 {
                Text("\(viewModel.loadingDone + 1) of \(viewModel.loadingTotal)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text("If the video is stored in iCloud, it is being downloaded first.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
