//
//  AgentUsageWidgetsLiveActivity.swift
//  AgentUsageWidgets
//
import ActivityKit
import AgentUsageKit
import SwiftUI
import WidgetKit

// MARK: - Live Activity Widget

struct AgentUsageWidgetsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AgentUsageLiveActivityAttributes.self) { context in
            LockScreenBannerView(context: context)
                .activityBackgroundTint(AgentUsageColors.usageProgress.opacity(0.08))
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let displayState = context.state.displayState(isStale: context.isStale)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ProviderWindowLabel(
                        provider: context.state.provider,
                        windowName: context.state.windowName(fallback: context.attributes.selectedMetric)
                    )
                    .padding(.horizontal, 6)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    LiveActivityValueView(state: context.state, displayState: displayState)
                        .padding(.horizontal, 6)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedDetailView(state: context.state, displayState: displayState)
                        .padding(.horizontal, 12)
                }
            } compactLeading: {
                ProviderIcon(context.state.provider, size: 16, decorative: false)
                    .foregroundStyle(AgentUsageColors.usageProgress)
            } compactTrailing: {
                CompactValueView(state: context.state, displayState: displayState)
            } minimal: {
                MinimalActivityGauge(state: context.state, displayState: displayState)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        context.state.accessibilityDescription(
                            fallbackWindowName: context.attributes.selectedMetric,
                            displayState: displayState
                        )
                    )
            }
            .keylineTint(
                displayState == .available
                    ? context.state.pace.tint
                    : AgentUsageColors.usageProgress
            )
        }
    }
}

// MARK: - Lock Screen / Banner

private struct LockScreenBannerView: View {
    let context: ActivityViewContext<AgentUsageLiveActivityAttributes>

    private var state: AgentUsageLiveActivityAttributes.ContentState { context.state }

    private var displayState: LiveActivityDisplayState {
        state.displayState(isStale: context.isStale)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ProviderIcon(state.provider, size: 14)
                    .foregroundStyle(AgentUsageColors.usageProgress)
                Text(state.provider.displayName)
                    .fontWeight(.bold)
                Text(state.windowName(fallback: context.attributes.selectedMetric))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .font(.subheadline)
            .lineLimit(1)

            if displayState == .available {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(state.percentageLabel)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("used")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if state.isUsingExtraUsage {
                        Text("+\(state.extraUsagePercent)% extra")
                            .font(.footnote)
                            .foregroundStyle(AgentUsageColors.extraUsageAccent)
                    }
                    Spacer(minLength: 8)
                    BannerResetView(state: state)
                }

                WidgetRedactablePaceBar(usage: state.paceWindow, now: .now)

                // Own line, as in `UsageRowView`, so long pace words are never cut off.
                LiveActivityPaceLabel(pace: state.pace)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                NeutralStateLabel(displayState: displayState, fetchedAt: state.fetchedAt)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            state.accessibilityDescription(
                fallbackWindowName: context.attributes.selectedMetric,
                displayState: displayState
            )
        )
    }
}

/// Trailing reset figure for the banner: a live countdown plus the clock time
/// it resets at, otherwise the static phrase.
private struct BannerResetView: View {
    let state: AgentUsageLiveActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(state.percentUsed >= 100 ? "Available in" : "Resets in")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let resetsAt = state.resetsAt {
                // Timer Text claims all offered width; trailing alignment keeps it flush right.
                Text(timerInterval: Date.now...max(resetsAt, .now), countsDown: true)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110, alignment: .trailing)
                Text("at \(UsageWindow.resetClockLabel(for: resetsAt, now: .now))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(state.timeUntilReset)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
            }
        }
        .lineLimit(1)
    }
}

// MARK: - Dynamic Island Components

private struct ProviderWindowLabel: View {
    let provider: AgentUsageKit.Provider
    let windowName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(provider)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(AgentUsageColors.usageProgress)
            Text(windowName)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(provider.displayName), \(windowName)")
    }
}

private struct LiveActivityValueView: View {
    let state: AgentUsageLiveActivityAttributes.ContentState
    let displayState: LiveActivityDisplayState

    var body: some View {
        if displayState == .available {
            Text(state.percentageLabel)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.usageAccessibilityDescription)
        } else {
            NeutralStateLabel(
                displayState: displayState,
                fetchedAt: state.fetchedAt,
                alignment: .trailing
            )
        }
    }
}

private struct CompactValueView: View {
    let state: AgentUsageLiveActivityAttributes.ContentState
    let displayState: LiveActivityDisplayState

    var body: some View {
        if displayState == .available, state.percentUsed >= 100, let resetsAt = state.resetsAt {
            // Timer Text reports a huge ideal width; cap it so compact island stays around the camera.
            let end = max(resetsAt, .now)
            Text(timerInterval: Date.now...end, countsDown: true)
                .monospacedDigit()
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(state.pace.tint)
                .multilineTextAlignment(.trailing)
                .frame(width: 50, alignment: .trailing)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .accessibilityLabel(state.resetAccessibilityDescription)
        } else if displayState == .available {
            HStack(spacing: 2) {
                Image(systemName: state.pace.symbol)
                Text(state.percentageLabel)
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
            }
            .foregroundStyle(state.pace.tint)
            .accessibilityLabel(state.usageAccessibilityDescription)
        } else {
            Image(systemName: displayState.iconName)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityLabel(displayState.message)
        }
    }
}

