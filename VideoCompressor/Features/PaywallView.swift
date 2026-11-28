import StoreKit
import SwiftUI

struct PaywallView: View {
    let reason: PaywallReason
    let entitlements: EntitlementService

    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var showsManageSubscriptions = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header
                    features
                    if entitlements.isPro {
                        proStatus
                    } else {
                        products
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                    Text("Compression always runs on your device. Subscriptions renew automatically until cancelled in your Apple ID settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 16) {
                        Link("Terms of Use", destination: AppLinks.termsOfUse)
                        Link("Privacy Policy", destination: AppLinks.privacyPolicy)
                    }
                    .font(.footnote)
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .manageSubscriptionsSheet(isPresented: $showsManageSubscriptions)
            .task { if entitlements.products.isEmpty { await entitlements.loadProducts() } }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "crown.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center)
            if let subtitle {
                Text(subtitle).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }

    private var title: LocalizedStringKey {
        if entitlements.isPro { return "You're Pro" }
        return switch reason {
        case .upgrade: "Video Compressor Pro"
        case .batch: "Compress many videos at once"
        case .targetSize: "Fit videos to any size"
        case .dailyLimit: "You've used today's free exports"
        }
    }

    private var subtitle: LocalizedStringKey? {
        if entitlements.isPro { return "Thank you for supporting Video Compressor." }
        return switch reason {
        case .upgrade: nil
        case .batch: "Batch compression is part of Pro."
        case .targetSize: "Choosing an exact size is part of Pro."
        case .dailyLimit: "Free exports reset tomorrow. Go Pro for unlimited exports."
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 12) {
            feature("infinity", "Unlimited exports")
            feature("square.stack.3d.up", "Batch compression for up to 10 videos")
            feature("scope", "Fit under any size, like 25 MB for email")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func feature(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint)
        }
    }

    @ViewBuilder
    private var products: some View {
        VStack(spacing: 12) {
            if entitlements.products.isEmpty {
                if entitlements.isLoadingProducts {
                    ProgressView()
                } else {
                    Text("Prices couldn't be loaded. Check your connection and try again.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Try Again") { Task { await entitlements.loadProducts() } }
                }
            }
            ForEach(entitlements.products, id: \.id) { product in
                Button {
                    Task { await buy(product) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(product.displayName).font(.headline)
                                if product.id == EntitlementService.ProductID.yearly {
                                    Text("Best value")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                                }
                            }
                            Text(periodDescription(product)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(product.displayPrice).font(.headline)
                    }
                    .padding(14)
                    .background(SelectionBackground(isSelected: product.id == EntitlementService.ProductID.yearly))
                }
                .buttonStyle(.plain)
                .disabled(entitlements.isPurchasing)
            }
            if entitlements.isPurchasing { ProgressView() }

            Button("Restore Purchases") { Task { await restore() } }
                .font(.subheadline)
                .disabled(entitlements.isPurchasing)
        }
    }

    private var proStatus: some View {
        Button("Manage Subscription") { showsManageSubscriptions = true }
            .buttonStyle(.bordered)
    }

    private func periodDescription(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return String(localized: "One-time purchase") }
        switch (period.unit, period.value) {
        case (.year, _): return String(localized: "Billed yearly")
        case (.month, _): return String(localized: "Billed monthly")
        default: return product.description
        }
    }

    private func buy(_ product: Product) async {
        message = nil
        do {
            if try await entitlements.purchase(product) { dismiss() }
        } catch {
            message = String(localized: "The purchase could not be completed. You have not been charged.")
        }
    }

    private func restore() async {
        message = nil
        do {
            try await entitlements.restore()
            if entitlements.isPro {
                dismiss()
            } else {
                message = String(localized: "No previous purchases were found.")
            }
        } catch {
            message = String(localized: "Purchases could not be restored. Please try again.")
        }
    }
}
