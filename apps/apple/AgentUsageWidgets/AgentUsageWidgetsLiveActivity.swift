//
//  AgentUsageWidgetsLiveActivity.swift
//  AgentUsageWidgets
//
import ActivityKit
import AgentUsageKit
import SwiftUI
import WidgetKit

// MARK: - Live Activity Widget

/// One anatomy in every state, so the banner never jumps: a header (provider ·
/// window, reset or countdown), a hero line, the pace bar and a status line.
/// Clock times instead of ticking seconds; the only countdown is the
/// minute-precision "in 1 hour, 12 minutes" at the limit.
struct AgentUsageWidgetsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AgentUsageLiveActivityAttributes.self) { context in
            LockScreenBannerView(
                presentation: LiveActivityPresentation(
                    state: context.state,
                    isStale: context.isStale,
                    now: .now
                )
            )
            .activityBackgroundTint(AgentUsageColors.widgetSurface)
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let presentation = LiveActivityPresentation(
                state: context.state,
                isStale: context.isStale,
                now: .now
            )

            return DynamicIsland {
                // Beside the camera there is no room for "Claude · Session" or the
                // countdown, so the header drops below it rather than truncating.
                DynamicIslandExpandedRegion(.leading) {
                    LiveActivityTitle(presentation: presentation)
                        .dynamicIsland(verticalPlacement: .belowIfTooWide)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    LiveActivityHeaderTrailing(presentation: presentation)
                        .dynamicIsland(verticalPlacement: .belowIfTooWide)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    LiveActivityBody(presentation: presentation)
                }
            } compactLeading: {
                ProviderIcon(presentation.state.provider, decorative: false)
                    .font(.body)
                    .foregroundStyle(AgentUsageColors.usageProgress)
            } compactTrailing: {
                CompactTrailingView(presentation: presentation)
            } minimal: {
                MinimalActivityGauge(presentation: presentation)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(presentation.accessibilityDescription)
            }
            // One shared margin, so the mark, bar and status start on one edge
            // and the reset, bar end and percent end on the other.
            .contentMargins(.horizontal, 24, for: .expanded)
            .keylineTint(presentation.tint)
        }
    }
}

// MARK: - Presentation

/// What the Live Activity shows for a content state at `now`. Every view reads
/// this, so the banner, the expanded island and the compact island agree.
private struct LiveActivityPresentation {
    enum Phase: Equatable {
        /// Live data with headroom, on extra usage, or locked.
        case running
        /// At the limit and not on extra usage: the waiting room.
        case atLimit
        /// Stale or awaiting a refresh: last value kept, dimmed.
        case stale
        /// The selected window is missing from the latest data.
        case unavailable
        /// The waiting room's ending: the window reset.
        case reset
    }

    let state: AgentUsageLiveActivityAttributes.ContentState
    let now: Date
    let phase: Phase
    /// The shared glance status (`WidgetPace`) for the pinned window.
    let pace: WidgetPace

    init(state: AgentUsageLiveActivityAttributes.ContentState, isStale: Bool, now: Date) {
        self.state = state
        self.now = now
        let window = state.paceWindow
        switch state.availability {
        case .reset:
            phase = .reset
        case .unavailable:
            phase = .unavailable
        case .awaitingRefresh:
            phase = .stale
        case .available:
            if isStale {
                phase = .stale
            } else if WidgetPace(usage: window, now: now).kind == .limitReached {
                phase = .atLimit
            } else {
                phase = .running
            }
        }
        pace = WidgetPace(
            usage: window,
            now: now,
            isStale: phase == .stale,
            fetchedAt: state.fetchedAt,
            approximateRunOut: true
        )
    }

    var window: UsageWindow { state.paceWindow }

    /// "Claude · Session".
    var title: String {
        "\(state.provider.displayName) · \(state.limitName)"
    }

    var percentageLabel: String {
        "\(max(0, state.percentUsed))%"
    }

    /// Whether `percentUsed` is a measured value. Once the pinned window has
    /// reset, the manager zeroes it while it awaits the Mac's next refresh, so
    /// the stale phase shows a dash rather than a "0%" that was never true.
    var hasMeasuredValue: Bool {
        state.availability != .awaitingRefresh
    }

    /// Whether the reset is a real future date, for "Back at" and the countdown.
    var hasFutureReset: Bool {
        guard let resetsAt = state.resetsAt else { return false }
        return window.hasResetDate && resetsAt > now
    }

    /// "Resets 4:52 pm", kept in every state that has a reset date.
    var resetText: String? {
        guard state.resetsAt != nil, window.hasResetDate else { return nil }
        return window.resetClockText(at: now)
    }

