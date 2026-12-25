//
//  WidgetUsageComponents.swift
//  AgentUsageWidgets
//
//  Compact WidgetKit adaptations of the shared provider-card visual system.
//

import AgentUsageKit
import SwiftUI
import WidgetKit

/// Small widget text styles. The HIG asks for widget text of 11 points or
/// larger, but macOS renders caption, caption 2, and footnote at 10 points;
/// subheadline is the smallest macOS style that meets it. iOS keeps its own
/// styles, which are already 11 points or larger.
extension Font.TextStyle {
    static var widgetCaption2: Font.TextStyle {
        #if os(macOS)
        .subheadline
        #else
        .caption2
        #endif
    }

    static var widgetCaption: Font.TextStyle {
        #if os(macOS)
        .subheadline
        #else
        .caption
        #endif
    }

    static var widgetFootnote: Font.TextStyle {
        #if os(macOS)
        .subheadline
        #else
        .footnote
        #endif
    }
}

extension Font {
    static var widgetCaption2: Font { .system(.widgetCaption2) }
    static var widgetCaption: Font { .system(.widgetCaption) }
    static var widgetFootnote: Font { .system(.widgetFootnote) }
}

extension EnvironmentValues {
    /// Without Pro, a widget keeps its real layout, names and bars but hides
    /// every figure: percents, status and reset times.
    @Entry var hidesUsageFigures = false
}

/// Draws a figure as a system placeholder bar while `hidesUsageFigures` is on.
private struct UsageFigureRedaction: ViewModifier {
    @Environment(\.hidesUsageFigures) private var hidesUsageFigures

    func body(content: Content) -> some View {
        if hidesUsageFigures {
            content.redacted(reason: .placeholder)
        } else {
            content
        }
    }
}

extension View {
    /// Marks a view that states usage, so a locked widget can hide it.
    func usageFigure() -> some View {
        modifier(UsageFigureRedaction())
    }
}

/// Glance surface for the system widget container: Pampas in light appearance,
/// warm graphite in dark (`AgentUsageColors.widgetSurface`). WidgetKit supplies
/// the outer shape and 16-point margins; this view must stay inside
/// `containerBackground` so StandBy and CarPlay can remove it.
struct WidgetProviderBackground: View {
    var body: some View {
        AgentUsageColors.widgetSurface
    }
}

/// Provider identity shared by every home-screen widget family. The mark stays
/// in the default group in accented mode; the percent and bar fill carry the accent.
struct WidgetProviderIdentity: View {
    let provider: AgentUsageKit.Provider
    var font: Font = .headline

    var body: some View {
        HStack(spacing: 5) {
            // Unsized, the mark tracks the font like an SF Symbol.
            ProviderIcon(provider)
                .foregroundStyle(AgentUsageColors.usageProgress)
            Text(provider.displayName)
                .foregroundStyle(.primary)
        }
            .font(font)
            .fontWeight(.semibold)
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(provider.displayName)
    }
}

/// A glance status: the one vocabulary every widget family and the Live
/// Activity use for symbol, tint, words and the reset line.
///
/// Order of precedence: locked, past its reset (waiting), stale, extra usage,
/// limit reached, runs out early, on track (with a projection), and no
/// forecast (green pace without a projection, shown grey, never a green check).
struct WidgetPace {
    enum Kind: Equatable {
        /// Green: the allowance lasts to the reset, backed by a projection.
        case lasts
        /// Too early to tell, or no estimate possible: neutral grey.
        case noForecast
        /// Orange: projected to run out before the reset.
        case runsOut
        /// Red: at the limit and not on paid extra usage.
        case limitReached
        /// On paid extra usage: full red bar, plum status.
        case extraUsage
        /// Data older than the stale threshold: value kept but dimmed.
        case stale
        /// The provider locked the window.
        case locked
        /// Past its reset date, waiting for the next period's data.
        case waiting
        /// Another live window of the same provider is at its limit.
        case blocked
    }

