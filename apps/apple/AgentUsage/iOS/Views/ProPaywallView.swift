//
//  ProPaywallView.swift
//  AgentUsage
//
//  Opened from Settings, a locked widget (agentusage://pro), the pin menu, the
//  Pin at Limit footer and a locked Mac in Spend's "Usage from" picker. Never
//  shown at launch.
//

#if os(iOS)
import AgentUsageKit
import StoreKit
import SwiftUI

enum ProPalette {
    static let decoration = AgentUsageColors.proHighlight

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? decoration : AgentUsageColors.proAction
    }

    static func highlight(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? AgentUsageColors.iconGraphite : AgentUsageColors.iconIce
    }
}

struct ProPaywallView: View {
    @Environment(\.colorScheme) private var colorScheme
    let source: PaywallSource
    @Environment(ProStore.self) private var proStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var restoreMessage: String?
    @State private var contentWidth: CGFloat = 0

    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    /// At accessibility text sizes a pinned bar would cover most of the sheet,
    /// so the purchase area joins the scrolling content instead.
    private var pinsPurchase: Bool { !dynamicTypeSize.isAccessibilitySize }

    /// Two columns only when each row keeps a comfortable measure: the iPad
    /// sheet and landscape iPhone, never portrait iPhone.
    private var usesTwoColumns: Bool {
        contentWidth >= 440 && !dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    ShowcaseHero()
                        .padding(.horizontal, -24)
                    header
                    features
                    if !pinsPurchase {
                        PurchasePanel()
                    }
                    footer
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: 520)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width - 48
                } action: { width in
                    contentWidth = width
                }
                .frame(maxWidth: .infinity)
            }
            .background(alignment: .top) {
                LinearGradient(colors: [ProPalette.decoration.opacity(0.28), ProPalette.highlight(colorScheme).opacity(0.5), .clear],
                               startPoint: .topLeading, endPoint: .bottom)
                    .frame(height: 360)
                    .ignoresSafeArea()
            }
            .modifier(PinnedPurchaseBar(isPinned: pinsPurchase))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
                }
            }
        }
        .tint(ProPalette.accent(colorScheme))
        .onAppear { Analytics.capture(.paywallViewed, ["source": source.rawValue]) }
        .onChange(of: proStore.isUnlocked) { _, unlocked in
            if unlocked { dismiss() }
        }
        .alert("Restore Purchases", isPresented: restoreMessageBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreMessage ?? "")
        }
    }

    @ViewBuilder
    private var closeButton: some View {
        if #available(iOS 26, *) {
            Button(role: .close) { dismiss() }
        } else {
            Button("Close", systemImage: "xmark") { dismiss() }
        }
    }

    // MARK: - Header

    private var headline: LocalizedStringKey {
        switch source {
        case .settings, .lockedWidget: "See your limits at a glance."
        case .pinAtLimit: "Watch the countdown to your next reset."
        case .pinMenu: "Keep a limit on your Lock Screen."
        case .usageSource: "Compare usage across your Macs."
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("Agent Usage Pro")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(headline)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Features

    private var features: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading),
                                 count: usesTwoColumns ? 2 : 1), spacing: 18) {
            ForEach(ProFeature.all) { feature in
                FeatureRow(feature: feature)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 12) {
            Button {
                Task { restoreMessage = await proStore.restore() }
            } label: {
                HStack(spacing: 8) {
                    Text("Restore Purchases")
                    if proStore.isRestoring {
                        ProgressView()
                    }
                }
            }
            .disabled(proStore.isRestoring)

            HStack(spacing: 16) {
                Link("Terms of Use", destination: Self.termsURL)
                Link("Privacy Policy", destination: Constants.privacyPolicyURL)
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

// MARK: - Hero

/// Fixed-size sample artwork scales as a unit in narrow sheets.
private struct ShowcaseHero: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(0..<3) { index in
                    Circle()
                        .stroke(ProPalette.decoration.opacity(0.24), lineWidth: 1)
                        .frame(width: 200 + CGFloat(index) * 58)
                }

                MiniHomeWidget(colorScheme: colorScheme)
                    .frame(width: 150, height: 150)
                    .rotationEffect(.degrees(-7))
                    .offset(x: -80, y: -14)

                MiniLiveActivity()
                    .frame(width: 196)
                    .overlay {
                        RoundedRectangle(cornerRadius: 22)
                            .strokeBorder(.white.opacity(0.25))
                    }
                    .shadow(color: AgentUsageColors.iconGraphite.opacity(0.22), radius: 15, y: 9)
                    .rotationEffect(.degrees(5))
                    .offset(x: 60, y: 26)
            }
            .frame(width: 360, height: 200)
            .scaleEffect(min(1, proxy.size.width / 360))
            .frame(maxWidth: .infinity)
        }
        .frame(height: 200)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample Home Screen widget and Live Activity showing usage for two providers.")
        .accessibilityAddTraits(.isImage)
    }
}

