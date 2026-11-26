import SwiftUI

struct ConfigureView: View {
    @Bindable var viewModel: CompressionViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if viewModel.isBatch {
                    batchSummary
                } else if let item = viewModel.items.first {
                    SingleSourceSummary(item: item)
                    if viewModel.canTrim {
                        TrimSection(viewModel: viewModel, duration: item.asset.duration)
                    }
                }
                modePicker
                switch viewModel.modeKind {
                case .preset: presetList
                case .targetSize: TargetSizeSection(viewModel: viewModel)
                }
                Text("Sizes are estimates. The actual file depends on the video's content. Compression runs on this device and never uploads your video.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { bottomBar }
    }

    // MARK: Sections

    private var batchSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(viewModel.items.count) videos")
                .font(.headline)
            ForEach(viewModel.items) { item in
                HStack(spacing: 12) {
                    Thumbnail(image: item.thumbnail)
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Format.bytes(item.asset.fileSize)) · \(Format.duration(item.asset.duration))")
                            .font(.subheadline)
                        Text("\(Format.dimensions(item.asset.pixelSize)) · \(item.asset.codec)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .accessibilityElement(children: .combine)
            }
            Text("The same settings are applied to every video.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var modePicker: some View {
        Picker("Mode", selection: $viewModel.modeKind) {
            Text("Presets").tag(CompressionViewModel.ModeKind.preset)
            Text("Target size").tag(CompressionViewModel.ModeKind.targetSize)
        }
        .pickerStyle(.segmented)
    }

    private var presetList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a size")
                .font(.headline)
            ForEach(viewModel.availablePresets) { preset in
                PresetRow(
                    preset: preset,
                    estimatedBytes: viewModel.totalPresetEstimate(preset),
                    isSelected: preset == viewModel.selectedPreset
                ) {
                    viewModel.selectedPreset = preset
                }
            }
            if !viewModel.isBatch, let item = viewModel.items.first,
               !viewModel.presetEstimate(item, viewModel.selectedPreset).likelySavesSpace {
                Label("This preset may not make this video much smaller.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if !viewModel.entitlements.isPro {
                Text("Free exports left today: \(viewModel.entitlements.freeExportsRemaining) of \(EntitlementService.freeDailyLimit)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                viewModel.startCompression()
            } label: {
                HStack {
                    if viewModel.needsPro && !viewModel.entitlements.isPro {
                        Image(systemName: "lock.fill")
                    }
                    if viewModel.isBatch {
                        Text("Compress \(viewModel.items.count) Videos")
                    } else {
                        Text("Compress")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button("Choose Different Videos", role: .cancel) {
                viewModel.reset()
            }
            .font(.subheadline)
        }
        .padding()
        .background(.bar)
    }
}

// MARK: - Source summary

private struct SingleSourceSummary: View {
    let item: VideoItem

    var body: some View {
        let asset = item.asset
        VStack(alignment: .leading, spacing: 12) {
            if let thumbnail = item.thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 200)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Preview of the selected video")
            }
            Text("Original")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Size", Format.bytes(asset.fileSize))
                row("Duration", Format.duration(asset.duration))
                row("Resolution", Format.dimensions(asset.pixelSize))
                row("Format", asset.codec + (asset.isHDR ? " · HDR" : ""))
                row("Audio", asset.hasAudio ? String(localized: "Included") : String(localized: "None"))
            }
            if asset.isHDR {
                Label("HDR is kept when using Target size; presets may convert HDR to standard dynamic range.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value)
        }
        .font(.subheadline)
    }
}

struct Thumbnail: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color(.secondarySystemBackground)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}

// MARK: - Trim

private struct TrimSection: View {
    @Bindable var viewModel: CompressionViewModel
    let duration: TimeInterval
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                slider(
                    "Start", value: Binding(get: { viewModel.trimStart }, set: { viewModel.setTrimStart($0) })
                )
                slider(
                    "End", value: Binding(get: { viewModel.trimEnd }, set: { viewModel.setTrimEnd($0) })
                )
                HStack {
                    Text("Length: \(Format.duration(viewModel.trimEnd - viewModel.trimStart))")
                        .font(.subheadline.monospacedDigit())
                    Spacer()
                    Button("Reset") { viewModel.resetTrim() }
                        .disabled(viewModel.trimRange == nil)
                }
            }
            .padding(.top, 8)
        } label: {
            HStack {
                Label("Trim", systemImage: "scissors").font(.headline)
                if viewModel.trimRange != nil {
                    Spacer()
                    Text(Format.duration(viewModel.trimEnd - viewModel.trimStart))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func slider(_ title: LocalizedStringKey, value: Binding<TimeInterval>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(Format.preciseDuration(value.wrappedValue)).font(.subheadline.monospacedDigit())
            }
            Slider(value: value, in: 0...duration)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Format.preciseDuration(value.wrappedValue))
        }
    }
}

// MARK: - Presets

private struct PresetRow: View {
    let preset: CompressionPreset
    let estimatedBytes: Int64
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: preset.systemImage)
                    .font(.title3)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.title).font(.headline)
                    Text(preset.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("About \(Format.bytes(estimatedBytes)) · \(preset.codec.displayName)")
                        .font(.caption.weight(.medium))
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
            }
            .padding(12)
            .background(SelectionBackground(isSelected: isSelected))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SelectionBackground: View {
    let isSelected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color(.secondarySystemBackground))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2)
            )
    }
}

// MARK: - Target size

private struct TargetSizeSection: View {
    @Bindable var viewModel: CompressionViewModel
    @FocusState private var fieldFocused: Bool

    private let quickSizesMB: [Double] = [10, 25, 50, 100]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(viewModel.isBatch ? "Fit each video under" : "Fit under")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                ForEach(quickSizesMB, id: \.self) { megabytes in
                    chip(megabytes)
                }
            }

            HStack {
                Text("Custom")
                Spacer()
                TextField("Size", value: $viewModel.targetMB, format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 100)
                    .textFieldStyle(.roundedBorder)
                    .focused($fieldFocused)
                Text("MB")
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { fieldFocused = false }
                }
            }

            planSummary
        }
    }

    private func chip(_ megabytes: Double) -> some View {
        let isSelected = viewModel.targetMB == megabytes
        return Button {
            viewModel.targetMB = megabytes
            fieldFocused = false
        } label: {
            VStack(spacing: 2) {
                Text(Format.bytes(Int64(megabytes * 1_000_000))).font(.headline)
                if megabytes == 25 {
                    Text("Email limit").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 4)
            .background(SelectionBackground(isSelected: isSelected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var planSummary: some View {
        if let plan = viewModel.worstTargetPlan {
            VStack(alignment: .leading, spacing: 6) {
                if plan.feasibility == .tooSmall {
                    Label("This is too small for the video's length. Choose a larger size or trim the video.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                } else {
                    Text("Up to \(Format.dimensions(plan.outputSize)) · \(plan.codec.displayName)")
                    HStack(spacing: 6) {
                        Text("Expected quality:")
                        Text(plan.quality.title).foregroundStyle(plan.quality.color).bold()
                    }
                    if plan.feasibility == .alreadySmaller {
                        Label("This video is already close to that size.", systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("The result is aimed to be under this size, and may come out smaller.")
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
    }
}

private extension TargetPlan.Quality {
    var title: String {
        switch self {
        case .good: String(localized: "Good")
        case .fair: String(localized: "Fair")
        case .low: String(localized: "Low")
        }
    }

    var color: Color {
        switch self {
        case .good: .green
        case .fair: .orange
        case .low: .red
        }
    }
}