    /// Opacity for the hero percent and bar while the data is stale.
    static let staleOpacity = 0.45

    let kind: Kind
    /// SF Symbol for the status line. Size it with `imageScale`, relative to the words.
    let symbol: String
    /// Colour of the status symbol (and the words where a surface colours them).
    let tint: Color
    /// Status words: "On track", "Runs out 3:40 pm", "Extra usage, +12%", "As of 2:10 pm".
    let words: String
    /// Reset line: "Resets 4:52 pm", "Resets Thu 9:00", "Use reset by 3:59 pm"
    /// while a banked reset is about to expire, or else "Back at 4:52 pm" at the limit.
    let resetWords: String
    /// Bar fill colour: red for limit reached and extra usage, the pace colour
    /// otherwise, and grey for neutral states.
    let barTint: Color
    /// No pace colour: no forecast, stale, locked, waiting. The bar fills grey.
    let isNeutral: Bool
    /// Stale: dim the hero percent and bar to `staleOpacity`.
    let dims: Bool
    /// Whether the bar shows the used value. Locked and waiting windows draw an empty track.
    let showsUsage: Bool

    /// - Parameters:
    ///   - isStale: The data is older than the stale threshold.
    ///   - fetchedAt: When the data was fetched, for "As of 2:10 pm".
    ///   - approximateRunOut: "Runs out about 3:40 pm" (Live Activity wording).
    init(
        usage: UsageWindow,
        now: Date,
        isStale: Bool = false,
        fetchedAt: Date? = nil,
        approximateRunOut: Bool = false
    ) {
        let resetText = usage.deadlineClockText(at: now)
        if usage.lockedReason != nil {
            self.init(kind: .locked, symbol: "lock.fill", tint: .secondary, words: "Locked",
                      resetWords: resetText, barTint: .secondary, showsUsage: false)
        } else if usage.pace(at: now) == nil {
            self.init(kind: .waiting, symbol: "arrow.clockwise.circle.fill", tint: .secondary,
                      words: "Waiting for update", resetWords: resetText, barTint: .secondary,
                      showsUsage: false)
        } else if isStale {
            let words = fetchedAt.map { "As of \($0.formatted(date: .omitted, time: .shortened))" }
                ?? "Not up to date"
            self.init(kind: .stale, symbol: "clock.arrow.circlepath", tint: .secondary,
                      words: words, resetWords: resetText, barTint: .secondary)
        } else if usage.isUsingExtraUsage {
            self.init(kind: .extraUsage, symbol: "plus.circle.fill", tint: AgentUsageColors.extraUsageAccent,
                      words: "Extra usage, +\(usage.extraUsagePercent)%", resetWords: resetText,
                      barTint: Pace.limitReached.tint)
        } else if usage.pace(at: now) == .limitReached {
            self.init(kind: .limitReached, symbol: Pace.limitReached.symbol, tint: Pace.limitReached.tint,
                      words: Pace.limitReached.label, resetWords: Self.backWords(for: usage, now: now),
                      barTint: Pace.limitReached.tint)
        } else if usage.pace(at: now) == .runsOutEarly {
            let words = usage.runOutText(at: now, approximate: approximateRunOut) ?? Pace.runsOutEarly.label
            self.init(kind: .runsOut, symbol: Pace.runsOutEarly.symbol, tint: Pace.runsOutEarly.tint,
                      words: words, resetWords: resetText, barTint: Pace.runsOutEarly.tint)
        } else if usage.hasProjection(at: now) {
            self.init(kind: .lasts, symbol: Pace.onTrack.symbol, tint: Pace.onTrack.tint,
                      words: Pace.onTrack.label, resetWords: resetText, barTint: Pace.onTrack.tint)
        } else {
            let words = usage.elapsedFraction(at: now) == nil ? UsageWindow.noEstimateLabel : "Too early to tell"
            self.init(kind: .noForecast, symbol: "clock", tint: .secondary, words: words,
                      resetWords: resetText, barTint: .secondary)
        }
    }

