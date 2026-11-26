import SwiftUI

@main
struct VideoCompressorApp: App {
    @State private var viewModel = CompressionViewModel()

    init() {
        OutputRepository.shared.purgeStaleFiles()
    }

    var body: some Scene {
        WindowGroup {
            RootView(viewModel: viewModel)
        }
    }
}
