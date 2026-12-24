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
        var runs = 0
        var error: (any Error)?
        var onRun: () async -> Void = {}
        var isOnline = true
        var onNetworkCheck: () async -> Void = {}
        /// Seconds the Mac has been awake since it started.
        var uptime: TimeInterval = 1_000

        func run(_ url: URL) async throws {
            runs += 1
            await onRun()
            if let error { throw error }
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
    @Test func shippedScriptRunsOnlyClaudeUsageBehindALock() {
        let commands = ClaudeLoginRenewalService.scriptSource.split(separator: "\n").filter { !$0.hasPrefix("--") }
        let lock = "lockf -kt 0 ~/Library/Caches/com.tartinerlabs.AgentUsage.renewal.lock"
        let claude = "~/.local/bin/claude -p /usage --safe-mode --no-session-persistence"
        #expect(commands == ["do shell script \"\(lock) \(claude)\""])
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

    // MARK: - With the view model

    private func makeViewModel(
        _ service: ClaudeLoginRenewalService,
        credentials: MockCredentialProvider,
        codex: CountingProvider? = nil
    ) async -> UsageViewModel {
        let api = MockAPIService()
        await api.setMockSnapshot(UsageSnapshot(
            session: UsageWindow(utilization: 50, resetsAt: Date().addingTimeInterval(3_600), windowType: .session),
            opus: UsageWindow(utilization: 30, resetsAt: Date().addingTimeInterval(86_400), windowType: .opus),
            sonnet: nil,
            fetchedAt: Date()
        ))
        return UsageViewModel(
            credentialProvider: credentials,
            claudeLoginRenewal: service,
            apiService: api,
            providerUsageServices: codex.map { [.codex: $0] } ?? [:],
            defaults: testDefaults.defaults
        )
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
#endif
