//
//  MenuBarPopoverLayoutTests.swift
//  AgentUsageTests
//

#if os(macOS)
import AgentUsageKit
import CoreGraphics
import Foundation
import Testing
@testable import AgentUsage

@Suite("MenuBarPopoverLayout")
struct MenuBarPopoverLayoutTests {
    private typealias Layout = MenuBarPopoverLayout

    // MARK: - Height

    @Test func listFitsItsContentUnderTheCap() {
        #expect(Layout.scrollHeight(listContentHeight: 400, chromeHeight: 120) == 400)
    }

    @Test func shortListsAreNotPaddedOut() {
        #expect(Layout.scrollHeight(listContentHeight: 60, chromeHeight: 120) == 60)
    }

    @Test func tallListsAreCappedSoThePopoverNeverExceedsTheMaximum() {
        let chrome: CGFloat = 96 + 84
        let height = Layout.scrollHeight(listContentHeight: 1_200, chromeHeight: chrome)
        #expect(height + chrome == Layout.maxHeight)
    }

    @Test func unmeasuredListStartsAtTheCap() {
        let chrome: CGFloat = 84
        let height = Layout.scrollHeight(listContentHeight: nil, chromeHeight: chrome)
        #expect(height + chrome == Layout.maxHeight)
    }

    @Test func chromeTallerThanTheCapLeavesNoListHeight() {
        #expect(Layout.scrollHeight(listContentHeight: 200, chromeHeight: 700) == 0)
    }

    // MARK: - Plan and spend

    private let enUS = Locale(identifier: "en_US")

    @Test func planAndSpendJoinsPlanTodayAndThirtyDays() {
        let text = Layout.planAndSpendText(planName: "Max 20x", today: 18.4, last30Days: 412.3, source: nil, locale: enUS)
        #expect(text == "Max 20x plan · $18.40 today · $412 in 30 days")
    }

    @Test func planAndSpendNamesTheMacsWhenSeveralPublish() {
        let text = Layout.planAndSpendText(planName: "Pro", today: 3.1, last30Days: 74.8, source: "all Macs", locale: enUS)
        #expect(text == "Pro plan · $3.10 today · $75 in 30 days, all Macs")
    }

    @Test func planWithoutSpendHasNoSourceSuffix() {
        // Cursor has no local token cost, so nothing is scoped to a Mac.
        let text = Layout.planAndSpendText(planName: "Pro", today: nil, last30Days: nil, source: "all Macs", locale: enUS)
        #expect(text == "Pro plan")
    }

    @Test func planAndSpendIsNilWithNothingToSay() {
        #expect(Layout.planAndSpendText(planName: nil, today: nil, last30Days: nil, source: nil) == nil)
        #expect(Layout.planAndSpendText(planName: "", today: nil, last30Days: nil, source: "this Mac") == nil)
    }

    // MARK: - Footer

    @Test func footerSaysWhenItUpdatedAndWhenItUpdatesNext() {
        #expect(Layout.footerStatusText(updated: "2m ago", nextRefresh: "next in 3m")
            == "Updated 2m ago. Next update in 3m.")
        #expect(Layout.footerStatusText(updated: "2m ago", nextRefresh: nil) == "Updated 2m ago.")
        #expect(Layout.footerStatusText(updated: nil, nextRefresh: "next in <1m") == "Next update in <1m.")
        #expect(Layout.footerStatusText(updated: nil, nextRefresh: nil) == nil)
    }

    // MARK: - Expansion

    @Test func verdictProviderStartsExpanded() {
        var state = MenuBarExpansionState()
        state.sync(available: [.codex, .claude, .grok], verdictProvider: .grok)
        #expect(state.expanded == [.grok])
    }

    @Test func firstProviderStartsExpandedWhenAllIsClear() {
        var state = MenuBarExpansionState()
        state.sync(available: [.codex, .claude], verdictProvider: nil)
        #expect(state.expanded == [.codex])
    }

    @Test func nothingIsSeededBeforeThereIsData() {
        var state = MenuBarExpansionState()
        state.sync(available: [], verdictProvider: nil)
        #expect(state.expanded.isEmpty)
        #expect(!state.isSeeded)
        state.sync(available: [.claude], verdictProvider: .claude)
        #expect(state.expanded == [.claude])
    }

    @Test func choicesStandAfterTheSeed() {
        var state = MenuBarExpansionState()
        state.sync(available: [.claude, .codex], verdictProvider: .claude)
        state.setExpanded(.claude, false)
        state.setExpanded(.codex, true)
        // A later verdict naming another provider does not reopen it.
        state.sync(available: [.claude, .codex], verdictProvider: .claude)
        #expect(state.expanded == [.codex])
    }

    @Test func providersThatDisappearArePruned() {
        var state = MenuBarExpansionState()
        state.sync(available: [.claude, .codex], verdictProvider: .claude)
        state.setExpanded(.codex, true)
        state.sync(available: [.claude], verdictProvider: .claude)
        #expect(state.expanded == [.claude])
        // Coming back, it stays closed.
        state.sync(available: [.claude, .codex], verdictProvider: .claude)
        #expect(state.expanded == [.claude])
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
        let cycle = UsageWindow(
            utilization: 40, resetsAt: cycleEnd, windowID: "cursor.total",
            displayName: "Total", totalDuration: 30 * 86_400
        )
        let cursor = ProviderUsageSnapshot(provider: .cursor, windows: [cycle], extraUsage: extra, fetchedAt: now)
        #expect(cursor.extraUsageCapResetsAt == cycleEnd)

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

        let claude = ProviderUsageSnapshot(provider: .claude, windows: [cycle], extraUsage: extra, fetchedAt: now)
        #expect(claude.extraUsageCapResetsAt == nil)
    }

    @Test func resetCreditExpiryCountsTheSoonestCredits() {
        let now = Date()
        let soon = now.addingTimeInterval(3_600)
        let credits = RateLimitResetCredits(availableCount: 3, expirations: [soon, soon, now.addingTimeInterval(86_400)])
        let note = credits.expiryNote(now: now)
        #expect(note?.hasPrefix("2 expire ") == true)
        #expect(RateLimitResetCredits(availableCount: 1).expiryNote(now: now) == nil)
    }
}
#endif
