//
//  MediumWidgetView.swift
//  AgentUsageWidgets
//

import SwiftUI
import AgentUsageKit
import WidgetKit

/// Up to three windows in one grid: name and status on the left, bars that
/// share both edges in the middle, and the percent in a trailing column.
struct MediumWidgetView: View {
    /// Three two-line rows fill the Medium container.
    private static let maxRows = 3

    private struct Row: Identifiable {
        let provider: AgentUsageKit.Provider
        let usage: UsageWindow
        let pace: WidgetPace
        /// False for a single provider's further windows, which indent under
        /// the first row's name instead of repeating it.
        var showsProvider = true

        var id: String { "\(provider.rawValue)/\(usage.windowID.rawValue)" }
    }

    let entry: WidgetEntry
    /// Stretches the bars so the grid spans the full width, lining the rows
    /// up with the locked widget's header. Otherwise the grid is centred.
    var fillsWidth = false

    var body: some View {
        let rows = rows
        if rows.isEmpty {
            WidgetNoDataView(reason: entry.unavailableReason, provider: entry.provider)
        } else {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                ForEach(rows) { row in
                    gridRow(row)
                }
            }
            // Centred vertically, so the slack is shared above and below the rows.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
        }
    }

    /// One row per provider, configured provider first. With a single provider,
    /// its windows fill the rows instead, the glance window first.
    private var rows: [Row] {
        let glances = entry.glanceWindows
        if glances.count >= 2 {
            return glances.prefix(Self.maxRows).map { glance in
                Row(
                    provider: glance.provider,
                    usage: glance.window,
                    pace: entry.pace(for: glance.window, provider: glance.provider, fetchedAt: glance.fetchedAt)
                )
            }
        }
        guard let glance = glances.first else { return [] }
        let others = entry.liveWindows(for: glance.provider).filter { $0.windowID != glance.window.windowID }
        let windows = Array(([glance.window] + others).prefix(Self.maxRows))
        return windows.enumerated().map { index, usage in
            Row(
                provider: glance.provider,
                usage: usage,
                pace: entry.pace(for: usage, provider: glance.provider, fetchedAt: glance.fetchedAt, shown: windows),
                showsProvider: index == 0
            )
        }
    }

    private func gridRow(_ row: Row) -> some View {
        GridRow {
            VStack(alignment: .leading, spacing: 2) {
                WidgetWindowTitle(provider: row.showsProvider ? row.provider : nil, limitName: row.usage.limitName)
                    .font(.widgetFootnote)
                WidgetStatusLabel(pace: row.pace, showsSymbol: row.pace.flagsAttention)
                    .font(.widgetCaption2)
            }
            // A modifier on `GridRow` would collapse it into one cell, so the
            // first cell speaks for the row and the others stay hidden.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WidgetPace.accessibilityLabel(provider: row.provider, usage: row.usage))
            .accessibilityValue(row.pace.accessibilityValue(for: row.usage))
            .accessibilityHint(row.pace.resetWords)

            WidgetRedactablePaceBar(usage: row.usage, now: entry.date, isStale: row.pace.kind == .stale)
                // Capped so the name column keeps room for "Claude · Session".
                .frame(minWidth: 40, maxWidth: fillsWidth ? .infinity : 88)
                // A stretched bar yields to the names rather than truncating them.
                .layoutPriority(fillsWidth ? -1 : 0)
                .accessibilityHidden(true)

            WidgetPercentText(usage: row.usage, style: .title3, dims: row.pace.dims)
                .gridColumnAlignment(.trailing)
                .accessibilityHidden(true)
        }
    }
}

#if DEBUG
#Preview("Medium", as: .systemMedium) {
    AgentUsageWidgets()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.preview(provider: .grok)
    WidgetEntry.previewMixedFreshness()
    WidgetEntry.previewExtraUsage()
    WidgetEntry.previewBlocked()
    WidgetEntry.previewStale()
}

#Preview("Medium — No data", as: .systemMedium) {
    AgentUsageWidgets()
} timeline: {
    WidgetEntry.previewNoData()
}
#endif
