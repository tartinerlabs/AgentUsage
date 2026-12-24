//
//  NotificationServiceTests.swift
//  AgentUsageTests
//

import Foundation
import os
import Testing
import UserNotifications
@testable import AgentUsage
@testable import AgentUsageKit

@Suite("NotificationService")
struct NotificationServiceTests {
    private let testDefaults = TestUserDefaults()

    @Test func permissionStatesMapToDeliverability() {
        #expect(SystemUserNotificationCenterClient.permissionState(for: .notDetermined) == .notDetermined)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .denied) == .denied)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .authorized) == .authorized)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .provisional) == .authorized)
        #if os(iOS)
        #expect(SystemUserNotificationCenterClient.permissionState(for: .ephemeral) == .authorized)
        #endif
    }

    @Test func firstSnapshotAboveThresholdDoesNotAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)

        await service.checkThresholdCrossings(
            oldSnapshot: nil,
            newSnapshot: snapshot(session: 80)
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func cachedSnapshotCrossingAlertsAfterServiceRelaunch() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 20, sessionReset: reset),
            newSnapshot: snapshot(session: 30, sessionReset: reset)
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Claude Current session: 25%"])
    }

    @Test func jumpAcrossSeveralThresholdsAlertsOnlyForHighest() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 10, sessionReset: reset),
            newSnapshot: snapshot(session: 80, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 10, sessionReset: reset),
            newSnapshot: snapshot(session: 80, sessionReset: reset)
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Claude Current session: 75%"])
    }

    @Test func repeatedCrossingDoesNotDuplicateAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)
        let oldSnapshot = snapshot(session: 20, sessionReset: reset)
        let newSnapshot = snapshot(session: 30, sessionReset: reset)

        await service.checkThresholdCrossings(oldSnapshot: oldSnapshot, newSnapshot: newSnapshot)
        await service.checkThresholdCrossings(oldSnapshot: oldSnapshot, newSnapshot: newSnapshot)

        #expect(await center.notifications().count == 1)
    }

    /// The old period's percentage says nothing about the new one.
    @Test func levelsReachedAgainAfterAResetAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let old = snapshot(session: 80, sessionReset: now.addingTimeInterval(-600))
        let new = snapshot(session: 60, sessionReset: now.addingTimeInterval(4 * 3_600))

        await service.checkThresholdCrossings(oldSnapshot: old, newSnapshot: new)
        await service.checkThresholdCrossings(oldSnapshot: old, newSnapshot: new)

        #expect(await center.notifications().map(\.title) == ["Claude Current session: 50%"])
    }

    /// Providers report one reset a few seconds apart, and can move it before it is due.
    @Test(arguments: [2.0, 10_800.0]) func aMovedResetTimeDoesNotRepeatAlerts(movedBy seconds: TimeInterval) async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)
        let moved = reset.addingTimeInterval(seconds)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 40, sessionReset: reset), newSnapshot: snapshot(session: 52, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 52, sessionReset: reset), newSnapshot: snapshot(session: 49, sessionReset: moved)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 49, sessionReset: moved), newSnapshot: snapshot(session: 51, sessionReset: moved)
        )

        #expect(await center.notifications().map(\.title) == ["Claude Current session: 50%"])
    }

    /// Claude's API can leave the reset time out, which reads as the time of the fetch.
    @Test func aMissingResetTimeDoesNotRepeatAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let start = Date()
        func reading(_ session: Double, minute: Double) -> ProviderUsageSnapshot {
            let time = start.addingTimeInterval(minute * 60)
            return providerSnapshot(provider: .claude, utilization: session, resetsAt: time, type: .session, now: time)
        }

        await service.checkThresholdCrossings(oldSnapshot: reading(40, minute: 0), newSnapshot: reading(52, minute: 5))
        await service.checkThresholdCrossings(oldSnapshot: reading(52, minute: 5), newSnapshot: reading(53, minute: 10))
        // The reset time comes back in the next reading.
        let later = start.addingTimeInterval(900)
        await service.checkThresholdCrossings(
            oldSnapshot: reading(53, minute: 10),
            newSnapshot: providerSnapshot(
                provider: .claude, utilization: 54, resetsAt: later.addingTimeInterval(7_200), type: .session, now: later
            )
        )

        #expect(await center.notifications().map(\.title) == ["Claude Current session: 50%"])
    }

    /// A banked reset can refill a limit without moving its reset time.
    @Test func levelsAlertAgainAfterABankedResetIsUsed() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)

        for (old, new) in [(40.0, 55.0), (55, 2), (2, 51)] {
            await service.checkThresholdCrossings(
                oldSnapshot: snapshot(session: old, sessionReset: reset), newSnapshot: snapshot(session: new, sessionReset: reset)
            )
        }

        #expect(await center.notifications().map(\.title) == ["Claude Current session: 50%", "Claude Current session: 50%"])
    }

    /// Providers leave out a limit until it is used, or for one reading.
    @Test func aLimitThatAppearsLaterAlertsOnce() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let weekly = UsageWindow(utilization: 10, resetsAt: now.addingTimeInterval(86_400), windowType: .codexWeekly)
        func session(_ utilization: Double, resetIn: TimeInterval = 3_600) -> UsageWindow {
            UsageWindow(utilization: utilization, resetsAt: now.addingTimeInterval(resetIn), windowType: .codexFiveHour)
        }
        func codex(_ windows: UsageWindow...) -> ProviderUsageSnapshot {
            ProviderUsageSnapshot(provider: .codex, windows: windows, fetchedAt: now)
        }

        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: codex(weekly))
        await service.checkThresholdCrossings(oldSnapshot: codex(weekly), newSnapshot: codex(weekly, session(30)))
        await service.checkThresholdCrossings(oldSnapshot: codex(weekly, session(30)), newSnapshot: codex(weekly))
        await service.checkThresholdCrossings(oldSnapshot: codex(weekly), newSnapshot: codex(weekly, session(31, resetIn: 3_601)))

        #expect(await center.notifications().map(\.title) == ["Codex 5-hour limit: 25%"])
    }

    /// Claude reports no usage at all between a reset and the next prompt.
    @Test func levelsAlertWhenUsageReturnsAfterAnEmptyReading() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()

        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 80, sessionReset: now.addingTimeInterval(-60)))
        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 55, sessionReset: now.addingTimeInterval(3_600)))

        #expect(await center.notifications().map(\.title) == ["Claude Current session: 50%"])
    }

    /// The session was full, the banked reset left an empty reading, and usage starts again.
    @Test func everyLevelAlertsAgainAfterABankedResetAndAnEmptyReading() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let old = now.addingTimeInterval(7_200)
        let new = now.addingTimeInterval(18_000)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 90, sessionReset: old), newSnapshot: snapshot(session: 100, sessionReset: old)
        )
        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 30, sessionReset: new))
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 30, sessionReset: new), newSnapshot: snapshot(session: 60, sessionReset: new)
        )

        #expect(await center.notifications().map(\.title) == [100, 25, 50].map { "Claude Current session: \($0)%" })
    }

    /// The cached reading after a relaunch says which levels had been passed.
    @Test func aLimitThatGoesMissingAfterARelaunchDoesNotRepeatAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 60, sessionReset: reset), newSnapshot: snapshot(session: 60, sessionReset: reset)
        )
        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 61, sessionReset: reset))

        #expect(await center.notifications().isEmpty)
    }

    /// Levels passed while a limit's alerts were off stay silent until its next period.
    @Test func turningALimitOnIsSilentAboutLevelsItHasPassed() async {
        let center = RecordingUserNotificationCenterClient()
        let settings = OSAllocatedUnfairLock(initialState: sessionSettings(.off))
        let service = NotificationService(notificationCenter: center, settingsProvider: { settings.withLock { $0 } }, defaults: testDefaults.defaults)
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 20, sessionReset: reset))
        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 60, sessionReset: reset))
        let on = sessionSettings(.from25)
        settings.withLock { $0 = on }
        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 61, sessionReset: reset))
        #expect(await center.notifications().isEmpty)

        await service.checkThresholdCrossings(oldSnapshot: nil, newSnapshot: snapshot(session: 76, sessionReset: reset))
        #expect(await center.notifications().map(\.title) == ["Claude Current session: 75%"])
    }

    /// The provider moved the reset by hours while the Mac slept past the old time.
    @Test func aResetMovedWhileAsleepDoesNotRepeatAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let old = now.addingTimeInterval(-600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 40, sessionReset: old), newSnapshot: snapshot(session: 52, sessionReset: old)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 52, sessionReset: old),
            newSnapshot: snapshot(session: 53, sessionReset: old.addingTimeInterval(3 * 3_600))
        )

        #expect(await center.notifications().map(\.title) == ["Claude Current session: 50%"])
    }

    /// Two refreshes can overlap, and the one that read usage first can finish last.
    @Test func anOlderReadingThatArrivesLateIsIgnored() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let start = Date()
        func reading(_ session: Double, second: Double) -> ProviderUsageSnapshot {
            providerSnapshot(
                provider: .codex, utilization: session, resetsAt: start.addingTimeInterval(3_600),
                type: .codexFiveHour, now: start.addingTimeInterval(second)
            )
        }

        await service.checkThresholdCrossings(oldSnapshot: reading(20, second: 0), newSnapshot: reading(60, second: 10))
        await service.checkThresholdCrossings(oldSnapshot: reading(60, second: 10), newSnapshot: reading(20, second: 5))
        await service.checkThresholdCrossings(oldSnapshot: reading(20, second: 5), newSnapshot: reading(61, second: 20))

        #expect(await center.notifications().map(\.title) == ["Codex 5-hour limit: 50%"])
    }

    /// The Mac woke up with seconds left in the next period.
    @Test func aReadingInTheLastMinuteOfTheNextPeriodAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let reset = Date().addingTimeInterval(30)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 80, sessionReset: reset.addingTimeInterval(-5 * 3_600)),
            newSnapshot: snapshot(session: 80, sessionReset: reset)
        )

        #expect(await center.notifications().map(\.title) == ["Claude Current session: 75%"])
    }

    /// After a relaunch the app can't tell whether it already alerted for a limit that its cached
    /// reading lacks, so it stays silent.
    @Test func aRelaunchStaysSilentAboutLimitsItHasNotCached() async {
        let now = Date()
        let weekly = UsageWindow(utilization: 10, resetsAt: now.addingTimeInterval(86_400), windowType: .codexWeekly)
        let session = UsageWindow(utilization: 80, resetsAt: now.addingTimeInterval(3_600), windowType: .codexFiveHour)
        for cached in [[], [weekly]] {
            let center = RecordingUserNotificationCenterClient()
            let service = makeService(center: center)
            await service.checkThresholdCrossings(
                oldSnapshot: ProviderUsageSnapshot(provider: .codex, windows: cached, fetchedAt: now),
                newSnapshot: ProviderUsageSnapshot(provider: .codex, windows: [weekly, session], fetchedAt: now)
            )
            #expect(await center.notifications().isEmpty)
        }
    }

    @Test func otherProvidersAlertWithTheirOwnLimitNames() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let reset = now.addingTimeInterval(3 * 86_400 + 60)

        await service.checkThresholdCrossings(
            oldSnapshot: providerSnapshot(provider: .codex, utilization: 70, resetsAt: reset, type: .codexWeekly, now: now),
            newSnapshot: providerSnapshot(provider: .codex, utilization: 80, resetsAt: reset, type: .codexWeekly, now: now)
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Codex Weekly limit: 75%"])
        #expect(notifications.first?.body.hasPrefix("You've used 75% of your weekly limit. Resets in ") == true)
    }

    @Test func sameWindowNamesOnDifferentProvidersAlertSeparately() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        let reset = now.addingTimeInterval(86_400)

        for provider in [Provider.codex, .grok] {
            await service.checkThresholdCrossings(
                oldSnapshot: providerSnapshot(provider: provider, utilization: 40, resetsAt: reset, type: .codexWeekly, now: now),
                newSnapshot: providerSnapshot(provider: provider, utilization: 60, resetsAt: reset, type: .codexWeekly, now: now)
            )
        }

        #expect(await center.notifications().map(\.title) == [
            "Codex Weekly limit: 50%",
            "Grok Weekly limit: 50%",
        ])
    }

    @Test func snapshotComparisonNoLongerFiresResetAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(
                session: 95,
                sessionReset: Date().addingTimeInterval(-60)
            ),
            newSnapshot: snapshot(
                session: 10,
                sessionReset: Date().addingTimeInterval(3_600)
            )
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func nearLimitWindowSchedulesResetAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let resetsAt = now.addingTimeInterval(3_600)

        await service.armResetNotifications(
            from: [providerSnapshot(provider: .claude, utilization: 95, resetsAt: resetsAt, type: .session, now: now)],
            now: now
        )

        let notifications = await center.notifications()
        #expect(notifications.map(\.title) == ["Claude Current session reset"])
        #expect(notifications.first?.identifier == "reset.claude.session.2000003600")
        #expect(notifications.first?.triggerInterval == 3_600)
        #expect(await center.pendingIdentifiers() == ["reset.claude.session.2000003600"])
    }

    @Test func resetAlertSkipsBelowThresholdExpiredAndDisabled() async {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let future = now.addingTimeInterval(3_600)

        let below = RecordingUserNotificationCenterClient()
        await makeService(
            center: below,
            settings: NotificationSettings()
        ).armResetNotifications(
            from: [providerSnapshot(provider: .claude, utilization: 80, resetsAt: future, type: .session, now: now)],
            now: now
        )
        #expect(await below.notifications().isEmpty)

        let expired = RecordingUserNotificationCenterClient()
        await makeService(
            center: expired,
            settings: NotificationSettings()
        ).armResetNotifications(
            from: [providerSnapshot(
                provider: .codex,
                utilization: 100,
                resetsAt: now.addingTimeInterval(-60),
                type: .codexFiveHour,
                now: now
            )],
            now: now
        )
        #expect(await expired.notifications().isEmpty)

        let disabled = RecordingUserNotificationCenterClient()
        await makeService(
            center: disabled,
            settings: NotificationSettings(notifyOnReset: false)
        ).armResetNotifications(
            from: [providerSnapshot(provider: .claude, utilization: 95, resetsAt: future, type: .session, now: now)],
            now: now
        )
        #expect(await disabled.notifications().isEmpty)
    }

    @Test func rearmingKeepsDueResetAlertsAfterWindowReset() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let dueReset = now.addingTimeInterval(30)
        let nextPeriod = now.addingTimeInterval(5 * 3_600)
        let firstSnapshot = providerSnapshot(
            provider: .codex,
            utilization: 100,
            resetsAt: dueReset,
            type: .codexFiveHour,
            now: now
        )

        await service.armResetNotifications(from: [firstSnapshot], now: now)
        await service.armResetNotifications(from: [firstSnapshot], now: now)
        #expect(await center.notifications().count == 1)

        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .codex,
                utilization: 10,
                resetsAt: nextPeriod,
                type: .codexFiveHour,
                now: now
            )],
            now: now
        )

        #expect(await center.pendingIdentifiers() == ["reset.codex.codexFiveHour.2000000030"])
        #expect(await center.removedIdentifiers().isEmpty)
    }

    @Test func rearmingCancelsRecoveredWindowsStillFarFromReset() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let laterReset = now.addingTimeInterval(3_600)
        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .claude,
                utilization: 95,
                resetsAt: laterReset,
                type: .session,
                now: now
            )],
            now: now
        )

        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .claude,
                utilization: 40,
                resetsAt: laterReset,
                type: .session,
                now: now
            )],
            now: now
        )

        #expect(await center.pendingIdentifiers().isEmpty)
        #expect(await center.removedIdentifiers() == ["reset.claude.session.2000003600"])
    }

    @Test func grokWeeklyNearLimitSchedulesResetAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)

        await service.armResetNotifications(
            from: [providerSnapshot(
                provider: .grok,
                utilization: 100,
                resetsAt: now.addingTimeInterval(3_600),
                type: .grokWeekly,
                now: now
            )],
            now: now
        )

        #expect(await center.pendingIdentifiers() == ["reset.grok.grokWeekly.2000003600"])
    }

    @Test func resetAlertBodiesKeepProviderNamesAndSayLimitOnce() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: NotificationSettings()
        )
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let resetsAt = now.addingTimeInterval(3_600)
        let codex = ProviderUsageSnapshot(
            provider: .codex,
            windows: [
                UsageWindow(utilization: 95, resetsAt: resetsAt, windowType: .codexWeekly),
                UsageWindow(
                    utilization: 95,
                    resetsAt: resetsAt,
                    windowID: "codex.review.weekly",
                    displayName: "Code review weekly limit",
                    totalDuration: 604_800
                ),
                UsageWindow(
                    utilization: 100,
                    resetsAt: resetsAt,
                    windowID: "codex.model.codex_spark.five_hour",
                    displayName: "GPT-5.3-Codex-Spark 5-hour limit",
                    totalDuration: 18_000,
                    scope: UsageWindowScope(model: "GPT-5.3-Codex-Spark")
                ),
            ],
            fetchedAt: now
        )
        let antigravity = ProviderUsageSnapshot(
            provider: .antigravity,
            windows: [
                UsageWindow(
                    utilization: 92,
                    resetsAt: resetsAt,
                    windowID: "antigravity.api",
                    displayName: "API usage",
                    totalDuration: 0
                ),
            ],
            fetchedAt: now
        )

        await service.armResetNotifications(
            from: [
                providerSnapshot(provider: .claude, utilization: 95, resetsAt: resetsAt, type: .session, now: now),
                codex,
                antigravity,
            ],
            now: now
        )

        #expect(await center.notifications().map(\.body) == [
            "Your current session limit has reset.",
            "Your weekly limit has reset.",
            "Your code review weekly limit has reset.",
            "Your GPT-5.3-Codex-Spark 5-hour limit has reset.",
            "Your API usage limit has reset.",
        ])
    }

    @Test func extraUsageAlertsOncePerActivation() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: sessionSettings(.off)
        )
        let reset = Date().addingTimeInterval(3_600)

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 80, sessionReset: reset),
            newSnapshot: snapshot(session: 101, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 101, sessionReset: reset),
            newSnapshot: snapshot(session: 105, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 105, sessionReset: reset),
            newSnapshot: snapshot(session: 80, sessionReset: reset)
        )
        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 80, sessionReset: reset),
            newSnapshot: snapshot(session: 101, sessionReset: reset)
        )

        #expect(
            await center.notifications().map(\.title)
                == ["Claude Extra Usage Started", "Claude Extra Usage Started"]
        )
    }

    /// Claude readings with the session limit and the month's spend, a minute apart.
    private func alertsForSpend(
        _ readings: [(session: Double, spent: Double?)], relaunchesBefore relaunch: Int? = nil, nextPeriodFrom next: Int? = nil
    ) async -> [String] {
        let center = RecordingUserNotificationCenterClient()
        let start = Date()
        let saved = TestUserDefaults()
        var service = makeService(center: center, settings: sessionSettings(.off), defaults: saved.defaults)
        var last: ProviderUsageSnapshot?
        for (index, reading) in readings.enumerated() {
            if index == relaunch {
                service = makeService(center: center, settings: sessionSettings(.off), defaults: saved.defaults)
            }
            let time = start.addingTimeInterval(Double(index) * 60 + (index >= next ?? .max ? 5 * 3_600 : 0))
            let reset = start.addingTimeInterval(index >= next ?? .max ? 6 * 3_600 : 3_600)
            let snapshot = ProviderUsageSnapshot(
                provider: .claude,
                windows: [UsageWindow(utilization: reading.session, resetsAt: reset, windowType: .session)],
                extraUsage: reading.spent.map { ExtraUsageCost(used: $0, limit: 50, currencyCode: "USD") },
                fetchedAt: time
            )
            await service.checkThresholdCrossings(oldSnapshot: last, newSnapshot: snapshot)
            last = snapshot
        }
        return await center.notifications().map(\.body)
    }

    /// The provider stops counting at 100%, so only the money shows that extra usage started.
    @Test func spendAlertsWhileTheLimitStaysAt100Percent() async {
        let bodies = await alertsForSpend([(90, 10), (100, 10), (100, 12.4), (100, 15), (100, 20)])
        let spent = ExtraUsageCost(used: 12.4, limit: 50, currencyCode: "USD")
        #expect(bodies == [
            "Usage beyond your plan is being billed. You've spent \(spent.formattedUsed) of your \(spent.formattedLimit) limit.",
        ])
    }

    @Test func spendAlertsAgainOnlyForTheNextFullLimit() async {
        #expect(await alertsForSpend([(100, 10), (100, 12), (5, 12), (100, 12), (100, 13)]).count == 2)
        // The Mac slept from one full session to the next, so it never saw the limit empty.
        #expect(await alertsForSpend([(100, 10), (100, 12), (100, 13), (100, 14)], nextPeriodFrom: 2).count == 2)
        #expect(await alertsForSpend([(100, 10), (100, 12), (100, 13), (100, 13)], nextPeriodFrom: 2).count == 2, "spent once")
        #expect(await alertsForSpend([(40, 10), (100, 13), (100, 13)], nextPeriodFrom: 1).count == 1, "first seen full")
    }

    /// Bills arrive late, and a limit that has room again is not being billed.
    @Test func spendWithoutAFullLimitIsSilent() async {
        #expect(await alertsForSpend([(100, 10), (100, 12), (5, 12), (6, 12.5)]).count == 1)
        #expect(await alertsForSpend([(90, 10), (100, 10), (5, 12)]).isEmpty)
        #expect(await alertsForSpend([(90, 10), (100, 10), (5, 10), (6, 12)]).isEmpty)
        #expect(await alertsForSpend([(40, 10), (41, 11)]).isEmpty)
    }

    @Test func aFullLimitWithoutSpendIsSilent() async {
        #expect(await alertsForSpend([(40, 10), (100, 10), (100, 10)]).isEmpty, "nothing more was spent")
        #expect(await alertsForSpend([(100, nil), (100, 10), (100, 10)]).isEmpty, "turned on after spending earlier")
    }

    @Test func spendDoesNotAlertAgainAfterARelaunch() async {
        #expect(await alertsForSpend([(100, 10), (100, 12), (100, 14)], relaunchesBefore: 2).count == 1)
        #expect(await alertsForSpend([(100, 10), (100, 12), (100, 14)], relaunchesBefore: 1).count == 1, "still told once")
    }

    /// Two refreshes that started from the same reading, then one from a Mac without Claude's limits.
    @Test func overlappingAndEmptyReadingsDoNotRepeatExtraUsageAlerts() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center, settings: sessionSettings(.off))
        let start = Date()
        func reading(_ session: Double?, _ spent: Double?, minute: Double) -> ProviderUsageSnapshot {
            ProviderUsageSnapshot(
                provider: .claude,
                windows: session.map { [UsageWindow(utilization: $0, resetsAt: start.addingTimeInterval(3_600), windowType: .session)] } ?? [],
                extraUsage: spent.map { ExtraUsageCost(used: $0, limit: 50, currencyCode: "USD") },
                fetchedAt: start.addingTimeInterval(minute * 60)
            )
        }
        let before = reading(90, 10, minute: 0), full = reading(100, 12, minute: 1), empty = reading(nil, nil, minute: 3)

        await service.checkThresholdCrossings(oldSnapshot: before, newSnapshot: full)
        await service.checkThresholdCrossings(oldSnapshot: before, newSnapshot: reading(100, 12, minute: 2))
        await service.checkThresholdCrossings(oldSnapshot: full, newSnapshot: empty)
        await service.checkThresholdCrossings(oldSnapshot: empty, newSnapshot: reading(100, 14, minute: 4))
        await service.checkThresholdCrossings(oldSnapshot: full, newSnapshot: reading(100, 16, minute: 5))

        #expect(await center.notifications().map(\.title) == ["Claude Extra Usage Started"])
    }

    /// The week fills up during a full session, and a model's limit stays full for days.
    @Test func onlyThePlansOwnLimitsKeepExtraUsageGoing() async {
        func alerts(_ readings: [(session: Double, week: Double, fable: Double, spent: Double)]) async -> Int {
            let center = RecordingUserNotificationCenterClient()
            let saved = TestUserDefaults()
            var settings = sessionSettings(.off)
            settings[.claude, "opus"] = .off
            settings[.claude, "fable"] = .off
            let service = makeService(center: center, settings: settings, defaults: saved.defaults)
            let start = Date()
            var last: ProviderUsageSnapshot?
            for (index, reading) in readings.enumerated() {
                let next = ProviderUsageSnapshot(
                    provider: .claude,
                    windows: [
                        UsageWindow(utilization: reading.session, resetsAt: start.addingTimeInterval(3_600), windowType: .session),
                        UsageWindow(utilization: reading.week, resetsAt: start.addingTimeInterval(86_400), windowType: .opus),
                        UsageWindow(utilization: reading.fable, resetsAt: start.addingTimeInterval(86_400), windowType: .fable),
                    ],
                    extraUsage: ExtraUsageCost(used: reading.spent, limit: 50, currencyCode: "USD"),
                    fetchedAt: start.addingTimeInterval(Double(index) * 60)
                )
                await service.checkThresholdCrossings(oldSnapshot: last, newSnapshot: next)
                last = next
            }
            return await center.notifications().count
        }
        #expect(await alerts([(100, 90, 0, 10), (100, 90, 0, 12), (100, 100, 0, 14), (0, 100, 0, 16)]) == 1, "it never stopped")
        #expect(await alerts([(50, 50, 100, 10), (50, 50, 100, 12), (100, 60, 100, 12), (100, 60, 100, 14)]) == 2, "Fable, then the plan")
    }

    @Test func everyAlertSaysWhichProviderItIsAbout() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center)
        let now = Date()
        func codex(_ utilization: Double) -> ProviderUsageSnapshot {
            providerSnapshot(
                provider: .codex, utilization: utilization, resetsAt: now.addingTimeInterval(3_600), type: .codexWeekly, now: now
            )
        }

        await service.checkThresholdCrossings(oldSnapshot: codex(95), newSnapshot: codex(101))
        await service.armResetNotifications(from: [codex(101)], now: now)

        let notifications = await center.notifications()
        #expect(notifications.count == 3, "a level, extra usage and the reset")
        #expect(notifications.allSatisfy { $0.provider == .codex })
        #expect(NotificationService.provider(in: [:]) == nil, "scheduled by an earlier version")
    }

    @Test func firstSnapshotWithExtraUsageDoesNotAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: sessionSettings(.off)
        )

        await service.checkThresholdCrossings(
            oldSnapshot: nil,
            newSnapshot: snapshot(session: 101)
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func disabledNotificationTypesDoNotAlert() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(
            center: center,
            settings: sessionSettings(.off, notifyExtraUsage: false)
        )

        await service.checkThresholdCrossings(
            oldSnapshot: snapshot(session: 20),
            newSnapshot: snapshot(session: 101)
        )

        #expect(await center.notifications().isEmpty)
    }

    @Test func testNotificationSendsImmediatelyAfterPermissionGrant() async {
        let center = RecordingUserNotificationCenterClient(
            permissionState: .notDetermined,
            grantsPermission: true
        )
        let service = makeService(center: center)

        let result = await service.sendTestNotification()

        #expect(result == .sent)
        #expect(await center.permissionRequestCount() == 1)
        #expect(await center.notifications().map(\.title) == ["Test Notification"])
        #expect(await center.notifications().first?.triggerInterval == nil)
    }

    @Test func alertLevelIncludesEveryHigherLevel() {
        #expect(AlertLevel.off.thresholds.isEmpty)
        #expect(AlertLevel.atLimit.thresholds == [100])
        #expect(AlertLevel.from75.thresholds == [75, 100])
        #expect(AlertLevel.from50.thresholds == [50, 75, 100])
        #expect(AlertLevel.from25.thresholds == [25, 50, 75, 100])
    }

    @Test func eachLimitAlertsFromItsOwnLevel() async {
        let center = RecordingUserNotificationCenterClient()
        var settings = NotificationSettings()
        settings[.codex, "codexFiveHour"] = .atLimit
        settings[.codex, "codexWeekly"] = .from50
        let service = makeService(center: center, settings: settings)
        let now = Date()
        let reset = now.addingTimeInterval(3_600)
        func codex(_ fiveHour: Double, _ week: Double) -> ProviderUsageSnapshot {
            ProviderUsageSnapshot(
                provider: .codex,
                windows: [
                    UsageWindow(utilization: fiveHour, resetsAt: reset, windowType: .codexFiveHour),
                    UsageWindow(utilization: week, resetsAt: reset, windowType: .codexWeekly),
                ],
                fetchedAt: now
            )
        }

        await service.checkThresholdCrossings(oldSnapshot: codex(20, 20), newSnapshot: codex(80, 40))
        #expect(await center.notifications().isEmpty)

        await service.checkThresholdCrossings(oldSnapshot: codex(80, 40), newSnapshot: codex(100, 60))
        #expect(await center.notifications().map(\.title) == [
            "Codex 5-hour limit: 100%",
            "Codex Weekly limit: 50%",
        ])
    }

    @Test func limitThatIsOffStaysSilentWhenItResets() async {
        let center = RecordingUserNotificationCenterClient()
        let service = makeService(center: center, settings: sessionSettings(.off))
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let resetsAt = now.addingTimeInterval(3_600)

        await service.armResetNotifications(
            from: [
                providerSnapshot(provider: .claude, utilization: 95, resetsAt: resetsAt, type: .session, now: now),
                providerSnapshot(provider: .codex, utilization: 95, resetsAt: resetsAt, type: .codexFiveHour, now: now),
            ],
            now: now
        )

        #expect(await center.pendingIdentifiers() == ["reset.codex.codexFiveHour.2000003600"])
    }

    @Test func turningALimitOffCancelsAnAlertThatIsAboutToFire() async {
        let center = RecordingUserNotificationCenterClient()
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let snapshot = providerSnapshot(
            provider: .claude, utilization: 95, resetsAt: now.addingTimeInterval(40), type: .session, now: now
        )

        await makeService(center: center).armResetNotifications(from: [snapshot], now: now)
        #expect(await center.pendingIdentifiers().count == 1)

        await makeService(center: center, settings: sessionSettings(.off)).armResetNotifications(from: [snapshot], now: now)
        #expect(await center.pendingIdentifiers().isEmpty)
    }

    @Test func settingsRoundTripThroughInjectedDefaults() {
        let testDefaults = TestUserDefaults()
        var expected = NotificationSettings(notifyOnReset: false, notifyExtraUsage: false)
        expected[.claude, "opus"] = .from50
        expected[.codex, "codexFiveHour"] = .off

        expected.save(defaults: testDefaults.defaults)

        #expect(NotificationSettings.load(defaults: testDefaults.defaults) == expected)
    }

    @Test func settingsFromEarlierVersionsKeepTheirSwitches() throws {
        let json = """
        {"thresholds":[25,50,75,100],"notifySession":true,"notifyOpus":true,"notifySonnet":true,
        "notifyDesign":true,"notifyFable":true,"notifyOnReset":false,"notifyExtraUsage":true}
        """
        let settings = try JSONDecoder().decode(NotificationSettings.self, from: Data(json.utf8))

        #expect(!settings.notifyOnReset)
        #expect(settings.notifyExtraUsage)
        #expect(settings[.claude, "session"] == .from25)
    }

    private func makeService(
        center: RecordingUserNotificationCenterClient,
        settings: NotificationSettings = NotificationSettings(),
        defaults: UserDefaults? = nil
    ) -> NotificationService {
        NotificationService(
            notificationCenter: center,
            settingsProvider: { settings },
            defaults: defaults ?? testDefaults.defaults
        )
    }

    /// Settings with one level for Claude's session limit, the window `snapshot(session:)` moves.
    private func sessionSettings(_ level: AlertLevel, notifyExtraUsage: Bool = true) -> NotificationSettings {
        var settings = NotificationSettings(notifyExtraUsage: notifyExtraUsage)
        settings[.claude, "session"] = level
        return settings
    }

    private func providerSnapshot(
        provider: Provider,
        utilization: Double,
        resetsAt: Date,
        type: UsageWindowType,
        now: Date
    ) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(
            provider: provider,
            windows: [
                UsageWindow(utilization: utilization, resetsAt: resetsAt, windowType: type)
            ],
            fetchedAt: now
        )
    }

    private func snapshot(
        session: Double,
        sessionReset: Date = Date().addingTimeInterval(3_600)
    ) -> ProviderUsageSnapshot {
        ClaudeAPIService.providerSnapshot(from: UsageSnapshot(
            session: UsageWindow(
                utilization: session,
                resetsAt: sessionReset,
                windowType: .session
            ),
            opus: UsageWindow(
                utilization: 0,
                resetsAt: Date().addingTimeInterval(7_200),
                windowType: .opus
            ),
            sonnet: nil,
            fetchedAt: Date()
        ))
    }
}