/// A pinned window as a Live Activity banner, on the glance surface used by
/// the real banner. Status colour always travels with its glyph and words.
private struct MiniLiveActivity: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                ProviderIcon(.codex, size: 12)
                Text("Codex")
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("91%")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("Current session")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Gauge(value: 0.91) { Text("Usage") }
                .gaugeStyle(UsageBarGaugeStyle(tint: Pace.runsOutEarly.tint))

            Label(Pace.runsOutEarly.label, systemImage: Pace.runsOutEarly.symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Pace.runsOutEarly.tint)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AgentUsageColors.widgetSurface, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

/// systemSmall: provider, window, the percent as the hero, the bar, then the
/// status and reset lines. Mirrors `SmallWidgetView`.
private struct MiniHomeWidget: View {
    let colorScheme: ColorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                ProviderIcon(.claude, size: 13)
                Text("Claude")
            }
            .font(.system(size: 13, weight: .semibold))

            Text("Current session")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Text("42%")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
                .padding(.top, 1)

            Gauge(value: 0.42) { Text("Usage") }
                .gaugeStyle(UsageBarGaugeStyle(tint: Pace.onTrack.tint))
                .padding(.top, 4)

            Spacer(minLength: 4)

            Label(Pace.onTrack.label, systemImage: Pace.onTrack.symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Pace.onTrack.tint)
                .lineLimit(1)
            Text("Resets 4:52 pm")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.top, 1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AgentUsageColors.widgetSurface, in: .rect(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(colorScheme == .dark ? 0.12 : 0.6), lineWidth: 0.5)
        }
        .environment(\.colorScheme, colorScheme)
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.16), radius: 18, y: 10)
    }
}

// MARK: - Features

private struct ProFeature: Identifiable {
    let title: String
    let detail: String
    let systemImage: String

    var id: String { title }

    static let all: [ProFeature] = [
        ProFeature(title: "Home & Lock Screen widgets", detail: "Check usage and reset times without opening the app.", systemImage: "square.grid.2x2.fill"),
        ProFeature(title: "Live Activities", detail: "Pin a usage window to your Lock Screen until it resets.", systemImage: "pin.fill"),
        ProFeature(title: "Pin at Limit", detail: "Automatically pin the countdown when you hit a 5-hour limit.", systemImage: "bell.badge.fill"),
        ProFeature(title: "All your Macs", detail: "Compare spend and effort by Mac or see combined totals.", systemImage: "desktopcomputer"),
    ]
}

private struct FeatureRow: View {
    let feature: ProFeature
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .headline) private var tileSize: CGFloat = 36

    private var glyphColor: Color {
        ProPalette.accent(colorScheme)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: feature.systemImage)
                .font(.headline)
                .foregroundStyle(glyphColor)
                .frame(width: tileSize, height: tileSize)
                .background(
                    glyphColor.opacity(0.12),
                    in: .rect(cornerRadius: 10, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                    .font(.headline)
                Text(feature.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Purchase

private struct PurchasePanel: View {
    @Environment(ProStore.self) private var proStore
    @State private var purchaseMessage: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 8) {
            ProductView(id: ProStore.productID)
                .productViewStyle(ProPurchaseStyle { attempt += 1 })
                .id(attempt)
                .onInAppPurchaseCompletion { _, result in
                    purchaseMessage = await proStore.completePurchase(result)
                }
                .alert("Agent Usage Pro", isPresented: Binding(
                    get: { purchaseMessage != nil },
                    set: { if !$0 { purchaseMessage = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(purchaseMessage ?? "")
                }

            Text("One-time purchase for iPhone and iPad. No subscription.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ProPurchaseStyle: ProductViewStyle {
    let retry: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        switch configuration.state {
        case .success(let product):
            PurchaseButton(price: product.displayPrice) { configuration.purchase() }
                .disabled(configuration.hasCurrentEntitlement)
        case .loading:
            ProgressView("Loading price…")
        case .unavailable, .failure:
            VStack {
                Text("Price unavailable").foregroundStyle(.secondary)
                Button("Try Again", action: retry)
            }
        @unknown default:
            Button("Try Again", action: retry)
        }
    }
}

private struct PurchaseButton: View {
    let price: String
    let purchase: () -> Void

    var body: some View {
        Group {
            if #available(iOS 26, *) {
                button.buttonStyle(.glassProminent)
            } else {
                button.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .tint(AgentUsageColors.proAction)
    }

    private var button: some View {
        Button(action: purchase) {
            Text("Unlock Pro · \(price)")
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 28)
        }
    }
}

/// Pins the purchase panel to the bottom of the sheet, so the price is on
/// screen beside the hero, over a bar material so the features scrolling
/// beneath never show through the price.
private struct PinnedPurchaseBar: ViewModifier {
    let isPinned: Bool

    func body(content: Content) -> some View {
        if isPinned {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                bar
                    .background(.bar, ignoresSafeAreaEdges: .bottom)
                    .overlay(alignment: .top) { Divider() }
            }
        } else {
            content
        }
    }

    private var bar: some View {
        PurchasePanel()
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
    }
}

#Preview {
    ProPaywallView(source: .settings)
        .environment(ProStore())
}

#Preview("Dark") {
    ProPaywallView(source: .usageSource)
        .environment(ProStore())
        .preferredColorScheme(.dark)
}
#endif