    /// Clock of the reset without a verb: "4:52 pm", "Thu 09:00".
    var backClock: String? {
        guard hasFutureReset, let resetsAt = state.resetsAt else { return nil }
        return UsageWindow.resetClockLabel(for: resetsAt, now: now)
    }

    /// "Back at" for a reset later today, "Back" further out ("Back Thu 09:00").
    var backPrefix: String {
        guard let resetsAt = state.resetsAt,
              Calendar.current.isDate(resetsAt, inSameDayAs: now) else { return "Back" }
        return "Back at"
    }

    /// The colour of the keyline, the compact ring and its percent.
    var tint: Color {
        switch phase {
        case .running, .atLimit: pace.isNeutral ? .secondary : pace.barTint
        case .reset: Pace.onTrack.tint
        case .stale, .unavailable: .secondary
        }
    }

    // MARK: Status line

    var statusSymbol: String? {
        switch phase {
        case .running, .atLimit: pace.symbol
        case .stale: "clock.arrow.circlepath"
        case .unavailable: "exclamationmark.circle.fill"
        case .reset: nil
        }
    }

    var statusTint: Color {
        switch phase {
        case .running, .atLimit: pace.tint
        case .stale, .unavailable, .reset: .secondary
        }
    }

    /// The status words, or nil for an ending with no next reset to name.
    var statusWords: String? {
        switch phase {
        case .running, .atLimit:
            return pace.words
        case .stale:
            guard let fetchedAt = state.fetchedAt else { return "Waiting for your Mac" }
            return "As of \(fetchedAt.formatted(date: .omitted, time: .shortened)), waiting for your Mac"
        case .unavailable:
            return "Usage unavailable"
        case .reset:
            return nextResetText
        }
    }

    /// "Next window resets 9:52 pm" for the ending, from the window's length.
    var nextResetText: String? {
        guard let resetsAt = state.resetsAt,
              let duration = state.totalDuration, duration > 0 else { return nil }
        let next = resetsAt.addingTimeInterval(duration)
        return "Next window resets \(UsageWindow.resetClockLabel(for: next, now: now))"
    }

    /// "Codex is available again".
    var availableAgainText: String {
        "\(state.provider.displayName) is available again"
    }

    // MARK: Accessibility

