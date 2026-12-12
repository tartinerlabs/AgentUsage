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

struct ProPaywallView: View {
    @Environment(ProStore.self) private var proStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var restoreMessage: String?
    @State private var contentWidth: CGFloat = 0

    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private static let privacyURL = URL(string: "https://agent-usage-web.vercel.app/privacy")!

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
                VStack(spacing: 32) {
                    ShowcaseHero()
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
            .background { ShowcaseBackground() }
            .modifier(PinnedPurchaseBar(isPinned: pinsPurchase))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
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

    @ViewBuilder
    private var closeButton: some View {
        if #available(iOS 26, *) {
            Button(role: .close) { dismiss() }
        } else {
            Button("Close") { dismiss() }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 10) {
            Text("Agent Usage Pro")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(1.2)

            Text("Your limits,\nat a glance.")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)

            Text("Usage on your Home Screen and Lock Screen, on every iPhone and iPad with your Apple Account.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Features

    private var features: some View {
        Group {
            if usesTwoColumns {
                Grid(alignment: .topLeading, horizontalSpacing: 24, verticalSpacing: 20) {
                    GridRow {
                        FeatureRow(feature: ProFeature.all[0])
                        FeatureRow(feature: ProFeature.all[1])
                    }
                    GridRow {
                        FeatureRow(feature: ProFeature.all[2])
                        FeatureRow(feature: ProFeature.all[3])
                    }
                    GridRow {
                        FeatureRow(feature: ProFeature.all[4])
                            .gridCellColumns(2)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(ProFeature.all) { feature in
                        FeatureRow(feature: feature)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

// MARK: - Background

/// A soft Pacific Blue wash behind the hero that fades into the system
/// background, so the lower half of the sheet reads as a normal page.
private struct ShowcaseBackground: View {
    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemBackground)
            LinearGradient(
                colors: [
                    AgentUsageColors.iconPacificBlue.opacity(0.42),
                    AgentUsageColors.iconPacificBlue.opacity(0.12),
                    .clear,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 560)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Hero

/// The product, not a list: a Lock Screen with an inline widget, a rectangular
/// widget and a pinned Live Activity, and a small Home Screen widget in front.
/// All of it is illustrative sample data, drawn at a fixed size like a
/// screenshot, and read to VoiceOver as one description. It settles in once
/// with a spring and then holds still.
private struct ShowcaseHero: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var hasSettled = false

    private static let width: CGFloat = 320
    private static let height: CGFloat = 344
    private static let lockScreenWidth: CGFloat = 216
    private static let widgetSize: CGFloat = 146

    var body: some View {
        ZStack(alignment: .topLeading) {
            MiniLockScreen()
                .frame(width: Self.lockScreenWidth, height: 336)
                .opacity(hasSettled ? 1 : 0)
                .offset(y: hasSettled ? 0 : 16)

            // The Home Screen widget follows the system appearance; the Lock
            // Screen is always dark, as it is on a device.
            MiniHomeWidget(colorScheme: colorScheme)
                .frame(width: Self.widgetSize, height: Self.widgetSize)
                .rotationEffect(.degrees(hasSettled ? 4 : 0))
                .offset(x: Self.width - Self.widgetSize - 2, y: hasSettled ? 150 : 180)
                .opacity(hasSettled ? 1 : 0)
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        // Sample text is part of the illustration; it keeps its size so the
        // composition holds together. The real text below follows Dynamic Type.
        .dynamicTypeSize(.large)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of Pro: a Home Screen widget, Lock Screen widgets and a usage window pinned to the Lock Screen as a Live Activity.")
        .accessibilityAddTraits(.isImage)
        .onAppear {
            guard !hasSettled else { return }
            if reduceMotion {
                hasSettled = true
            } else {
                withAnimation(.spring(duration: 0.8, bounce: 0.25).delay(0.15)) {
                    hasSettled = true
                }
            }
        }
    }
}

/// A Lock Screen in miniature on a Pacific Blue to graphite wallpaper. The
/// widgets draw in the Lock Screen's single vibrant colour (white), as the
/// real accessories do; hue appears only in the Live Activity.
private struct MiniLockScreen: View {
    var body: some View {
        VStack(spacing: 0) {
            // accessoryInline: sits above the clock.
            Text("\(Image(systemName: Pace.onTrack.symbol)) Claude 42% · lasts to reset")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 14)
                .padding(.top, 22)

            Text("9:41")
                .font(.system(size: 60, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.92))
                .padding(.top, 2)

            // The trailing inset keeps the percent clear of the Home Screen
            // widget that overlaps the Lock Screen's right edge.
            MiniRectangularWidget()
                .padding(.leading, 20)
                .padding(.trailing, 56)
                .padding(.top, 4)

            Spacer(minLength: 0)

            MiniLiveActivity()
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(
                colors: [AgentUsageColors.iconPacificBlue, AgentUsageColors.iconGraphite],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .clipShape(.rect(cornerRadius: 34, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
    }
}

/// accessoryRectangular: title, a capacity bar with the percent, and a status
/// line led by its glyph. Stock `accessoryLinearCapacity` gauge.
private struct MiniRectangularWidget: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Codex · Weekly")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)

            HStack(spacing: 6) {
                Gauge(value: 0.68) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(.white)
                Text("68%")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .fixedSize()
            }

            HStack(spacing: 3) {
                Image(systemName: Pace.runsOutEarly.symbol)
                    .imageScale(.small)
                Text(Pace.runsOutEarly.label)
            }
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.9))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A pinned window as a Live Activity banner, on the glance surface used by
/// the real banner. Status colour always travels with its glyph and words.
private struct MiniLiveActivity: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                ProviderIcon(.claude, size: 12)
                Text("Claude")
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
        .padding(10)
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
            // Separates the widget from the dark Lock Screen behind it.
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(colorScheme == .dark ? 0.12 : 0), lineWidth: 0.5)
        }
        .environment(\.colorScheme, colorScheme)
        .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
    }
}

// MARK: - Features

private struct ProFeature: Identifiable {
    let title: String
    let detail: String
    let systemImage: String

    var id: String { title }

    static let all: [ProFeature] = [
        ProFeature(title: "Home Screen widgets", detail: "Small, medium and large, for any provider.", systemImage: "square.grid.2x2.fill"),
        ProFeature(title: "Lock Screen widgets", detail: "Circular, rectangular and inline.", systemImage: "lock.iphone"),
        ProFeature(title: "Pin to Lock Screen", detail: "Follow a window as a Live Activity until it resets.", systemImage: "pin.fill"),
        ProFeature(title: "Pin at Limit", detail: "Pins a 5-hour window automatically when it runs out.", systemImage: "bell.badge.fill"),
        ProFeature(title: "Every Mac", detail: "Spend, effort and Year in review from each of your Macs, or all of them combined.", systemImage: "desktopcomputer"),
    ]
}

/// A tinted symbol tile beside the title and detail, like a Settings row
/// without the list chrome.
private struct FeatureRow: View {
    let feature: ProFeature
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .headline) private var tileSize: CGFloat = 36

    /// Pacific Blue is light; darken it in light appearance so the glyph keeps
    /// 3:1 contrast against its tile.
    private var glyphColor: Color {
        colorScheme == .dark
            ? AgentUsageColors.iconPacificBlue
            : AgentUsageColors.iconPacificBlue.mix(with: .black, by: 0.3)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: feature.systemImage)
                .font(.headline)
                .foregroundStyle(glyphColor)
                .frame(width: tileSize, height: tileSize)
                .background(
                    AgentUsageColors.iconPacificBlue.opacity(colorScheme == .dark ? 0.22 : 0.16),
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

/// StoreKit's own product view, which shows the localised price, runs the
/// purchase sheet and hands the transaction to `Transaction.updates`, with
/// the one-time terms under it.
private struct PurchasePanel: View {
    var body: some View {
        VStack(spacing: 8) {
            ProductView(id: ProStore.productID) {
                Image("AgentUsageMark")
                    .resizable()
                    .scaledToFit()
                    .accessibilityHidden(true)
            }
            .productViewStyle(.compact)
            .padding(14)
            .modifier(ProductCardBackground())

            Text("One-time purchase, not a subscription.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Liquid Glass on iOS 26 and later; a material card before that.
private struct ProductCardBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
        } else {
            content
                .background(.regularMaterial, in: .rect(cornerRadius: 22, style: .continuous))
        }
    }
}

/// Pins the purchase panel to the bottom of the sheet, so the price is on
/// screen beside the hero. iOS 26 uses `safeAreaBar`, which adds the system
/// scroll-edge effect; earlier releases use `safeAreaInset` over a bar
/// material with a hairline divider.
private struct PinnedPurchaseBar: ViewModifier {
    let isPinned: Bool

    func body(content: Content) -> some View {
        if !isPinned {
            content
        } else if #available(iOS 26, *) {
            content.safeAreaBar(edge: .bottom) { bar }
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                bar
                    .background(.bar, ignoresSafeAreaEdges: .bottom)
                    .overlay(alignment: .top) { Divider() }
            }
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
    ProPaywallView()
        .environment(ProStore())
}
#endif
