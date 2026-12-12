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
    let source: PaywallSource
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
            .modifier(PinnedPurchaseBar(isPinned: pinsPurchase))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
                }
            }
        }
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
            Button("Close") { dismiss() }
        }
    }

    // MARK: - Header

    @Environment(\.colorScheme) private var colorScheme

    /// Pacific Blue, darkened in light appearance so the accented headline
    /// words keep contrast on the pale background.
    private var accentInk: Color {
        colorScheme == .dark
            ? AgentUsageColors.iconPacificBlue
            : AgentUsageColors.iconPacificBlue.mix(with: .black, by: 0.3)
    }

    private var header: some View {
        VStack(spacing: 10) {
            Text("Agent Usage Pro")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(1.2)

            Text("Your limits,\n\(Text("at a glance.").foregroundStyle(accentInk))")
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

// MARK: - Wallpaper

/// The Lock Screen wallpaper, drawn from the app's own subject: one large
/// usage ring, like the ring in the app icon, on a deep blue ground. White
/// accessory widgets read on it as they do on a device.
private struct Wallpaper: View {
    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.20, green: 0.29, blue: 0.53), Color(red: 0.09, green: 0.12, blue: 0.25)],
            startPoint: .top,
            endPoint: .bottom
        )
        // An overlay, so the ring never changes the wallpaper's size. It
        // circles the clock, so the time reads as sitting inside the ring.
        .overlay(alignment: .top) {
            UsageRing(progress: 0.72, lineWidth: 18, tint: AgentUsageColors.iconPacificBlue)
                .frame(width: 176, height: 176)
                .offset(y: 26)
        }
        .clipped()
    }
}

/// A usage ring: a faint full track with a rounded arc over it.
private struct UsageRing: View {
    let progress: Double
    let lineWidth: CGFloat
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.06), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(tint.opacity(0.7), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Hero

/// The product, not a list: the widgets and a pinned Live Activity with
/// illustrative sample data, drawn at a fixed size like a screenshot and read
/// to VoiceOver as one description. It settles in once and then holds still.
private struct ShowcaseHero: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var hasSettled = false

    var body: some View {
        heroContent
            .frame(maxWidth: .infinity)
            // Sample text is part of the illustration; it keeps its size so the
            // composition holds together. The real text below follows Dynamic Type.
            .dynamicTypeSize(.large)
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

    /// An iPhone with a real bezel and Dynamic Island, cropped at the bottom
    /// so it fades into the page, with a Home Screen widget in front.
    private var heroContent: some View {
        ZStack(alignment: .topLeading) {
            MiniPhone()
                .frame(width: 236, height: 470)
                .frame(width: 236, height: 380, alignment: .top)
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .shadow(color: .black.opacity(0.22), radius: 24, y: 14)
                .offset(x: 12, y: hasSettled ? 0 : 20)
                .opacity(hasSettled ? 1 : 0)

            MiniHomeWidget(colorScheme: colorScheme)
                .frame(width: 150, height: 150)
                .rotationEffect(.degrees(hasSettled ? 5 : 0))
                .offset(x: 166, y: hasSettled ? 196 : 226)
                .opacity(hasSettled ? 1 : 0)
        }
        .frame(width: 320, height: 380, alignment: .topLeading)
    }
}

/// An iPhone in miniature: a black bezel, the Dynamic Island, and a Lock
/// Screen with an inline widget, the clock, a rectangular widget and a pinned
/// Live Activity. The Lock Screen is always dark, as it is on a device.
private struct MiniPhone: View {
    var body: some View {
        ZStack(alignment: .top) {
            Wallpaper()

            VStack(spacing: 0) {
                Capsule()
                    .fill(.black)
                    .frame(width: 68, height: 20)
                    .padding(.top, 10)

                Text("Friday 12 December")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.top, 18)

                Text("9:41")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.95))

                MiniRectangularWidget()
                    .padding(.horizontal, 26)
                    .padding(.top, 2)

                Spacer(minLength: 0)

                MiniLiveActivity()
                    .padding(.horizontal, 10)
                    .padding(.bottom, 96)
            }
        }
        .environment(\.colorScheme, .dark)
        .clipShape(.rect(cornerRadius: 38, style: .continuous))
        .padding(7)
        .background(.black, in: .rect(cornerRadius: 45, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 45, style: .continuous)
                .strokeBorder(Color(white: 0.32), lineWidth: 1.5)
        }
    }
}

/// accessoryRectangular: title, a capacity bar with the percent, and a status
/// line led by its glyph. Stock `accessoryLinearCapacity` gauge, drawn in the
/// Lock Screen's single vibrant colour (white).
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
        .foregroundStyle(.white.opacity(0.92))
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
#endif
