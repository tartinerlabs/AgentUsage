# App Review Notes

App Store Connect holds the notes App Review reads, under App Review Information → Notes on each 1.0 version. The two blocks below are copied verbatim from there, as of 12 December 2026. Change them in App Store Connect first (`asc review-details set <version-id> --notes …`), then copy the result back here so the two stay the same.

## iOS and iPadOS 1.0 (in App Store Connect)

1,711 characters, measured with `wc -m`. The limit is 4,000.

```
Agent Usage on iPhone and iPad shows usage that the Agent Usage Mac app publishes to the user's private iCloud database. The iPhone and iPad app never signs in to an AI provider and has no account of its own, so no demo account is needed. Without a Mac running Agent Usage on the same iCloud account, it shows setup steps ("Finish setup on your Mac") instead of usage.

To see usage: install the Mac app (same app record, macOS 1.0) on a Mac signed in to the same iCloud account, grant it read access to the home folder when asked, and use any supported coding CLI (Claude Code or Codex). The iPhone or iPad fills in shortly after.

Agent Usage Pro (in-app purchase com.tartinerlabs.AgentUsage.pro.lifetime) is a one-time unlock on iPhone and iPad for Home Screen and Lock Screen widgets, pinning a usage window to the Lock Screen as a Live Activity, Pin at Limit, and usage from other Macs. The dashboard, notifications and the Mac app are free.

To reach the purchase screen: open the Settings tab and tap Agent Usage Pro, or tap any Agent Usage widget added to the Home Screen. Restore Purchases is in Settings and on the purchase screen.

Until Pro is unlocked, Home Screen widgets show a sample labelled Sample with an Unlock line, and Lock Screen widgets show a lock. After purchase they show the user's own usage.

Compliance: we intend Agent Usage to meet the App Review Guidelines in full. On iPhone and iPad it shows only the user's own usage, never signs in to an AI provider, and is not affiliated with Anthropic or OpenAI. If anything does not meet a guideline, please tell us and we will change or remove it promptly.

Privacy policy: in the app under Settings > About, and on the purchase screen.
```

## macOS 1.0 (in App Store Connect)

1,381 characters, measured with `wc -m`. The limit is 4,000.

```
Agent Usage is a menu bar app that shows how much of each AI coding subscription limit is used (Claude Code, Codex) and whether it lasts until it resets. It has no account of its own, so no demo account is needed.

It reads data that those command-line tools already keep on the Mac:
- Limits: the sign-in the CLI already stored (for Claude Code, its Keychain item).
- Token use and cost estimates: the CLIs' local log folders (~/.claude and ~/.codex), read only after the user grants read-only access in onboarding or Settings > Data Access. Nothing is written there and logs never leave the Mac.

On a Mac without any of these tools installed, onboarding still completes and the app shows each provider as not connected. Usage appears once one of the tools has been signed in and used.

Optional: if the user is signed in to iCloud, the Mac publishes usage totals to the user's private iCloud database so the iPhone and iPad app can show them. The Mac app is free and has no in-app purchases.

Compliance: we intend Agent Usage to meet the App Review Guidelines in full. The app is sandboxed, shows only the user's own usage, never changes the data it reads, and is not affiliated with Anthropic or OpenAI. If anything does not meet a guideline, please tell us and we will change or remove it promptly.

Privacy policy: right-click the menu bar icon and choose About Agent Usage.
```

## Next iOS version: Agent Usage Pro removed (draft, not in App Store Connect)

For the first iOS version without the in-app purchase, delete the paragraphs about Agent Usage Pro, the purchase screen and locked widgets from the iOS notes above, end the "Privacy policy" line after "Settings > About", and add this block. Do the same with the Pro lines in the 5.2.2 draft below.

```
In-app purchase removed: this version makes everything that Agent Usage Pro (com.tartinerlabs.AgentUsage.pro.lifetime) unlocked free for everyone: Home Screen and Lock Screen widgets, Live Activities, Pin at Limit and usage from other Macs. The app no longer sells or checks for the purchase, so there is no purchase screen and nothing to restore. We will remove the product from sale once this version is available.
```

## Next macOS version: "Keep Claude Limits Updated" (draft, not in App Store Connect)

Add this block to the macOS notes for the first version that ships the setting. We disclose it in full and offer to change or remove it. In the same edit, change "never changes the data it reads" in the notes above and the "It never refreshes tokens" line in the 5.2.2 draft below: the app still never does either itself, but with this setting on it runs the user's script, which has Claude Code renew its own login.