private struct ExpandedDetailView: View {
    let state: AgentUsageLiveActivityAttributes.ContentState
    let displayState: LiveActivityDisplayState

    var body: some View {
        if displayState == .available {
            VStack(spacing: 8) {
                WidgetRedactablePaceBar(usage: state.paceWindow, now: .now)
                    .accessibilityHidden(true)

                HStack {
                    LiveActivityPaceLabel(pace: state.pace)
                    if state.isUsingExtraUsage {
                        Text("+\(state.extraUsagePercent)% extra")
                            .foregroundStyle(AgentUsageColors.extraUsageAccent)
                    }
                    Spacer()
                    ResetCountdownView(state: state)
                }
                .font(.caption2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.usageAccessibilityDescription)
            .accessibilityHint(state.resetAccessibilityDescription)
        } else {
            NeutralStateLabel(displayState: displayState, fetchedAt: state.fetchedAt)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MinimalActivityGauge: View {
    let state: AgentUsageLiveActivityAttributes.ContentState
    let displayState: LiveActivityDisplayState

    var body: some View {
        Gauge(value: displayState == .available ? state.normalizedProgress : 0) {
            ProviderIcon(state.provider, size: 10)
        } currentValueLabel: {
            Image(systemName: displayState == .available ? state.pace.symbol : displayState.iconName)
                .font(.system(size: 7, weight: .semibold))
        }
        .gaugeStyle(.accessoryCircular)
        .tint(displayState == .available ? state.pace.tint : .secondary)
    }
}

/// The pace symbol in its tint, then the words in secondary grey, as in `UsageRowView`.
private struct LiveActivityPaceLabel: View {
    let pace: WidgetPace

    var body: some View {
        Label {
            Text(pace.words)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: pace.symbol)
                .foregroundStyle(pace.tint)
        }
        .lineLimit(1)
    }
}

private struct ResetCountdownView: View {
    let state: AgentUsageLiveActivityAttributes.ContentState

    var body: some View {
        Group {
            if let resetsAt = state.resetsAt {
                Text("Resets in ") + Text(resetsAt, style: .timer)
                    + Text(" · \(UsageWindow.resetClockLabel(for: resetsAt, now: .now))")
            } else if state.timeUntilReset == "now" {
                Text("Resets now")
            } else {
                Text("Resets in \(state.timeUntilReset)")
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .lineLimit(1)
        // Timer Text claims all offered width; trailing alignment keeps it flush right.
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct NeutralStateLabel: View {
    let displayState: LiveActivityDisplayState
    var fetchedAt: Date? = nil
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Label(displayState.message, systemImage: displayState.iconName)
                .lineLimit(1)
            if let fetchedAt {
                HStack(spacing: 3) {
                    Text("Updated")
                    Text(fetchedAt, style: .relative)
                }
                .font(.caption2)
                .lineLimit(1)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(displayState.message)
        .accessibilityValue(freshnessAccessibilityValue)
    }

    private var freshnessAccessibilityValue: String {
        guard let fetchedAt else { return "" }
        return "Updated \(fetchedAt.formatted(date: .omitted, time: .shortened))"
    }
}

// MARK: - Presentation State

private enum LiveActivityDisplayState: Equatable {
    case available
    case awaitingRefresh
    case unavailable
    case reset

    var message: String {
        switch self {
        case .available: ""
        case .awaitingRefresh: "Awaiting refresh"
        case .unavailable: "Usage unavailable"
        case .reset: "Limit reset"
        }
    }

    var iconName: String {
        switch self {
        case .available: "checkmark.circle.fill"
        case .awaitingRefresh: "arrow.clockwise"
        case .unavailable: "exclamationmark.circle"
        case .reset: "checkmark.circle.fill"
        }
    }
}

private extension AgentUsageLiveActivityAttributes.ContentState {
    var percentageLabel: String {
        "\(max(0, percentUsed))%"
    }

    var isUsingExtraUsage: Bool {
        percentUsed > 100
    }

    var extraUsagePercent: Int {
        max(0, percentUsed - 100)
    }

    /// Pace as the view renders, from the rebuilt window.
    var pace: WidgetPace {
        WidgetPace(usage: paceWindow, now: .now)
    }

    var usageAccessibilityDescription: String {
        var parts = ["\(percentageLabel) used", pace.words]
        if isUsingExtraUsage {
            parts.append("\(extraUsagePercent) percent extra usage")
        }
        return parts.joined(separator: ", ")
    }

    func windowName(fallback: String) -> String {
        guard let windowDisplayName, !windowDisplayName.isEmpty else { return fallback }
        return windowDisplayName
    }

    func displayState(isStale: Bool) -> LiveActivityDisplayState {
        if availability == .reset {
            return .reset
        }
        if availability == .unavailable {
            return .unavailable
        }
        if availability == .awaitingRefresh || isStale {
            return .awaitingRefresh
        }
        return .available
    }

    func accessibilityDescription(
        fallbackWindowName: String,
        displayState: LiveActivityDisplayState
    ) -> String {
        let prefix = "\(provider.displayName), \(windowName(fallback: fallbackWindowName))"
        switch displayState {
        case .available:
            var parts = [prefix, "\(percentageLabel) used", pace.words]
            if isUsingExtraUsage {
                parts.append("\(extraUsagePercent) percent extra usage")
            }
            parts.append(resetAccessibilityDescription)
            return parts.joined(separator: ", ")
        case .awaitingRefresh, .unavailable, .reset:
            var parts = [prefix, displayState.message]
            if let fetchedAt {
                parts.append("updated at \(fetchedAt.formatted(date: .omitted, time: .shortened))")
            }
            return parts.joined(separator: ", ")
        }
    }

    var resetAccessibilityDescription: String {
        if let resetsAt {
            return "resets at \(UsageWindow.resetClockLabel(for: resetsAt, now: .now))"
        }
        if timeUntilReset == "now" {
            return "resets now"
        }
        return "resets in \(timeUntilReset)"
    }
}

// MARK: - Previews

#if DEBUG
private extension AgentUsageLiveActivityAttributes {
    static var preview: AgentUsageLiveActivityAttributes {
        AgentUsageLiveActivityAttributes(selectedMetric: "Current session")
    }
}

private extension AgentUsageLiveActivityAttributes.ContentState {
    /// `elapsed` is how far through a `hours`-long window the preview sits,
    /// which drives the pace and the elapsed region of the bar.
    static func preview(
        provider: AgentUsageKit.Provider,
        windowID: UsageWindowID,
        windowName: String,
        percentUsed: Int,
        elapsed: Double,
        hours: Double = 5,
        availability: UsageActivityAvailability = .available
    ) -> Self {
        let duration = hours * 60 * 60
        let resetsAt = Date().addingTimeInterval(duration * (1 - elapsed))
        return Self(
            percentUsed: percentUsed,
            timeUntilReset: "2h 30m",
            statusRaw: UsageStatus.onTrack.rawValue,
            selection: UsageActivitySelection(provider: provider, windowID: windowID),
            windowDisplayName: windowName,
            resetsAt: resetsAt,
            fetchedAt: Date(),
            availabilityRaw: availability.rawValue,
            totalDuration: duration
        )
    }

    static let claudePreview = preview(
        provider: .claude,
        windowID: "session",
        windowName: "Current session",
        percentUsed: 45,
        elapsed: 0.6
    )

    static let codexPreview = preview(
        provider: .codex,
        windowID: "codexFiveHour",
        windowName: "5-hour limit",
        percentUsed: 72,
        elapsed: 0.5
    )

    static let cursorPreview = preview(
        provider: .cursor,
        windowID: "cursor-custom-monthly-requests",
        windowName: "Monthly included agent requests",
        percentUsed: 92,
        elapsed: 0.85,
        hours: 720
    )
}

#Preview("Providers", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.claudePreview
    AgentUsageLiveActivityAttributes.ContentState.codexPreview
    AgentUsageLiveActivityAttributes.ContentState.cursorPreview
}

#Preview("Expanded", as: .dynamicIsland(.expanded), using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.codexPreview
}

#Preview("Compact", as: .dynamicIsland(.compact), using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.preview(
        provider: .cursor,
        windowID: "cursor-custom-monthly-requests",
        windowName: "Monthly requests",
        percentUsed: 100,
        elapsed: 0.85,
        hours: 720
    )
}

#Preview("Minimal", as: .dynamicIsland(.minimal), using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.preview(
        provider: .claude,
        windowID: "session",
        windowName: "Current session",
        percentUsed: 0,
        elapsed: 0.1
    )
}

#Preview("Refresh and unavailable", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.preview(
        provider: .codex,
        windowID: "codexWeekly",
        windowName: "Weekly limit",
        percentUsed: 80,
        elapsed: 0.5,
        hours: 168,
        availability: .awaitingRefresh
    )
    AgentUsageLiveActivityAttributes.ContentState.preview(
        provider: .cursor,
        windowID: "cursor-custom-monthly-requests",
        windowName: "Monthly requests",
        percentUsed: 80,
        elapsed: 0.5,
        hours: 720,
        availability: .unavailable
    )
}

#Preview("Progress bounds and long label", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.preview(
        provider: .claude,
        windowID: "session",
        windowName: "Current session",
        percentUsed: 0,
        elapsed: 0.1
    )
    AgentUsageLiveActivityAttributes.ContentState.preview(
        provider: .codex,
        windowID: "codexWeekly",
        windowName: "Weekly limit",
        percentUsed: 100,
        elapsed: 0.85,
        hours: 168
    )
    AgentUsageLiveActivityAttributes.ContentState.preview(
        provider: .cursor,
        windowID: "cursor-custom-monthly-requests",
        windowName: "Monthly included agent requests with a deliberately long provider label",
        percentUsed: 135,
        elapsed: 0.85,
        hours: 720
    )
}
#endif
