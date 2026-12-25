//
//  WidgetNoDataView.swift
//  AgentUsageWidgets
//
//  Honest unavailable states for every widget family.
//

import AgentUsageKit
import SwiftUI
import WidgetKit

struct WidgetNoDataView: View {
    @Environment(\.widgetFamily) private var family

    let reason: WidgetUnavailableReason
    let provider: AgentUsageKit.Provider?

    init(
        reason: WidgetUnavailableReason = .noData,
        provider: AgentUsageKit.Provider? = nil
    ) {
        self.reason = reason
        self.provider = provider
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
        case .accessoryRectangular:
            rectangular
        case .accessoryInline:
            inline
        case .systemMedium, .systemLarge:
            horizontal
        default:
            compact
        }
    }

    // MARK: - System families

    /// One left edge: glyph, title, and hint stacked, not a hanging `Label`.
    private var compact: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let provider {
                WidgetProviderIdentity(provider: provider, font: .widgetFootnote)
            }
            Spacer(minLength: 4)
            // A redacted gauge in place of the figure the widget will show.
            if let usage = Self.placeholderEntry.selectedWindow {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetPercentText(usage: usage, style: .title)
                    WidgetRedactablePaceBar(usage: usage, now: .now)
                }
                .redacted(reason: .placeholder)
                .opacity(0.6)
                .accessibilityHidden(true)
                Spacer(minLength: 4)
            }
            Text(copy.title)
                .font(.headline)
            Text(copy.hint)
                .font(.widgetCaption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityUnavailableState(provider: provider, copy: copy)
    }

    /// The message, then a placeholder of the widget it stands in for:
    /// redacted rows with empty bars, so the space shows what will appear
    /// without passing for real numbers.
    private var horizontal: some View {
        VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 12) {
            if family == .systemLarge {
                HStack(alignment: .firstTextBaseline) {
                    Text("Usage")
                        .font(.headline)
                    Spacer(minLength: 8)
                    if let provider {
                        WidgetProviderIdentity(provider: provider, font: .widgetFootnote)
                    }
                }
            } else if let provider {
                WidgetProviderIdentity(provider: provider, font: .widgetFootnote)
            }

            message

            Group {
                if family == .systemLarge {
                    // Two groups fill the Large widget the way real usage does.
                    VStack(alignment: .leading, spacing: 10) {
                        WidgetSampleRows(entry: Self.placeholderEntry)
                        WidgetSampleRows(entry: Self.placeholderEntry)
                    }
                } else {
                    MediumWidgetView(entry: Self.placeholderEntry)
                }
            }
            .redacted(reason: .placeholder)
            .opacity(0.6)
            .accessibilityHidden(true)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityUnavailableState(provider: provider, copy: copy)
    }

    private var message: some View {
        HStack(spacing: 12) {
            Image(systemName: copy.iconName)
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(copy.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text(copy.hint)
                    .font(.widgetCaption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Only ever drawn redacted, so its numbers never show.
    private static var placeholderEntry: WidgetEntry {
        WidgetEntry(date: .now, snapshots: [WidgetTimelineLoader.gallerySample(now: .now)])
    }

    // MARK: - Accessory families

    /// No gauge, so it can't pass for 0%: the standard accessory background,
    /// the reason's glyph, and a dash.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: copy.iconName)
                    .font(.caption)
                Text("–")
                    .font(.body)
                    .fontDesign(.rounded)
                    .fontWeight(.bold)
            }
            .widgetAccentable()
        }
        .accessibilityUnavailableState(provider: provider, copy: copy)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let provider {
                Label(provider)
                    .font(.widgetCaption)
                    .fontWeight(.semibold)
            }
            Label(copy.title, systemImage: copy.iconName)
                .font(.widgetCaption)
                .fontWeight(.semibold)
            Text(copy.hint)
                .font(.widgetCaption2)
                .foregroundStyle(.secondary)
                // Without a provider row the hint has room for a second line.
                .lineLimit(provider == nil ? 2 : 1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityUnavailableState(provider: provider, copy: copy)
    }

    /// One sentence that names the app when no provider is known:
    /// "Agent Usage: No data", "Claude: Awaiting refresh".
    private var inline: some View {
        Text("\(provider?.displayName ?? "Agent Usage"): \(copy.inlineTitle)")
            .accessibilityUnavailableState(provider: provider, copy: copy)
    }

    private var copy: WidgetUnavailableCopy {
        switch reason {
        case .noData:
            WidgetUnavailableCopy(
                title: "No usage data",
                inlineTitle: "No data",
                hint: "Open Agent Usage on your Mac",
                iconName: "chart.bar.xaxis"
            )
        case .windowUnavailable:
            WidgetUnavailableCopy(
                title: "Window unavailable",
                inlineTitle: "Window unavailable",
                hint: "Choose another usage window",
                iconName: "questionmark.circle"
            )
        case .awaitingRefresh:
            WidgetUnavailableCopy(
                title: "Awaiting refresh",
                inlineTitle: "Awaiting refresh",
                hint: "Open Agent Usage on your Mac",
                iconName: "arrow.clockwise.circle.fill"
            )
        }
    }
}

private struct WidgetUnavailableCopy {
    let title: String
    let inlineTitle: String
    let hint: String
    let iconName: String
}

private extension View {
    func accessibilityUnavailableState(
        provider: AgentUsageKit.Provider?,
        copy: WidgetUnavailableCopy
    ) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(
                provider.map { "\($0.displayName), \(copy.title)" } ?? copy.title
            )
            .accessibilityHint(copy.hint)
    }
}

/// The first provider's windows as the Large widget's full-width rows, so a
/// placeholder lines up with its header the way the Large widget does.
private struct WidgetSampleRows: View {
    let entry: WidgetEntry

    var body: some View {
        if let glance = entry.glanceWindows.first {
            let others = entry.liveWindows(for: glance.provider)
                .filter { $0.windowID != glance.window.windowID }
            let shown = Array(([glance.window] + others).prefix(3))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(shown.enumerated()), id: \.element.windowID) { index, usage in
                    WidgetUsageRow(
                        provider: index == 0 ? glance.provider : nil,
                        usage: usage,
                        pace: entry.pace(
                            for: usage,
                            provider: glance.provider,
                            fetchedAt: glance.fetchedAt,
                            shown: shown
                        ),
                        now: entry.date
                    )
                }
            }
        }
    }
}