    private init(
        kind: Kind,
        symbol: String,
        tint: Color,
        words: String,
        resetWords: String,
        barTint: Color,
        showsUsage: Bool = true
    ) {
        self.kind = kind
        self.symbol = symbol
        self.tint = tint
        self.words = words
        self.resetWords = resetWords
        self.barTint = barTint
        self.isNeutral = [.noForecast, .stale, .locked, .waiting].contains(kind)
        self.dims = kind == .stale
        self.showsUsage = showsUsage
    }

    /// The status for a window that has headroom while `blocker`, another live
    /// window of the same provider, is at its limit: "Week limit reached",
    /// with the reset line (`backWords`) from the blocker. The bar keeps the
    /// shown window's own colour (`base`), as every surface draws it.
    static func blocked(by blocker: UsageWindow, base: WidgetPace, now: Date) -> WidgetPace {
        // "Week, all models" names the period first; the status needs only "Week".
        let period = blocker.limitName.components(separatedBy: ", ").first ?? blocker.limitName
        return WidgetPace(
            kind: .blocked,
            symbol: Pace.limitReached.symbol,
            tint: Pace.limitReached.tint,
            words: "\(period) limit reached",
            resetWords: backWords(for: blocker, now: now),
            barTint: base.barTint
        )
    }

    /// The first of `windows`, other than `shown`, that is at its limit (or
    /// locked) and not on paid extra usage, as of `now`. Use it to decide
    /// whether to show `blocked(by:base:now:)` for `shown`.
    static func blockingWindow(
        among windows: [UsageWindow],
        excluding shown: UsageWindow,
        now: Date
    ) -> UsageWindow? {
        windows.first { window in
            window.id != shown.id
                && !window.isUsingExtraUsage
                && window.pace(at: now) == .limitReached
        }
    }

    /// "Back at 4:52 pm" for a reset later today, "Back Thu 9:00" or "Back 1 Jan"
    /// further out. "Use reset by 3:59 pm" while a banked reset that is about to expire can end
    /// the wait sooner. Falls back to the reset text when there is no future reset.
    static func backWords(for usage: UsageWindow, now: Date) -> String {
        if usage.resetToUseBy(at: now) != nil { return usage.deadlineClockText(at: now) }
        guard usage.hasResetDate, usage.resetsAt > now else { return usage.resetClockText(at: now) }
        let clock = UsageWindow.resetClockLabel(for: usage.resetsAt, now: now)
        return Calendar.current.isDate(usage.resetsAt, inSameDayAs: now) ? "Back at \(clock)" : "Back \(clock)"
    }
}


extension WidgetPace {
    /// Whether a list row shows the status symbol. Lists keep the glyph for the
    /// states that need attention; "On track" and "Too early to tell" read
    /// from their colour and words alone.
    var flagsAttention: Bool {
        kind != .lasts && kind != .noForecast
    }

    /// Opacity of the hero percent and bar. Stale data dims to `staleOpacity`
    /// in full colour. Accented and vibrant modes flatten colour, so a deep dim
    /// would leave the value unreadable there; they dim less and let the
    /// "As of" status carry the staleness.
    static func valueOpacity(dims: Bool, in mode: WidgetRenderingMode) -> Double {
        guard dims else { return 1 }
        return mode == .fullColor ? staleOpacity : 0.7
    }
}

/// The pace bar for glance surfaces: no tinted elapsed region, a "where you
/// should be" tick that disappears once the bar is full, and the fill in the
/// accented group. `PaceBarGaugeStyle` draws custom shapes, so `.redacted`
/// never touches it: blank it while a placeholder or privacy redaction is
/// active, and for locked or rolled-over windows. Neutral and stale states
/// fill grey; stale dims the bar.
struct WidgetRedactablePaceBar: View {
    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.widgetRenderingMode) private var renderingMode

    let usage: UsageWindow
    let now: Date
    var isStale: Bool = false

    var body: some View {
        let pace = WidgetPace(usage: usage, now: now, isStale: isStale)
        if redactionReasons.isEmpty, pace.showsUsage {
            PaceBar(
                usage: usage,
                now: now,
                tint: pace.barTint,
                showsTickAtLimit: false,
                accentsFill: true
            )
            .opacity(WidgetPace.valueOpacity(dims: pace.dims, in: renderingMode))
        } else {
            Gauge(value: 0) { Text("Usage") }
                .gaugeStyle(PaceBarGaugeStyle(elapsed: nil, tint: .secondary))
        }
    }
}

