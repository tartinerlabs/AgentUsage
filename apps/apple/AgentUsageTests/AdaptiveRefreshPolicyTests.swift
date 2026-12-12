//
//  AdaptiveRefreshPolicyTests.swift
//  AgentUsageTests
//

import Foundation
import Testing
@testable import AgentUsage

@Suite("AdaptiveRefreshPolicy")
struct AdaptiveRefreshPolicyTests {
    private let start = Date(timeIntervalSince1970: 1_750_000_000)
    private var farReset: Date { start.addingTimeInterval(5 * 3600) }

    private func window(
        _ utilization: Double,
        at offset: TimeInterval,
        resetsAt: Date? = nil,
        key: String = "claude/five_hour"
    ) -> AdaptiveRefreshInputs.Window {
        AdaptiveRefreshInputs.Window(
            key: key,
            utilization: utilization,
            resetsAt: resetsAt ?? farReset,
            fetchedAt: start.addingTimeInterval(offset)
        )
    }

    private func delay(_ policy: AdaptiveRefreshPolicy, at offset: TimeInterval, lowPower: Bool = false, notBefore: Date? = nil) -> TimeInterval {
        policy.delay(now: start.addingTimeInterval(offset), isLowPowerMode: lowPower, notBefore: notBefore)
    }

    @Test func firstSampleUsesBaseDelay() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])

        #expect(delay(policy, at: 0) == 300)
    }

    @Test func idleUsageBacksOffToMaximum() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        var delays: [TimeInterval] = []
        for step in 1...4 {
            let at = TimeInterval(step) * 600
            policy.record([window(10, at: at)])
            delays.append(delay(policy, at: at))
        }

        #expect(delays == [450, 675, 900, 900])
    }

    @Test func movingUsageSchedulesForTheNextStep() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        policy.record([window(13, at: 120)])

        // 3 pp in 120 s is 0.025 pp/s; 87 pp of headroom caps the step at 5 pp.
        #expect(abs(delay(policy, at: 120) - 200) < 0.001)
    }

    @Test func fastUsageIsHeldAtTheMinimum() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        policy.record([window(40, at: 120)])

        #expect(delay(policy, at: 120) == 120)
    }

    @Test func stepStopsAtTheNextAlertThreshold() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(73, at: 0)])
        policy.record([window(74, at: 600)])

        // 1 pp to the 75% alert at 1 pp per 600 s, not the 2.6 pp headroom step.
        #expect(abs(delay(policy, at: 600) - 600) < 0.001)
    }

    @Test func velocityIsSmoothedAcrossRefreshes() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        policy.record([window(13, at: 120)])
        policy.record([window(13, at: 240)])

        // Velocity halves to 0.0125 pp/s, so the 5 pp step takes 400 s.
        #expect(abs(delay(policy, at: 240) - 400) < 0.001)
    }

    @Test func unrefetchedWindowIsNotASample() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        policy.record([window(13, at: 120)])
        // A skipped or failed fetch leaves the cached window and its fetch date.
        policy.record([window(13, at: 120)])
        policy.record([window(13, at: 120)])

        #expect(abs(delay(policy, at: 600) - 200) < 0.001)
    }

    @Test func fastestWindowWins() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0), window(20, at: 0, key: "codex/weekly")])
        policy.record([window(11, at: 120), window(23, at: 120, key: "codex/weekly")])

        #expect(abs(delay(policy, at: 120) - 200) < 0.001)
    }

    @Test func lowPowerModeStretchesTheDelay() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])

        #expect(delay(policy, at: 0, lowPower: true) == 900)
    }

    @Test func refreshLandsJustAfterAReset() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(60, at: 0, resetsAt: start.addingTimeInterval(60))])

        #expect(delay(policy, at: 0) == 90)
    }

    @Test func cooldownIsNeverShortened() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])

        #expect(delay(policy, at: 0, notBefore: start.addingTimeInterval(1800)) == 1800)
    }

    @Test func newPeriodDropsTheVelocity() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        policy.record([window(13, at: 120)])
        policy.record([window(0, at: 240, resetsAt: farReset.addingTimeInterval(5 * 3600))])

        #expect(delay(policy, at: 240) == 300)
    }

    @Test func resetJitterKeepsTheVelocity() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        policy.record([window(13, at: 120, resetsAt: farReset.addingTimeInterval(2))])

        #expect(abs(delay(policy, at: 120) - 200) < 0.001)
    }

    @Test func activityEndsTheBackOff() {
        var policy = AdaptiveRefreshPolicy()
        policy.record([window(10, at: 0)])
        policy.record([window(10, at: 600)])
        policy.record([window(10, at: 1200)])
        #expect(delay(policy, at: 1200) == 675)

        policy.noteActivity()

        #expect(delay(policy, at: 1200) == 300)
    }
}

