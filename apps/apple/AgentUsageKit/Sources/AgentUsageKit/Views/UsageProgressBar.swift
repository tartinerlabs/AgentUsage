//
//  UsageProgressBar.swift
//  AgentUsageKit
//
//  Canonical linear usage indicator shared by app and extension surfaces.
//

import SwiftUI
import WidgetKit

/// The canonical AgentUsage progress track.
///
/// This preserves the iOS usage-row grammar: an 8-point fill over a secondary
/// 20%-opacity track, with 25/50/75% dividers and 4-point corners. A usage
/// window fills with its semantic status colour; a bare progress value uses
/// the neutral primary.
public struct UsageProgressBar: View {
    /// Normalized progress in the closed range `0...1`.
    public let progress: Double
    let tint: Color

    public init(progress: Double, tint: Color = AgentUsageColors.usageProgress) {
        // `min`/`max` pass NaN straight through, so reject non-finite values first.
        self.progress = progress.isFinite ? min(max(progress, 0), 1) : 0
        self.tint = tint
    }

    /// Fills with the window's semantic status colour. Only use this where the
    /// matching status symbol is also shown — a status colour never travels alone.
    public init(usage: UsageWindow, now: Date) {
        self.init(progress: usage.normalized, tint: usage.status(from: now).color)
    }

    public var body: some View {
        Gauge(value: progress) {
            Text("Usage")
        }
        .gaugeStyle(UsageBarGaugeStyle(tint: tint, showsTicks: true))
    }
}

/// The 8-point, 4-point-radius bar shared by every linear meter in the app.
///
/// `Gauge` ignores `markedValueLabels` and `GaugeStyleConfiguration` does not
/// expose them, so the quarter dividers are drawn here rather than passed in.
public struct UsageBarGaugeStyle: GaugeStyle {
    let tint: Color
    let track: Color
    let showsTicks: Bool

    public init(
        tint: Color,
        track: Color = Color.secondary.opacity(0.2),
        showsTicks: Bool = false
    ) {
        self.tint = tint
        self.track = track
        self.showsTicks = showsTicks
    }

    /// Drawn with shapes rather than a `GeometryReader`: widget layout on iOS 27
    /// traps in `GeometryReaderLayout.placeSubviews` when a measured width goes
    /// non-finite, while a shape only ever sees its final rect.
    public func makeBody(configuration: Configuration) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .fill(track)

            UsageBarFill(fraction: configuration.value)
                .fill(tint)

            if showsTicks {
                UsageBarTicks()
                    .fill(Color.primary.opacity(0.15))
            }
        }
        .frame(height: 8)
    }
}

/// A usage window's pace bar: the fill is what has been used, in the pace colour,
/// over a lighter region and a tick showing how far through the window you are.
///
/// A window with no elapsed value (no reset date, one-time credit) draws a plain
/// fill with no tick. A window past its reset date (rolled over, or an expired
/// one-time allowance) draws an empty neutral track.
public struct PaceBar: View {
    let progress: Double
    let elapsed: Double?
    let tint: Color
    let showsElapsedRegion: Bool
    let showsTickAtLimit: Bool
    let accentsFill: Bool

    /// - Parameters:
    ///   - tint: Overrides the pace colour of the fill (e.g. `.secondary` for a
    ///     neutral or stale glance). Ignored for a window past its reset.
    ///   - showsElapsedRegion: Draw the tinted elapsed region. Glance surfaces
    ///     (widgets, Live Activity) pass false and keep only the tick.
    ///   - showsTickAtLimit: Keep the elapsed tick once the fill is full.
    ///   - accentsFill: Put the fill in the widget accented group.
    public init(
        usage: UsageWindow,
        now: Date,
        tint: Color? = nil,
        showsElapsedRegion: Bool = true,
        showsTickAtLimit: Bool = true,
        accentsFill: Bool = false
    ) {
        if let pace = usage.pace(at: now) {
            progress = usage.normalized
            elapsed = usage.elapsedFraction(at: now)
            self.tint = tint ?? pace.tint
        } else {
            progress = 0
            elapsed = nil
            self.tint = .secondary
        }
        self.showsElapsedRegion = showsElapsedRegion
        self.showsTickAtLimit = showsTickAtLimit
        self.accentsFill = accentsFill
    }

    public var body: some View {
        Gauge(value: progress) {
            Text("Usage")
        }
        .gaugeStyle(
            PaceBarGaugeStyle(
                elapsed: elapsed,
                tint: tint,
                showsElapsedRegion: showsElapsedRegion,
                showsTickAtLimit: showsTickAtLimit,
                accentsFill: accentsFill
            )
        )
    }
}

