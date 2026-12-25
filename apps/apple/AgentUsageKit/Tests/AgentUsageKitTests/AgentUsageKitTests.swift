//
//  AgentUsageKitTests.swift
//  AgentUsageKit
//

import Testing
import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@testable import AgentUsageKit

private func expectSameColor(
    _ actual: Color,
    _ expected: Color,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let environment = EnvironmentValues()
    let actual = actual.resolve(in: environment)
    let expected = expected.resolve(in: environment)
    let tolerance: Float = 0.0001

    #expect(abs(actual.red - expected.red) < tolerance, sourceLocation: sourceLocation)
    #expect(abs(actual.green - expected.green) < tolerance, sourceLocation: sourceLocation)
    #expect(abs(actual.blue - expected.blue) < tolerance, sourceLocation: sourceLocation)
    #expect(abs(actual.opacity - expected.opacity) < tolerance, sourceLocation: sourceLocation)
}

private func resolvedRGB(_ color: Color, colorScheme: ColorScheme) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
    #if os(macOS)
    let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)!
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0
    appearance.performAsCurrentDrawingAppearance {
        NSColor(color).usingColorSpace(.sRGB)?.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    }
    return (red, green, blue, alpha)
    #else
    let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0
    UIColor(color).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    return (red, green, blue, alpha)
    #endif
}

private func expectResolvedColor(
    _ actual: Color,
    _ expected: Color,
    colorScheme: ColorScheme,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let actual = resolvedRGB(actual, colorScheme: colorScheme)
    let expected = resolvedRGB(expected, colorScheme: colorScheme)
    let tolerance: CGFloat = 0.0001

    #expect(abs(actual.0 - expected.0) < tolerance, sourceLocation: sourceLocation)
    #expect(abs(actual.1 - expected.1) < tolerance, sourceLocation: sourceLocation)
    #expect(abs(actual.2 - expected.2) < tolerance, sourceLocation: sourceLocation)
    #expect(abs(actual.3 - expected.3) < tolerance, sourceLocation: sourceLocation)
}

// MARK: - Design Token Tests

@Suite("AgentUsageColors")
struct AgentUsageColorsTests {
    @Test @MainActor func fixedApplicationRolesMatchDesignSystem() {
        expectSameColor(
            AgentUsageColors.iconPacificBlue,
            Color(red: 113 / 255, green: 151 / 255, blue: 212 / 255)
        )
        expectSameColor(
            AgentUsageColors.iconGraphite,
            Color(red: 55 / 255, green: 58 / 255, blue: 65 / 255)
        )
        expectSameColor(
            AgentUsageColors.iconIce,
            Color(red: 245 / 255, green: 246 / 255, blue: 248 / 255)
        )
        expectSameColor(
            AgentUsageColors.iconBackground,
            Color(red: 250 / 255, green: 244 / 255, blue: 239 / 255)
        )
        expectSameColor(
            AgentUsageColors.brandSecondary,
            Color(red: 113 / 255, green: 151 / 255, blue: 212 / 255)
        )
        expectSameColor(
            AgentUsageColors.brandBackground,
            Color(red: 244 / 255, green: 243 / 255, blue: 238 / 255)
        )
        expectSameColor(
            AgentUsageColors.extraUsageAccent,
            Color(red: 139 / 255, green: 94 / 255, blue: 131 / 255)
        )
        expectSameColor(extraUsageAccentColor, AgentUsageColors.extraUsageAccent)
    }

    @Test @MainActor func glanceSurfaceAndExtraUsageAdaptToAppearance() {
        expectResolvedColor(
            AgentUsageColors.widgetSurface,
            AgentUsageColors.brandBackground,
            colorScheme: .light
        )
        expectResolvedColor(
            AgentUsageColors.widgetSurface,
            AgentUsageColors.brandBackgroundDark,
            colorScheme: .dark
        )
        expectResolvedColor(
            AgentUsageColors.extraUsageAccent,
            Color(red: 139 / 255, green: 94 / 255, blue: 131 / 255),
            colorScheme: .light
        )
        expectResolvedColor(
            AgentUsageColors.extraUsageAccent,
            Color(red: 185 / 255, green: 138 / 255, blue: 176 / 255),
            colorScheme: .dark
        )
    }

    /// The app tint carries no hue — status colours are the only colour in the UI —
    /// and it contrasts with the background in both appearances.
    @Test func usageProgressIsNeutralInBothAppearances() {
        for scheme in [ColorScheme.light, .dark] {
            let (red, green, blue, _) = resolvedRGB(AgentUsageColors.usageProgress, colorScheme: scheme)
            #expect(abs(red - green) < 0.0001 && abs(green - blue) < 0.0001)
        }
        #expect(resolvedRGB(AgentUsageColors.usageProgress, colorScheme: .light).0 < 0.3)
        #expect(resolvedRGB(AgentUsageColors.usageProgress, colorScheme: .dark).0 > 0.7)
    }
}

@Suite("UsageProgressBar")
struct UsageProgressBarTests {
    @Test @MainActor func progressIsClampedToValidGaugeRange() {
        #expect(UsageProgressBar(progress: -0.1).progress == 0)
        #expect(UsageProgressBar(progress: 0.42).progress == 0.42)
        #expect(UsageProgressBar(progress: 1.1).progress == 1)
        #expect(UsageProgressBar(progress: .nan).progress == 0)
        #expect(UsageProgressBar(progress: .infinity).progress == 0)
    }

    @Test @MainActor func usageFillUsesSemanticStatusColor() {
        let now = Date()
        for utilization in [10.0, 80, 94] {
            let usage = UsageWindow(
                utilization: utilization,
                resetsAt: now.addingTimeInterval(3600),
                windowType: .session
            )
            #expect(UsageProgressBar(usage: usage, now: now).tint == usage.status(from: now).color)
        }
    }
}

@Suite("PaceBar")
struct PaceBarTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let rect = CGRect(x: 0, y: 0, width: 200, height: 14)

    @Test @MainActor func elapsedIsClampedAndNonFiniteBecomesZero() {
        #expect(PaceBarGaugeStyle(elapsed: -0.2, tint: .green).elapsed == 0)
        #expect(PaceBarGaugeStyle(elapsed: 0.4, tint: .green).elapsed == 0.4)
        #expect(PaceBarGaugeStyle(elapsed: 1.3, tint: .green).elapsed == 1)
        #expect(PaceBarGaugeStyle(elapsed: .nan, tint: .green).elapsed == 0)
        #expect(PaceBarGaugeStyle(elapsed: .infinity, tint: .green).elapsed == 0)
        #expect(PaceBarGaugeStyle(elapsed: nil, tint: .green).elapsed == nil)
    }

    @Test @MainActor func tickAtLimitFollowsTheGlanceOption() {
        let inApp = PaceBarGaugeStyle(elapsed: 0.5, tint: .red)
        #expect(inApp.showsTick(value: 1))
        let glance = PaceBarGaugeStyle(elapsed: 0.5, tint: .red, showsTickAtLimit: false)
        #expect(glance.showsTick(value: 0.8))
        #expect(!glance.showsTick(value: 1))
        #expect(!PaceBarGaugeStyle(elapsed: nil, tint: .red).showsTick(value: 0.5))
    }

    @Test @MainActor func barTintOverrideKeepsTheValue() {
        let duration: TimeInterval = 5 * 60 * 60
        let usage = UsageWindow(
            utilization: 30,
            resetsAt: now.addingTimeInterval(duration * 0.9),
            windowID: "session",
            displayName: "Current session",
            totalDuration: duration
        )
        let bar = PaceBar(usage: usage, now: now, tint: .secondary)
        #expect(bar.progress == 0.3)
        #expect(bar.tint == Color.secondary)
    }

    @Test @MainActor func tickIsHiddenAtTheEndsAndForNonFiniteInput() {
        for fraction in [0.0, 1.0, -0.5, 1.5, .nan, .infinity] {
            #expect(ElapsedTick(fraction: fraction).path(in: rect).isEmpty)
        }
        let infiniteRect = CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 14)
        #expect(ElapsedTick(fraction: 0.5).path(in: infiniteRect).isEmpty)
    }

    @Test @MainActor func tickIsTwoPointsWideAtTheElapsedFraction() {
        let bounds = ElapsedTick(fraction: 0.25).path(in: rect).boundingRect
        #expect(bounds.width == 2)
        #expect(bounds.height == rect.height)
        #expect(bounds.midX == 50)
        // Near the ends the tick stays inside the track.
        #expect(ElapsedTick(fraction: 0.001).path(in: rect).boundingRect.minX == 0)
        #expect(ElapsedTick(fraction: 0.999).path(in: rect).boundingRect.maxX == rect.width)
    }

    @Test @MainActor func barUsesPaceTintAndElapsedFraction() {
        let duration: TimeInterval = 5 * 60 * 60
        let usage = UsageWindow(
            utilization: 82,
            resetsAt: now.addingTimeInterval(duration / 2),
            windowID: "session",
            displayName: "Current session",
            totalDuration: duration
        )
        let bar = PaceBar(usage: usage, now: now)
        #expect(bar.progress == 0.82)
        #expect(bar.elapsed == 0.5)
        #expect(bar.tint == Pace.runsOutEarly.tint)
    }

    @Test @MainActor func barWithoutElapsedValueHasNoTick() {
        let usage = UsageWindow(utilization: 40, resetsAt: .distantFuture, windowType: .session)
        let bar = PaceBar(usage: usage, now: now)
        #expect(bar.elapsed == nil)
        #expect(bar.progress == 0.4)
        #expect(bar.tint == Pace.onTrack.tint)
    }

    @Test @MainActor func rolledOverWindowIsAnEmptyNeutralTrack() {
        let usage = UsageWindow(
            utilization: 60,
            resetsAt: now.addingTimeInterval(-60),
            windowID: "session",
            displayName: "Current session",
            totalDuration: 5 * 60 * 60
        )
        let bar = PaceBar(usage: usage, now: now)
        #expect(bar.progress == 0)
        #expect(bar.elapsed == nil)
        #expect(bar.tint == Color.secondary)
    }
}

// MARK: - UsageStatus Tests

@Suite("UsageStatus")
struct UsageStatusTests {
    @Test func labels() {
        #expect(UsageStatus.onTrack.label == "Low")
        #expect(UsageStatus.warning.label == "Moderate")
        #expect(UsageStatus.critical.label == "High")
    }

