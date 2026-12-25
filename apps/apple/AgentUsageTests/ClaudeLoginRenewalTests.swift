//
//  ClaudeLoginRenewalTests.swift
//  AgentUsageTests
//

#if os(macOS)
import AgentUsageKit
import Foundation
import Testing
@testable import AgentUsage

@Suite("Claude login renewal")
@MainActor
struct ClaudeLoginRenewalTests {
    /// Stands in for macOS running the installed script.
    @MainActor
    private final class ScriptRunner {
        /// Runs that renew the login.
        var runs = 0
        /// Runs that look up banked resets, and what they print.
        var lookups = 0
        var foundResets: String?
        var error: (any Error)?
        var onRun: () async -> Void = {}
        var isOnline = true
        var onNetworkCheck: () async -> Void = {}
        /// Seconds the Mac has been awake since it started.
        var uptime: TimeInterval = 1_000

        func run(_ url: URL, _ action: ClaudeLoginRenewalService.ScriptAction) async throws -> String? {
            if action == .findResets {
                lookups += 1
                if let error { throw error }
                return foundResets
            }
            runs += 1
            await onRun()
            if let error { throw error }
            return "ignored"
        }
    }

    private struct ScriptFailure: LocalizedError {
        let errorDescription: String?
    }

    /// What macOS reports when the script's `lockf` finds an earlier run still going.
    private let locked = ScriptFailure(errorDescription: "execution error: lockf: /x/renewal.lock: already locked (75)")
    private let testDefaults = TestUserDefaults()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "renewal-\(UUID().uuidString)")
    private let runner = ScriptRunner()
    private let lapse = Date(timeIntervalSinceReferenceDate: 800_000_000.123)

    /// Another call stands in for a relaunch: only the saved values carry over.
    private func makeService() -> ClaudeLoginRenewalService {
        ClaudeLoginRenewalService(
            defaults: testDefaults.defaults,
            scriptsFolder: folder,
            hasNetwork: { [runner] in
                await runner.onNetworkCheck()
                return runner.isOnline
            },
            uptime: { [runner] in runner.uptime },
            runScript: runner.run
        )
    }

    private func installScript(edited: Bool = false) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = try #require(ClaudeLoginRenewalService.scriptFileForDragging())
        var script = try Data(contentsOf: source)
        if edited { script.append(Data("-- edited".utf8)) }
        try script.write(to: folder.appending(path: source.lastPathComponent))
    }

    private func makeEnabledService() async throws -> ClaudeLoginRenewalService {
        try installScript()
        let service = makeService()
        service.beginSetup()
        #expect(await service.finishSetup())
        runner.runs = 0
        return service
    }

    /// The lock is what keeps two runs apart once the app has quit.
    @Test func shippedScriptRunsClaudeUsageBehindALock() throws {
        let script = ClaudeLoginRenewalService.scriptSource
        #expect(script.contains(#"runAlone("~/.local/bin/claude -p /usage --safe-mode --no-session-persistence")"#))
        #expect(script.contains("lockf -kt 0 ~/Library/Caches/com.tartinerlabs.AgentUsage.renewal.lock"))
        #expect(script.components(separatedBy: "do shell script").count == 2, "one place starts anything")
        var error: NSDictionary?
        #expect(try #require(NSAppleScript(source: script)).compileAndReturnError(&error), "\(error ?? [:])")
    }

    /// A key pressed on the usage screen could use a reset, and Remote Control would connect
    /// this Mac to the user's account on every check.
    @Test func lookupPressesNoKeysAndStaysOffRemoteControl() {
        let script = ClaudeLoginRenewalService.scriptSource
        #expect(script.contains(/\bsend\b/) == false)
        #expect(script.contains(#"\"disableRemoteControl\":true"#))
        #expect(script.contains("CLAUDE_CODE_SKIP_PROMPT_HISTORY 1"), "leaves no session behind")
    }

    /// Closing Claude Code while it renews the login can sign the user out.
    @Test func lookupNeverClosesClaudeCodeDuringARenewal() throws {
        let script = ClaudeLoginRenewalService.scriptSource
        let wait = try #require(script.firstRange(of: "|| [renewing])} {second}"))
        let close = try #require(script.firstRange(of: "exec kill $claude"))
        #expect(wait.upperBound < close.lowerBound)
        #expect(script.components(separatedBy: "kill").count == 2, "one place closes it")
    }

    @Test func scriptStateFollowsTheFolder() throws {
        let service = makeService()
        #expect(service.scriptState == .missing)
        try installScript(edited: true)
        service.refreshScriptState()
        #expect(service.scriptState == .changed)
        try installScript()
        service.refreshScriptState()
        #expect(service.scriptState == .ready)
    }

    @Test(arguments: [true, false])
    func setupRunsTheScriptOnceThenTurnsOn(whileRunning: Bool) async throws {
        try installScript()
        // Either all three clicks land during the run, or the last two just after it.
        if whileRunning { runner.onRun = { try? await Task.sleep(for: .milliseconds(50)) } }
        let service = makeService()
        #expect(service.isEnabled == false, "off by default")
        service.beginSetup()

        // Three quick clicks.
        async let first = service.finishSetup()
        async let second = service.finishSetup()
        async let third = service.finishSetup()
        let results = await [first, second, third]

        #expect(results.filter { $0 }.count == 1, "one click ran it")
        #expect(runner.runs == 1)
        #expect(service.isEnabled)
        #expect(service.isPresentingSetup == false)
        #expect(makeService().isEnabled, "kept across launches")
    }

    @Test func failedSetupStaysOpenAndOff() async throws {
        try installScript()
        runner.error = ScriptFailure(errorDescription: "x.applescript:0:47: execution error: Some problem (3)\n")
        let service = makeService()
        service.beginSetup()

        #expect(await service.finishSetup(), "it ran, so the login is worth reading again")
        #expect(service.isEnabled == false)
        #expect(service.isPresentingSetup)
        #expect(service.setupError == "Some problem (3)")
    }

    @Test func cancellingWhileTheScriptRunsLeavesItOff() async throws {
        try installScript()
        let service = makeService()
        service.beginSetup()
        runner.onRun = { service.isPresentingSetup = false }

        #expect(await service.finishSetup(), "it ran, so the login is worth reading again")
        #expect(service.isEnabled == false)
    }

    @Test func missingClaudeCodeIsExplained() {
        let error = ScriptFailure(errorDescription: "execution error: lockf: /Users/me/.local/bin/claude: No such file or directory (1)")
        #expect(ClaudeLoginRenewalService.explanation(for: error).hasPrefix("Claude Code wasn’t found"))
    }

    @Test func outdatedClaudeCodeIsExplained() {
        let error = ScriptFailure(errorDescription: "execution error: error: unknown option '--safe-mode' (1)")
        #expect(ClaudeLoginRenewalService.explanation(for: error).contains("newer version of Claude Code"))
    }

    @Test func reopenedSetupIsNotFinishedByTheCancelledOne() async throws {
        try installScript()
        let service = makeService()
        service.beginSetup()
        runner.onRun = {
            service.isPresentingSetup = false
            service.beginSetup()
        }

        _ = await service.finishSetup()
        #expect(service.isEnabled == false, "nobody chose Turn On in the reopened sheet")
        #expect(service.isPresentingSetup)
    }

    @Test func setupChecksTheScriptAgainRightBeforeRunningIt() async throws {
        try installScript()
        let service = makeService()
        service.beginSetup()
        try installScript(edited: true)

        #expect(await service.finishSetup() == false)
        #expect(runner.runs == 0)
        #expect(service.scriptState == .changed)
    }

    /// Setup usually starts from "Limits paused", so its run is the try for that lapse.
    @Test(arguments: [true, false])
    func setupDuringALapseReportsTheOutcome(renewed: Bool) async throws {
        try installScript()
        let service = makeService()
        service.loginHasLapsed(at: lapse)
        service.beginSetup()
        #expect(await service.finishSetup())

        if renewed {
            service.loginIsValid()
            #expect(service.lastRenewedAt != nil)
            #expect(service.lastFailure == nil)
        } else {
            service.loginHasLapsed(at: lapse)
            #expect(service.lastRenewedAt == nil)
            #expect(service.lastFailure != nil)
            #expect(await service.renew() == false, "setup was the try for this lapse")
        }
    }

    @Test func eachLapseGetsOneAutomaticTryEvenAfterARelaunch() async throws {
        let service = try await makeEnabledService()
        service.loginHasLapsed(at: lapse)
        #expect(await service.renew())
        service.loginHasLapsed(at: lapse)
        #expect(service.lastFailure != nil)
        #expect(service.lastFailure?.reason == nil, "it ran, but the login is still lapsed")
        #expect(await service.renew() == false, "the same lapse")

        let relaunched = makeService()
        runner.uptime += 86_400
        relaunched.loginHasLapsed(at: lapse)
        #expect(await relaunched.renew() == false, "still the same lapse")
        #expect(relaunched.lastFailure != nil, "so Settings still offers Try Again")
        #expect(runner.runs == 1)

        // The renewed login can lapse unseen while the Mac sleeps.
        relaunched.loginHasLapsed(at: lapse.addingTimeInterval(8 * 3_600))
        #expect(await relaunched.renew(), "a new lapse")
        relaunched.allowRetry()
        #expect(await relaunched.renew(), "the user asked again")
        #expect(runner.runs == 3)
    }

    /// The script outlives the app, so a run cut off by a quit may still be going.
    @Test func leavesARunFromBeforeAQuitAlone() async throws {
        let service = try await makeEnabledService()
        service.loginHasLapsed(at: lapse)
        runner.onRun = { [runner] in
            // The app quits and is opened again while the script runs.
            runner.onRun = {}
            let relaunched = makeService()
            relaunched.loginHasLapsed(at: lapse)
            #expect(await relaunched.renew() == false)
            #expect(relaunched.lastFailure == nil, "it has not failed yet")
            #expect(runner.runs == 1)
        }
        #expect(await service.renew())
    }

    /// However long the earlier run takes, the lock decides, and the try is kept for later.
    @Test func aLockedScriptDoesNotUseUpTheTry() async throws {
        let service = try await makeEnabledService()
        service.loginHasLapsed(at: lapse)
        runner.error = locked
        #expect(await service.renew() == false)
        service.loginHasLapsed(at: lapse)
        #expect(service.lastFailure == nil)

        service.beginSetup()
        #expect(await service.finishSetup() == false)
        #expect(service.setupError?.contains("still finishing") == true)
        service.isPresentingSetup = false

        runner.error = nil
        runner.uptime += ClaudeLoginRenewalService.unfinishedRunLimit + 1
        #expect(await service.renew(), "the earlier run has ended")
    }

    @Test func wakingWithoutANetworkKeepsTheTry() async throws {
        let service = try await makeEnabledService()
        service.loginHasLapsed(at: lapse)
        runner.isOnline = false
        #expect(await service.renew() == false)
        #expect(runner.runs == 0)

        // Nor does setting it up again.
        service.beginSetup()
        #expect(await service.finishSetup() == false)
        #expect(service.setupError?.contains("internet") == true)
        service.isPresentingSetup = false

        runner.isOnline = true
        #expect(await service.renew())
    }

    @Test func renewingByHandIsNotCreditedToAFailedScript() async throws {
        let service = try await makeEnabledService()
        runner.error = ScriptFailure(errorDescription: "execution error: Some problem (3)")
        service.loginHasLapsed(at: lapse)
        #expect(await service.renew())
        service.loginHasLapsed(at: lapse)
        #expect(service.lastFailure?.reason == "Some problem (3)")

        service.loginIsValid()
        #expect(service.lastRenewedAt == nil)
        #expect(service.lastFailure == nil)
    }

    @Test func doesNothingWhenOffOrTheScriptIsNotOurs() async throws {
        try installScript()
        let off = makeService()
        off.loginHasLapsed(at: lapse)
        #expect(await off.renew() == false, "off")

        let service = try await makeEnabledService()
        service.loginHasLapsed(at: lapse)
        try installScript(edited: true)
        #expect(await service.renew() == false, "edited")
        try installScript()
        service.turnOff()
        #expect(await service.renew() == false, "turned off")
        #expect(runner.runs == 0)
    }

    // MARK: - Banked resets

    private let expiry = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 86_400).rounded())

    /// One reset left and one already used, in the shape Claude Code 2.1.357 saves.
    private func answer(resetsLeft: Int = 1) -> String {
        let endsAt = ISO8601DateFormatter().string(from: expiry)
        return """
        {"grants":[{"label":"One full limit reset","resets_total":1,"resets_left":\(resetsLeft),"ends_at":"\(endsAt)","paused":false,\
        "clears":["five_hour","seven_day"]},\
        {"label":"One Fable reset","resets_total":1,"resets_left":0,"ends_at":"\(endsAt)","paused":false}],"cooldown_until":null}
        """
    }

    private func hoursFromNow(_ hours: Double) -> Date { Date().addingTimeInterval(hours * 3_600) }

    @Test func resetsAreLookedUpEveryFewHours() async throws {
        let service = try await makeEnabledService()
        service.loginIsValid(until: hoursFromNow(24))
        runner.foundResets = answer()

        // Setup has just renewed, and Claude Code still has that answer, without resets.
        #expect(await service.findResets() == false)
        #expect(await service.findResets(now: hoursFromNow(0.1)))
        #expect(service.bankedResets?.expirations == [expiry], "the used one is left out")
        #expect(service.bankedResets?.weeklyExpirations == [expiry])
        #expect(service.bankedResets?.sessionExpirations == [expiry])

        #expect(await service.findResets(now: hoursFromNow(2)) == false, "not due")
        #expect(await service.findResets(userAsked: true, now: hoursFromNow(2)), "asked for")
        runner.foundResets = answer(resetsLeft: 0)
        #expect(await service.findResets(now: hoursFromNow(4)))
        #expect(service.bankedResets?.availableCount == 0, "used since")
        #expect(makeService().bankedResets == service.bankedResets, "kept across launches")
        #expect(runner.runs == 0)
    }

    /// No answer does not mean that none are banked.
    @Test(arguments: [nil, "", #"{"grants":null,"cooldown_until":null}"#])
    func anUnansweredLookupKeepsWhatWasKnown(output: String?) async throws {
        let service = try await makeEnabledService()
        service.loginIsValid(until: hoursFromNow(24))
        runner.foundResets = answer()
        #expect(await service.findResets(now: hoursFromNow(0.1)))
        #expect(service.didResetsLookupFail == false)

        runner.foundResets = output
        #expect(await service.findResets(now: hoursFromNow(4)) == false)
        #expect(service.bankedResets?.expirations == [expiry])
        #expect(service.didResetsLookupFail)
        #expect(runner.lookups == 2)

        _ = await service.findResets(now: hoursFromNow(1))
        #expect(runner.lookups == 2, "not at every refresh")
    }

    /// Trusting a folder is the user's to do, so say when that is what is missing.
    @Test func aMissingTrustedFolderIsNoticed() async throws {
        let service = try await makeEnabledService()
        service.loginIsValid(until: hoursFromNow(24))
        runner.error = ScriptFailure(errorDescription: "execution error: no trusted folder\n    while executing (1)")
        #expect(await service.findResets(now: hoursFromNow(0.1)) == false)
        #expect(service.hasNoTrustedFolder)

        runner.error = nil
        runner.foundResets = answer()
        #expect(await service.findResets(userAsked: true, now: hoursFromNow(0.1)))
        #expect(service.hasNoTrustedFolder == false)
    }

    @Test func setupThatDoesNotFinishKeepsNoResets() async throws {
        try installScript()
        runner.foundResets = answer()
        let service = makeService()
        service.loginIsValid(until: hoursFromNow(8))
        service.beginSetup()
        runner.onRun = { service.isPresentingSetup = false }
        _ = await service.finishSetup()

        #expect(runner.lookups == 1)
        #expect(service.isEnabled == false)
        #expect(service.bankedResets == nil, "nothing would keep them up to date")
        #expect(makeService().bankedResets == nil)
    }

    @Test func settingTheClockBackDoesNotStopLookups() async throws {
        let service = try await makeEnabledService()
        service.loginIsValid(until: hoursFromNow(8))
        #expect(service.canLookUpResets() == false, "just renewed")
        #expect(service.canLookUpResets(now: hoursFromNow(-24)))
    }

    /// Closing Claude Code while it renews the login can sign the user out.
    @Test func neverLooksUpResetsWhileTheLoginMightBeRenewed() async throws {
        let service = try await makeEnabledService()
        let now = hoursFromNow(1)
        #expect(await service.findResets(userAsked: true, now: now) == false, "login not read yet")
        service.loginIsValid(until: nil)
        #expect(await service.findResets(userAsked: true, now: now) == false, "expiry unknown")
        service.loginIsValid(until: now.addingTimeInterval(10 * 60))
        #expect(await service.findResets(userAsked: true, now: now) == false, "about to expire")
        service.loginIsValid(until: hoursFromNow(8))
        service.loginHasLapsed(at: lapse)
        #expect(await service.findResets(userAsked: true, now: now) == false, "lapsed")
        #expect(runner.lookups == 0)
    }

    @Test func aLockedScriptDoesNotCountAsALookup() async throws {
        let service = try await makeEnabledService()
        service.loginIsValid(until: hoursFromNow(24))
        runner.error = locked
        #expect(await service.findResets(now: hoursFromNow(0.1)) == false)
        #expect(service.didResetsLookupFail == false)

        runner.error = nil
        runner.foundResets = answer()
        #expect(await service.findResets(now: hoursFromNow(0.1)))
    }

    @Test func turningOnFindsResetsStraightAwayAndTurningOffForgetsThem() async throws {
        try installScript()
        runner.foundResets = answer()
        let service = makeService()
        service.loginIsValid(until: hoursFromNow(8))
        service.beginSetup()
        #expect(await service.finishSetup())
        #expect(runner.lookups == 1)
        #expect(runner.runs == 1)
        #expect(service.bankedResets?.availableCount == 1)

        service.turnOff()
        #expect(service.bankedResets == nil)
        #expect(makeService().bankedResets == nil)
        #expect(await service.findResets(userAsked: true, now: hoursFromNow(1)) == false)
    }

    // MARK: - With the view model

    private func makeViewModel(
        _ service: ClaudeLoginRenewalService,
        credentials: MockCredentialProvider,
        codex: CountingProvider? = nil,
        syncService: MockUsageSyncService = MockUsageSyncService()
    ) async -> UsageViewModel {
        let api = MockAPIService()
        await api.setMockSnapshot(UsageSnapshot(
            session: UsageWindow(utilization: 50, resetsAt: Date().addingTimeInterval(3_600), windowType: .session),
            opus: UsageWindow(utilization: 30, resetsAt: Date().addingTimeInterval(86_400), windowType: .opus),
            sonnet: nil,
            weeklyBreakdown: [UsageShare(key: "claude_code", displayName: "Claude Code", percent: 100)],
            fetchedAt: Date()
        ))
        return UsageViewModel(
            credentialProvider: credentials,
            claudeLoginRenewal: service,
            apiService: api,
            providerUsageServices: codex.map { [.codex: $0] } ?? [:],
            usageSyncService: syncService,
            defaults: testDefaults.defaults
        )
    }

    /// A refresh finds the resets by itself and shares them, also when none are left.
    @Test func aRefreshFindsResetsAndSharesThem() async throws {
        try installScript()
        testDefaults.defaults.set(true, forKey: "claudeLoginRenewalEnabled")
        runner.foundResets = answer()
        let service = makeService()
        let credentials = MockCredentialProvider()
        await credentials.configure(credentials: MockCredentialProvider.validCredentials())
        let syncService = MockUsageSyncService()
        let viewModel = await makeViewModel(service, credentials: credentials, syncService: syncService)
        viewModel.addCustomClaudeReset(expiringAt: hoursFromNow(100))

        func sharedResets() async -> RateLimitResetCredits? {
            await syncService.lastPublishedProviderSnapshots()?.first { $0.provider == .claude }?.rateLimitResetCredits
        }
        #expect(viewModel.claudeBankedResets()?.expirations.count == 1, "the one added by hand")

        await viewModel.refresh(force: true)
        await waitUntil { viewModel.claudeCodeResets != nil && !service.isRunning }
        #expect(runner.lookups == 1)
        let shown = viewModel.usageSnapshot(for: .claude)
        #expect(shown?.rateLimitResetCredits?.expirations == [expiry], "instead of the one added by hand")
        #expect(shown?.usageBreakdown.map(\.key) == ["claude_code"], "the rest of the snapshot is kept")
        for _ in 0..<200 where await sharedResets()?.expirations != [expiry] { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await sharedResets()?.expirations == [expiry], "shared by itself, though the refresh has just shared")

        runner.foundResets = answer(resetsLeft: 0)
        await viewModel.findClaudeResets(userAsked: true)
        #expect(viewModel.claudeBankedResets() == nil)
        #expect(await sharedResets()?.availableCount == 0)

        service.turnOff()
        await viewModel.refreshContinuitySync()
        #expect(viewModel.claudeBankedResets()?.expirations.count == 1)
        #expect(await sharedResets()?.expirations.count == 1, "the one added by hand, now that nothing is reported")
        #expect(await sharedResets()?.checkedAt == nil)
    }

    /// iPhone and iPad drop a report after a day, so they need to hear that it still holds. The
    /// refresh before the lookup shares the older report, or none if that is over a day old.
    @Test(arguments: [(hoursAgo: 25.0, isSharedBefore: false), (hoursAgo: 4.0, isSharedBefore: true)])
    func findingTheSameResetsSharesTheNewReport(hoursAgo: Double, isSharedBefore: Bool) async throws {
        try installScript()
        let old = RateLimitResetCredits(availableCount: 1, expirations: [expiry], checkedAt: hoursFromNow(-hoursAgo))
        testDefaults.defaults.set(true, forKey: "claudeLoginRenewalEnabled")
        testDefaults.defaults.set(try JSONEncoder().encode(old), forKey: "claudeBankedResets")
        // Not due, so only the lookup below runs.
        testDefaults.defaults.set(Date(), forKey: "claudeBankedResetsLookedUpAt")
        runner.foundResets = answer()
        let service = makeService()
        let credentials = MockCredentialProvider()
        await credentials.configure(credentials: MockCredentialProvider.validCredentials())
        let syncService = MockUsageSyncService()
        let viewModel = await makeViewModel(service, credentials: credentials, syncService: syncService)
        func shared() async -> RateLimitResetCredits? {
            await syncService.lastPublishedProviderSnapshots()?.first { $0.provider == .claude }?.rateLimitResetCredits
        }
        await viewModel.refresh(force: true)
        await viewModel.refreshContinuitySync()
        #expect(runner.lookups == 0)
        #expect(await shared() == (isSharedBefore ? old : nil))

        await viewModel.findClaudeResets(userAsked: true)
        #expect(viewModel.claudeCodeResets?.expirations == [expiry])
        #expect(await shared() == viewModel.claudeCodeResets)
    }

    // MARK: - Pace under the expiry date

    /// Four of seven days in, with a reset that expires a day later.
    private func paceNote(
        used: Double,
        daysToWeeklyReset: Double = 3,
        weeklyExpiriesInDays: [Double] = [1],
        cooldownInDays: Double? = nil,
        lockedReason: String? = nil,
        readDaysAgo: Double = 0
    ) -> String? {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func days(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
        let weekly = UsageWindow(utilization: used, resetsAt: days(daysToWeeklyReset), windowType: .opus)
            .with(lockedReason: lockedReason)
            .measured(at: days(-readDaysAgo))
        let credits = RateLimitResetCredits(
            availableCount: 2,
            expirations: ([0.5] + weeklyExpiriesInDays).map(days),
            weeklyExpirations: weeklyExpiriesInDays.map(days),
            cooldownUntil: cooldownInDays.map(days)
        )
        return credits.paceNote(weekly: weekly, at: now)
    }

    @Test func expiringResetSaysHowMuchWillBeUsedByThen() {
        #expect(paceNote(used: 40) == "At this pace, you’ll have used about 50% when this expires.")
        #expect(paceNote(used: 40, weeklyExpiriesInDays: [1, 2]) == paceNote(used: 40), "the first that refills the weekly limit")
        #expect(paceNote(used: 84) == "At this pace, you’ll run out before this expires. You can use it then.")
        #expect(paceNote(used: 84, cooldownInDays: 0.9) == "At this pace, you’ll run out before this expires.")
        #expect(paceNote(used: 84, cooldownInDays: 0.1) == paceNote(used: 84), "usable again by then")
        // Read 3.3 days in, 84% runs out before day 4, which is now.
        #expect(paceNote(used: 84, readDaysAgo: 0.7) == "You may have run out already. You can use this now.")
        #expect(paceNote(used: 84, cooldownInDays: 0.1, readDaysAgo: 0.7) == "You may have run out already.")
    }

    @Test func expiringResetMakesNoClaimItCannotSupport() {
        #expect(paceNote(used: 40, weeklyExpiriesInDays: []) == nil, "not known to refill the weekly limit")
        #expect(paceNote(used: 40, weeklyExpiriesInDays: [3]) == nil, "the limit renews by itself first")
        #expect(paceNote(used: 100) == nil)
        #expect(paceNote(used: 40, lockedReason: "locked") == nil)
        #expect(paceNote(used: 0) == nil)
        #expect(paceNote(used: 10, daysToWeeklyReset: 6) == nil, "too early to estimate")
        #expect(paceNote(used: 40, daysToWeeklyReset: -1, weeklyExpiriesInDays: [-2]) == nil, "waiting for new limits")
    }

    /// Without the script, nothing notices that a reset was used.
    @Test func aReportOlderThanADayIsNotShown() async throws {
        let old = RateLimitResetCredits(availableCount: 1, expirations: [expiry], checkedAt: hoursFromNow(-25))
        testDefaults.defaults.set(true, forKey: "claudeLoginRenewalEnabled")
        testDefaults.defaults.set(try JSONEncoder().encode(old), forKey: "claudeBankedResets")
        let service = makeService()
        #expect(service.bankedResets == old)
        let viewModel = await makeViewModel(service, credentials: MockCredentialProvider())
        #expect(viewModel.claudeBankedResets() == nil)
    }

    /// Claude Code can renew the login and then fail to read the usage.
    @Test(arguments: [true, false])
    func pausedLimitsResumeByThemselves(scriptFailsAfterRenewing: Bool) async throws {
        let service = try await makeEnabledService()
        let credentials = MockCredentialProvider()
        await credentials.setMockError(CredentialError.expired(at: lapse))
        let viewModel = await makeViewModel(service, credentials: credentials)
        var statusWhileRunning: ProviderStatus?
        if scriptFailsAfterRenewing { runner.error = ScriptFailure(errorDescription: "execution error: Some problem (1)") }
        runner.onRun = {
            statusWhileRunning = viewModel.status(for: .claude)
            await credentials.setMockError(nil)
            await credentials.configure(credentials: MockCredentialProvider.validCredentials())
        }

        await viewModel.refresh(force: true)
        await waitUntil { viewModel.status(for: .claude) == .fresh && viewModel.snapshot != nil }

        #expect(runner.runs == 1)
        #expect(statusWhileRunning == .renewingLogin)
        #expect(viewModel.status(for: .claude) == .fresh)
        #expect(viewModel.snapshot != nil)
        #expect(service.lastRenewedAt != nil)
        #expect(service.lastFailure == nil)
    }

    @Test func limitsStayPausedWhenTheScriptDoesNotHelp() async throws {
        let service = try await makeEnabledService()
        let credentials = MockCredentialProvider()
        await credentials.setMockError(CredentialError.expired(at: lapse))
        let viewModel = await makeViewModel(service, credentials: credentials)

        await viewModel.refresh(force: true)
        await waitUntil { service.lastFailure != nil }
        await viewModel.refresh(force: true)

        #expect(runner.runs == 1, "not again for the same lapse")
        #expect(viewModel.status(for: .claude) == .tokenExpired)
        #expect(service.lastFailure != nil)
    }

    /// The follow-up refresh also reads logs and other providers, so it can still be running.
    @Test func tryAgainWorksRightAfterAFailure() async throws {
        let service = try await makeEnabledService()
        let credentials = MockCredentialProvider()
        await credentials.setMockError(CredentialError.expired(at: lapse))
        let viewModel = await makeViewModel(service, credentials: credentials)
        await viewModel.refresh(force: true)
        await waitUntil { service.lastFailure != nil }

        service.allowRetry()
        await viewModel.refresh(force: true)
        await waitUntil { runner.runs == 2 }
        #expect(runner.runs == 2)
    }

    @Test func turningClaudeOffStopsARenewalThatHasNotStarted() async throws {
        let service = try await makeEnabledService()
        let credentials = MockCredentialProvider()
        await credentials.setMockError(CredentialError.expired(at: lapse))
        let codex = CountingProvider()
        let viewModel = await makeViewModel(service, credentials: credentials, codex: codex)
        var didTurnOff = false
        runner.onNetworkCheck = {
            await viewModel.setProviderEnabled(.claude, enabled: false)
            didTurnOff = true
        }

        await viewModel.refresh(force: true)
        await waitUntil { didTurnOff }
        try await Task.sleep(for: .milliseconds(100))

        #expect(viewModel.isProviderEnabled(.claude) == false)
        #expect(runner.runs == 0)
    }

    @Test func resumingFetchesOnlyClaudeAgain() async throws {
        let service = try await makeEnabledService()
        let credentials = MockCredentialProvider()
        await credentials.setMockError(CredentialError.expired(at: lapse))
        let codex = CountingProvider()
        let viewModel = await makeViewModel(service, credentials: credentials, codex: codex)
        runner.onRun = {
            await credentials.setMockError(nil)
            await credentials.configure(credentials: MockCredentialProvider.validCredentials())
        }

        await viewModel.refresh(force: true)
        await waitUntil { viewModel.snapshot != nil }
        try await Task.sleep(for: .milliseconds(100))

        #expect(viewModel.status(for: .claude) == .fresh)
        #expect(await codex.fetchCount == 1)
    }

    private actor CountingProvider: ProviderUsageServiceProtocol {
        let provider = Provider.codex
        private(set) var fetchCount = 0

        func fetchSnapshot() async throws -> ProviderUsageSnapshot? {
            fetchCount += 1
            return ProviderUsageSnapshot(
                provider: .codex,
                windows: [UsageWindow(utilization: 40, resetsAt: Date().addingTimeInterval(3_600), windowType: .session)],
                fetchedAt: Date()
            )
        }
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }
}

extension ClaudeLoginRenewalTests {
    /// Otherwise the week keeps saying to use a reset that has gone until the next lookup is due.
    @Test(arguments: [(usedAfter: 1.0, looksAgain: true), (usedAfter: 85.0, looksAgain: false)])
    func usingAResetLooksThemUpAgain(usedAfter: Double, looksAgain: Bool) async throws {
        try installScript()
        testDefaults.defaults.set(true, forKey: "claudeLoginRenewalEnabled")
        runner.foundResets = answer()
        let service = makeService()
        let credentials = MockCredentialProvider()
        await credentials.configure(credentials: MockCredentialProvider.validCredentials())
        let api = MockAPIService()
        func read(weekly: Double) async {
            await api.setMockSnapshot(UsageSnapshot(
                session: nil,
                opus: UsageWindow(utilization: weekly, resetsAt: Date().addingTimeInterval(5 * 86_400), windowType: .opus),
                sonnet: nil,
                fetchedAt: Date()
            ))
        }
        let viewModel = UsageViewModel(
            credentialProvider: credentials,
            claudeLoginRenewal: service,
            apiService: api,
            usageSyncService: MockUsageSyncService(),
            defaults: testDefaults.defaults
        )
        await read(weekly: 80)
        await viewModel.refresh(force: true)
        await waitUntil { viewModel.claudeCodeResets?.availableCount == 1 && !service.isRunning }
        #expect(runner.lookups == 1)

        runner.foundResets = answer(resetsLeft: 0)
        await read(weekly: usedAfter)
        await viewModel.refresh(force: true)
        if looksAgain {
            await waitUntil { viewModel.claudeCodeResets?.availableCount == 0 && !service.isRunning }
            #expect(viewModel.claudeBankedResets() == nil)
        } else {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(runner.lookups == (looksAgain ? 2 : 1))
    }
}
#endif
