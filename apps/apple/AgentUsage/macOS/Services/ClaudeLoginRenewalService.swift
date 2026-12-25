//
//  ClaudeLoginRenewalService.swift
//  AgentUsage
//
//  Opt-in: runs a script the user installed, which has Claude Code renew its lapsed login
//  and look up banked limit resets.
//

#if os(macOS)
import AgentUsageKit
import AppKit
import Carbon
import Network
import OSLog

/// Keeps Claude's live limits going for people who only use the Claude desktop app.
///
/// Only Claude Code renews the login this app reads. The sandbox stops the app from running
/// it, so the user adds a script to the app's Application Scripts folder, which macOS runs
/// outside the sandbox. The app can read that folder but never writes to it.
///
/// Stopping Claude Code while it renews can sign the user out. So a run is never cancelled,
/// two never overlap, and each lapse gets one automatic try. A lapse is identified by when
/// the login expired, so the rule holds across relaunches.
///
/// Anthropic also tells only Claude Code about banked limit resets, so the same script looks
/// those up a few times a day.
@MainActor
@Observable
final class ClaudeLoginRenewalService {
    static let shared = ClaudeLoginRenewalService()

    enum ScriptState: Equatable {
        case missing
        /// Not the script this version ships, so it is not run.
        case changed
        case ready
    }

    /// The script's handlers. AppleScript looks a handler up by its name in lower case.
    nonisolated enum ScriptAction: String {
        case renew
        case findResets = "findresets"
    }

    /// An AppleScript, not a shell script: macOS marks a file dragged out of a sandboxed app
    /// as quarantined, and refuses to run a shell script with that mark.
    static let scriptName = "renew-claude.applescript"

    /// Kept here because Xcode compiles `.applescript` resources, and people should be able
    /// to read the file they install.
    ///
    /// `lockf` ships with macOS and refuses to start while an earlier run holds the lock,
    /// even one from before the app quit. macOS releases the lock when that run ends.
    ///
    /// `renew`: `/usage` waits for the renewed login to be saved. `claude update` and `claude
    /// auth status` can quit before that when Anthropic is slow to answer, which signs the user
    /// out. The options leave out the user's hooks, plugins and MCP servers, and keep no session.
    ///
    /// `findResets`: only the usage screen looks up banked resets; `-p /usage` leaves them out.
    /// Closing it stops Claude Code, so it must only run while the login is far from expiring. The
    /// Mac can still sleep past that, so it never closes Claude Code while that holds the lock it
    /// takes to renew. A crash can leave that lock behind, hence the look at its age and owner.
    /// Never have it press a key: that screen can use a reset, and the question Claude Code asks
    /// about a new folder is the user's to answer. Hence a folder they already trust, outside
    /// the ones macOS asks about, and without that folder's own settings, which can change the
    /// sign-in. Remote Control stays off, or each check would connect this Mac to the user's account.
    static let scriptSource = #"""
        -- Runs Claude Code for Agent Usage, one run at a time.

        -- Asks for your usage, which renews Claude Code's login if it has expired.
        on renew()
        	runAlone("~/.local/bin/claude -p /usage --safe-mode --no-session-persistence")
        end renew