    @Test func icons() {
        #expect(UsageStatus.onTrack.icon == "checkmark.circle.fill")
        #expect(UsageStatus.warning.icon == "exclamationmark.triangle.fill")
        #expect(UsageStatus.critical.icon == "xmark.circle.fill")
    }

    @Test func colorsUseSystemSemanticRoles() {
        expectSameColor(UsageStatus.onTrack.color, .green)
        expectSameColor(UsageStatus.warning.color, .orange)
        expectSameColor(UsageStatus.critical.color, .red)
    }

    @Test func codable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for status in [UsageStatus.onTrack, .warning, .critical] {
            let data = try encoder.encode(status)
            let decoded = try decoder.decode(UsageStatus.self, from: data)
            #expect(decoded == status)
        }
    }

    @Test func comparableOrdersBySeverity() {
        #expect(UsageStatus.onTrack < UsageStatus.warning)
        #expect(UsageStatus.warning < UsageStatus.critical)
        #expect(UsageStatus.onTrack < UsageStatus.critical)
        #expect(max(UsageStatus.onTrack, UsageStatus.critical) == .critical)
    }
}

@Suite("UsageWindow.Trend")
struct UsageWindowTrendTests {
    @Test func presentationMappingsStayInParityAcrossSurfaces() {
        #expect(UsageWindow.Trend.increasing.icon == "arrow.up.right")
        #expect(UsageWindow.Trend.stable.icon == "arrow.right")
        #expect(UsageWindow.Trend.decreasing.icon == "arrow.down.right")

        #expect(UsageWindow.Trend.increasing.accessibilityLabel == "increasing")
        #expect(UsageWindow.Trend.stable.accessibilityLabel == "stable")
        #expect(UsageWindow.Trend.decreasing.accessibilityLabel == "decreasing")

        expectSameColor(UsageWindow.Trend.increasing.color, .orange)
        expectSameColor(UsageWindow.Trend.stable.color, .secondary)
        expectSameColor(UsageWindow.Trend.decreasing.color, .green)
    }
}

// MARK: - UsageWindowType Tests

@Suite("Provider")
struct ProviderTests {
    @Test func presentationMappingsMatchDesignSystem() {
        #expect(Provider.claude.displayName == "Claude")
        #expect(Provider.claude.iconName == "sparkles")
        #expect(Provider.claude.markAssetName == "ClaudeProviderMark")

        #expect(Provider.codex.displayName == "Codex")
        #expect(Provider.codex.iconName == "chevron.left.forwardslash.chevron.right")
        #expect(Provider.codex.markAssetName == "CodexProviderMark")

        #expect(Provider.openCode.iconName == "curlybraces")
        #expect(Provider.openCodeGo.iconName == "curlybraces")
        #expect(Provider.openCode.markAssetName == "OpenCodeProviderMark")
        #expect(Provider.openCodeGo.markAssetName == "OpenCodeProviderMark")

        #expect(Provider.grok.displayName == "Grok")
        #expect(Provider.grok.iconName == "bolt.fill")
        #expect(Provider.grok.markAssetName == "GrokProviderMark")

        #expect(Set(Provider.allCases.map(\.markAssetName)).count == 5)
        for provider in Provider.allCases {
            #expect(provider.hasMarkAsset)
        }
    }

    @Test func linksAreProviderMetadataNotViewSwitches() {
        #expect(Provider.claude.links.map(\.label) == ["Status", "Usage"])
        #expect(Provider.claude.links.map(\.urlString) == [
            "https://status.anthropic.com",
            "https://claude.ai/settings/usage",
        ])

        #expect(Provider.codex.links.map(\.label) == ["Status", "Usage"])
        #expect(Provider.codex.links.map(\.urlString) == [
            "https://status.openai.com",
            "https://platform.openai.com/usage",
        ])

        #expect(Provider.grok.links.map(\.label) == ["Status", "Usage", "Console"])
        #expect(Provider.grok.links.map(\.urlString) == [
            "https://status.x.ai",
            "https://grok.com/?_s=usage",
            "https://console.x.ai",
        ])

        #expect(Provider.openCode.links.isEmpty)
        #expect(Provider.openCodeGo.links.isEmpty)
        #expect(Provider.claude.links.allSatisfy { $0.url != nil })
    }

    @Test func displayNamesDistinguishOpenCodeOfferings() {
        #expect(Provider.openCode.displayName == "OpenCode Zen")
        #expect(Provider.openCodeGo.displayName == "OpenCode Go")
    }

    @Test func cursorIsNoLongerAProvider() {
        // Cursor became Grok Build; stored "cursor" values must not decode.
        #expect(Provider(rawValue: "cursor") == nil)
    }

    @Test func grokIsAnAdditiveRateWindowAndTokenCostProvider() throws {
        #expect(Provider.grok.displayName == "Grok")
        #expect(Provider.grok.iconName == "bolt.fill")
        #expect(Provider.grok.capabilities == [.rateWindows, .tokenCost])
        #expect(Provider.grok.supports(.rateWindows))
        #expect(Provider.grok.pricingProviderKey == "xai")
        #expect(Provider.antigravity.capabilities == [.rateWindows])
        #expect(Provider.antigravity.pricingProviderKey == nil)

        let data = try JSONEncoder().encode(Provider.grok)
        #expect(try JSONDecoder().decode(Provider.self, from: data) == .grok)
    }
}

@Suite("UsageActivitySelection")
struct UsageActivitySelectionTests {
    @Test func providerSelectionsRoundTripIncludingCustomWindow() throws {
        let selections = [
            UsageActivitySelection(provider: .claude, windowID: "session"),
            UsageActivitySelection(provider: .codex, windowID: "codex-weekly"),
            UsageActivitySelection(provider: .antigravity, windowID: "antigravity.dynamic.usage-2026"),
        ]

        let data = try JSONEncoder().encode(selections)
        let decoded = try JSONDecoder().decode([UsageActivitySelection].self, from: data)

        #expect(decoded == selections)
        #expect(decoded.last?.windowID.rawValue == "antigravity.dynamic.usage-2026")
    }

    @Test func mostUrgentPrefersCriticalAntigravityOverClaude() {
        let now = Date()
        let snapshots = [
            snapshot(provider: .claude, utilization: 45, resetsIn: 3_600, now: now, type: .session),
            snapshot(provider: .codex, utilization: 72, resetsIn: 3_600, now: now, type: .codexFiveHour),
            snapshot(provider: .antigravity, utilization: 92, resetsIn: 86_400, now: now, windowID: "antigravity.monthly"),
        ]

        let selection = UsageActivitySelection.mostUrgent(in: snapshots, now: now)

        #expect(selection?.provider == .antigravity)
        #expect(selection?.windowID.rawValue == "antigravity.monthly")
    }

    @Test func mostUrgentIgnoresExpiredWindowsAndSkipsGrok() {
        let now = Date()
        let snapshots = [
            snapshot(provider: .claude, utilization: 99, resetsIn: -60, now: now, type: .session),
            snapshot(provider: .codex, utilization: 40, resetsIn: 3_600, now: now, type: .codexFiveHour),
            ProviderUsageSnapshot(provider: .grok, windows: [], fetchedAt: now),
        ]

        let selection = UsageActivitySelection.mostUrgent(in: snapshots, now: now)

        #expect(selection?.provider == .codex)
        #expect(selection?.windowID.rawValue == UsageWindowType.codexFiveHour.rawValue)
    }

    @Test func mostUrgentReturnsNilWhenNoLiveWindows() {
        let now = Date()
        let snapshots = [
            snapshot(provider: .claude, utilization: 80, resetsIn: -60, now: now, type: .session),
        ]

        #expect(UsageActivitySelection.mostUrgent(in: snapshots, now: now) == nil)
        #expect(UsageActivitySelection.mostUrgent(in: [], now: now) == nil)
    }

    @Test func glanceWindowsOrderByRecencyAndHonorPreferredWindow() {
        let now = Date()
        let claude = ProviderUsageSnapshot(
            provider: .claude,
            windows: [
                UsageWindow(utilization: 20, resetsAt: now.addingTimeInterval(3_600), windowType: .session),
                UsageWindow(utilization: 88, resetsAt: now.addingTimeInterval(86_400), windowType: .opus),
            ],
            fetchedAt: now,
            lastUsedAt: now.addingTimeInterval(-7_200)
        )
        let codex = snapshot(
            provider: .codex,
            utilization: 50,
            resetsIn: 3_600,
            now: now,
            type: .codexFiveHour,
            lastUsedAt: now.addingTimeInterval(-3_600)
        )
        let antigravity = snapshot(
            provider: .antigravity,
            utilization: 92,
            resetsIn: 86_400,
            now: now,
            windowID: "antigravity.monthly",
            lastUsedAt: now.addingTimeInterval(-60)
        )

        let preferred = UsageActivitySelection(provider: .claude, windowID: "session")
        let glances = UsageActivitySelection.glanceWindows(
            in: [antigravity, claude, codex],
            preferring: preferred,
            now: now
        )

        #expect(glances.map(\.provider) == [.antigravity, .codex, .claude])
        #expect(glances.first?.window.windowID.rawValue == "antigravity.monthly")
        #expect(glances.last?.window.windowID.rawValue == "session")
        #expect(glances.contains { $0.provider == .grok } == false)
    }

    @Test func sortedByRecencyPutsDatedActivityFirstAndBreaksTiesCanonically() {
        let now = Date()
        let grok = ProviderUsageSnapshot(provider: .grok, windows: [], fetchedAt: now)
        let antigravity = snapshot(
            provider: .antigravity,
            utilization: 91,
            resetsIn: 3_600,
            now: now,
            windowID: "antigravity.monthly",
            lastUsedAt: now.addingTimeInterval(-3_600)
        )
        let claude = snapshot(
            provider: .claude,
            utilization: 20,
            resetsIn: 3_600,
            now: now,
            type: .session,
            lastUsedAt: now.addingTimeInterval(-60)
        )
        let expiredCodex = snapshot(
            provider: .codex,
            utilization: 99,
            resetsIn: -60,
            now: now,
            type: .codexFiveHour
        )

        let ordered = UsageActivitySelection.sortedByRecency(
            [grok, antigravity, expiredCodex, claude],
            now: now
        )

        #expect(ordered.map(\.provider) == [.claude, .antigravity, .codex, .grok])
    }

