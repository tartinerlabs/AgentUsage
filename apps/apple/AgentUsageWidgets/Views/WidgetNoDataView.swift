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
            Image(systemName: copy.iconName)
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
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

    private var horizontal: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let provider {
                WidgetProviderIdentity(provider: provider, font: .widgetFootnote)
            }
            Spacer(minLength: 0)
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
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityUnavailableState(provider: provider, copy: copy)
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
