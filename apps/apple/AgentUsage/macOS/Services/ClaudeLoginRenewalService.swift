//
//  ClaudeLoginRenewalService.swift
//  AgentUsage
//
//  Opt-in: runs a script the user installed when Claude Code's login has lapsed.
//

#if os(macOS)
import AppKit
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

    /// An AppleScript, not a shell script: macOS marks a file dragged out of a sandboxed app
    /// as quarantined, and refuses to run a shell script with that mark.
    static let scriptName = "renew-claude.applescript"

    /// Kept here because Xcode compiles `.applescript` resources, and people should be able
    /// to read the file they install.
    static let scriptSource = """
        -- Renews Claude Code's login for Agent Usage.
        -- This also installs Claude Code updates.
        do shell script "~/.local/bin/claude update"

        """

    struct Failure: Equatable {
        let date: Date
        /// Why the script failed, or nil when it ran but the login is still lapsed.
        let reason: String?
    }

    /// A run outlives the app if it quits. Claude Code allows an update 10 minutes to
    /// download, so a relaunch leaves an unfinished run this long before starting another.
    /// Measured in time the Mac was awake, because the script stops while it sleeps.
    static let unfinishedRunLimit: TimeInterval = 15 * 60

    private(set) var isEnabled: Bool
    private(set) var isRunning = false
    private(set) var scriptState = ScriptState.missing
    private(set) var lastRenewedAt: Date?
    private(set) var lastFailure: Failure?
    /// Why the check in the setup sheet failed.
    private(set) var setupError: String?
    var isPresentingSetup = false

    /// When the login expired, if it had the last time it was read.
    @ObservationIgnored private var currentLapse: Date?
    /// A run for a lapsed login has finished, and the login has not been read since.
    @ObservationIgnored private var finishedRun: FinishedRun?
    /// Changes with each presentation, so a cancelled setup cannot finish in a later one.
    @ObservationIgnored private var setupID = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let installedScriptURL: URL?
    @ObservationIgnored private let hasNetwork: () async -> Bool
    @ObservationIgnored private let uptime: () -> TimeInterval
    @ObservationIgnored private let runScript: (URL) async throws -> Void

    private struct FinishedRun {
        let error: String?
    }

    private static let enabledKey = "claudeLoginRenewalEnabled"
    private static let renewedAtKey = "claudeLoginRenewedAt"
    /// Kept only while a run is in progress.
    private static let startedAtKey = "claudeLoginRenewalStartedAt"
    private static let triedLapseKey = "claudeLoginRenewalTriedLapse"

    init(
        defaults: UserDefaults = .standard,
        scriptsFolder: URL? = ClaudeLoginRenewalService.scriptsFolder,
        hasNetwork: @escaping () async -> Bool = ClaudeLoginRenewalService.checkNetwork,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        runScript: @escaping (URL) async throws -> Void = ClaudeLoginRenewalService.runAppleScript
    ) {
        self.defaults = defaults
        self.installedScriptURL = scriptsFolder?.appending(path: Self.scriptName)
        self.hasNetwork = hasNetwork
        self.uptime = uptime
        self.runScript = runScript
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        self.lastRenewedAt = defaults.object(forKey: Self.renewedAtKey) as? Date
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
        guard !hasUnfinishedRun else {
            setupError = "An earlier run may still be finishing. Try again in a few minutes."
            return false
        }
        setupError = nil
        // If the login has lapsed, this is the try for that lapse.
        let error = await run()
        guard isPresentingSetup, setupID == id else { return true }
        setupError = error
        if error == nil {
            setEnabled(true)
            isPresentingSetup = false
        }
        return true
    }

    func turnOff() {
        setEnabled(false)
        lastFailure = nil
    }

    private func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        Analytics.capture(.settingChanged, ["setting": "claude_login_renewal", "value": enabled])
    }

    // MARK: - Renewal

    /// The login was read and is valid.
    func loginIsValid(now: Date = Date()) {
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
        if let error = await run() {
            Logger.credentials.error("Claude login renewal script failed: \(error)")
        }
        return true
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
    /// suspension in between. Returns why it failed, if it did.
    private func run() async -> String? {
        guard let installedScriptURL else { return nil }
        isRunning = true
        defaults.set(uptime(), forKey: Self.startedAtKey)
        let lapse = currentLapse
        if let lapse { defaults.set(lapse, forKey: Self.triedLapseKey) }
        // Keeps the Mac from idling to sleep halfway through a renewal.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Renewing Claude Code's login")
        var failure: String?
        do {
            try await runScript(installedScriptURL)
        } catch {
            failure = Self.explanation(for: error)
        }
        ProcessInfo.processInfo.endActivity(activity)
        defaults.removeObject(forKey: Self.startedAtKey)
        if lapse != nil { finishedRun = FinishedRun(error: failure) }
        isRunning = false
        return failure
    }

    /// macOS reports the script's path and position first, then "execution error:" and the cause.
    static func explanation(for error: any Error) -> String {
        let text = error.localizedDescription
        // 127 is the shell's "command not found".
        if text.contains("(127)") {
            return "Claude Code wasn’t found at ~/.local/bin/claude, where its own installer puts it."
        }
        guard let cause = text.range(of: "execution error: ") else { return text }
        return text[cause.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A fresh reading: `NetworkMonitor` can still hold its value from before the Mac slept.
    private nonisolated static func checkNetwork() async -> Bool {
        for await path in NWPathMonitor() { return path.status == .satisfied }
        return false
    }

    /// Nonisolated, because macOS calls the completion handler off the main thread.
    private nonisolated static func runAppleScript(at url: URL) async throws {
        let task = try NSUserAppleScriptTask(url: url)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            task.execute(withAppleEvent: nil) { _, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }
}
#endif