    @Test func sortedByRecencyUsesLiveUtilizationWhenActivityIsUnknown() {
        let now = Date()
        let grok = ProviderUsageSnapshot(provider: .grok, windows: [], fetchedAt: now)
        let antigravity = snapshot(
            provider: .antigravity,
            utilization: 91,
            resetsIn: 86_400,
            now: now,
            windowID: "antigravity.monthly"
        )
        let claude = snapshot(
            provider: .claude,
            utilization: 20,
            resetsIn: 3_600,
            now: now,
            type: .session
        )
        let expiredCodex = snapshot(
            provider: .codex,
            utilization: 99,
            resetsIn: -60,
            now: now,
            type: .codexFiveHour
        )

        let ordered = UsageActivitySelection.sortedByRecency(
            [grok, antigravity, expiredCodex, claude],
            now: now
        )

        #expect(ordered.map(\.provider) == [.antigravity, .claude, .codex, .grok])
    }

    @Test func sortedByRecencyPrefersSoonerResetWhenUtilizationTies() {
        let now = Date()
        let antigravity = snapshot(
            provider: .antigravity,
            utilization: 80,
            resetsIn: 86_400,
            now: now,
            windowID: "antigravity.monthly"
        )
        let claude = snapshot(
            provider: .claude,
            utilization: 80,
            resetsIn: 3_600,
            now: now,
            type: .session
        )

        let ordered = UsageActivitySelection.sortedByRecency([antigravity, claude], now: now)

        #expect(ordered.map(\.provider) == [.claude, .antigravity])
    }

    @Test func sortedByUrgencyPutsLiveQuotaBeforeEmptyWindowsAndBreaksTiesCanonically() {
        let now = Date()
        let grok = ProviderUsageSnapshot(provider: .grok, windows: [], fetchedAt: now)
        let antigravity = snapshot(
            provider: .antigravity,
            utilization: 91,
            resetsIn: 3_600,
            now: now,
            windowID: "antigravity.monthly"
        )
        let claude = snapshot(
            provider: .claude,
            utilization: 91,
            resetsIn: 3_600,
            now: now,
            type: .session
        )
        let expiredCodex = snapshot(
            provider: .codex,
            utilization: 99,
            resetsIn: -60,
            now: now,
            type: .codexFiveHour
        )

        let ordered = UsageActivitySelection.sortedByUrgency(
            [grok, antigravity, expiredCodex, claude],
            now: now
        )

        #expect(ordered.map(\.provider) == [.claude, .antigravity, .codex, .grok])
    }

    @Test func primaryWindowFallsBackToMostUrgentWhenPreferredIsExpired() {
        let now = Date()
        let snapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(
                    utilization: 30,
                    resetsAt: now.addingTimeInterval(-60),
                    windowType: .codexFiveHour
                ),
                UsageWindow(
                    utilization: 81,
                    resetsAt: now.addingTimeInterval(86_400),
                    windowType: .codexWeekly
                ),
            ],
            fetchedAt: now
        )
        let preferred = UsageActivitySelection(
            provider: .codex,
            windowID: UsageWindowID(rawValue: UsageWindowType.codexFiveHour.rawValue)
        )

        let window = snapshot.primaryWindow(preferring: preferred, now: now)

        #expect(window?.windowType == .codexWeekly)
    }

    private func snapshot(
        provider: Provider,
        utilization: Double,
        resetsIn: TimeInterval,
        now: Date,
        type: UsageWindowType? = nil,
        windowID: UsageWindowID? = nil,
        lastUsedAt: Date? = nil
    ) -> ProviderUsageSnapshot {
        let window: UsageWindow
        if let type {
            window = UsageWindow(
                utilization: utilization,
                resetsAt: now.addingTimeInterval(resetsIn),
                windowType: type
            )
        } else {
            window = UsageWindow(
                utilization: utilization,
                resetsAt: now.addingTimeInterval(resetsIn),
                windowID: windowID ?? "custom",
                displayName: "Usage",
                totalDuration: 86_400
            )
        }
        return ProviderUsageSnapshot(
            provider: provider,
            windows: [window],
            fetchedAt: now,
            lastUsedAt: lastUsedAt
        )
    }
}

@Suite("UsageWindowType")
struct UsageWindowTypeTests {
    @Test func displayNames() {
        #expect(UsageWindowType.session.displayName == "Current session")
        #expect(UsageWindowType.opus.displayName == "All models")
        #expect(UsageWindowType.sonnet.displayName == "Sonnet")
        #expect(UsageWindowType.fable.displayName == "Fable")

        #expect(UsageWindowType.openCodeGoFiveHour.displayName == "Rolling Usage")
        #expect(UsageWindowType.openCodeGoWeekly.displayName == "Weekly Usage")
        #expect(UsageWindowType.openCodeGoMonthly.displayName == "Monthly Usage")
        #expect(UsageWindowType.grokWeekly.displayName == "Weekly limit")
    }

    @Test func totalDurations() {
        // Session: 5 hours
        #expect(UsageWindowType.session.totalDuration == 5 * 60 * 60)

        // Opus: 7 days
        #expect(UsageWindowType.opus.totalDuration == 7 * 24 * 60 * 60)

        // Sonnet: 7 days
        #expect(UsageWindowType.sonnet.totalDuration == 7 * 24 * 60 * 60)

        // Fable: 7 days
        #expect(UsageWindowType.fable.totalDuration == 7 * 24 * 60 * 60)
        #expect(UsageWindowType.grokWeekly.totalDuration == 7 * 24 * 60 * 60)
    }

    @Test func codable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for type in [UsageWindowType.session, .opus, .sonnet, .fable] {
            let data = try encoder.encode(type)
            let decoded = try decoder.decode(UsageWindowType.self, from: data)
            #expect(decoded == type)
        }
    }
}

// MARK: - UsageWindow Tests

@Suite("UsageWindow")
struct UsageWindowTests {

    // MARK: - Basic Properties

    @Test func percentUsed() {
        let window = UsageWindow(utilization: 45.7, resetsAt: Date(), windowType: .session)
        #expect(window.percentUsed == 45)
    }

    @Test func percentUsedRoundsDown() {
        let window = UsageWindow(utilization: 99.9, resetsAt: Date(), windowType: .session)
        #expect(window.percentUsed == 99)
    }

    @Test func isAtLimitWhenExactly100() {
        let window = UsageWindow(utilization: 100, resetsAt: Date(), windowType: .session)
        #expect(window.isAtLimit == true)
    }

    @Test func isAtLimitWhenOver100() {
        let window = UsageWindow(utilization: 105, resetsAt: Date(), windowType: .session)
        #expect(window.isAtLimit == true)
    }

    @Test func isNotAtLimitWhenBelow100() {
        let window = UsageWindow(utilization: 99.9, resetsAt: Date(), windowType: .session)
        #expect(window.isAtLimit == false)
    }

    // MARK: - Extra Usage

    @Test func isUsingExtraUsageWhenOver100() {
        let window = UsageWindow(utilization: 115, resetsAt: Date(), windowType: .session)
        #expect(window.isUsingExtraUsage == true)
    }

    @Test func isNotUsingExtraUsageAt100() {
        let window = UsageWindow(utilization: 100, resetsAt: Date(), windowType: .session)
        #expect(window.isUsingExtraUsage == false)
    }

    @Test func isNotUsingExtraUsageBelow100() {
        let window = UsageWindow(utilization: 50, resetsAt: Date(), windowType: .session)
        #expect(window.isUsingExtraUsage == false)
    }

    @Test func extraUsagePercentCalculation() {
        let window = UsageWindow(utilization: 115.7, resetsAt: Date(), windowType: .session)
        #expect(window.extraUsagePercent == 15)
    }

    @Test func extraUsagePercentZeroWhenBelow100() {
        let window = UsageWindow(utilization: 80, resetsAt: Date(), windowType: .session)
        #expect(window.extraUsagePercent == 0)
    }

    @Test func extraUsagePercentZeroAtExactly100() {
        let window = UsageWindow(utilization: 100, resetsAt: Date(), windowType: .session)
        #expect(window.extraUsagePercent == 0)
    }

    // MARK: - Normalized (0-1 range for gauges)

    @Test func normalizedClampsTo0() {
        let window = UsageWindow(utilization: -10, resetsAt: Date(), windowType: .session)
        #expect(window.normalized == 0)
    }

    @Test func normalizedClampsTo1() {
        let window = UsageWindow(utilization: 150, resetsAt: Date(), windowType: .session)
        #expect(window.normalized == 1)
    }

    @Test func normalizedConvertsCorrectly() {
        let window = UsageWindow(utilization: 50, resetsAt: Date(), windowType: .session)
        #expect(window.normalized == 0.5)
    }

    // MARK: - Time Until Reset

