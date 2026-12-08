//
//  Constants.swift
//  AgentUsage
//

import Foundation
import SwiftUI
import AgentUsageKit

/// `nonisolated` because the project builds with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`.
/// Without it every constant here is MainActor-isolated, and the actors that need them
/// (`ClaudeAPIService`, `CodexUsageService`, the log sources) cannot read
/// them. These are immutable `Sendable` values, safe from any isolation.
nonisolated enum Constants {
    // MARK: - Google providers
    #if os(macOS)
    static var geminiHomeDirectory: URL { realHomeDirectory.appendingPathComponent(".gemini") }
    static var geminiSessionsDirectory: URL { geminiHomeDirectory.appendingPathComponent("tmp") }
    static var geminiCredentialsURL: URL { geminiHomeDirectory.appendingPathComponent("oauth_creds.json") }
    static var antigravityStateDirectory: URL {
        antigravityStateDirectories.first { FileManager.default.fileExists(atPath: $0.path) }
            ?? antigravityStateDirectories[0]
    }
    static var antigravityStateDirectories: [URL] {
        ["Antigravity", "Antigravity IDE", "antigravity"].map {
            realHomeDirectory.appendingPathComponent("Library/Application Support/\($0)/User/globalStorage")
        }
    }

    #endif

    // MARK: - Branding
    /// User-facing product name shown in the UI (window/nav titles, About and Settings
    /// headings, notifications, share card). Single source of truth for in-app display.
    /// Keep in sync with `INFOPLIST_KEY_CFBundleDisplayName` in the build settings, which
    /// drives the OS-level name under the app icon and cannot reference this constant.
    static let appDisplayName = "Agent Usage"

    /// Not-affiliated disclaimer shared by the Mac About panel and iOS Settings.
    /// Covers every shipped provider; the wording still needs legal sign-off.
    static let notAffiliatedDisclaimer =
        "Claude belongs to Anthropic PBC, Codex to OpenAI, Cursor to Anysphere, Grok to xAI, "
            + "and Gemini CLI and Antigravity to Google. "
            + "\(appDisplayName) is not affiliated with or endorsed by any of them."

    // MARK: - Window IDs
    static let mainWindowID = "main-window"
    static let onboardingWindowID = "onboarding-window"

    // MARK: - App Group
    /// Shared App Group container identifier. Backs the SwiftData store, widget data
    /// sharing, and the security-scoped bookmark suite. Must match the
    /// `com.apple.security.application-groups` entitlement across all targets.
    static let appGroupIdentifier = "group.com.tartinerlabs.AgentUsage"

    // MARK: - Brand Colors
    static let iconPacificBlue = AgentUsageColors.iconPacificBlue
    static let brandPrimary = AgentUsageColors.usageProgress
    static let controlTint = AgentUsageColors.controlTint
    static let brandSecondary = AgentUsageColors.brandSecondary
    static let brandBackground = AgentUsageColors.brandBackground
    static let extraUsageAccent = AgentUsageColors.extraUsageAccent

    // MARK: - API
    static let apiBaseURL = "https://api.anthropic.com"
    static let apiUsagePath = "/api/oauth/usage"
    static let apiProfilePath = "/api/oauth/profile"
    static let anthropicBetaHeader = "oauth-2025-04-20"
    /// Used in the `claude-cli/<version>` User-Agent when no installed Claude Code
    /// version can be read from `~/.claude/sessions`.
    static let claudeCodeVersionFallback = "2.1.280"

    /// Full URL for the Anthropic OAuth usage endpoint. `cedar_ember=1` asks it to
    /// include banked "reset your limits" grants; without it `cedar_ember` is null.
    static var usageURL: URL {
        URL(string: apiBaseURL + apiUsagePath + "?cedar_ember=1")!
    }

    // MARK: - Codex (ChatGPT subscription live usage)
    /// Server-side ChatGPT quota endpoint. Reflects usage from both Codex CLI and
    /// OpenCode-via-ChatGPT, unlike the stale local rollout logs.
    static let codexUsageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    static let codexTokenRefreshURL = URL(string: "https://auth.openai.com/oauth/token")!
    static let codexOAuthClientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    static let codexAccountIDHeader = "ChatGPT-Account-Id"
    static let codexPrimaryUsedPercentHeader = "x-codex-primary-used-percent"
    static let codexSecondaryUsedPercentHeader = "x-codex-secondary-used-percent"

    /// Dedicated reset-credits endpoint (per-credit expiry). Best-effort: the usage body's
    /// `rate_limit_reset_credits.available_count` is the count-only fallback. Requires extra
    /// headers the endpoint expects: `OpenAI-Beta: codex-1`, `originator: Codex Desktop`.
    static let codexResetCreditsURL = URL(string: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits")!

    // MARK: - Cursor (subscription live usage)
    /// Cursor does not document a personal-usage API. These are the same
    /// dashboard endpoints used by Cursor's own signed-in clients.
    static let cursorUsageURL = URL(string: "https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage")!
    static let cursorPlanURL = URL(string: "https://api2.cursor.sh/aiserver.v1.DashboardService/GetPlanInfo")!
    static let cursorTokenRefreshURL = URL(string: "https://api2.cursor.sh/oauth/token")!
    static let cursorUsageSummaryURL = URL(string: "https://cursor.com/api/usage-summary")!
    static let cursorLegacyUsageURL = URL(string: "https://cursor.com/api/usage")!
    static let cursorOAuthClientID = "KbZUR41cY7W6zRSdpSUJ7I7mLYBKOCmB"

    // MARK: - Grok (SuperGrok / Grok Build live usage)
    /// Same JSON billing endpoint Grok Build uses for `/usage`. Session OAuth from
    /// `~/.grok/auth.json`; this is not a grok.com HTML scrape.
    static let grokBillingURL = URL(string: "https://cli-chat-proxy.grok.com/v1/billing")!
    static let grokBillingCreditsURL = URL(string: "https://cli-chat-proxy.grok.com/v1/billing?format=credits")!
    static let grokTokenRefreshURL = URL(string: "https://auth.x.ai/oauth2/token")!
    static let grokClientSurfaceHeader = "x-grok-client-surface"
    static let grokClientVersionHeader = "x-grok-client-version"
    static let grokClientSurface = "grok-build"
    static let grokClientVersionFallback = "1.0.0"
    static let cursorConnectProtocolVersionHeader = "Connect-Protocol-Version"
    static let cursorKeychainAccessTokenService = "cursor-access-token"
    static let cursorKeychainRefreshTokenService = "cursor-refresh-token"
    static let cursorStateAccessTokenKey = "cursorAuth/accessToken"
    static let cursorStateRefreshTokenKey = "cursorAuth/refreshToken"
    static let cursorStateMembershipTypeKey = "cursorAuth/stripeMembershipType"

    // MARK: - Network Configuration
    static let requestTimeout: TimeInterval = 30
    static let maxRetryAttempts = 3
    static let initialRetryDelay: TimeInterval = 1.0
    static let retryBackoffMultiplier: Double = 2.0

    /// Upper bound on any single in-loop retry sleep. `Retry-After` can be minutes or
    /// hours; sleeping that long inside the API actor would serialize every later
    /// request behind it. Longer backoff is handled by `rateLimitedUntil` in the view
    /// model, which suppresses auto-refresh without holding the actor.
    static let maxRetryDelay: TimeInterval = 30

    /// Default cooldown after a rate-limit (HTTP 429) response with no `Retry-After`
    /// header. Auto-refresh is suppressed for this long so we stop hammering the
    /// endpoint that just throttled us.
    static let rateLimitCooldownFallback: TimeInterval = 120

    // MARK: - Continuity Sync (CloudKit)
    static let continuitySyncRevokedKey = "appConnectionRevoked"

    /// When true, ⌘Q closes the main window and leaves the menu bar extra running.
    /// Actual quit is the status-item context menu (and the popover Quit button).
    static let commandQClosesWindowKey = "commandQClosesWindow"

    // MARK: - Providers
    /// Raw values of the providers the user turned off in Settings (macOS). Stored as
    /// the disabled list so providers added later start enabled.
    static let disabledProvidersKey = "disabledProviders"

    /// How stale a macOS-published snapshot may be before iOS stops treating it
    /// as fresh. iOS never fetches provider usage directly; it waits for the Mac
    /// to publish the next snapshot.
    static let syncFallbackThreshold: TimeInterval = 6 * 3600

    // MARK: - Claude Code Keychain
    static let claudeCodeKeychainService = "Claude Code-credentials"
    static var claudeCodeKeychainAccount: String {
        NSUserName()
    }

    // MARK: - macOS Only (file system access)
    #if os(macOS)

    /// The user's real home directory.
    ///
    /// Under the App Sandbox, `FileManager.homeDirectoryForCurrentUser` and
    /// `NSHomeDirectory()` return the app's *container* home
    /// (`~/Library/Containers/…/Data`), which does not contain the CLI tools' logs.
    /// `getpwuid(getuid())` returns the true home (`/Users/<name>`) even when
    /// sandboxed, which is what we need both to preset the folder-access panel and
    /// to build the real log paths that the security-scoped bookmarks grant access to.
    nonisolated static var realHomeDirectory: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            let path = String(cString: dir)
            if !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// Real per-provider root directories the user grants access to. Each granted
    /// directory covers its entire subtree (the paths below are all subpaths).
    nonisolated static var claudeHomeDirectory: URL {
        realHomeDirectory.appendingPathComponent(".claude")
    }
    nonisolated static var codexHomeDirectory: URL {
        realHomeDirectory.appendingPathComponent(".codex")
    }
    nonisolated static var openCodeHomeDirectory: URL {
        realHomeDirectory.appendingPathComponent(".local/share/opencode")
    }
    nonisolated static var cursorStateDirectory: URL {
        realHomeDirectory.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage")
    }
    /// Grok Build home (`GROK_HOME`, default `~/.grok`).
    nonisolated static var grokHomeDirectory: URL {
        let env = ProcessInfo.processInfo.environment
        if let grokHome = env["GROK_HOME"], !grokHome.isEmpty {
            return URL(fileURLWithPath: grokHome, isDirectory: true)
        }
        return realHomeDirectory.appendingPathComponent(".grok")
    }
    nonisolated static var cursorStateDBURLs: [URL] {
        [cursorStateDirectory.appendingPathComponent("state.vscdb")]
    }

    /// Xcode's Coding Assistant bundles its own Claude Code and Codex agent homes,
    /// separate from the CLI ones. Sessions run from Xcode write only here, in the
    /// same on-disk formats. Note this lives outside every per-provider grant root
    /// above, so it is readable only under Full Disk Access or a home-folder grant.
    nonisolated static let xcodeCodingAssistantPath = "Library/Developer/Xcode/CodingAssistant"

    nonisolated static var claudeProjectsDirectories: [URL] {
        let home = realHomeDirectory
        return [
            home.appendingPathComponent(".claude/projects"),
            home.appendingPathComponent(".config/claude/projects"),
            home.appendingPathComponent("\(xcodeCodingAssistantPath)/ClaudeAgentConfig/projects")
        ]
    }

    /// Codex CLI session rollout logs (`rollout-*.jsonl`), nested by year/month/day.
    nonisolated static var codexSessionsDirectories: [URL] {
        let home = realHomeDirectory
        return [
            home.appendingPathComponent(".codex/sessions"),
            home.appendingPathComponent(".codex/archived_sessions"),
            home.appendingPathComponent("\(xcodeCodingAssistantPath)/codex/sessions")
        ]
    }

    /// Codex CLI OAuth credentials (`auth.json`). Honors `CODEX_HOME`, then default locations.
    /// Used as the bearer-token source for the live `/wham/usage` fetch.
    nonisolated static var codexAuthFileURLs: [URL] {
        let env = ProcessInfo.processInfo.environment
        let home = realHomeDirectory
        var urls: [URL] = []
        if let codexHome = env["CODEX_HOME"], !codexHome.isEmpty {
            urls.append(URL(fileURLWithPath: codexHome).appendingPathComponent("auth.json"))
        }
        urls.append(home.appendingPathComponent(".codex/auth.json"))
        urls.append(home.appendingPathComponent(".config/codex/auth.json"))
        return urls
    }

    /// Grok Build session directories (`summary.json` + `updates.jsonl` per session).
    nonisolated static var grokSessionsDirectories: [URL] {
        [grokHomeDirectory.appendingPathComponent("sessions")]
    }

    /// Grok Build OAuth credentials (`auth.json`). Honors `GROK_HOME`.
    nonisolated static var grokAuthFileURLs: [URL] {
        [grokHomeDirectory.appendingPathComponent("auth.json")]
    }

    /// Installed Grok Build version (`version.json`), used as `x-grok-client-version`.
    nonisolated static var grokVersionFileURLs: [URL] {
        [grokHomeDirectory.appendingPathComponent("version.json")]
    }

    /// OpenCode SQLite database (XDG data home, with fallback).
    nonisolated static var openCodeDatabaseURLs: [URL] {
        let home = realHomeDirectory
        var urls: [URL] = []
        if let xdgData = ProcessInfo.processInfo.environment["XDG_DATA_HOME"], !xdgData.isEmpty {
            urls.append(URL(fileURLWithPath: xdgData).appendingPathComponent("opencode/opencode.db"))
        }
        urls.append(home.appendingPathComponent(".local/share/opencode/opencode.db"))
        return urls
    }
    #endif
}

/// `UserDefaults` is documented by Apple as thread-safe, but Foundation does not
/// mark it `Sendable`. The injected `defaults` instance legitimately crosses
/// isolation domains here — `UsageViewModel` (main actor) hands it to the
/// `UsageHistoryService` actor, which passes it on to the `UsageHistoryRepository`
/// model actor. `.standard` is a shared singleton used by several objects at once,
/// so `sending` is not an option; this conformance states the guarantee Foundation
/// leaves implicit. `TestUserDefaults` wraps a real suite rather than subclassing,
/// so no unsynchronized subclass inherits this.
extension UserDefaults: @retroactive @unchecked Sendable {}
