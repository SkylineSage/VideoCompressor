import SwiftUI

struct SettingsView: View {
    let entitlements: EntitlementService
    let calibration: CalibrationStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var includeEstimateData = true
    @State private var showsMailFailure = false
    @State private var showsPaywall = false
    @State private var showsManageSubscriptions = false
    @State private var restoreMessage: LocalizedStringResource?

    var body: some View {
        NavigationStack {
            List {
                proSection
                privacySection
                supportSection
                legalSection
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showsPaywall) {
                PaywallView(reason: .upgrade, entitlements: entitlements)
            }
            .manageSubscriptionsSheet(isPresented: $showsManageSubscriptions)
            .alert("No Mail App Available", isPresented: $showsMailFailure) {
                Button("Copy Email Address") { UIPasteboard.general.string = AppLinks.supportEmail }
                Button("OK", role: .cancel) {}
            } message: {
                Text("Write to \(AppLinks.supportEmail) from any mail app.")
            }
            .alert(
                restoreMessage.map { Text($0) } ?? Text(""),
                isPresented: Binding(get: { restoreMessage != nil }, set: { if !$0 { restoreMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    // MARK: Sections

    private var proSection: some View {
        Section("Pro") {
            if entitlements.isPro {
                Label("You're Pro", systemImage: "checkmark.seal.fill")
                Button("Manage Subscription") { showsManageSubscriptions = true }
            } else {
                Button {
                    showsPaywall = true
                } label: {
                    Label("Go Pro", systemImage: "crown")
                }
                Text("Free exports left today: \(entitlements.freeExportsRemaining) of \(EntitlementService.freeDailyLimit)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("Restore Purchases") { Task { await restore() } }
        }
    }

    private var privacySection: some View {
        Section {
            Label("Your videos never leave this device.", systemImage: "lock.shield")
            Label("No account, no ads, no tracking, and no analytics.", systemImage: "eye.slash")
        } header: {
            Text("Privacy")
        } footer: {
            Text("Videos are processed on this device. Temporary copies are deleted when you finish, and Photos access is requested only when you save a result.")
        }
    }

    private var supportSection: some View {
        Section {
            Button {
                sendFeedback()
            } label: {
                Label("Send Feedback", systemImage: "envelope")
            }
            Toggle("Include estimate accuracy data", isOn: $includeEstimateData)
            Link(destination: AppLinks.supportPage) {
                Label("Help & Support", systemImage: "questionmark.circle")
            }
            NavigationLink {
                DiagnosticsView(store: calibration)
            } label: {
                Label("Estimate Accuracy Data", systemImage: "chart.bar")
            }
        } header: {
            Text("Support")
        } footer: {
            Text("Feedback opens a prefilled email. It includes your device model, iOS version, and app version, never your videos.")
        }
    }

    private var legalSection: some View {
        Section("Legal") {
            Link("Privacy Policy", destination: AppLinks.privacyPolicy)
            Link("Terms of Use", destination: AppLinks.termsOfUse)
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: AppInfo.versionString)
        }
    }

    // MARK: Actions

    private func sendFeedback() {
        guard let url = FeedbackComposer.mailURL(includeEstimateData: includeEstimateData, calibration: calibration) else {
            showsMailFailure = true
            return
        }
        openURL(url) { accepted in
            if !accepted { showsMailFailure = true }
        }
    }

    private func restore() async {
        do {
            try await entitlements.restore()
            restoreMessage = entitlements.isPro
                ? "Purchases restored." : "No previous purchases were found."
        } catch {
            restoreMessage = "Purchases could not be restored. Please try again."
        }
    }
}