```
OPTIONAL SETTING: KEEP CLAUDE LIMITS UPDATED (Settings > Tracking, off by default)

Agent Usage reads the user's Claude limits with the login that Claude Code, Anthropic's command-line tool, keeps on their Mac. That login lapses after several hours, and only Claude Code can renew it. Without this setting the app then shows "Limits paused" and how to resume. Claude Code is also the only tool that Anthropic tells about a user's banked limit resets; without this setting the user can add their expiry dates by hand, which the app shares with the user's iPhone and iPad in the same way as the other figures.

If the user turns the setting on, the app shows them a short AppleScript in full and asks them to drag it into the app's Application Scripts folder in Finder. The app cannot write to that folder. The app runs the script with NSUserAppleScriptTask. It runs outside the App Sandbox and starts the user's own copy of Claude Code, through macOS's lockf so that two runs can never overlap. It does two things, and neither sends a prompt to an AI model:

1. When the login has lapsed, it runs "claude -p /usage --safe-mode --no-session-persistence". This asks Claude Code to print the user's own usage, and Claude Code renews its login to do that. The app ignores what it prints. The app does this by itself at most once per lapse; the user can ask for another try.
2. When the app refreshes, at most every three hours, or when the user chooses Check Now, it opens Claude Code's own usage screen in a folder the user has already trusted, using macOS's expect. Once Claude Code has looked up the user's banked limit resets, the script reads them from Claude Code's settings file with macOS's jq, then closes Claude Code. If Claude Code happens to be renewing its login then, the script lets that finish before closing it. Only the resets are passed to the app. The script presses no keys, so it cannot use a reset. The app shares the resets with the user's iPhone and iPad through their private iCloud, like the other figures.

The app checks that the script is unchanged before each run. The setting adds no login item or background helper: only the running app starts the script. If the user quits the app during a run, that run is left to finish, because stopping Claude Code while it renews its login could sign the user out. The user can turn the setting off or delete the script at any time. Everything else in the app works without it.

To test: it needs Claude Code installed with its own installer and signed in. Turn the setting on, choose Open Folder, drag the script into the Finder window that opens (or use Copy and paste it there), then choose Turn On, which runs the script to check it. For banked resets, first run "claude" once in a project folder inside the home folder (not the home folder itself, Desktop, Documents or Downloads) and accept its question about trusting the folder. If the account has any, they show on Claude's page; if not, it says "None banked". Just after a renewal, Check Now becomes available again in two minutes.

We want to be open about how this works. If you have any concerns, we are happy to change or remove it.
```

## Guideline 5.2.2 disclosure draft (not in App Store Connect)

A longer single block that also discloses each provider endpoint and the requests that identify as the provider's own client. It is not in App Store Connect. Use it only if App Review asks how the app gets provider data, after resolving the items below. It is 3,472 characters; its three `[...]` placeholders take 82 of those. Fill them in, then count again, and keep it under 4,000.