/// The pace bar's look: an 8-point track, the elapsed region at `tint` 30%
/// opacity, the used fill in `tint`, and a 2-point elapsed tick in the primary
/// colour that stays visible once the fill has passed it. Shapes only, as in
/// `UsageBarGaugeStyle`.
///
/// Glance surfaces pass `showsElapsedRegion: false` and `showsTickAtLimit: false`:
/// no tinted elapsed region, and no tick once the bar is full. The defaults keep
/// the in-app look.
public struct PaceBarGaugeStyle: GaugeStyle {
    /// How far through the window you are, `0...1`, or nil for no elapsed region or tick.
    let elapsed: Double?
    let tint: Color
    let showsElapsedRegion: Bool
    let showsTickAtLimit: Bool
    let accentsFill: Bool

    public init(
        elapsed: Double?,
        tint: Color,
        showsElapsedRegion: Bool = true,
        showsTickAtLimit: Bool = true,
        accentsFill: Bool = false
    ) {
        self.elapsed = elapsed.map { $0.isFinite ? min(max($0, 0), 1) : 0 }
        self.tint = tint
        self.showsElapsedRegion = showsElapsedRegion
        self.showsTickAtLimit = showsTickAtLimit
        self.accentsFill = accentsFill
    }

    /// Whether the elapsed tick is drawn for a gauge value.
    func showsTick(value: Double) -> Bool {
        guard elapsed != nil else { return false }
        return showsTickAtLimit || value < 1
    }

    public func makeBody(configuration: Configuration) -> some View {
        ZStack {
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.secondary.opacity(0.18))

                if showsElapsedRegion, let elapsed {
                    UsageBarFill(fraction: elapsed)
                        .fill(tint.opacity(0.3))
                }

                UsageBarFill(fraction: configuration.value)
                    .fill(tint)
                    .widgetAccentable(accentsFill)
            }
            .frame(height: 8)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            if let elapsed, showsTick(value: configuration.value) {
                ElapsedTick(fraction: elapsed)
                    .fill(Color.primary)
            }
        }
        .frame(height: 14)
    }
}

/// A 2-point line, the full height of the gauge, at `fraction` of its width.
/// Hidden at 0 and 1, where it would sit on the track's ends.
struct ElapsedTick: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        guard rect.width.isFinite, clamped > 0, clamped < 1 else { return Path() }
        let x = min(max(rect.minX + rect.width * clamped - 1, rect.minX), rect.maxX - 2)
        return Path(roundedRect: CGRect(x: x, y: rect.minY, width: 2, height: rect.height), cornerRadius: 1)
    }
}

/// The leading `fraction` of the track, keeping the track's 4-point corners.
private struct UsageBarFill: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        guard rect.width.isFinite, clamped > 0 else { return Path() }
        var fill = rect
        fill.size.width = rect.width * clamped
        return RoundedRectangle(cornerRadius: 4).path(in: fill)
    }
}

/// One-point dividers at 25%, 50% and 75% of the track.
private struct UsageBarTicks: Shape {
    func path(in rect: CGRect) -> Path {
        guard rect.width.isFinite else { return Path() }
        var path = Path()
        for position in [0.25, 0.5, 0.75] {
            path.addRect(CGRect(x: rect.minX + rect.width * position, y: rect.minY, width: 1, height: rect.height))
        }
        return path
    }
}

#Preview("Pace bars") {
    let now = Date()
    let hour: TimeInterval = 60 * 60
    func window(_ utilization: Double, elapsed: Double, lockedReason: String? = nil) -> UsageWindow {
        UsageWindow(
            utilization: utilization,
            resetsAt: now.addingTimeInterval(5 * hour * (1 - elapsed)),
            windowID: "session",
            displayName: "Current session",
            totalDuration: 5 * hour,
            lockedReason: lockedReason
        )
    }
    return VStack(alignment: .leading, spacing: 12) {
        PaceBar(usage: window(30, elapsed: 0.6), now: now)
        PaceBar(usage: window(45, elapsed: 0.19), now: now)
        PaceBar(usage: window(82, elapsed: 0.5), now: now)
        PaceBar(usage: window(100, elapsed: 0.7), now: now)
        PaceBar(usage: UsageWindow(utilization: 40, resetsAt: .distantFuture, windowType: .session), now: now)
        PaceBar(usage: window(60, elapsed: 0.5), now: now.addingTimeInterval(4 * hour))
    }
    .padding()
    .frame(width: 280)
}
