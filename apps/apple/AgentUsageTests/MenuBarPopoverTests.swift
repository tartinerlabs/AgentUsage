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

    // MARK: - Headline

    @Test func headlineNamesOneProvidersLimit() {
        let now = Date()
        let week = UsageWindow(utilization: 80, resetsAt: now.addingTimeInterval(5 * 86_400), windowType: .opus)
        let verdict = UsageVerdict.runsOutEarly(provider: .claude, window: week, runOut: now)
        #expect(verdict.limit(of: .claude)?.windowID == week.windowID)
        #expect(verdict.limit(of: .codex) == nil)
        #expect(UsageVerdict.allClear.limit(of: .claude) == nil)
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