    var accessibilityDescription: String {
        var parts = ["\(state.provider.displayName), \(state.windowDisplayName ?? state.limitName)"]
        switch phase {
        case .running:
            parts.append("\(percentageLabel) used")
        case .atLimit:
            if let backClock {
                parts.append("\(backPrefix) \(backClock)")
            }
        case .stale:
            if hasMeasuredValue { parts.append("\(percentageLabel) used") }
        case .unavailable:
            break
        case .reset:
            parts.append(availableAgainText)
        }
        if let statusWords { parts.append(statusWords) }
        if phase != .atLimit, phase != .reset, let resetText { parts.append(resetText) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Shared anatomy

private extension View {
    /// The hero: rounded bold at the large title step, so it follows Dynamic Type.
    /// Design and weight are set on the view: `Font.system(_:design:weight:)` with a
    /// text style renders as regular SF Pro in widget and Live Activity previews.
    func liveActivityHeroFont() -> some View {
        font(.largeTitle).fontDesign(.rounded).fontWeight(.bold)
    }
}

/// Header leading: provider mark and "Claude · Session". Never truncates the
/// provider before the window name.
private struct LiveActivityTitle: View {
    let presentation: LiveActivityPresentation

    var body: some View {
        HStack(spacing: 6) {
            ProviderIcon(presentation.state.provider)
                .foregroundStyle(AgentUsageColors.usageProgress)
            Text(presentation.title)
                .lineLimit(1)
        }
        .font(.subheadline)
        .fontWeight(.semibold)
        .accessibilityElement(children: .combine)
    }
}

/// Header trailing: "Resets 4:52 pm"; at the limit, a minute-precision
/// countdown to the reset ("in 1 hour, 12 minutes"); "Ends shortly" for the ending.
private struct LiveActivityHeaderTrailing: View {
    let presentation: LiveActivityPresentation

    var body: some View {
        Group {
            switch presentation.phase {
            case .atLimit:
                if presentation.hasFutureReset, let resetsAt = presentation.state.resetsAt {
                    Text("in \(Text(.currentDate, format: .offset(to: resetsAt, allowedFields: [.day, .hour, .minute], maxFieldCount: 2, sign: .never)))")
                } else if let resetText = presentation.resetText {
                    Text(resetText)
                }
            case .reset:
                Text("Ends shortly")
            case .running, .stale:
                if let resetText = presentation.resetText {
                    Text(resetText)
                }
            case .unavailable:
                EmptyView()
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .lineLimit(1)
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Hero, bar and status: the part of the anatomy below the header.
private struct LiveActivityBody: View {
    let presentation: LiveActivityPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            hero
            bar
            status
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The hero line keeps the hero's height in every state: the states without
    /// a percent sit over a hidden percent of the same font.
    private var hero: some View {
        ZStack(alignment: .leading) {
            Text("100%")
                .liveActivityHeroFont()
                .hidden()

            switch presentation.phase {
            case .stale where !presentation.hasMeasuredValue:
                Text("–")
                    .liveActivityHeroFont()
                    .foregroundStyle(.secondary)
            case .running, .stale:
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(presentation.percentageLabel)
                        .liveActivityHeroFont()
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .widgetAccentable()
                    Text("used")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(presentation.phase == .stale ? WidgetPace.staleOpacity : 1)
            case .atLimit:
                if let backClock = presentation.backClock {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(presentation.backPrefix)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(backClock)
                            .liveActivityHeroFont()
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .widgetAccentable()
                    }
                } else {
                    Text(presentation.percentageLabel)
                        .liveActivityHeroFont()
                        .monospacedDigit()
                        .widgetAccentable()
                }
            case .unavailable:
                Text("–")
                    .liveActivityHeroFont()
                    .foregroundStyle(.secondary)
            case .reset:
                Label {
                    Text(presentation.availableAgainText)
                        .font(.title3)
                        .fontWeight(.bold)
                        .minimumScaleFactor(0.7)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Pace.onTrack.tint)
                }
                .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var bar: some View {
        switch presentation.phase {
        case .stale where !presentation.hasMeasuredValue:
            Gauge(value: 0) { Text("Usage") }
                .gaugeStyle(PaceBarGaugeStyle(elapsed: nil, tint: .secondary, showsElapsedRegion: false))
        case .running, .atLimit, .stale:
            WidgetRedactablePaceBar(
                usage: presentation.window,
                now: presentation.now,
                isStale: presentation.phase == .stale
            )
        case .unavailable, .reset:
            Gauge(value: 0) { Text("Usage") }
                .gaugeStyle(PaceBarGaugeStyle(elapsed: nil, tint: .secondary, showsElapsedRegion: false))
        }
    }

    /// One status line, always present so the banner keeps its height.
    private var status: some View {
        Group {
            if let words = presentation.statusWords {
                if let symbol = presentation.statusSymbol {
                    Label {
                        Text(words)
                    } icon: {
                        Image(systemName: symbol)
                            .imageScale(.small)
                    }
                    .fontWeight(.semibold)
                } else {
                    Text(words)
                }
            } else {
                Text(" ")
            }
        }
        .font(.footnote)
        .foregroundStyle(presentation.statusTint)
        .lineLimit(1)
    }
}

// MARK: - Lock Screen / Banner

private struct LockScreenBannerView: View {
    let presentation: LiveActivityPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LiveActivityTitle(presentation: presentation)
                    .layoutPriority(1)
                LiveActivityHeaderTrailing(presentation: presentation)
            }
            LiveActivityBody(presentation: presentation)
        }
        .padding(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityDescription)
    }
}

// MARK: - Dynamic Island

/// Compact trailing: a small capacity ring and the percent in the pace tint.
/// At the limit, the red octagon and the back-at clock in the primary colour,
/// so colour is never the only sign of the limit.
private struct CompactTrailingView: View {
    let presentation: LiveActivityPresentation

    var body: some View {
        Group {
            switch presentation.phase {
            case .atLimit:
                HStack(spacing: 3) {
                    Image(systemName: Pace.limitReached.symbol)
                        .foregroundStyle(Pace.limitReached.tint)
                    if let resetsAt = presentation.state.resetsAt, presentation.hasFutureReset {
                        Text(compactClock(resetsAt))
                            .foregroundStyle(.primary)
                    }
                }
            case .reset:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Pace.onTrack.tint)
            case .unavailable:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.secondary)
            case .stale where !presentation.hasMeasuredValue:
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
            case .running, .stale:
                HStack(spacing: 4) {
                    CompactCapacityRing(
                        progress: presentation.state.normalizedProgress,
                        tint: presentation.tint
                    )
                    .frame(width: 14, height: 14)
                    Text(presentation.percentageLabel)
                        .foregroundStyle(presentation.tint)
                }
                .opacity(presentation.phase == .stale ? WidgetPace.staleOpacity : 1)
            }
        }
        .font(.footnote)
        .fontDesign(.rounded)
        .fontWeight(.semibold)
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityDescription)
    }

    /// "4:52" today (the time without the day period, to fit beside the camera),
    /// "Thu" further out.
    private func compactClock(_ resetsAt: Date) -> String {
        if Calendar.current.isDate(resetsAt, inSameDayAs: presentation.now) {
            return resetsAt.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
        }
        return resetsAt.formatted(.dateTime.weekday(.abbreviated))
    }
}

/// The compact island's capacity ring. The system's accessory circular gauge
/// keeps its own size, which is too large beside the compact percent, so the
/// ring is drawn from two stock circle strokes at the text's size.
private struct CompactCapacityRing: View {
    let progress: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.25), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}

/// Minimal: a capacity ring in the pace tint with the provider mark inside, so
/// the island says whose usage it is and how much, beside another app's activity.
private struct MinimalActivityGauge: View {
    let presentation: LiveActivityPresentation