        -- Opens Claude Code's usage screen in a folder you already trust, waits while it looks up your
        -- banked limit resets, then closes it. Gives Agent Usage only those resets. It presses no keys,
        -- so it can't use a reset.
        on findResets()
        	runAlone("expect <<'END'
        log_user 0
        array set env {TERM xterm-256color DISABLE_AUTOUPDATER 1 CLAUDE_CODE_SKIP_PROMPT_HISTORY 1}
        set stty_init {rows 50 columns 140}
        set state $env(HOME)/.claude.json
        set since [expr {([clock seconds] - 60) * 1000}]
        set settings {{\"disableRemoteControl\":true,\"remoteControlAtStartup\":false}}
        set trusted {.projects // {} | to_entries[] | select(.value.hasTrustDialogAccepted).key}
        set resets {.cachedUsageUtilization | select(.fetchedAtMs > $t).utilization.cedar_ember // empty | {grants, cooldown_until}}
        set lock $env(HOME)/.claude/.oauth_refresh.lock
        set picked 0
        foreach folder [split [exec jq -r $trusted $state] \\n] {
          if {[regexp {/(Desktop|Documents|Downloads|Mobile Documents|CloudStorage)(/|$)|^/Volumes/} $folder]} continue
          if {![catch {cd $folder}]} {
            set picked 1
            break
          }
        }
        if {!$picked} {error {no trusted folder}}
        proc second {} {
          global awake last ended
          expect -timeout 1 eof {set ended 1}
          incr awake
          if {abs([clock seconds] - $last) > 10} {set awake 0}
          set last [clock seconds]
        }
        proc renewing {} {
          global lock claude since
          expr {![catch {file mtime $lock} made] && $made * 1000 > $since
            && [catch {exec jq -e --argjson p $claude {.pid and .pid != $p} $lock.owner}]}
        }
        set awake 10
        set last [clock seconds]
        set ended 0
        set answer {}
        set claude [spawn $env(HOME)/.local/bin/claude /usage --safe-mode --setting-sources user --settings $settings]
        for {set i 0} {$i < 30 && !$ended && $answer eq {}} {incr i} {
          second
          if {![catch {exec jq -ce --argjson t $since $resets $state} found]} {set answer $found}
        }
        # Stopping Claude Code while it renews your login can sign you out, so wait for that however
        # long it takes. It can start just after the Mac wakes, so first stay awake for ten seconds.
        if {!$ended} second
        while {!$ended && ($awake < 10 || [renewing])} {second}
        catch {exec kill $claude}
        catch {expect -timeout 5 eof}
        puts $answer
        END")
        end findResets

        on runAlone(command)
        	do shell script "lockf -kt 0 ~/Library/Caches/com.tartinerlabs.AgentUsage.renewal.lock " & command
        end runAlone

        """#

    struct Failure: Equatable {
        let date: Date
        /// Why the script failed, or nil when it ran but the login is still lapsed.
        let reason: String?
    }

    /// A run outlives the app if it quits, and the script's lock stops a second one. This is
    /// only how long a relaunch waits before it calls such a run failed, and is far longer
    /// than a renewal takes. Measured in time the Mac was awake, because the script stops
    /// while it sleeps.
    static let unfinishedRunLimit: TimeInterval = 15 * 60

    private(set) var isEnabled: Bool
    private(set) var runningAction: ScriptAction?
    var isRunning: Bool { runningAction != nil }
    private(set) var scriptState = ScriptState.missing
    private(set) var lastRenewedAt: Date?
    private(set) var lastFailure: Failure?
    /// What Claude Code last reported, with a count of 0 if none are banked.
    private(set) var bankedResets: RateLimitResetCredits? {
        didSet { defaults.set(bankedResets.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.bankedResetsKey) }
    }
    /// Why the check in the setup sheet failed.
    private(set) var setupError: String?
    var isPresentingSetup = false

    /// When the login expired, if it had the last time it was read.
    @ObservationIgnored private var currentLapse: Date?
    /// When the login expires, from the last time it was read and valid.
    @ObservationIgnored private var loginExpiresAt: Date?
    @ObservationIgnored private var lastRenewalRunEndedAt: Date?
    /// A run for a lapsed login has finished, and the login has not been read since.
    @ObservationIgnored private var finishedRun: FinishedRun?
    /// Changes with each presentation, so a cancelled setup cannot finish in a later one.
    @ObservationIgnored private var setupID = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let installedScriptURL: URL?
    @ObservationIgnored private let hasNetwork: () async -> Bool
    @ObservationIgnored private let uptime: () -> TimeInterval
    @ObservationIgnored private let runScript: (URL, ScriptAction) async throws -> String?

    private struct FinishedRun {
        let error: String?
    }

    private enum RunOutcome {
        case ran(error: String?)
        /// An earlier run still holds the script's lock, so this one did nothing.
        case busy
    }

    private static let enabledKey = "claudeLoginRenewalEnabled"
    private static let renewedAtKey = "claudeLoginRenewedAt"
    /// Kept only while a run is in progress.
    private static let startedAtKey = "claudeLoginRenewalStartedAt"
    private static let triedLapseKey = "claudeLoginRenewalTriedLapse"
    private static let bankedResetsKey = "claudeBankedResets"
    private static let resetsLookupKey = "claudeBankedResetsLookedUpAt"

    init(
        defaults: UserDefaults = .standard,
        scriptsFolder: URL? = ClaudeLoginRenewalService.scriptsFolder,
        hasNetwork: @escaping () async -> Bool = ClaudeLoginRenewalService.checkNetwork,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        runScript: @escaping (URL, ScriptAction) async throws -> String? = ClaudeLoginRenewalService.runAppleScript
    ) {
        self.defaults = defaults
        self.installedScriptURL = scriptsFolder?.appending(path: Self.scriptName)
        self.hasNetwork = hasNetwork
        self.uptime = uptime
        self.runScript = runScript
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        self.lastRenewedAt = defaults.object(forKey: Self.renewedAtKey) as? Date
        self.bankedResets = !isEnabled ? nil : defaults.data(forKey: Self.bankedResetsKey)
            .flatMap { try? JSONDecoder().decode(RateLimitResetCredits.self, from: $0) }
        refreshScriptState()
    }

    // MARK: - Script

    static var scriptsFolder: URL? {
        try? FileManager.default.url(
            for: .applicationScriptsDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
    }

    /// A copy for Finder to pick up when the user drags the script out of the setup sheet.
    static func scriptFileForDragging() -> URL? {
        let url = FileManager.default.temporaryDirectory.appending(path: scriptName)
        do {
            try Data(scriptSource.utf8).write(to: url)
            return url
        } catch {
            Logger.credentials.error("Could not write the renewal script to drag: \(error.localizedDescription)")
            return nil
        }
    }

    func refreshScriptState() {
        let state: ScriptState = if let installedScriptURL, let installed = try? Data(contentsOf: installedScriptURL) {
            installed == Data(Self.scriptSource.utf8) ? .ready : .changed
        } else {
            .missing
        }
        // Polled while the setup sheet is open, so only publish a real change.
        if state != scriptState { scriptState = state }
    }

    /// Lets people who can't drag paste the file into the folder instead.
    func copyScriptFile() {
        guard let file = Self.scriptFileForDragging() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([file as NSURL])
    }

    func openScriptsFolder() {
        guard let folder = Self.scriptsFolder else { return }
        NSWorkspace.shared.open(folder)
    }

    func showScriptInFinder() {
        guard let installedScriptURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([installedScriptURL])
    }

    // MARK: - Setting

    func beginSetup() {
        setupID += 1
        setupError = nil
        refreshScriptState()
        isPresentingSetup = true
    }

    /// Run the script once to prove it works, then turn the setting on. Returns whether the
    /// script ran: it may have renewed the login even if it failed or setup was cancelled.
    func finishSetup() async -> Bool {
        let id = setupID
        let isOnline = await hasNetwork()
        refreshScriptState()
        guard isPresentingSetup, setupID == id, !isRunning, scriptState == .ready else { return false }
        guard isOnline else {
            setupError = "Claude Code needs the internet for this. Connect, then try again."
            return false
        }
        setupError = nil
        // First, because a renewal hides the resets for a while. Setup goes on without them.
        var foundResets: RateLimitResetCredits?
        if canLookUpResets() {
            foundResets = try? await lookUpResets()
            guard isPresentingSetup, setupID == id, scriptState == .ready else { return false }
        }
        // If the login has lapsed, this is the try for that lapse.
        guard case .ran(let error) = await run() else {
            if isPresentingSetup, setupID == id {
                setupError = "An earlier run is still finishing. Try again in a few minutes."
            }
            return false
        }
        guard isPresentingSetup, setupID == id else { return true }
        setupError = error
        if error == nil {
            setEnabled(true)
            if let foundResets {
                bankedResets = foundResets
                defaults.set(foundResets.checkedAt, forKey: Self.resetsLookupKey)
            }
            isPresentingSetup = false
        }
        return true
    }

    func turnOff() {
        setEnabled(false)
        lastFailure = nil
        // Nothing keeps them up to date any more.
        bankedResets = nil
        defaults.removeObject(forKey: Self.resetsLookupKey)
    }

    private func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        Analytics.capture(.settingChanged, ["setting": "claude_login_renewal", "value": enabled])
    }

    // MARK: - Renewal

    /// The login was read and is valid.
    func loginIsValid(until expiry: Date? = nil, now: Date = Date()) {
        loginExpiresAt = expiry
        currentLapse = nil
        lastFailure = nil
        guard finishedRun != nil else { return }
        finishedRun = nil
        lastRenewedAt = now
        defaults.set(now, forKey: Self.renewedAtKey)
    }

    /// The login was read and had expired at `lapse`.
    func loginHasLapsed(at lapse: Date?, now: Date = Date()) {
        currentLapse = lapse ?? .distantPast
        loginExpiresAt = nil
        if let finishedRun {
            self.finishedRun = nil
            lastFailure = Failure(date: now, reason: finishedRun.error)
        } else if lastFailure == nil, isEnabled, hasTriedCurrentLapse, !isRunning, !hasUnfinishedRun {
            // Tried before the app was last opened. Say so again, so it can be retried.
            lastFailure = Failure(date: now, reason: nil)
        }
    }

    /// Have Claude Code renew the lapsed login, at most once by itself for each lapse.
    /// Returns whether the script ran. Only reading the login again shows if it helped, and
    /// that can be so even when the script failed after renewing.
    func renew() async -> Bool {
        // Checked first, so a Mac waking before Wi-Fi is back does not use up the try.
        guard isEnabled, await hasNetwork() else { return false }
        refreshScriptState()
        guard isEnabled, !isRunning, scriptState == .ready, !hasUnfinishedRun,
              currentLapse != nil, !hasTriedCurrentLapse
        else { return false }
        guard case .ran(let error) = await run() else { return false }
        if let error { Logger.credentials.error("Claude login renewal script failed: \(error)") }
        return true
    }

    /// Claude was turned off in the app, so a renewal that has not started must not.
    func stopTracking() {
        currentLapse = nil
        loginExpiresAt = nil
        finishedRun = nil
        lastFailure = nil
    }

    /// The user asked for another try at the same lapse.
    func allowRetry() {
        defaults.removeObject(forKey: Self.triedLapseKey)
    }

    private var hasTriedCurrentLapse: Bool {
        currentLapse != nil && currentLapse == defaults.object(forKey: Self.triedLapseKey) as? Date
    }

    /// A run this app started before it quit, which may still be going. Restarting the Mac
    /// ends one, and also sets the uptime back.
    private var hasUnfinishedRun: Bool {
        guard !isRunning, let startedAt = defaults.object(forKey: Self.startedAtKey) as? TimeInterval else { return false }
        return (0..<Self.unfinishedRunLimit).contains(uptime() - startedAt)
    }

    /// Callers check first that nothing is running and that the script is ours, with no
    /// suspension in between.
    private func run() async -> RunOutcome {
        guard let installedScriptURL else { return .busy }
        runningAction = .renew
        defaults.set(uptime(), forKey: Self.startedAtKey)
        let lapse = currentLapse
        let earlierLapse = defaults.object(forKey: Self.triedLapseKey)
        if let lapse { defaults.set(lapse, forKey: Self.triedLapseKey) }
        // Keeps the Mac from idling to sleep halfway through a renewal.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Renewing Claude Code's login")
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            runningAction = nil
            lastRenewalRunEndedAt = Date()
        }
        var failure: String?
        do {
            _ = try await runScript(installedScriptURL, .renew)
        } catch where Self.isLocked(error) {
            // The try was not used. The start time stays, for the run that is still going.
            defaults.set(earlierLapse, forKey: Self.triedLapseKey)
            return .busy
        } catch {
            failure = Self.explanation(for: error)
        }
        defaults.removeObject(forKey: Self.startedAtKey)
        if lapse != nil { finishedRun = FinishedRun(error: failure) }
        return .ran(error: failure)
    }

    // MARK: - Banked resets

    private static let resetsLookupInterval: TimeInterval = 3 * 3_600
    /// Claude Code renews a login shortly before it expires, and must not be stopped then.
    private static let loginMargin: TimeInterval = 15 * 60
    /// For about a minute after `-p /usage`, Claude Code reuses that answer, which has no resets.
    private static let pauseAfterRenewal: TimeInterval = 2 * 60

    /// The last lookup found no folder to start Claude Code in.
    private(set) var hasNoTrustedFolder = false

    /// The last lookup ended without an answer.
    var didResetsLookupFail: Bool {
        guard runningAction != .findResets, let last = lastResetsLookup else { return false }
        return (bankedResets?.checkedAt ?? .distantPast) < last
    }

    private var lastResetsLookup: Date? { defaults.object(forKey: Self.resetsLookupKey) as? Date }

    /// Have Claude Code look up banked resets, every few hours unless the user asked.
    /// Returns whether it answered.
    func findResets(userAsked: Bool = false, now: Date = Date()) async -> Bool {
        guard isEnabled, userAsked || isResetsLookupDue(now: now), await hasNetwork() else { return false }
        refreshScriptState()
        guard isEnabled, scriptState == .ready, canLookUpResets(now: now),
              userAsked || isResetsLookupDue(now: now)
        else { return false }
        let earlierLookup = lastResetsLookup
        defaults.set(Date(), forKey: Self.resetsLookupKey)
        do {
            let found = try await lookUpResets()
            hasNoTrustedFolder = false
            // It may have been turned off in the meantime.
            guard isEnabled, let found else { return false }
            bankedResets = found
            return true
        } catch where Self.isLocked(error) {
            defaults.set(earlierLookup, forKey: Self.resetsLookupKey)
        } catch {
            hasNoTrustedFolder = error.localizedDescription.contains("no trusted folder")
            Logger.credentials.error("Banked resets lookup failed: \(Self.explanation(for: error))")
        }
        return false
    }

    /// Makes the next `findResets` look them up, without waiting for the interval.
    func resetsMayHaveChanged() {
        defaults.removeObject(forKey: Self.resetsLookupKey)
    }

    private func isResetsLookupDue(now: Date) -> Bool {
        guard let last = lastResetsLookup else { return true }
        return !(0..<Self.resetsLookupInterval).contains(now.timeIntervalSince(last))
    }

    /// Whether the script can run now and Claude Code would answer.
    func canLookUpResets(now: Date = Date()) -> Bool {
        guard !isRunning, !hasUnfinishedRun, let loginExpiresAt else { return false }
        if let lastRenewalRunEndedAt,
           (0..<Self.pauseAfterRenewal).contains(now.timeIntervalSince(lastRenewalRunEndedAt)) { return false }
        return loginExpiresAt.timeIntervalSince(now) > Self.loginMargin
    }

    /// Callers check first that it can run and that the script is ours, with no suspension in
    /// between. Returns nil when Claude Code gave no answer.
    private func lookUpResets() async throws -> RateLimitResetCredits? {
        guard let installedScriptURL else { return nil }
        runningAction = .findResets
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Looking up banked Claude resets")
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            runningAction = nil
        }
        let output = try await runScript(installedScriptURL, .findResets)
        return Self.resets(from: output ?? "", checkedAt: Date())
    }

    /// nil when Claude Code gave no answer, which does not mean that none are banked.
    static func resets(from output: String, checkedAt: Date) -> RateLimitResetCredits? {
        guard let answer = try? JSONDecoder().decode(ClaudeAPIService.CedarEmberResponse.self, from: Data(output.utf8)),
              answer.grants != nil
        else { return nil }
        let credits = ClaudeAPIService.resetCredits(from: answer, now: checkedAt)
        return RateLimitResetCredits(
            availableCount: credits?.availableCount ?? 0,
            expirations: credits?.expirations ?? [],
            weeklyExpirations: credits?.weeklyExpirations ?? [],
            sessionExpirations: credits?.sessionExpirations ?? [],
            grantLabels: credits?.grantLabels ?? [],
            cooldownUntil: credits?.cooldownUntil,
            checkedAt: checkedAt
        )
    }

    // MARK: - Running the script

    /// `lockf` exits with 75 when the lock is taken.
    private static func isLocked(_ error: any Error) -> Bool {
        error.localizedDescription.contains("already locked (75)")
    }

    /// macOS reports the script's path and position first, then "execution error:" and the cause.
    static func explanation(for error: any Error) -> String {
        let text = error.localizedDescription
        if text.contains("claude: No such file or directory") {
            return "Claude Code wasn’t found at ~/.local/bin/claude, where its own installer puts it."
        }
        // `--safe-mode` arrived in Claude Code 2.1.169.
        if text.contains("unknown option") {
            return "This needs a newer version of Claude Code. Update it, then try again."
        }
        guard let cause = text.range(of: "execution error: ") else { return text }
        return text[cause.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A fresh reading: `NetworkMonitor` can still hold its value from before the Mac slept.
    private nonisolated static func checkNetwork() async -> Bool {
        for await path in NWPathMonitor() { return path.status == .satisfied }
        return false
    }

    /// Runs one of the script's handlers and returns its result. Nonisolated, because macOS
    /// calls the completion handler off the main thread.
    private nonisolated static func runAppleScript(at url: URL, action: ScriptAction) async throws -> String? {
        let task = try NSUserAppleScriptTask(url: url)
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite),
            eventID: AEEventID(kASSubroutineEvent),
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(NSAppleEventDescriptor(string: action.rawValue), forKeyword: AEKeyword(keyASSubroutineName))
        event.setParam(.list(), forKeyword: AEKeyword(keyDirectObject))
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String?, any Error>) in
            task.execute(withAppleEvent: event) { result, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: result?.stringValue) }
            }
        }
    }
}
#endif
