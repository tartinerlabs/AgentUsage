//
//  MenuBarPopoverTests.swift
//  AgentUsageTests
//

#if os(macOS)
import AgentUsageKit
import Foundation
import Testing
@testable import AgentUsage

@Suite("Menu bar popover")
struct MenuBarPopoverTests {
    // MARK: - Refresh tooltip

    @Test func refreshTooltipSaysWhenItUpdatedAndWhenItUpdatesNext() {
        #expect(UsageViewModel.refreshHelpText(updated: "2m ago", nextRefresh: "next in 3m")
            == "Updated 2m ago. Next update in 3m.")
        #expect(UsageViewModel.refreshHelpText(updated: "2m ago", nextRefresh: nil) == "Updated 2m ago.")
        #expect(UsageViewModel.refreshHelpText(updated: nil, nextRefresh: "next in <1m") == "Next update in <1m.")
        #expect(UsageViewModel.refreshHelpText(updated: nil, nextRefresh: nil) == "Refresh usage")
    }

    // MARK: - Provider summary

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func summary(
        cost: Double? = nil, resets: RateLimitResetCredits? = nil, extra: ExtraUsageCost? = nil, credits: CreditBalance? = nil
    ) -> String? {
        UsageViewModel.providerSummary(
            costToday: cost, resets: resets, extraUsage: extra, credits: credits, now: now, locale: Locale(identifier: "en_US")
        )
    }

    @Test func summaryLeavesOutWhatThereIsNoneOf() {
        #expect(summary() == nil)
        #expect(summary(cost: 0, resets: RateLimitResetCredits(availableCount: 0), credits: CreditBalance(remaining: 0)) == nil)
        #expect(summary(extra: ExtraUsageCost(used: 0, limit: 50, currencyCode: "USD")) == nil)
        #expect(
            summary(
                cost: 0.004,
                extra: ExtraUsageCost(used: 0.003, limit: 50, currencyCode: "USD"),
                credits: CreditBalance(remaining: 0.003)
            ) == nil,
            "amounts that would read as 0"
        )
        let extra = ExtraUsageCost(used: 12.4, limit: 50, currencyCode: "USD")
        #expect(summary(extra: extra) == "\(extra.formattedUsed) of \(extra.formattedLimit) extra usage")
        #expect(summary(cost: 97.31) == "$97.31 API cost today")
        #expect(summary(cost: 1_250.5, credits: CreditBalance(remaining: 1_250)) == "$1,250.50 API cost today · 1,250 credits")
        #expect(summary(credits: .unlimited) == "Unlimited credits")
    }

    @Test func summarySaysWhenTheFirstResetsExpire() {
        let soon = now.addingTimeInterval(3 * 86_400)
        let later = now.addingTimeInterval(5 * 86_400)
        let clock = UsageWindow.resetClockLabel(for: soon, now: now, locale: Locale(identifier: "en_US"))
        func resets(_ dates: [Date]) -> RateLimitResetCredits {
            RateLimitResetCredits(availableCount: dates.count, expirations: dates)
        }
        #expect(summary(cost: 2, resets: resets([soon])) == "$2.00 API cost today · 1 limit reset, expires \(clock)")
        #expect(summary(resets: resets([soon, soon])) == "2 limit resets, expire \(clock)")
        #expect(summary(resets: resets([soon, later])) == "2 limit resets, 1 expires \(clock)")
        #expect(summary(resets: resets([soon, soon, later])) == "3 limit resets, 2 expire \(clock)")
        #expect(summary(resets: RateLimitResetCredits(availableCount: 2)) == "2 limit resets", "no expiry known")
    }

    // MARK: - Limit rows

    /// VoiceOver reads the row's value instead of its text, so it must say the same time.
    @Test @MainActor func rowSpeaksTheTimeItShows() {
        func row(resetIn: TimeInterval, isOneTime: Bool = false) -> (spoken: String, clock: String) {
            let window = UsageWindow(
                utilization: 40, resetsAt: now.addingTimeInterval(resetIn),
                windowID: "session", displayName: "Session", totalDuration: 5 * 3_600, isOneTime: isOneTime
            )
            return (UsageRowView(title: "Session", usage: window, now: now).accessibilityValue, window.resetClockText(at: now))
        }
        let live = row(resetIn: 3_600)
        #expect(live.spoken.hasSuffix(live.clock))
        let waiting = row(resetIn: -600)
        #expect(waiting.spoken == "\(waiting.clock), waiting for update")
        let expired = row(resetIn: -600, isOneTime: true)
        #expect(expired.spoken == expired.clock)
    }

    // MARK: - Status rows

    @Test func extraUsageCaptionNamesTheCapResetOnlyWhenKnown() {
        #expect(ExtraUsageRow.caption(capResetsAt: nil) == "Billed after a limit is reached.")
        let reset = Date(timeIntervalSince1970: 1_800_000_000)
        let caption = ExtraUsageRow.caption(capResetsAt: reset)
        #expect(caption.hasPrefix("Billed after a limit is reached. Cap resets "))
        #expect(caption.contains(reset.formatted(.dateTime.day().month(.abbreviated))))
    }

    @Test func extraUsageCapResetsAtFollowsTheBillingCycle() {
        let now = Date()
        let cycleEnd = now.addingTimeInterval(6 * 86_400)
        let extra = ExtraUsageCost(used: 5, limit: 20, currencyCode: "USD")
        let weekly = UsageWindow(
            utilization: 10, resetsAt: now.addingTimeInterval(86_400), windowID: "grok.weekly",
            displayName: "Weekly", totalDuration: 7 * 86_400
        )
        let monthly = UsageWindow(
            utilization: 10, resetsAt: cycleEnd, windowID: "grok.monthly",
            displayName: "Monthly limit", totalDuration: 30 * 86_400
        )
        let grok = ProviderUsageSnapshot(provider: .grok, windows: [weekly, monthly], extraUsage: extra, fetchedAt: now)
        #expect(grok.extraUsageCapResetsAt == cycleEnd)
        let grokNoMonthly = ProviderUsageSnapshot(provider: .grok, windows: [weekly], extraUsage: extra, fetchedAt: now)
        #expect(grokNoMonthly.extraUsageCapResetsAt == nil)

        let claude = ProviderUsageSnapshot(provider: .claude, windows: [monthly], extraUsage: extra, fetchedAt: now)
        #expect(claude.extraUsageCapResetsAt == nil)
    }
}
#endif