    @Test func timeUntilResetShowsDaysAndHours() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(2 * 24 * 60 * 60 + 3 * 60 * 60) // 2 days, 3 hours
        let window = UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .opus)

        #expect(window.timeUntilReset(from: now) == "2d 3h")
    }

    @Test func timeUntilResetShowsHoursAndMinutes() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(3 * 60 * 60 + 45 * 60) // 3 hours, 45 minutes
        let window = UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .session)

        #expect(window.timeUntilReset(from: now) == "3h 45m")
    }

    @Test func timeUntilResetShowsOnlyMinutes() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(30 * 60) // 30 minutes
        let window = UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .session)

        #expect(window.timeUntilReset(from: now) == "30m")
    }

    @Test func timeUntilResetShowsNowWhenPast() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(-60) // 1 minute ago
        let window = UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .session)

        #expect(window.timeUntilReset(from: now) == "now")
    }

    @Test func timeUntilResetShowsZeroMinutes() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(30) // 30 seconds
        let window = UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .session)

        #expect(window.timeUntilReset(from: now) == "0m")
    }

    // MARK: - Status Calculation (Complex Logic)

    @Test func statusCriticalAt90Percent() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(4 * 60 * 60) // 4 hours left
        let window = UsageWindow(utilization: 90, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .critical)
    }

    @Test func statusCriticalAt100Percent() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(4 * 60 * 60)
        let window = UsageWindow(utilization: 100, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .critical)
    }

    @Test func statusWarningAt75Percent() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(4 * 60 * 60)
        let window = UsageWindow(utilization: 75, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .warning)
    }

    @Test func statusWarningAt89Percent() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(4 * 60 * 60)
        let window = UsageWindow(utilization: 89, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .warning)
    }

    @Test func statusOnTrackWhenResetPassed() {
        let now = Date()
        let resetsAt = now.addingTimeInterval(-60) // Reset already passed
        let window = UsageWindow(utilization: 95, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .onTrack)
    }

    // MARK: - Status Pace Calculation (below 75%)

    @Test func statusOnTrackWhenOnPace() {
        // Session: 5 hours total
        // If 2.5 hours elapsed (50% time), 50% usage should be on track
        let now = Date()
        let timeRemaining: TimeInterval = 2.5 * 60 * 60 // 50% time remaining
        let resetsAt = now.addingTimeInterval(timeRemaining)
        let window = UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .onTrack)
    }

    @Test func statusOnTrackWhenSlightlyAheadOfPace() {
        // Session: 5 hours total
        // If 2.5 hours elapsed (50% time), 55% usage (5% ahead) should still be on track
        let now = Date()
        let timeRemaining: TimeInterval = 2.5 * 60 * 60
        let resetsAt = now.addingTimeInterval(timeRemaining)
        let window = UsageWindow(utilization: 55, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .onTrack)
    }

    @Test func statusWarningWhenModeratelyAheadOfPace() {
        // Session: 5 hours total
        // If 2.5 hours elapsed (50% time), 70% usage (20% ahead) should be warning
        let now = Date()
        let timeRemaining: TimeInterval = 2.5 * 60 * 60
        let resetsAt = now.addingTimeInterval(timeRemaining)
        let window = UsageWindow(utilization: 70, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .warning)
    }

    @Test func statusCriticalWhenFarAheadOfPace() {
        // Session: 5 hours total
        // If 1 hour elapsed (20% time), 60% usage (40% ahead) should be critical
        let now = Date()
        let timeRemaining: TimeInterval = 4 * 60 * 60 // 80% time remaining
        let resetsAt = now.addingTimeInterval(timeRemaining)
        let window = UsageWindow(utilization: 60, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .critical)
    }

    @Test func statusOnTrackWhenBehindPace() {
        // Session: 5 hours total
        // If 4 hours elapsed (80% time), 50% usage should be on track (behind pace)
        let now = Date()
        let timeRemaining: TimeInterval = 1 * 60 * 60 // 20% time remaining
        let resetsAt = now.addingTimeInterval(timeRemaining)
        let window = UsageWindow(utilization: 50, resetsAt: resetsAt, windowType: .session)

        #expect(window.status == .onTrack)
    }

    // MARK: - Codable

    @Test func codable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let resetsAt = Date(timeIntervalSince1970: 1700000000)
        let window = UsageWindow(utilization: 45.5, resetsAt: resetsAt, windowType: .opus)

        let data = try encoder.encode(window)
        let decoded = try decoder.decode(UsageWindow.self, from: data)

        #expect(decoded.utilization == 45.5)
        #expect(decoded.resetsAt == resetsAt)
        #expect(decoded.windowType == .opus)
    }
}

// MARK: - UsageSnapshot Tests

@Suite("UsageSnapshot")
struct UsageSnapshotTests {

    @Test func initializesWithAllWindows() {
        let now = Date()
        let session = UsageWindow(utilization: 30, resetsAt: now.addingTimeInterval(3600), windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now.addingTimeInterval(86400), windowType: .opus)
        let sonnet = UsageWindow(utilization: 40, resetsAt: now.addingTimeInterval(86400), windowType: .sonnet)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: sonnet, fetchedAt: now)

        #expect(snapshot.session?.utilization == 30)
        #expect(snapshot.opus.utilization == 50)
        #expect(snapshot.sonnet?.utilization == 40)
        #expect(snapshot.fetchedAt == now)
        #expect(snapshot.hasExtraUsageEnabled == false)
    }

    @Test func hasExtraUsageEnabledDefaultsFalse() {
        let now = Date()
        let session = UsageWindow(utilization: 30, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: now)
        #expect(snapshot.hasExtraUsageEnabled == false)
    }

    @Test func hasExtraUsageEnabledWhenCostPresent() {
        let now = Date()
        let session = UsageWindow(utilization: 30, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now, windowType: .opus)
        let cost = ExtraUsageCost(used: 1.50, limit: 50.0, currencyCode: "USD")

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, extraUsage: cost, fetchedAt: now)
        #expect(snapshot.hasExtraUsageEnabled == true)
        #expect(snapshot.extraUsage?.used == 1.50)
        #expect(snapshot.extraUsage?.limit == 50.0)
    }

    @Test func isExtraUsageActiveWhenSessionOver100() {
        let now = Date()
        let session = UsageWindow(utilization: 115, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: now)
        #expect(snapshot.isExtraUsageActive == true)
    }

    @Test func isExtraUsageActiveWhenOpusOver100() {
        let now = Date()
        let session = UsageWindow(utilization: 50, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 110, resetsAt: now, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: now)
        #expect(snapshot.isExtraUsageActive == true)
    }

    @Test func isExtraUsageActiveWhenSonnetOver100() {
        let now = Date()
        let session = UsageWindow(utilization: 50, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now, windowType: .opus)
        let sonnet = UsageWindow(utilization: 120, resetsAt: now, windowType: .sonnet)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: sonnet, fetchedAt: now)
        #expect(snapshot.isExtraUsageActive == true)
    }

    @Test func isExtraUsageNotActiveWhenAllBelow100() {
        let now = Date()
        let session = UsageWindow(utilization: 50, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 80, resetsAt: now, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: now)
        #expect(snapshot.isExtraUsageActive == false)
    }

    // MARK: - allWindowsExpired

    @Test func allWindowsExpiredTrueWhenAllWindowsPast() {
        let past = Date().addingTimeInterval(-3600)
        let session = UsageWindow(utilization: 50, resetsAt: past, windowType: .session)
        let opus = UsageWindow(utilization: 30, resetsAt: past, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: Date())
        #expect(snapshot.allWindowsExpired == true)
    }

    @Test func allWindowsExpiredFalseWhenAnyWindowFuture() {
        let past = Date().addingTimeInterval(-3600)
        let future = Date().addingTimeInterval(3600)
        let session = UsageWindow(utilization: 50, resetsAt: past, windowType: .session)
        let opus = UsageWindow(utilization: 30, resetsAt: future, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: Date())
        #expect(snapshot.allWindowsExpired == false)
    }

    @Test func allWindowsExpiredFalseWhenAllWindowsFuture() {
        let future = Date().addingTimeInterval(3600)
        let session = UsageWindow(utilization: 50, resetsAt: future, windowType: .session)
        let opus = UsageWindow(utilization: 30, resetsAt: future, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: Date())
        #expect(snapshot.allWindowsExpired == false)
    }

    @Test func allWindowsExpiredChecksOptionalWindows() {
        let past = Date().addingTimeInterval(-3600)
        let future = Date().addingTimeInterval(3600)
        let session = UsageWindow(utilization: 50, resetsAt: past, windowType: .session)
        let opus = UsageWindow(utilization: 30, resetsAt: past, windowType: .opus)
        let sonnet = UsageWindow(utilization: 20, resetsAt: future, windowType: .sonnet)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: sonnet, fetchedAt: Date())
        #expect(snapshot.allWindowsExpired == false, "future sonnet window should keep snapshot fresh")
    }

    // MARK: - UsageWindow.isExpired

    @Test func usageWindowIsExpiredTrueForPastReset() {
        let now = Date()
        let window = UsageWindow(
            utilization: 97,
            resetsAt: now.addingTimeInterval(-60),
            windowType: .session
        )
        #expect(window.isExpired(from: now) == true)
    }

    @Test func usageWindowIsExpiredFalseForFutureReset() {
        let now = Date()
        let window = UsageWindow(
            utilization: 42,
            resetsAt: now.addingTimeInterval(3600),
            windowType: .session
        )
        #expect(window.isExpired(from: now) == false)
    }

    @Test func usageWindowHasRolledOverOnlyForPastRecurringReset() {
        let now = Date()
        let past = UsageWindow(utilization: 55, resetsAt: now.addingTimeInterval(-60), windowType: .session)
        let future = UsageWindow(utilization: 55, resetsAt: now.addingTimeInterval(3600), windowType: .session)
        #expect(past.hasRolledOver(from: now) == true)
        #expect(future.hasRolledOver(from: now) == false)
    }

    @Test func extraUsageCostPercentUsed() {
        let cost = ExtraUsageCost(used: 25.0, limit: 50.0, currencyCode: "USD")
        #expect(cost.percentUsed == 50.0)
    }

    @Test func extraUsageCostPercentUsedZeroLimit() {
        let cost = ExtraUsageCost(used: 10.0, limit: 0, currencyCode: "USD")
        #expect(cost.percentUsed == 0)
    }

    @Test func extraUsageCostNormalized() {
        let cost = ExtraUsageCost(used: 25.0, limit: 50.0, currencyCode: "USD")
        #expect(cost.normalized == 0.5)
    }

    @Test func extraUsageCostNormalizedClampsTo1() {
        let cost = ExtraUsageCost(used: 75.0, limit: 50.0, currencyCode: "USD")
        #expect(cost.normalized == 1.0)
    }

    @Test func extraUsageCostFormattedAmounts() {
        let cost = ExtraUsageCost(used: 1.50, limit: 50.0, currencyCode: "USD")
        #expect(cost.formattedUsed.contains("1.50"))
        #expect(cost.formattedLimit.contains("50"))
        #expect(!cost.formattedLimit.contains("50.00"))
        #expect(!cost.formattedUsed.contains("US"))
        #expect(!cost.formattedLimit.contains("US"))
    }

    @Test func extraUsageCostDropsCentsOnWholeAmounts() {
        let cost = ExtraUsageCost(used: 112, limit: 250, currencyCode: "USD")
        #expect(cost.formattedUsed.contains("112"))
        #expect(!cost.formattedUsed.contains("."))
        #expect(!cost.formattedLimit.contains("."))
        #expect(!cost.formattedUsed.contains("US"))
    }

    @Test func extraUsageCostCodable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let cost = ExtraUsageCost(used: 12.34, limit: 100.0, currencyCode: "USD")

        let data = try encoder.encode(cost)
        let decoded = try decoder.decode(ExtraUsageCost.self, from: data)

        #expect(decoded.used == 12.34)
        #expect(decoded.limit == 100.0)
        #expect(decoded.currencyCode == "USD")
    }

    @Test func sonnetCanBeNil() {
        let now = Date()
        let session = UsageWindow(utilization: 30, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: now)

        #expect(snapshot.sonnet == nil)
    }

    @Test func codable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let now = Date(timeIntervalSince1970: 1700000000)
        let session = UsageWindow(utilization: 30, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now, windowType: .opus)
        let sonnet = UsageWindow(utilization: 40, resetsAt: now, windowType: .sonnet)
        let fable = UsageWindow(utilization: 16, resetsAt: now, windowType: .fable)

        let cost = ExtraUsageCost(used: 5.0, limit: 50.0, currencyCode: "USD")
        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: sonnet, fable: fable, extraUsage: cost, fetchedAt: now)
        let data = try encoder.encode(snapshot)
        let decoded = try decoder.decode(UsageSnapshot.self, from: data)

        #expect(decoded.session?.utilization == 30)
        #expect(decoded.opus.utilization == 50)
        #expect(decoded.sonnet?.utilization == 40)
        #expect(decoded.fable?.utilization == 16)
        #expect(decoded.fable?.windowType == .fable)
        #expect(decoded.hasExtraUsageEnabled == true)
        #expect(decoded.extraUsage?.used == 5.0)
        #expect(decoded.extraUsage?.limit == 50.0)
        #expect(decoded.extraUsage?.currencyCode == "USD")
        #expect(decoded.fetchedAt == now)
    }

    @Test func codableWithNilSonnet() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let now = Date(timeIntervalSince1970: 1700000000)
        let session = UsageWindow(utilization: 30, resetsAt: now, windowType: .session)
        let opus = UsageWindow(utilization: 50, resetsAt: now, windowType: .opus)

        let snapshot = UsageSnapshot(session: session, opus: opus, sonnet: nil, fetchedAt: now)
        let data = try encoder.encode(snapshot)
        let decoded = try decoder.decode(UsageSnapshot.self, from: data)

        #expect(decoded.sonnet == nil)
        #expect(decoded.hasExtraUsageEnabled == false)
    }

    @Test func codableBackwardsCompatibleWithoutExtraUsage() throws {
        // Simulate decoding old cached data that doesn't have extraUsage
        let json = """
        {
            "session": {"utilization": 30, "resetsAt": 0, "windowType": "session"},
            "opus": {"utilization": 50, "resetsAt": 0, "windowType": "opus"},
            "fetchedAt": 0
        }
        """
        let data = json.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(UsageSnapshot.self, from: data)

        #expect(decoded.extraUsage == nil)
        #expect(decoded.hasExtraUsageEnabled == false)
    }
}