```
The Agent Usage Mac menu bar app shows the user's own subscription limit use in Claude Code and Codex, plus token and cost estimates from local logs. The iPhone/iPad app shows the same figures; its widgets and Live Activities need Agent Usage Pro (see IN-APP PURCHASE).

HOW IT WORKS
- No sign-in in our app. It reuses the token the user's installed tool stored on their Mac and asks that provider for the user's own usage only.
- It never asks for passwords or changes any plan, billing or account setting. Credential files, databases and Keychain items are opened read-only and never modified. It never refreshes tokens or logs in for the user: if a stored token is expired or rejected, it shows no data until the user signs in again in that tool.
- Every request identifies as Agent Usage (User-Agent AgentUsage/1.0), never as the provider's own client.
- From local logs it extracts only token counts, model names, timestamps and session or effort metadata. Prompt and response text is not stored or sent.
- Tokens go only to that provider's own servers. Usage figures (no credentials) sync to the user's private iCloud. A public price list comes from GitHub with no user data.
- Anonymous product analytics (PostHog, EU) record a few events such as app launch, onboarding completed and settings changed. No tokens, file paths, account names or usage figures, no user identity, no IP-based location. Settings > Share Anonymous Analytics turns it off.
- The iPhone/iPad app and widgets never contact any AI provider. They only use the user's private iCloud database, reading the Mac's figures and writing a small sync receipt.

PER PROVIDER (Mac only)
- Claude Code: Keychain "Claude Code-credentials"; GET api.anthropic.com/api/oauth/usage, /profile.
- Codex: ~/.codex/auth.json (or $CODEX_HOME / ~/.config/codex); GET chatgpt.com/backend-api/wham/usage, rate-limit-reset-credits.

PERMISSIONS
- macOS may ask to allow Keychain access, used only to read the token above.
- The app is sandboxed. To read log and token files, the user turns on Full Disk Access (the app only opens that pane) or picks their home folder in a standard Open panel (read-only).

USER CONTROL
Settings > Tracking turns each provider off (at least one stays on); a disabled provider is not read, fetched or synced. Settings > Sync > Revoke Sync stops iCloud sharing.

IN-APP PURCHASE (iPhone/iPad only)
Agent Usage Pro (com.tartinerlabs.AgentUsage.pro.lifetime) is a one-time, non-consumable purchase. It unlocks widgets, Live Activities and views of other Macs' usage. Open it from Settings > Agent Usage Pro or by tapping a locked widget; Restore Purchases is on the same screen. Without Pro, widgets show a locked state. The Mac app has no purchases.

PRIVACY POLICY
In the app: Settings > About on iPhone/iPad, About Agent Usage on the Mac.

AFFILIATION
Agent Usage is independent and not affiliated with or endorsed by Anthropic or OpenAI.

REVIEWING WITHOUT ACCOUNTS
Without these tools, no AI provider is contacted and [CONFIRM: clean-Mac screen]. Recording of a set-up Mac: [LINK: screen recording]
1. Click the menu bar icon.
2. Click Choose Home Folder… (or turn on Full Disk Access, then quit and reopen the app). Also in Settings > Data Access.
3. Open Settings > Tracking and turn a provider off and on.
4. Open Settings > Sync to see Sync Now and Revoke Sync.
5. On iPhone/iPad, sign in to the same iCloud account; with no Mac publishing it shows [CONFIRM: iOS empty-state text].
```

### Developer to confirm before using the draft

Each item matches a placeholder above or a risk that the Notes text does not fully resolve.

1. **Provider permission evidence.** The "Supporting material" line has been removed from AFFILIATION. The code has no evidence that any provider allows third-party use. Every endpoint is undocumented, internal or first-party:
   - Anthropic: `/api/oauth/*`
   - OpenAI: `chatgpt.com/backend-api/wham/*`
   - Google: `v1internal:` methods

   Add a supporting-material line back only for a provider where you have real written permission or a clear terms clause. Otherwise consider leaving that provider out of the review build. Never let a line imply permission that does not exist.
2. **Requests that present as the provider's own client.** The Notes now disclose these. The alternative is to remove them before submitting (send `AgentUsage/1.0` and give up the data they unlock). Do not submit Notes that call these neutral reads while the headers stay.
   - **Claude: resolved.** Sends `User-Agent: AgentUsage/1.0` (ClaudeAPIService.swift). The app no longer reads `~/.claude/sessions/*.json`. Cost: `cedar_ember` now returns `eligible: false`, `ineligible_reason: "surface"`, so Claude banked limit resets are no longer shown. Checked live on 12 December 2026; the usage limits themselves are unaffected.
   - **Codex: resolved.** The reset-credits request no longer sends `originator` or `OpenAI-Beta`. Checked live on 12 December 2026: the endpoint returns the same fields without them.
   - **Grok: resolved by holding it back from 1.0.** Grok Build 2.0.15 signs in through Cursor, which the billing API rejects, and no longer writes the logs the token estimates read. `GrokUsageService` and `GrokLogSource` are commented out in DependencyContainer.swift and `.grok` is in `ProviderSettings.unshippedProviders`. Before that, the billing requests had already stopped sending `x-grok-client-surface` or `x-grok-client-version`, only `User-Agent: AgentUsage/1.0` (covered by GrokUsageServiceTests.fetchSnapshotSendsCreditsQueryAndIdentifiesAsThisApp). This could not be checked live: on 12 December 2026, a fresh Grok Build 2.0.15 sign-in stores a Cursor OIDC session in `auth.json`, and the billing endpoint returns 401 for it with or without those headers. The CLI apparently exchanges it for a separate xAI token. So Grok live quota is currently broken for new Grok Build sign-ins, independent of this change.
   - **Antigravity: resolved by holding it back from 1.0.** Checked live on 12 December 2026 with a fresh `agy login`: `ideType` makes no difference, but with `User-Agent: AgentUsage/1.0` `loadCodeAssist` returns no project or tier and every quota method returns 403, even with the right project. So Antigravity works only while posing as Antigravity's client. `.antigravity: GoogleUsageService()` is commented out in DependencyContainer.swift and `.antigravity` is in `ProviderSettings.unshippedProviders`, like OpenCode. Items 8 and 10 and the Antigravity half of item 7 no longer apply to the 1.0 build.