@Suite("RefreshScheduler adaptive")
struct RefreshSchedulerAdaptiveTests {
    private let now = Date(timeIntervalSince1970: 1_750_000_000)

    @MainActor private func makeScheduler(
        lowPower: Bool = false,
        inputs: AdaptiveRefreshInputs = AdaptiveRefreshInputs(windows: [
            .init(key: "claude/five_hour", utilization: 10, resetsAt: Date(timeIntervalSince1970: 1_750_018_000), fetchedAt: Date(timeIntervalSince1970: 1_750_000_000))
        ])
    ) -> (RefreshScheduler, TestUserDefaults) {
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(RefreshFrequency.adaptive.rawValue, forKey: "refreshInterval")
        let now = now
        let scheduler = RefreshScheduler(defaults: testDefaults.defaults, now: { now }, isLowPowerMode: { lowPower })
        scheduler.adaptiveInputs = { inputs }
        return (scheduler, testDefaults)
    }

    @Test @MainActor func schedulesFromThePolicy() {
        let (scheduler, _) = makeScheduler()
        scheduler.startAutoRefresh()

        #expect(scheduler.nextScheduledRefresh == now.addingTimeInterval(300))
        scheduler.stopAutoRefresh()
    }

    @Test @MainActor func lowPowerModeStretchesTheSchedule() {
        let (scheduler, _) = makeScheduler(lowPower: true)
        scheduler.startAutoRefresh()

        #expect(scheduler.nextScheduledRefresh == now.addingTimeInterval(900))
        scheduler.stopAutoRefresh()
    }

    @Test @MainActor func activityPullsAnIdleRefreshInToTheMinimum() {
        let (scheduler, _) = makeScheduler()
        scheduler.startAutoRefresh()

        scheduler.noteActivity()

        #expect(scheduler.nextScheduledRefresh == now.addingTimeInterval(120))
        scheduler.stopAutoRefresh()
    }

    @Test @MainActor func activityPullsInAtMostOncePerMaximumDelay() {
        var clock = now
        let testDefaults = TestUserDefaults()
        testDefaults.defaults.set(RefreshFrequency.adaptive.rawValue, forKey: "refreshInterval")
        let scheduler = RefreshScheduler(defaults: testDefaults.defaults, now: { clock }, isLowPowerMode: { false })
        scheduler.adaptiveInputs = { AdaptiveRefreshInputs(windows: [
            .init(key: "claude/five_hour", utilization: 10, resetsAt: nil, fetchedAt: Date(timeIntervalSince1970: 1_750_000_000))
        ]) }
        scheduler.startAutoRefresh()
        scheduler.noteActivity()
        #expect(scheduler.nextScheduledRefresh == now.addingTimeInterval(120))

        // A later write within 15 minutes must not keep re-arming the floor.
        clock = now.addingTimeInterval(60)
        scheduler.refreshInterval = .adaptive
        scheduler.noteActivity()

        #expect(scheduler.nextScheduledRefresh == clock.addingTimeInterval(300))
        scheduler.stopAutoRefresh()
    }

    @Test @MainActor func activityWaitsOutACooldown() {
        let (scheduler, _) = makeScheduler(inputs: AdaptiveRefreshInputs(
            windows: [.init(key: "claude/five_hour", utilization: 10, resetsAt: nil, fetchedAt: Date(timeIntervalSince1970: 1_750_000_000))],
            notBefore: Date(timeIntervalSince1970: 1_750_000_200)
        ))
        scheduler.startAutoRefresh()
        #expect(scheduler.nextScheduledRefresh == now.addingTimeInterval(300))

        scheduler.noteActivity()

        #expect(scheduler.nextScheduledRefresh == now.addingTimeInterval(200))
        scheduler.stopAutoRefresh()
    }

    @Test @MainActor func activityIsIgnoredOnFixedIntervals() {
        let (scheduler, _) = makeScheduler()
        scheduler.refreshInterval = .fiveMinutes
        scheduler.startAutoRefresh()

        scheduler.noteActivity()

        #expect(scheduler.nextScheduledRefresh == now.addingTimeInterval(300))
        scheduler.stopAutoRefresh()
    }
}