@Suite("CreditBalance")
struct CreditBalanceTests {
    @Test func displayValueIsUnlimitedOrTheBalance() {
        #expect(CreditBalance.unlimited.displayValue == "Unlimited")
        #expect(CreditBalance(remaining: 25).displayValue == "25 available")
        #expect(CreditBalance(remaining: .infinity).displayValue == nil)
    }

    @Test func codableRoundTripsFiniteAndUnlimited() throws {
        for balance in [CreditBalance(remaining: 9.99), .unlimited] {
            let data = try JSONEncoder().encode(balance)
            #expect(try JSONDecoder().decode(CreditBalance.self, from: data) == balance)
        }
    }

    @Test func providerSnapshotRoundTripsCreditBalanceAndProviderDefinedWindows() throws {
        let fetchedAt = Date(timeIntervalSince1970: 1_750_000_000)
        let snapshot = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(
                    utilization: 12,
                    resetsAt: fetchedAt.addingTimeInterval(86_400),
                    windowID: "codex.review.weekly",
                    displayName: "Code review weekly limit",
                    totalDuration: 604_800
                ),
                UsageWindow(
                    utilization: 40,
                    resetsAt: fetchedAt.addingTimeInterval(3_600),
                    windowID: "codex.model.codex_spark.five_hour",
                    displayName: "GPT-5.3-Codex-Spark 5-hour limit",
                    totalDuration: 18_000,
                    scope: UsageWindowScope(model: "GPT-5.3-Codex-Spark")
                ),
            ],
            creditBalance: CreditBalance(remaining: 1_250),
            fetchedAt: fetchedAt
        )

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(ProviderUsageSnapshot.self, from: data)

        #expect(decoded.creditBalance == CreditBalance(remaining: 1_250))
        #expect(decoded.windows.map(\.windowID.rawValue) == [
            "codex.review.weekly",
            "codex.model.codex_spark.five_hour",
        ])
        #expect(decoded.windows.map(\.displayName) == [
            "Code review weekly limit",
            "GPT-5.3-Codex-Spark 5-hour limit",
        ])
        #expect(decoded.windows.last?.scope?.model == "GPT-5.3-Codex-Spark")

        // Older iOS builds decode `windowType` strictly, so provider-defined windows
        // must carry a legacy value they already know.
        let object = try JSONSerialization.jsonObject(with: data)
        let json = try #require(object as? [String: Any])
        let windows = try #require(json["windows"] as? [[String: Any]])
        #expect(windows.map { $0["windowType"] as? String } == ["custom", "custom"])
    }

    @Test func providerSnapshotWithoutCreditBalanceDecodesAsNil() throws {
        let payload = """
        {
          "provider": "codex",
          "windows": [],
          "fetchedAt": 1000
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970

        let snapshot = try decoder.decode(
            ProviderUsageSnapshot.self,
            from: try #require(payload.data(using: .utf8))
        )

        #expect(snapshot.creditBalance == nil)
    }
}

@Suite("Pace")
struct PaceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    /// A session-length window with `elapsed` (0-1) of its five hours gone.
    private func session(utilization: Double, elapsed: Double, lockedReason: String? = nil) -> UsageWindow {
        let duration: TimeInterval = 5 * 60 * 60
        return UsageWindow(
            utilization: utilization,
            resetsAt: now.addingTimeInterval(duration * (1 - elapsed)),
            windowID: "session",
            displayName: "Current session",
            totalDuration: duration,
            lockedReason: lockedReason
        )
    }

    @Test func presentation() {
        #expect(Pace.onTrack.label == "On track")
        #expect(Pace.runsOutEarly.label == "Runs out early")
        #expect(Pace.limitReached.label == "Limit reached")
        #expect(Pace.onTrack.symbol == "checkmark.circle.fill")
        #expect(Pace.runsOutEarly.symbol == "exclamationmark.triangle.fill")
        #expect(Pace.limitReached.symbol == "xmark.octagon.fill")
        expectSameColor(Pace.onTrack.tint, .green)
        expectSameColor(Pace.runsOutEarly.tint, .orange)
        expectSameColor(Pace.limitReached.tint, .red)
    }

    // MARK: Elapsed fraction

    @Test func elapsedFractionAtBoundaries() throws {
        #expect(session(utilization: 10, elapsed: 0).elapsedFraction(at: now) == 0)
        #expect(try #require(session(utilization: 10, elapsed: 0.5).elapsedFraction(at: now)) == 0.5)
        #expect(session(utilization: 10, elapsed: 1).elapsedFraction(at: now) == 1)
    }

    @Test func elapsedFractionClampsBeforeWindowStart() {
        let window = UsageWindow(
            utilization: 0,
            resetsAt: now.addingTimeInterval(2 * day),
            windowID: "session",
            displayName: "Current session",
            totalDuration: day
        )
        #expect(window.elapsedFraction(at: now) == 0)
    }

    @Test func elapsedFractionIsNilWithoutAWindowLength() {
        let window = UsageWindow(
            utilization: 40,
            resetsAt: now.addingTimeInterval(day),
            windowID: "legacy",
            displayName: "Usage",
            totalDuration: 0
        )
        #expect(window.elapsedFraction(at: now) == nil)
        #expect(window.projectedRunOut(at: now) == nil)
        #expect(window.pace(at: now) == .onTrack)
    }

    @Test func zeroDurationWindowAtHighUsageMakesNoLastsClaim() {
        let window = UsageWindow(
            utilization: 95,
            resetsAt: now.addingTimeInterval(day),
            windowID: "claude.limit",
            displayName: "Additional limit",
            totalDuration: 0
        )
        #expect(window.pace(at: now) == .onTrack)
        #expect(window.paceLabel(at: now) == "No estimate")
    }

    @Test func elapsedFractionIsNilWithoutAResetDate() {
        let window = UsageWindow(utilization: 90, resetsAt: .distantFuture, windowType: .opus)
        #expect(window.elapsedFraction(at: now) == nil)
        #expect(window.pace(at: now) == .onTrack)
        #expect(window.paceLabel(at: now) == "No estimate")
    }

    @Test func elapsedFractionIsNilForOneTimeCredits() {
        let window = UsageWindow(
            utilization: 90,
            resetsAt: now.addingTimeInterval(day),
            windowID: "credit",
            displayName: "Usage credit",
            totalDuration: 7 * day,
            isOneTime: true
        )
        #expect(window.elapsedFraction(at: now) == nil)
        #expect(window.pace(at: now) == .onTrack)
        #expect(window.paceLabel(at: now) == "No estimate")
    }

    @Test func projectedUtilizationFollowsTheLineToRunOut() throws {
        // Four of seven days in.
        let weekly = UsageWindow(utilization: 40, resetsAt: now.addingTimeInterval(3 * day), windowType: .opus)
        #expect(weekly.projectedUtilization(at: now, now: now) == 40)
        #expect(weekly.projectedUtilization(at: now.addingTimeInterval(day), now: now) == 50)
        let runOut = try #require(weekly.projectedRunOut(at: now))
        #expect(abs(try #require(weekly.projectedUtilization(at: runOut, now: now)) - 100) < 0.001)

        let early = UsageWindow(utilization: 5, resetsAt: now.addingTimeInterval(6 * day), windowType: .opus)
        #expect(early.projectedUtilization(at: now.addingTimeInterval(day), now: now) == nil)
    }

    @Test func elapsedFractionIsNilAfterReset() {
        let window = UsageWindow(utilization: 50, resetsAt: now.addingTimeInterval(-60), windowType: .session)
        #expect(window.elapsedFraction(at: now) == nil)
    }

    @Test func rolledOverWindowHasNoPace() {
        let window = UsageWindow(utilization: 50, resetsAt: now.addingTimeInterval(-60), windowType: .session)
        #expect(window.pace(at: now) == nil)
        #expect(window.paceLabel(at: now) == nil)
    }

    @Test func rolledOverWindowAtLimitIsNotLimitReached() {
        let window = UsageWindow(utilization: 100, resetsAt: now.addingTimeInterval(-60), windowType: .session)
        #expect(window.pace(at: now) == nil)
        #expect(window.paceLabel(at: now) == nil)
    }

    @Test func rolledOverLockedWindowIsNotLimitReached() {
        let window = UsageWindow(
            utilization: 20,
            resetsAt: now.addingTimeInterval(-60),
            windowID: "session",
            displayName: "Current session",
            totalDuration: 5 * 60 * 60,
            lockedReason: "weekly_limit"
        )
        #expect(window.pace(at: now) == nil)
    }

    @Test(arguments: [40.0, 100.0])
    func expiredOneTimeCreditHasNoPace(utilization: Double) {
        let window = UsageWindow(
            utilization: utilization,
            resetsAt: now.addingTimeInterval(-60),
            windowID: "credit",
            displayName: "Usage credit",
            totalDuration: 0,
            isOneTime: true
        )
        #expect(window.pace(at: now) == nil)
        #expect(window.paceLabel(at: now) == nil)
    }

    @Test func customWindowsWithARealDurationProject() {
        let window = UsageWindow(
            utilization: 80,
            resetsAt: now.addingTimeInterval(3 * day),
            windowID: "grok-weekly-credits",
            displayName: "Weekly limit",
            totalDuration: 7 * day
        )
        #expect(window.windowType == .custom)
        #expect(window.elapsedFraction(at: now) != nil)
        #expect(window.pace(at: now) == .runsOutEarly)
    }

    // MARK: Projection

    @Test func runOutBeforeResetRunsOutEarly() {
        // 60% used with half the window gone: empty at 5/6 of the window.
        let window = session(utilization: 60, elapsed: 0.5)
        let runOut = window.projectedRunOut(at: now)
        #expect(runOut != nil && runOut! < window.resetsAt)
        #expect(window.pace(at: now) == .runsOutEarly)
        #expect(window.paceLabel(at: now) == "Runs out early")
    }

    @Test func runOutAfterResetLastsToReset() {
        let window = session(utilization: 40, elapsed: 0.5)
        let runOut = window.projectedRunOut(at: now)
        #expect(runOut != nil && runOut! > window.resetsAt)
        #expect(window.pace(at: now) == .onTrack)
        #expect(window.paceLabel(at: now) == "On track")
    }

    @Test func runOutExactlyAtResetLastsToReset() throws {
        let window = session(utilization: 50, elapsed: 0.5)
        let runOut = try #require(window.projectedRunOut(at: now))
        #expect(abs(runOut.timeIntervalSince(window.resetsAt)) < 0.001)
        #expect(window.pace(at: now) == .onTrack)
    }

    /// Only a new reading moves the estimate, never the clock.
    @Test func runOutStaysPutUntilUsageIsReadAgain() throws {
        // 60% used with half of the 5 hours gone: empty at 5/6, 100 minutes from now.
        let window = session(utilization: 60, elapsed: 0.5).measured(at: now)
        let runOut = try #require(window.projectedRunOut(at: now))
        let hourLater = now.addingTimeInterval(3_600)
        #expect(window.projectedRunOut(at: hourLater) == runOut)
        #expect(window.pace(at: hourLater) == .runsOutEarly)
        #expect(window.runOutText(at: hourLater) == window.runOutText(at: now))
        #expect(window.with(budget: nil).projectedRunOut(at: hourLater) == runOut)

        // Past the estimate with nothing new, the time would be wrong but the warning still holds.
        let passed = runOut.addingTimeInterval(60)
        #expect(window.pace(at: passed) == .runsOutEarly)
        #expect(window.runOutText(at: passed) == "May have run out")
        #expect(window.pace(at: window.resetsAt.addingTimeInterval(1)) == nil)

        // Too little had elapsed when it was read, however late it is now.
        let early = session(utilization: 20, elapsed: 0.1).measured(at: now)
        #expect(early.paceLabel(at: hourLater) == UsageWindow.tooEarlyToEstimateLabel)
    }

    /// A provider that leaves out the reset time gets a period that starts at the reading.
    @Test func aPeriodThatHasJustStartedHasNoEstimate() {
        let window = session(utilization: 55, elapsed: 0).measured(at: now)
        #expect(window.projectedRunOut(at: now) == nil)
        #expect(window.paceLabel(at: now.addingTimeInterval(600)) == UsageWindow.tooEarlyToEstimateLabel)
    }

    /// Stored and synced snapshots carry one fetch time, which their limits start from.
    @Test func snapshotsSayWhenTheirLimitsWereRead() throws {
        let window = session(utilization: 60, elapsed: 0.5)
        let snapshot = ProviderUsageSnapshot(provider: .codex, windows: [window], fetchedAt: now)
        #expect(snapshot.windows.first?.measuredAt == now)
        let decoded = try JSONDecoder().decode(ProviderUsageSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded.windows.first?.measuredAt == now)
    }

    @Test func nothingUsedHasNoRunOut() {
        let window = session(utilization: 0, elapsed: 0.5)
        #expect(window.projectedRunOut(at: now) == nil)
        #expect(window.pace(at: now) == .onTrack)
    }

    // MARK: Minimum elapsed floor

    @Test func antigravityEarlyInTheMonthIsTooEarlyToEstimate() {
        // A monthly quota mock: 45% used, 19% of the month elapsed.
        let month: TimeInterval = 30 * day
        let window = UsageWindow(
            utilization: 45,
            resetsAt: now.addingTimeInterval(month * 0.81),
            windowID: "antigravity-monthly",
            displayName: "Month",
            totalDuration: month
        )
        #expect(window.projectedRunOut(at: now) == nil)
        #expect(window.pace(at: now) == .onTrack)
        #expect(window.paceLabel(at: now) == "Too early to estimate")
    }

    @Test func projectionStartsAtTheFloor() {
        #expect(session(utilization: 40, elapsed: 0.24).pace(at: now) == .onTrack)
        #expect(session(utilization: 40, elapsed: 0.24).paceLabel(at: now) == UsageWindow.tooEarlyToEstimateLabel)
        #expect(session(utilization: 40, elapsed: 0.25).pace(at: now) == .runsOutEarly)
    }

    @Test func highUsageProjectsBeforeTheFloor() {
        // Codex five-hour window: 68% used 31 minutes in. Runs out well before reset.
        let early = session(utilization: 68, elapsed: 31.0 / 300)
        #expect(early.hasProjection(at: now))
        #expect(early.pace(at: now) == .runsOutEarly)
        #expect(early.paceLabel(at: now) == Pace.runsOutEarly.label)
        // The bypass starts at exactly 50%; just under it stays too early.
        #expect(session(utilization: 50, elapsed: 0.1).pace(at: now) == .runsOutEarly)
        #expect(session(utilization: 49.9, elapsed: 0.1).pace(at: now) == .onTrack)
        #expect(session(utilization: 49.9, elapsed: 0.1).paceLabel(at: now) == UsageWindow.tooEarlyToEstimateLabel)
    }

    // MARK: Limit reached

    @Test func limitReachedAtOneHundredPercentEvenEarly() {
        let window = session(utilization: 100, elapsed: 0.05)
        #expect(window.pace(at: now) == .limitReached)
        #expect(window.paceLabel(at: now) == "Limit reached")
        #expect(session(utilization: 115, elapsed: 0.9).pace(at: now) == .limitReached)
    }

    @Test func limitReachedWhenLocked() {
        let window = session(utilization: 20, elapsed: 0.5, lockedReason: "weekly_limit")
        #expect(window.pace(at: now) == .limitReached)
    }

    // MARK: Reset clock text

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }

    private let locale = Locale(identifier: "en_GB")

    /// 2026-12-08 (a Tuesday) at `hour`:`minute` UTC.
    private func date(day: Int = 8, month: Int = 12, year: Int = 2026, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func window(resettingAt resetsAt: Date, isOneTime: Bool = false) -> UsageWindow {
        UsageWindow(
            utilization: 10,
            resetsAt: resetsAt,
            windowID: "session",
            displayName: "Current session",
            totalDuration: 5 * 60 * 60,
            isOneTime: isOneTime
        )
    }

    @Test func resetTextSameDayShowsTheTime() {
        let text = window(resettingAt: date(hour: 16, minute: 52))
            .resetClockText(at: date(hour: 10), calendar: calendar, locale: locale)
        #expect(text == "Resets 16:52")
    }

    @Test func resetTextAnotherWeekdayShowsTheDayAndTime() {
        let text = window(resettingAt: date(day: 10, hour: 9))
            .resetClockText(at: date(hour: 10), calendar: calendar, locale: locale)
        #expect(text == "Resets Thu 09:00")
    }

    @Test func resetTextAWeekOrMoreOutShowsTheDate() {
        let text = window(resettingAt: date(day: 1, month: 1, year: 2027, hour: 0))
            .resetClockText(at: date(hour: 10), calendar: calendar, locale: locale)
        #expect(text == "Resets 1 Jan")
        let sameWeekdayNextWeek = window(resettingAt: date(day: 15, hour: 9))
            .resetClockText(at: date(hour: 10), calendar: calendar, locale: locale)
        #expect(sameWeekdayNextWeek == "Resets 15 Dec")
    }

    @Test func resetTextVerbsForOneTimePastAndMissingDates() {
        let now = date(hour: 10)
        #expect(window(resettingAt: date(hour: 16, minute: 52), isOneTime: true)
            .resetClockText(at: now, calendar: calendar, locale: locale) == "Expires 16:52")
        let earlier = date(hour: 9)
        let clock = UsageWindow.resetClockLabel(for: earlier, now: now, calendar: calendar, locale: locale)
        #expect(window(resettingAt: earlier)
            .resetClockText(at: now, calendar: calendar, locale: locale) == "Reset at \(clock)")
        #expect(window(resettingAt: .distantFuture).resetClockText(at: now) == "No reset date")
    }

    @Test func countdownOnlyUnderADay() {
        let now = date(hour: 10)
        #expect(window(resettingAt: now.addingTimeInterval(2 * 60 * 60)).showsResetCountdown(at: now))
        #expect(!window(resettingAt: now.addingTimeInterval(day)).showsResetCountdown(at: now))
        #expect(!window(resettingAt: now.addingTimeInterval(-60)).showsResetCountdown(at: now))
        #expect(!window(resettingAt: .distantFuture).showsResetCountdown(at: now))
    }

    // MARK: Projection and run-out text

    @Test func hasProjectionMatchesTheEstimateLabels() {
        #expect(!session(utilization: 10, elapsed: 0.1).hasProjection(at: now))
        #expect(session(utilization: 10, elapsed: 0.1).paceLabel(at: now) == UsageWindow.tooEarlyToEstimateLabel)
        #expect(session(utilization: 10, elapsed: 0.25).hasProjection(at: now))
        #expect(session(utilization: 0, elapsed: 0.6).hasProjection(at: now))
        let noLength = UsageWindow(
            utilization: 40,
            resetsAt: now.addingTimeInterval(day),
            windowID: "legacy",
            displayName: "Usage",
            totalDuration: 0
        )
        #expect(!noLength.hasProjection(at: now))
        #expect(!UsageWindow(utilization: 40, resetsAt: .distantFuture, windowType: .session).hasProjection(at: now))
        // Past its reset, a window has no projection.
        #expect(!session(utilization: 50, elapsed: 0.5).hasProjection(at: now.addingTimeInterval(day)))
    }

    /// A window of `length` that resets at `resetsAt`.
    private func window(utilization: Double, length: TimeInterval, resettingAt resetsAt: Date) -> UsageWindow {
        UsageWindow(
            utilization: utilization,
            resetsAt: resetsAt,
            windowID: "custom.window",
            displayName: "Window",
            totalDuration: length
        )
    }

    @Test func runOutTextTodayShowsTheTime() {
        // Started 07:30, 80% used by 10:00: runs out at 10:37:30, before the 12:30 reset.
        let usage = window(utilization: 80, length: 5 * 60 * 60, resettingAt: date(hour: 12, minute: 30))
        let now = date(hour: 10)
        #expect(usage.runOutText(at: now, calendar: calendar, locale: locale) == "Runs out 10:37")
        #expect(usage.runOutText(at: now, approximate: true, calendar: calendar, locale: locale)
            == "Runs out about 10:37")
    }

    @Test func runOutTextWithinAWeekShowsTheWeekday() {
        // Week from Sun 6 Dec 10:00, 50% used two days in: runs out Thu 10 Dec.
        let usage = window(utilization: 50, length: 7 * day, resettingAt: date(day: 13, hour: 10))
        #expect(usage.runOutText(at: date(hour: 10), calendar: calendar, locale: locale) == "Runs out Thu")
    }

    @Test func runOutTextAWeekOrMoreOutShowsTheDate() {
        // Month from 30 Nov 10:00, 40% used eight days in: runs out 20 Dec.
        let usage = window(utilization: 40, length: 30 * day, resettingAt: date(day: 30, hour: 10))
        #expect(usage.runOutText(at: date(hour: 10), calendar: calendar, locale: locale) == "Runs out 20 Dec")
    }

    @Test func runOutTextIsNilUnlessRunningOutEarly() {
        let now = date(hour: 10)
        let lasting = window(utilization: 20, length: 5 * 60 * 60, resettingAt: date(hour: 12, minute: 30))
        #expect(lasting.pace(at: now) == .onTrack)
        #expect(lasting.runOutText(at: now) == nil)
        let tooEarly = window(utilization: 40, length: 5 * 60 * 60, resettingAt: date(hour: 14, minute: 30))
        #expect(tooEarly.runOutText(at: now) == nil)
        let atLimit = window(utilization: 100, length: 5 * 60 * 60, resettingAt: date(hour: 12, minute: 30))
        #expect(atLimit.pace(at: now) == .limitReached)
        #expect(atLimit.runOutText(at: now) == nil)
    }
}

@Suite("UsageVerdict")
struct UsageVerdictTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let hours: TimeInterval = 60 * 60

    /// A window (five hours unless given) with `elapsed` (0-1) of it gone.
    private func window(
        _ id: String,
        utilization: Double,
        elapsed: Double,
        duration: TimeInterval = 5 * 60 * 60,
        lockedReason: String? = nil
    ) -> UsageWindow {
        UsageWindow(
            utilization: utilization,
            resetsAt: now.addingTimeInterval(duration * (1 - elapsed)),
            windowID: UsageWindowID(rawValue: id),
            displayName: id,
            totalDuration: duration,
            lockedReason: lockedReason
        )
    }

    private func snapshot(_ provider: Provider, _ windows: [UsageWindow]) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(provider: provider, windows: windows, fetchedAt: now)
    }

    @Test func noSnapshotsIsNoData() {
        let verdict = UsageCalculations.verdict(for: [], asOf: now)
        guard case .noData = verdict else { Issue.record("Expected noData, got \(verdict)"); return }
        #expect(verdict.pace == nil)
    }

    @Test func onlyResetWindowsIsNoData() {
        let expired = UsageWindow(
            utilization: 90,
            resetsAt: now.addingTimeInterval(-60),
            windowID: "session",
            displayName: "Current session",
            totalDuration: 5 * hours
        )
        let verdict = UsageCalculations.verdict(for: [snapshot(.claude, [expired])], asOf: now)
        guard case .noData = verdict else { Issue.record("Expected noData, got \(verdict)"); return }
    }

    @Test func allOnTrackIsAllClear() {
        let verdict = UsageCalculations.verdict(for: [
            snapshot(.claude, [window("session", utilization: 20, elapsed: 0.5)]),
            snapshot(.codex, [window("weekly", utilization: 10, elapsed: 0.6)]),
            // 45% used with 19% elapsed: too early to estimate, so still green.
            snapshot(.antigravity, [window("month", utilization: 45, elapsed: 0.19, duration: 30 * 24 * hours)]),
        ], asOf: now)
        guard case .allClear = verdict else { Issue.record("Expected allClear, got \(verdict)"); return }
        #expect(verdict.pace == .onTrack)
    }

    @Test func earliestRunOutWins() throws {
        // Codex: 80% at half time runs out at 62.5% of five hours from its start.
        // Claude: 60% at half time runs out at 83% of five hours, so later.
        let verdict = UsageCalculations.verdict(for: [
            snapshot(.claude, [window("session", utilization: 60, elapsed: 0.5)]),
            snapshot(.codex, [window("five-hour", utilization: 80, elapsed: 0.5)]),
        ], asOf: now)
        guard case let .runsOutEarly(provider, window, runOut) = verdict else {
            Issue.record("Expected runsOutEarly, got \(verdict)"); return
        }
        #expect(provider == .codex)
        #expect(window.windowID == "five-hour")
        #expect(runOut == window.projectedRunOut(at: now))
        #expect(runOut < window.resetsAt)
        #expect(verdict.pace == .runsOutEarly)
    }

    @Test func limitReachedOutranksRunOut() {
        let verdict = UsageCalculations.verdict(for: [
            snapshot(.claude, [window("session", utilization: 90, elapsed: 0.3)]),
            snapshot(.grok, [window("weekly", utilization: 100, elapsed: 0.7)]),
        ], asOf: now)
        guard case let .limitReached(provider, window) = verdict else {
            Issue.record("Expected limitReached, got \(verdict)"); return
        }
        #expect(provider == .grok)
        #expect(window.windowID == "weekly")
        #expect(verdict.pace == .limitReached)
    }

    @Test func lockedWindowIsLimitReached() {
        let verdict = UsageCalculations.verdict(for: [
            snapshot(.claude, [window("session", utilization: 10, elapsed: 0.5, lockedReason: "overage")]),
        ], asOf: now)
        guard case .limitReached(.claude, _) = verdict else {
            Issue.record("Expected limitReached, got \(verdict)"); return
        }
    }

    private var usedUpCredit: UsageWindow {
        UsageWindow(
            utilization: 100,
            resetsAt: now.addingTimeInterval(90 * 24 * hours),
            windowID: "cinder_cove",
            displayName: "Claude Code and Cowork credit",
            totalDuration: 0,
            isOneTime: true
        )
    }

    @Test func usedUpOneTimeCreditIsNotLimitReached() {
        let verdict = UsageCalculations.verdict(for: [
            snapshot(.claude, [window("session", utilization: 20, elapsed: 0.5), usedUpCredit]),
        ], asOf: now)
        guard case .allClear = verdict else { Issue.record("Expected allClear, got \(verdict)"); return }
    }
}

@Suite("UsageWindow.limitName")
struct UsageWindowLimitNameTests {
    private func window(_ type: UsageWindowType) -> UsageWindow {
        UsageWindow(utilization: 10, resetsAt: Date(), windowType: type)
    }

    @Test func knownTypesUseSpecNames() {
        #expect(window(.session).limitName == "Session")
        #expect(window(.opus).limitName == "Week, all models")
        #expect(window(.sonnet).limitName == "Week, Sonnet")
        #expect(window(.codexFiveHour).limitName == "5 hours")
        #expect(window(.codexWeekly).limitName == "Week")
        #expect(window(.grokWeekly).limitName == "Week")
        // The published name is unchanged.
        #expect(window(.session).displayName == "Current session")
    }

    @Test func customWindowsMapFromIDAndLength() {
        let grokMonthly = UsageWindow(
            utilization: 45, resetsAt: Date(), windowID: "grok.monthly",
            displayName: "Monthly limit", totalDuration: 31 * 24 * 60 * 60
        )
        #expect(grokMonthly.limitName == "Month")

        let scopedWeek = UsageWindow(
            utilization: 5, resetsAt: Date(), windowID: "claude.limit.weekly_scoped.opus",
            displayName: "Opus", totalDuration: 7 * 24 * 60 * 60, scope: UsageWindowScope(model: "Opus")
        )
        #expect(scopedWeek.limitName == "Week, Opus")

        let unknown = UsageWindow(
            utilization: 5, resetsAt: Date(), windowID: "antigravity.total",
            displayName: "Total usage", totalDuration: 0
        )
        #expect(unknown.limitName == "Total usage")
    }

    @Test func shortNamesDropWhatTheProviderHeadingSays() {
        #expect(window(.opus).shortLimitName == "Week")
        #expect(window(.fable).shortLimitName == "Fable")
        #expect(window(.session).shortLimitName == "Session")
        #expect(window(.codexFiveHour).shortLimitName == "5 hours")
    }

    @Test func onlyLimitsBesideThePlansOwnAreNamed() {
        #expect(window(.session).sideLimitName == nil)
        #expect(window(.opus).sideLimitName == nil)
        #expect(window(.codexWeekly).sideLimitName == nil)
        #expect(window(.fable).sideLimitName == "Fable")
        let review = UsageWindow(
            utilization: 5, resetsAt: Date(), windowID: "codex.review.weekly",
            displayName: "Code review weekly limit", totalDuration: 7 * 24 * 60 * 60
        )
        #expect(review.sideLimitName == "Code review weekly")
        #expect(codexPlanLimit(resetsAt: Date()).sideLimitName == nil)
    }

    /// The plan's own limit, of a length the app has no name for.
    private func codexPlanLimit(resetsAt: Date) -> UsageWindow {
        UsageWindow(
            utilization: 100, resetsAt: resetsAt, windowID: "codex-custom-codexWeekly",
            displayName: "Usage limit", totalDuration: 30 * 24 * 60 * 60
        )
    }

    @Test func codexPlanLimitOfUnusualLengthKeepsItsRank() {
        let now = Date()
        let fiveHours = UsageWindow(utilization: 100, resetsAt: now.addingTimeInterval(3_600), windowType: .codexFiveHour)
        let month = codexPlanLimit(resetsAt: now.addingTimeInterval(20 * 86_400))
        let snapshot = ProviderUsageSnapshot(provider: .codex, windows: [fiveHours, month], fetchedAt: now)
        guard case let .limitReached(_, window) = UsageCalculations.verdict(for: [snapshot], asOf: now) else {
            Issue.record("Expected limitReached"); return
        }
        #expect(window.windowID == month.windowID, "it blocks longest")
    }

    @Test func thePlansOwnLimitOutranksOneModels() {
        let now = Date()
        func reached(_ type: UsageWindowType, inHours hours: Double) -> UsageWindow {
            UsageWindow(utilization: 100, resetsAt: now.addingTimeInterval(hours * 3_600), windowType: type)
        }
        func headline(_ windows: [UsageWindow]) -> UsageWindowType? {
            let snapshot = ProviderUsageSnapshot(provider: .claude, windows: windows, fetchedAt: now)
            guard case let .limitReached(_, window) = UsageCalculations.verdict(for: [snapshot], asOf: now) else { return nil }
            return window.windowType
        }
        #expect(headline([reached(.session, inHours: 1), reached(.fable, inHours: 90)]) == .session)
        #expect(headline([reached(.fable, inHours: 90), reached(.session, inHours: 1)]) == .session)
        #expect(headline([reached(.session, inHours: 1), reached(.opus, inHours: 90)]) == .opus)
        #expect(headline([reached(.fable, inHours: 90)]) == .fable)
    }

    @Test func bankedResetHelpsOnlyTheLimitItRefillsWhileItLasts() {
        let now = Date()
        let hour: TimeInterval = 3_600
        let claude = RateLimitResetCredits(
            availableCount: 1,
            expirations: [now.addingTimeInterval(15 * hour)],
            weeklyExpirations: [now.addingTimeInterval(15 * hour)],
            cooldownUntil: now.addingTimeInterval(2 * hour)
        )
        func later(_ hours: Double) -> Date { now.addingTimeInterval(hours * hour) }
        #expect(claude.canRefill(window(.opus), at: later(9), now: now))
        #expect(!claude.canRefill(window(.opus), at: later(16), now: now), "expired by then")
        #expect(!claude.canRefill(window(.opus), at: now, now: now), "still cooling down")
        #expect(!claude.canRefill(window(.session), at: later(9), now: now), "refills only the week")
        let session = RateLimitResetCredits(availableCount: 1, expirations: [later(15)], sessionExpirations: [later(15)])
        #expect(session.canRefill(window(.session), at: later(9), now: now))
        #expect(!session.canRefill(window(.session), at: later(16), now: now))
        #expect(!session.canRefill(window(.opus), at: later(9), now: now))
        #expect(!claude.canRefill(window(.opus).with(lockedReason: "seat_removed"), at: later(9), now: now), "a reset unlocks nothing")

        let byHand = RateLimitResetCredits(availableCount: 1, expirations: [later(1)])
        #expect(!byHand.canRefill(window(.opus), at: now, now: now), "not known to refill Claude's week")
        #expect(byHand.canRefill(window(.codexWeekly), at: now, now: now), "every Codex reset does")

        let countOnly = RateLimitResetCredits(availableCount: 2)
        #expect(countOnly.canRefill(window(.codexWeekly), at: now, now: now))
        #expect(!countOnly.canRefill(window(.codexWeekly), at: later(9), now: now), "may expire before then")
    }

    /// A Claude week that started 45 hours ago, with a reset that expires in 3 unless said otherwise.
    private func weekWithReset(
        used: Double,
        expiresInHours: Double = 3,
        cooldownInHours: Double? = nil,
        checkedHoursAgo: Double? = nil,
        type: UsageWindowType = .opus,
        lockedReason: String? = nil,
        now: Date
    ) throws -> UsageWindow {
        func later(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3_600) }
        let weekly = UsageWindow(utilization: used, resetsAt: later(168 - 45), windowType: type)
            .with(lockedReason: lockedReason)
        let credits = RateLimitResetCredits(
            availableCount: 1,
            expirations: [later(expiresInHours)],
            weeklyExpirations: type == .codexWeekly ? [] : [later(expiresInHours)],
            cooldownUntil: cooldownInHours.map(later),
            checkedAt: checkedHoursAgo.map { later(-$0) }
        )
        let snapshot = ProviderUsageSnapshot(
            provider: type == .codexWeekly ? .codex : .claude,
            windows: [weekly],
            rateLimitResetCredits: credits,
            fetchedAt: now
        )
        return try #require(snapshot.windows.first)
    }

    @Test(arguments: [UsageWindowType.opus, .codexWeekly])
    func paceIsMeasuredAgainstAResetAboutToExpire(type: UsageWindowType) throws {
        // Fri 25 Dec 2026, 12:59 UTC.
        let now = Date(timeIntervalSince1970: 1_798_203_540)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_GB")
        func text(_ window: UsageWindow, at date: Date) -> String {
            window.deadlineClockText(at: date, calendar: calendar, locale: locale)
        }

        let nearlyFull = try weekWithReset(used: 99, type: type, now: now)
        #expect(try abs(#require(nearlyFull.elapsedFraction(at: now)) - 45.0 / 48) < 0.0001)
        #expect(nearlyFull.pace(at: now) == .runsOutEarly, "full before the reset expires")
        #expect(text(nearlyFull, at: now) == "Use reset by 15:59")

        // 60% in 45 hours runs out after 75: before the week ends, but after the reset expires.
        let steady = try weekWithReset(used: 60, type: type, now: now)
        #expect(steady.pace(at: now) == .onTrack)
        #expect(steady.paceLabel(at: now) == Pace.onTrack.label)
        let afterExpiry = now.addingTimeInterval(3 * 3_600 + 1)
        #expect(steady.pace(at: afterExpiry) == .runsOutEarly, "the week counts again")
        #expect(text(steady, at: afterExpiry) == "Resets Wed 15:59")
        #expect(steady.resetsAt == now.addingTimeInterval(123 * 3_600), "alerts and history keep the real reset")
    }

    @Test func paceIgnoresAResetThatCannotHelpToday() throws {
        let now = Date()
        func isIgnored(_ window: UsageWindow) -> Bool {
            window.resetToUseBy(at: now) == nil && window.elapsedFraction(at: now) == 45.0 / 168
        }
        #expect(try !isIgnored(weekWithReset(used: 60, expiresInHours: 23.9, now: now)))
        #expect(try isIgnored(weekWithReset(used: 60, expiresInHours: 24, now: now)))
        #expect(try isIgnored(weekWithReset(used: 60, expiresInHours: -1, now: now)))
        #expect(try isIgnored(weekWithReset(used: 60, cooldownInHours: 4, now: now)), "expires before it can be used")
        #expect(try !isIgnored(weekWithReset(used: 60, cooldownInHours: 1, now: now)))
        #expect(try isIgnored(weekWithReset(used: 60, checkedHoursAgo: 25, now: now)), "may have been used since")
        #expect(try !isIgnored(weekWithReset(used: 60, checkedHoursAgo: 1, now: now)))
        #expect(try isIgnored(weekWithReset(used: 60, type: .fable, now: now)), "not known to refill one model's limit")
        #expect(try isIgnored(weekWithReset(used: 60, lockedReason: "seat_removed", now: now)))
        // The limit renews by itself first.
        let endingSoon = UsageWindow(utilization: 60, resetsAt: now.addingTimeInterval(3_600), windowType: .opus)
        let expiry = now.addingTimeInterval(2 * 3_600)
        let credits = RateLimitResetCredits(availableCount: 1, expirations: [expiry], weeklyExpirations: [expiry])
        #expect(credits.expiryToUseBy(refilling: endingSoon, at: now) == nil)
    }

    @Test func bankedResetsReachTheWindowsHoweverTheyArrive() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expiry = now.addingTimeInterval(3 * 3_600)
        let weekly = UsageWindow(utilization: 60, resetsAt: now.addingTimeInterval(123 * 3_600), windowType: .opus)
        var snapshot = ProviderUsageSnapshot(provider: .claude, windows: [weekly], fetchedAt: now)
        #expect(snapshot.windows.first?.resetToUseBy(at: now) == nil)
        snapshot.rateLimitResetCredits = RateLimitResetCredits(
            availableCount: 1, expirations: [expiry], weeklyExpirations: [expiry]
        )
        #expect(snapshot.windows.first?.resetToUseBy(at: now) == expiry)
        let synced = try JSONDecoder().decode(ProviderUsageSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(synced.windows.first?.resetToUseBy(at: now) == expiry)
        snapshot.rateLimitResetCredits = nil
        #expect(snapshot.windows.first?.resetToUseBy(at: now) == nil, "used")
    }
}

@Suite("ContinuityFeature")
struct ContinuityFeatureTests {
    private static func ledger(featureLevel: Int = ContinuityFeature.currentLevel) -> DeviceUsageLedger {
        DeviceUsageLedger(
            deviceID: "air",
            deviceName: "MacBook Air",
            anchorDay: "2026-12-12",
            publishedAt: Date(timeIntervalSince1970: 1_000_000),
            providers: [],
            featureLevel: featureLevel
        )
    }

    @Test func newLedgerCarriesTheCurrentLevel() throws {
        let data = try JSONEncoder().encode(Self.ledger())
        let decoded = try JSONDecoder().decode(DeviceUsageLedger.self, from: data)

        #expect(decoded.featureLevel == ContinuityFeature.currentLevel)
        #expect(ContinuityFeature.allCases.allSatisfy { decoded.supports($0) })
    }

    @Test func ledgerFromAnOlderMacDecodesAsLevelZero() throws {
        let data = try JSONEncoder().encode(Self.ledger())
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["featureLevel"] = nil
        let older = try JSONSerialization.data(withJSONObject: json)

        let decoded = try JSONDecoder().decode(DeviceUsageLedger.self, from: older)

        #expect(decoded.featureLevel == 0)
        #expect(ContinuityFeature.allCases.allSatisfy { !decoded.supports($0) })
    }
}