private actor RecordingUserNotificationCenterClient: UserNotificationCenterClient {
    struct RecordedNotification: Equatable, Sendable {
        let identifier: String
        let title: String
        let body: String
        let triggerInterval: TimeInterval?
        let provider: Provider?
    }

    private var currentPermissionState: NotificationPermissionState
    private let grantsPermission: Bool
    private var requests: [RecordedNotification] = []
    private var pending: [String: RecordedNotification] = [:]
    private var removed: [String] = []
    private var requestCount = 0

    init(
        permissionState: NotificationPermissionState = .authorized,
        grantsPermission: Bool = true
    ) {
        self.currentPermissionState = permissionState
        self.grantsPermission = grantsPermission
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestCount += 1
        currentPermissionState = grantsPermission ? .authorized : .denied
        return grantsPermission
    }

    func permissionState() async -> NotificationPermissionState {
        currentPermissionState
    }

    func add(_ request: UNNotificationRequest) async throws {
        let triggerInterval = (request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
        let recorded = RecordedNotification(
            identifier: request.identifier,
            title: request.content.title,
            body: request.content.body,
            triggerInterval: triggerInterval,
            provider: NotificationService.provider(in: request.content.userInfo)
        )
        requests.append(recorded)
        if request.trigger != nil {
            pending[request.identifier] = recorded
        }
    }

    func pendingNotificationIdentifiers() async -> [String] {
        Array(pending.keys)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) async {
        removed.append(contentsOf: identifiers)
        for identifier in identifiers {
            pending.removeValue(forKey: identifier)
        }
    }

    func notifications() -> [RecordedNotification] {
        requests
    }

    func pendingIdentifiers() -> [String] {
        Array(pending.keys)
    }

    func removedIdentifiers() -> [String] {
        removed
    }

    func permissionRequestCount() -> Int {
        requestCount
    }
}