    // The compact ring, not `Gauge(.accessoryCircularCapacity)`: in the minimal
    // presentation that gauge drew no ring, only an oversized mark.
    var body: some View {
        ZStack {
            CompactCapacityRing(
                progress: presentation.phase == .unavailable || !presentation.hasMeasuredValue
                    ? 0 : presentation.state.normalizedProgress,
                tint: presentation.tint
            )
            ProviderIcon(presentation.state.provider, size: 12)
        }
        .frame(width: 24, height: 24)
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
    /// which drives the pace and the "where you should be" tick.
    static func preview(
        provider: AgentUsageKit.Provider = .claude,
        windowID: UsageWindowID = "session",
        windowName: String = "Current session",
        limitName: String = "Session",
        percentUsed: Int,
        elapsed: Double,
        hours: Double = 5,
        fetchedMinutesAgo: Double = 0,
        availability: UsageActivityAvailability = .available
    ) -> Self {
        let duration = hours * 60 * 60
        let resetsAt = Date().addingTimeInterval(duration * (1 - elapsed))
        return Self(
            percentUsed: percentUsed,
            timeUntilReset: "",
            statusRaw: UsageStatus.onTrack.rawValue,
            selection: UsageActivitySelection(provider: provider, windowID: windowID),
            windowDisplayName: windowName,
            resetsAt: resetsAt,
            fetchedAt: Date().addingTimeInterval(-fetchedMinutesAgo * 60),
            availabilityRaw: availability.rawValue,
            totalDuration: duration,
            windowLimitName: limitName
        )
    }

    /// Orange: runs out about an hour before the reset.
    static let running = preview(percentUsed: 82, elapsed: 0.61)

    /// The waiting room: Codex at its 5-hour limit, back in about 1 hr 12 min.
    static let atLimit = preview(
        provider: .codex,
        windowID: "codexFiveHour",
        windowName: "5-hour limit",
        limitName: "5 hours",
        percentUsed: 100,
        elapsed: 0.76
    )

    /// Awaiting refresh, as the manager publishes it once the pinned window has
    /// reset: the zeroed percent shows as a dash beside the time it was true.
    /// (The dimmed-value stale state comes from `context.isStale`, which a
    /// preview cannot set.)
    static let stale = preview(
        percentUsed: 0,
        elapsed: 1,
        fetchedMinutesAgo: 70,
        availability: .awaitingRefresh
    )

    /// The ending after the reset.
    static let resetEnding = preview(
        provider: .codex,
        windowID: "codexFiveHour",
        windowName: "5-hour limit",
        limitName: "5 hours",
        percentUsed: 0,
        elapsed: 1,
        availability: .reset
    )

    /// On paid extra usage: full red bar, plum status, reset line unchanged.
    static let extraUsage = preview(
        provider: .cursor,
        windowID: "cursor-custom-monthly-requests",
        windowName: "Monthly included agent requests",
        limitName: "Month",
        percentUsed: 135,
        elapsed: 0.85,
        hours: 720
    )
}

#Preview("Running", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.running
}

#Preview("Waiting room at limit", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.atLimit
}

#Preview("Stale", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.stale
}

#Preview("Reset ending", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.resetEnding
}

#Preview("Extra usage", as: .content, using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.extraUsage
}

#Preview("Compact", as: .dynamicIsland(.compact), using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.running
}

#Preview("Compact at limit", as: .dynamicIsland(.compact), using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.atLimit
}

#Preview("Minimal", as: .dynamicIsland(.minimal), using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.running
}

#Preview("Expanded", as: .dynamicIsland(.expanded), using: AgentUsageLiveActivityAttributes.preview) {
    AgentUsageWidgetsLiveActivity()
} contentStates: {
    AgentUsageLiveActivityAttributes.ContentState.running
    AgentUsageLiveActivityAttributes.ContentState.atLimit
}
#endif
