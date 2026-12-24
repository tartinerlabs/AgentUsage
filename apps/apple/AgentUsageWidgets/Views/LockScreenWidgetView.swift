//
//  LockScreenWidgetView.swift
//  AgentUsageWidgets
//

import SwiftUI
import AgentUsageKit
import WidgetKit

/// Lock Screen accessories. They draw in one colour, so the capacity fill and a
/// status glyph carry the pace, not hue.
struct LockScreenWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: WidgetEntry

    /// Locked with the user's own usage: "Pro" takes the figure's place. Read
    /// from the entry, because this view builds the content it wraps.
    private var hidesUsageFigures: Bool {
        entry.isLocked && !entry.isSample
    }

    var body: some View {
        if entry.isLocked, !entry.isSample, family != .accessoryInline,
           let usage = entry.selectedWindow {
            // Inline is one line of text, so it keeps the lock sentence.
            WidgetLockedPreview { content(for: usage, pace: entry.selectedPace(for: usage)) }
        } else if entry.isLocked {
            WidgetLockedAccessoryView()
        } else if let usage = entry.selectedWindow {
            accessible(content(for: usage, pace: entry.selectedPace(for: usage)), usage: usage)
        } else {
            // WidgetNoDataView switches on the same family, so each accessory
            // shape gets its own empty treatment.
            WidgetNoDataView(reason: entry.unavailableReason, provider: entry.provider)
        }
    }

    @ViewBuilder
    private func content(for usage: UsageWindow, pace: WidgetPace) -> some View {
        switch family {
        case .accessoryCircular:
            circularView(for: usage, pace: pace)
        case .accessoryRectangular:
            rectangularView(for: usage, pace: pace)
        case .accessoryInline:
            inlineView(for: usage, pace: pace)
        default:
            circularView(for: usage, pace: pace)
        }
    }

    private func accessible(_ content: some View, usage: UsageWindow) -> some View {
        let pace = entry.selectedPace(for: usage)
        return content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WidgetPace.accessibilityLabel(provider: entry.provider, usage: usage))
            .accessibilityValue(pace.accessibilityValue(for: usage))
            .accessibilityHint("\(pace.resetWords). From your Mac, \(entry.lastUpdatedDescription)")
    }

    private func valueOpacity(_ pace: WidgetPace) -> Double {
        WidgetPace.valueOpacity(dims: pace.dims, in: renderingMode)
    }

    // MARK: - Circular

    /// A capacity ring that fills, the percent in the centre, and a status glyph
    /// above it only when the window is not plainly lasting to its reset. At the
    /// limit the centre gives the time you are back instead.
    private func circularView(for usage: UsageWindow, pace: WidgetPace) -> some View {
        let atLimit = pace.kind == .limitReached && usage.hasResetDate

        return Gauge(value: atLimit ? 1 : (pace.showsUsage ? usage.normalized : 0)) {
            EmptyView()
        } currentValueLabel: {
            VStack(spacing: 0) {
                if pace.kind != .lasts, !hidesUsageFigures {
                    Image(systemName: pace.symbol)
                        .font(.caption2)
                        .imageScale(.small)
                }
                Group {
                    if hidesUsageFigures {
                        Text("Pro")
                    } else if atLimit {
                        Text(Self.shortClock(for: usage.resetsAt, now: entry.date))
                    } else {
                        Text("\(usage.percentUsed)%")
                    }
                }
                .font(.body)
                .fontDesign(.rounded)
                .fontWeight(.bold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(pace.barTint)
        .widgetAccentable()
        // Stale dims the ring with the percent, as the bar dims elsewhere.
        .opacity(valueOpacity(pace))
    }

    /// "4:52" today, "Thu" within the week, "23 Dec" after that: short enough
    /// for the centre of the ring.
    static func shortClock(for date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
        }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        return days < 7
            ? date.formatted(.dateTime.weekday(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated))
    }

    // MARK: - Rectangular

    /// Line 1 names the provider and window and never gives way to the number;
    /// line 2 is the capacity bar and percent; line 3 the status.
    private func rectangularView(for usage: UsageWindow, pace: WidgetPace) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title(for: usage))
                .font(.subheadline)
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            HStack(spacing: 6) {
                Gauge(value: pace.showsUsage ? usage.normalized : 0) {
                    EmptyView()
                }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(pace.barTint)
                .widgetAccentable()

                if hidesUsageFigures {
                    Label("Pro", systemImage: "lock.fill")
                        .font(.headline)
                        .fixedSize()
                } else {
                    Text("\(usage.percentUsed)%")
                        .font(.headline)
                        .fontDesign(.rounded)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .fixedSize()
                }
            }
            .opacity(valueOpacity(pace))

            HStack(spacing: 3) {
                Image(systemName: pace.symbol)
                    .imageScale(.small)
                Text(pace.words)
            }
            .font(.caption)
            .fontWeight(.medium)
            .lineLimit(1)
            .usageFigure()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(for usage: UsageWindow) -> String {
        guard let provider = entry.provider else { return usage.limitName }
        return "\(provider.displayName) · \(usage.limitName)"
    }

    // MARK: - Inline

    /// One sentence: "Claude 82% · out 3:40 pm", led by the status glyph.
    private func inlineView(for usage: UsageWindow, pace: WidgetPace) -> some View {
        let name = entry.provider.map { "\($0.displayName) " } ?? ""
        // At the limit the glyph already says it's full, so the back-at time
        // takes the percent's place and fits beside the system date. Stale
        // drops the percent too, so "as of 2:10 pm" is never clipped.
        if pace.kind == .limitReached || pace.kind == .stale {
            return Text("\(Image(systemName: pace.symbol)) \(name)\(inlineStatus(for: usage, pace: pace))")
        }
        return Text("\(Image(systemName: pace.symbol)) \(name)\(usage.percentUsed)% · \(inlineStatus(for: usage, pace: pace))")
    }

    private func inlineStatus(for usage: UsageWindow, pace: WidgetPace) -> String {
        switch pace.kind {
        case .runsOut:
            if let runOut = usage.projectedRunOut(at: entry.date), runOut > entry.date {
                return "out \(UsageWindow.runOutClockLabel(for: runOut, now: entry.date))"
            }
            return Self.lowercasingFirst(pace.words)
        case .limitReached:
            return Self.lowercasingFirst(pace.resetWords)
        case .extraUsage:
            return "extra +\(usage.extraUsagePercent)%"
        case .lasts, .noForecast, .stale, .locked, .waiting, .blocked:
            return Self.lowercasingFirst(pace.words)
        }
    }

    private static func lowercasingFirst(_ text: String) -> String {
        text.prefix(1).lowercased() + text.dropFirst()
    }
}

#if DEBUG
#Preview("Circular", as: .accessoryCircular) {
    AgentUsageLockScreenWidget()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.preview(provider: .claude)
    WidgetEntry.preview(provider: .grok)
    WidgetEntry.previewAtLimit()
    WidgetEntry.previewExtraUsage()
    WidgetEntry.previewStale()
    WidgetEntry.previewNoData()
}

#Preview("Rectangular", as: .accessoryRectangular) {
    AgentUsageLockScreenWidget()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.preview(provider: .grok)
    WidgetEntry.previewBlocked()
    WidgetEntry.previewAtLimit()
    WidgetEntry.previewExtraUsage()
    WidgetEntry.previewStale()
    WidgetEntry.previewNoData()
}

#Preview("Inline", as: .accessoryInline) {
    AgentUsageLockScreenWidget()
} timeline: {
    WidgetEntry.previewOverview()
    WidgetEntry.previewAtLimit()
    WidgetEntry.previewStale()
    WidgetEntry.previewNoData()
}
#endif
