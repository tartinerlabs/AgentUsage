//
//  ProPaywallView.swift
//  AgentUsage
//
//  Opened from Settings, a locked widget (agentusage://pro), the pin menu, the
//  Pin at Limit footer and a locked Mac in Spend's "Usage from" picker. Never
//  shown at launch.
//

#if os(iOS)
import StoreKit
import SwiftUI

struct ProPaywallView: View {
    @Environment(ProStore.self) private var proStore
    @Environment(\.dismiss) private var dismiss
    @State private var restoreMessage: String?

    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private static let privacyURL = URL(string: "https://agent-usage-web.vercel.app/privacy")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    header
                    features
                    purchase
                    footer
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onChange(of: proStore.isUnlocked) { _, unlocked in
            if unlocked { dismiss() }
        }
        .alert("Restore Purchases", isPresented: restoreMessageBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreMessage ?? "")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Agent Usage Pro")
                .font(.largeTitle.bold())
            Text("Your usage on the Home Screen and Lock Screen. Pay once; it's yours on every iPhone and iPad with your Apple Account.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 16) {
            feature("Home Screen widgets", detail: "Small, medium and large, for any provider.", systemImage: "square.grid.2x2")
            feature("Lock Screen widgets", detail: "Circular, rectangular and inline.", systemImage: "lock.iphone")
            feature("Pin to Lock Screen", detail: "Follow a window as a Live Activity until it resets.", systemImage: "pin")
            feature("Pin at Limit", detail: "Pins a 5-hour window automatically when it runs out.", systemImage: "bell.badge")
            feature("Every Mac", detail: "Spend, effort and Year in review from each of your Macs, or all of them combined.", systemImage: "desktopcomputer")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func feature(_ title: String, detail: String, systemImage: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
                .frame(width: 28)
        }
        .accessibilityElement(children: .combine)
    }

    /// StoreKit's own product view: it shows the localised price, runs the
    /// purchase sheet and hands the transaction to `Transaction.updates`.
    private var purchase: some View {
        ProductView(id: ProStore.productID)
            .productViewStyle(.compact)
            .padding()
            .background(.fill.quinary, in: .rect(cornerRadius: 16))
    }

    private var footer: some View {
        VStack(spacing: 12) {
            Button {
                Task { restoreMessage = await proStore.restore() }
            } label: {
                if proStore.isRestoring {
                    ProgressView()
                } else {
                    Text("Restore Purchases")
                }
            }
            .disabled(proStore.isRestoring)

            HStack(spacing: 16) {
                Link("Terms of Use", destination: Self.termsURL)
                Link("Privacy Policy", destination: Self.privacyURL)
            }
            .font(.footnote)
        }
    }

    private var restoreMessageBinding: Binding<Bool> {
        Binding(
            get: { restoreMessage != nil },
            set: { isPresented in
                if !isPresented { restoreMessage = nil }
            }
        )
    }
}
#endif