3. **Token refresh: resolved in PR #189.** Grok (now held back from 1.0) no longer refreshes tokens, matching Codex (#186). The app only reads the access token each tool stored. A Grok 401 logs "re-auth required" and returns nil without calling auth.x.ai (GrokUsageService.swift:95-96). The Notes now say the app never refreshes tokens; that is only true once #189 is merged into the submitted build.
4. **[LINK: screen recording].** Record on a Mac where every shipped provider is set up.
5. **[CONFIRM: iOS empty-state text].** The candidates are "Waiting for your Mac…" (ContinuityOnboardingView.swift:108) and "Waiting for Usage" (UsageDashboardView.swift:411). Check which one appears with no Mac publishing. The Mac labels are now taken from code: the onboarding button is "Choose Home Folder…" (DataAccessOnboardingView.swift:198), and the settings pane is "Data Access" (SettingsPane.swift:28). AGENTS.md's "Settings → Local Data Access" is stale. Both the onboarding and settings copy say the user must quit and reopen after turning on Full Disk Access (DataAccessOnboardingView.swift:214-215, DataAccessSettingsPane.swift:50-51).
6. **[CONFIRM: clean-Mac screen].** No "not set up" copy exists in the macOS or Shared views. DependencyContainer.swift:77-79 says UsageViewModel decides what to show based on whether data comes back, so providers with no data are probably hidden. Check on a clean Mac and write what actually appears, for example "providers with no local tool are not shown". "No AI provider is contacted" holds: each service returns nil or throws before any network call. The LiteLLM price fetch from GitHub still runs.
7. **Keychain prompt.** These are not shown in code:
   - Whether `/usr/bin/security`, run as a child of the sandboxed app, triggers a prompt for the Claude and Antigravity items.
   - What that prompt says.
   - Whether it reaches the login keychain at all.