/// The hero figure: "82%" in rounded bold with monospaced digits, sized by a
/// text style so it follows Dynamic Type, in the accented group, and dimmed
/// while stale.
struct WidgetPercentText: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    let usage: UsageWindow
    let style: Font.TextStyle
    var dims: Bool = false

    var body: some View {
        Text("\(usage.percentUsed)%")
            .font(.system(style))
            .fontDesign(.rounded)
            .fontWeight(.bold)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .widgetAccentable()
            .opacity(WidgetPace.valueOpacity(dims: dims, in: renderingMode))
            .usageFigure()
    }
}

/// "Claude · Session" for list rows: mark, provider name, and the short window
/// name. A row without a provider is a further window of the group above,
/// indented so its name lines up with the provider name.
struct WidgetWindowTitle: View {
    let provider: AgentUsageKit.Provider?
    let limitName: String

    var body: some View {
        HStack(spacing: 5) {
            if let provider {
                ProviderIcon(provider)
                    .foregroundStyle(AgentUsageColors.usageProgress)
                Text(provider.displayName)
                    .fontWeight(.semibold)
                    .layoutPriority(1)
                Text("· \(limitName)")
                    .foregroundStyle(.secondary)
            } else {
                // Keeps the provider mark's width so the names line up.
                Image(systemName: "square")
                    .hidden()
                Text(limitName)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

/// The status line: symbol sized relative to the words, both in the pace tint.
struct WidgetStatusLabel: View {
    let pace: WidgetPace
    var showsSymbol: Bool = true

    var body: some View {
        HStack(spacing: 3) {
            if showsSymbol {
                Image(systemName: pace.symbol)
                    .imageScale(.small)
            }
            Text(pace.words)
        }
        .fontWeight(.semibold)
        .foregroundStyle(pace.tint)
        .lineLimit(1)
        .usageFigure()
    }
}

/// One window in a Large group: title and percent, the bar, then status on the
/// left and the reset on the right. Pass `provider` for the group's first row.
struct WidgetUsageRow: View {
    let provider: AgentUsageKit.Provider?
    let usage: UsageWindow
    let pace: WidgetPace
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                WidgetWindowTitle(provider: provider, limitName: usage.limitName)
                    .font(.widgetFootnote)
                Spacer(minLength: 4)
                WidgetPercentText(usage: usage, style: .headline, dims: pace.dims)
                    .fixedSize()
            }

            WidgetRedactablePaceBar(usage: usage, now: now, isStale: pace.kind == .stale)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                WidgetStatusLabel(pace: pace, showsSymbol: pace.flagsAttention)
                Spacer(minLength: 4)
                Text(pace.resetWords)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
                    .usageFigure()
            }
            .font(.widgetCaption2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetPace.accessibilityLabel(provider: provider, usage: usage))
        .accessibilityValue(pace.accessibilityValue(for: usage))
        .accessibilityHint(pace.resetWords)
    }
}

extension WidgetPace {
    /// "Claude, Current session usage": the full window name, not `limitName`.
    static func accessibilityLabel(provider: AgentUsageKit.Provider?, usage: UsageWindow) -> String {
        if let provider {
            return "\(provider.displayName), \(usage.displayName) usage"
        }
        return "\(usage.displayName) usage"
    }

    /// "82 percent used, Runs out 3:40 pm".
    func accessibilityValue(for usage: UsageWindow) -> String {
        "\(usage.percentUsed) percent used, \(words)"
    }
}