8. **loadCodeAssist side effects.** The code does not show whether Google's `v1internal:loadCodeAssist` has server-side side effects, such as provisioning. If it does, "never changes any plan, billing or account setting" may need softening for Google.
9. **File access coverage.** All listed paths are covered by either grant: Full Disk Access, or the home-folder bookmark (SandboxFolderAccessService.swift:17-22, 87-123). Per-provider bookmarks are only a legacy fallback for users upgrading (:169-180). `$CODEX_HOME`, `GROK_HOME`, `GOOGLE_CLOUD_PROJECT` and `LITELLM_*` apply only if those variables are set for GUI apps, which a Finder-launched sandboxed app normally does not inherit.
10. **Antigravity database open mode.** Antigravity's state.vscdb is opened SQLITE_OPEN_READONLY without `immutable=1` and read through WAL (GoogleUsageService.swift:34, 41). A read-only connection to a live WAL database takes read locks in the `-shm` file, and with Full Disk Access it can write to that file. The Notes say "opened read-only and never modified". To make that airtight, open it as `file:...?immutable=1` with SQLITE_OPEN_URI.
11. **Not-affiliated disclaimer.** The in-app wording (Constants.swift:39-44) is marked as needing legal sign-off.
12. **PostHog (PR #187, merged): resolved in the Notes.** The analytics line in the Notes matches Analytics.swift: EU host, no person profiles (`personProfiles = .identifiedOnly`, never identified), `disableGeoIp`, no autocapture or screen views, nothing sent in Debug, under XCTest or without a token, and the "Share Anonymous Analytics" toggle (GeneralSettingsPane.swift:51, SettingsView+iOS.swift:143). PrivacyInfo.xcprivacy declares Product Interaction and Other Usage Data for Analytics, which matches the published App Privacy answers. Still open: whether PostHog's per-install anonymous ID must be declared as a Device ID.
13. **Optional reviewer access.** Decide whether to offer reviewers a test Mac session or a call. Do not put real provider credentials in the Notes.

### Internal: claims and evidence for the draft

Paths are relative to `apps/apple/` unless they start with `AgentUsageKit/`. Line numbers come from the working tree on fix/release-1-0-medium as read on 2026-12-11. Other agents were editing at the time, so check line numbers again before relying on them.

| Notes claim | Evidence |
|---|---|
| Mac shows limits for the 2 shipped providers | Provider.swift:13-19; DependencyContainer.swift:41-46, 77-85 (Codex; Grok is commented out). Cursor and Gemini CLI were removed in ee00a0b and 9951a94. ProviderSettings.swift lists openCode, openCodeGo, antigravity and grok as unshipped. DependencyContainer.swift has OpenCode, Antigravity (GoogleUsageService) and Grok commented out. |
| Token and cost estimates from local logs (all but Antigravity) | TokenUsageService.swift:413-465 (Claude). CodexLogSource.swift:21-34. GrokLogSource.swift:20-29 (Grok figures are estimates). Antigravity has `.rateWindows` only (Provider.swift:100) and no log source. |
| iPhone/iPad shows the same figures; widgets and Live Activities need Pro | UsageSyncService.swift:261-282. Widgets: AgentUsageWidgets/TimelineProvider.swift:50-66, locked state WidgetLockedView.swift (links to agentusage://pro). Pro: ProStore.swift:41 (product ID), ProPaywallView.swift (purchase, restore), SettingsView+iOS.swift (Settings > Agent Usage Pro). |
| No sign-in; reuses the tool's stored token | MacOSCredentialService.swift:45-54. CodexUsageService.swift:146-157. GrokUsageService.swift:145-173. GoogleUsageService.swift:14-28, 57-65 |
| Own usage only | Each request is authorized with that user's own token: ClaudeAPIService.swift:127, 186. CodexUsageService.swift:164-168. GrokUsageService.swift:271-278. GoogleUsageService.swift:309-317 |
| Never asks for passwords | None of the services listed above read anything except stored tokens. |
| Never changes any plan, billing or account setting | Claude uses only GETs: usage sets GET explicitly (ClaudeAPIService.swift:124-133), and profile uses the URLRequest default GET (:181-189). Codex uses only GETs (CodexUsageService.swift:163, 617). Grok's billing calls are GETs (GrokUsageService.swift:272). Google calls are read-named `v1internal:` methods (GoogleUsageService.swift:258-296); see confirm item 8. No token refresh (confirm item 3). |
| Opened read-only and never modified | Claude: Keychain read only (MacOSCredentialService.swift:29-33, 45). Codex: a grep found no write APIs; logs are opened with FileHandle(forReadingFrom:) (CodexLogSource.swift:335). Grok: never writes auth.json (GrokUsageService.swift:20-22). Google: SQLITE_OPEN_READONLY without immutable, read through WAL (GoogleUsageService.swift:11, 34, 41), and find-generic-password (:98); see confirm item 10. Claude logs are only read (TokenUsageService.swift:643-695). The only Keychain delete removes the app's own legacy item (KeychainHelper.swift:59-83; AgentUsageApp.swift:38). |
| Never refreshes tokens or logs in for the user | Grok: GrokUsageService.swift:95-96 (401 returns nil). Codex: CodexUsageService.swift:20-24, 119-123. Claude: MacOSCredentialService.swift:29-33. Google: GoogleUsageService.swift:183, 244-246. Grep for oauth/token, auth.x.ai and grant_type in AgentUsage/Services on fix/release-1-0-low finds nothing. Needs PR #189. |
| Requests that identify as the provider's own client | Claude and Codex send `AgentUsage/1.0` and no client headers (ClaudeAPIService.performRequest; CodexUsageService.fetchResetCreditsDetails, covered by CodexUsageServiceTests.resetCreditsDetailsIdentifiesAsThisApp). Grok sends only `AgentUsage/1.0` too (GrokUsageService.fetchJSON, covered by GrokUsageServiceTests.fetchSnapshotSendsCreditsQueryAndIdentifiesAsThisApp). Antigravity, the only provider that needs its client's identity (GoogleUsageService), is commented out and unshipped. |
| Logs: only tokens, models, timestamps and session or effort metadata; no text stored or sent | The parsers decode whole log records, conversation content included, and keep only selected fields. Claude: TokenUsageService.swift:413-465 (also keeps sessionId, message id, requestId, effort and the fast-mode flag). Codex: CodexLogSource.swift:21-34. Grok: GrokLogSource.swift:146-210, 261-274, 309-314, 359. Effort summaries sync in the ledger. |
| Tokens go only to the provider's own servers | Claude: ClaudeAPIService.swift:127, 186 (api.anthropic.com). Codex: CodexUsageService.swift:164-168, 618-624 (chatgpt.com). Grok: Constants.swift:104-106; GrokUsageService.swift:239-240 (grok.com, x.ai). Google: GoogleUsageService.swift:309 (googleapis.com) |
| Usage figures sync to private iCloud, with no credentials | UsageSyncService.swift:766-767 (privateCloudDatabase), :261-282, :439-446. UsageData.swift:805-822. DeviceUsageLedger.swift:74-88. AGENTS.md says credentials are never mirrored. KeychainHelper.swift:59-76 deletes the legacy iCloud copy. |
| Anonymous analytics: PostHog EU, a few events, no tokens/paths/accounts/usage, no identity or geo-IP, user toggle | Analytics.swift:4-9 (scope), :37-53 (EU host, identifiedOnly, disableGeoIp, no lifecycle, screen views or swizzling), :33-36 (Release only, not under XCTest, token required). Events: Analytics.swift:11-18; every `Analytics.capture` call passes only platform, provider, setting name and value, onboarding skipped/rerun, Wrapped year, or Live Activity provider and automatic. Toggle: GeneralSettingsPane.swift:51, SettingsView+iOS.swift:143. Privacy manifest: PrivacyInfo.xcprivacy:13, 25. |
| Public price list from GitHub, no user data | TokenUsage.swift:312, 451-455 (bearerToken nil; macOS only). Environment overrides: LITELLM_PROXY_URL with a LITELLM_API_KEY or LITELLM_MASTER_KEY bearer token, and LITELLM_MODEL_COST_MAP_URL (TokenUsage.swift:443-447, 538-557). True for a default install; consider removing these overrides from the App Store build. |
| iOS and widgets never contact providers; private iCloud only, plus a sync receipt | All provider services are `#if os(macOS)`: ClaudeAPIService.swift:93, 708-710; CodexUsageService.swift:8; GrokUsageService.swift:8; GoogleUsageService.swift:1. The iOS UsageViewModel has no credential dependency (UsageViewModel.swift:682-718; DependencyContainer.swift:111-118). iOS writes an acknowledgement receipt (UsageViewModel.swift:1621 in the iOS block at 1568-1697; UsageSyncService.acknowledge :309-340) and creates a snapshot subscription (UsageViewModel.swift:1690). Widgets read the App Group cache and the private CloudKit snapshot (TimelineProvider.swift:50-80). |
| Claude: Keychain item and endpoints | Constants.swift:64-66, 153-156. MacOSCredentialService.swift:47-54. ClaudeAPIService.swift:124-134, 181-204 |
| Codex: file and endpoints | Constants.swift:81, 89, 230-242 ($CODEX_HOME, then ~/.codex, then ~/.config/codex). CodexUsageService.swift:161-192, 587-643 |
| Grok: file and endpoints | Constants.swift:104-106, 249-252. GrokUsageService.swift:199-234, 239-291 |
| Antigravity: Keychain or database, and endpoint | Constants.swift:24-26. GoogleUsageService.swift:31-113, 265-283 |
| Keychain prompt, used only to read the token | MacOSCredentialService.swift:40-43 (relies on the macOS allow prompt). The prompt text is unverified (confirm item 7). |
| Sandboxed; Full Disk Access or home folder; app only opens the pane | AgentUsage.entitlements:5-26 (app-sandbox, files.user-selected.read-only). SandboxFolderAccessService.swift:15-22, 87-138. Choose Home Folder… and the quit-and-reopen copy: DataAccessOnboardingView.swift:198, 214-215; DataAccessSettingsPane.swift:50-51 |
| Settings > Tracking turns providers off (at least one stays on): not read, fetched or synced | SettingsPane.swift:22-28 (panes: General, Menu Bar, Tracking, Notifications, Sync, Data Access; `.providers` is titled "Tracking"). ProviderSettingsPane.swift:19, 22-23, 27-29, 50. UsageViewModel.swift:1425-1426 (Claude), :1951-1960 (others), :1899 (sync filter). DependencyContainer.swift:49-54 and TokenUsageService.swift:187-188 (logs) |
| Settings > Sync > Revoke Sync | SyncSettingsPane.swift:22-72 |
| Privacy policy in the app | Constants.privacyPolicyURL; iOS Settings > About (SettingsView+iOS.swift), Mac About panel credits (AppDelegate.aboutPanelCredits), Pro paywall footer (ProPaywallView.swift) |
| Not affiliated | Constants.swift:39-44 (the disclaimer names the providers; wording pending legal sign-off) |
| Without tools: no AI provider contacted | Claude throws without a credential. Codex returns nil (CodexUsageService.swift:105-108). Grok returns nil (GrokUsageService.swift:88-91). Google returns nil (GoogleUsageService.swift:243). The on-screen result is unverified (confirm item 6). |
