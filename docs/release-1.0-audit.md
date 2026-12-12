# AgentUsage 1.0 App Store Readiness Audit

Paths are relative to `apps/apple/`.

## Verdict

**Not ready to submit yet.** One blocker stops submission: there is no privacy policy anywhere. Three high-severity bugs should also be fixed before 1.0:

- The Codex refresh flow signs users out of the Codex CLI.
- The incremental Claude import loses records.
- Strict decoding of synced data means a future provider or window type would break every 1.0 iPhone, iPad and widget, and those clients can't be patched after release.

Builds are healthy:

- **macOS and iOS Debug builds:** 0 warnings, 0 errors.
- **macOS tests:** 536 of 572 pass. The other 36 are iOS-only and didn't run.
- **iOS simulator tests:** 562 of 563 pass. The one that didn't run is macOS-only.

The 1.0 version bump has not been made yet.

## Blockers

- **No privacy policy URL in the app or on the marketing site.** `AgentUsage/iOS/Views/SettingsView+iOS.swift:145` and `AgentUsage/macOS/AppDelegate.swift:260` link only to GitHub, and `apps/web` has no `/privacy` page. App Store Connect requires the URL, and Guideline 5.1.1(i) asks for an in-app link.
  - Fix: publish `/privacy` on `apps/web` and set the URL in App Store Connect for both platforms. Add a "Privacy Policy" link in iOS Settings > About and in the Mac About panel.

## High

- **Codex token refresh uses up the Codex CLI's single-use refresh token and throws away the rotated one.** `AgentUsage/Services/CodexUsageService.swift:179` (fetch on 401 at :122-139). The user is silently signed out of `codex`, and AgentUsage then hits `.sessionExpired` on every poll.
  - Fix: don't refresh. On a 401, show "Run `codex` to refresh" (as Claude does) and let the CLI own renewal.
- **The incremental Claude import drops the first new JSONL line after every refresh.** `AgentUsage/Services/TokenUsageService.swift:276`, with the offset stored at :244/:254 and the line dropped at :353-356. The stored offset is always at a record boundary, so `skippingFirstLine` throws away a complete record. Tokens and cost are undercounted on Today, 30 Days, Wrapped and the synced ledger. No test covers this path.
  - Fix: skip the first line only when the byte at `offset-1` is not `\n`. Better: store the offset just past the last newline consumed, and never skip a line.
- **Synced payloads decode unknown enum values strictly, so a newer Mac would break 1.0 iPhones, iPads, widgets and other Macs.** `AgentUsageKit/Sources/AgentUsageKit/Models/UsageData.swift:857`, plus :236 and :247, `DeviceUsageLedger.swift:111` and `EffortUsage.swift:100`. `UsageSyncService.swift:628/733` decodes the whole array in one call. If a later version adds a `Provider` or `UsageWindowType` case, `fetchLatest()` returns nil and every provider's data disappears for clients that haven't updated.
  - Fix: before 1.0, make decoding lenient. Use `try?` with a fallback to `.custom` or nil, decode arrays element by element and skip entries that fail, and add a test with an unknown provider and window type.

## Medium

- **Grok never appears in the menu bar by default.** `AgentUsage/macOS/ViewModels/MenuBarSettingsManager.swift:85` pins `grok.monthly`, but the service emits `grokWeekly`. `extraUsageCapResetsAt` (`Views/ProviderStatusRows.swift:120`) has the same mismatch.
  - Fix: default the pin to `grokWeekly`, and fall back to `windows.first`.
- **Codex and Grok sessions put their whole lifetime cost on the last active day.** `AgentUsage/Services/CodexLogSource.swift:362` and `GrokLogSource.swift:278`, bucketed in `TokenUsageService.swift:106-120`.
  - Fix: emit per-turn deltas with their own timestamps. At minimum, document the behaviour and keep these entries out of Today and Yesterday.
- **A failed LiteLLM pricing refresh is retried once per imported file, with no backoff.** `AgentUsage/Services/TokenUsageRepository.swift:383`, and `Models/TokenUsage.swift:377-395`. On networks that drop packets, the import can stall for a long time.
  - Fix: record the time of the last attempt and skip retries for about 15 minutes. Call it once per refresh, not once per file.
- **Actor reentrancy lets one save's failure be reported as another's.** `AgentUsageKit/.../UsageSyncService.swift:513`: the shared `sendFailure` flag is reset and read across an `await`. `baseRecord` (:802) also hands out the cached CKRecord for in-place mutation.
  - Fix: track failures per record ID, and copy the record in `baseRecord`.
- **iPhone and iPad can wake each other in an acknowledgement loop.** `AgentUsage/ViewModels/UsageViewModel.swift:1599` re-acknowledges the same snapshot on every refresh, and each push triggers `refresh(force:)` (`iOS/iOSAppDelegate.swift:49`). APNs throttling is the only limit. It costs battery and CloudKit quota, and it also drives the widget reloads listed under Low.
  - Fix: store the last acknowledged `syncGeneration` and skip acknowledging when it hasn't changed.
- **Dismissed or stopped Live Activities come back after a relaunch.** `AgentUsage/iOS/Services/LiveActivityManager.swift:162`: `dismissedResetsAt` is kept only in memory.
  - Fix: persist it in UserDefaults and prune entries whose reset has passed.
- **The widget shows usage again after the user taps Disconnect on iOS.** `AgentUsageWidgets/TimelineProvider.swift:20` fetches `latest` and saves it back to the App Group. The revoked flag is in standard defaults, which the extension can't read.
  - Fix: mirror the flag into the App Group, and return `[]` when it's set.
- **The iOS app shows only empty states without a paired Mac, so it is exposed to App Review Guidelines 2.1 and 4.2.** `AgentUsage/Shared/Views/UsageDashboardView.swift:404`, and `SpendView.swift:49`.
  - Fix: add App Review notes and a screen recording of the Mac-to-iPhone flow. Optionally add a clearly labelled demo mode.
- **The Mac window and popover can spin on "Loading…" forever.** `AgentUsage/Shared/Views/UsageDashboardView.swift:394`, and `MenuBarView.swift:150`. This happens when Claude is off and no other provider returns data.
  - Fix: show the per-provider errors, or a "No providers connected" state with a link to Settings.
- **The test host calls live provider APIs with the developer's real credentials.** `AgentUsage/Views/MenuBarIconView.swift:198` has an unguarded `.task { initializeIfNeeded() }`. It uses up the developer's quota on every local test run.
  - Fix: remove the `.task`, or move the `isRunningTests` guard into `UsageViewModel.initializeIfNeeded`.

## Low

- **Grok and Cursor refresh flows also use the owning tool's refresh token.** `AgentUsage/Services/GrokUsageService.swift:199`, and `CursorUsageService.swift:388-442`. Grok also hits the token endpoint on every poll while its stored token is expired. Whether this signs users out depends on xAI or Cursor rotating refresh tokens, which is unconfirmed.
  - Fix: read the access token only. At minimum, cache the refreshed access token between polls.
- **A Claude 429 with no usable Retry-After header is retried immediately, twice.** `AgentUsage/Services/ClaudeAPIService.swift:56`.
  - Fix: treat `.rateLimited(nil)` as non-retryable, or parse HTTP-date values.
- **`security` subprocess output is read only after `waitUntilExit()`.** `AgentUsage/macOS/Services/MacOSCredentialService.swift:63/76`, and the same pattern in `CursorUsageService.swift:197-205` and `GoogleUsageService.swift:104/109`. Output larger than the pipe buffer would deadlock, and a waiting call blocks a cooperative-pool thread.
  - Fix: read stdout before waiting, or use a termination handler.
- **The Data Access status says "Full Disk Access enabled" for users who only granted the home folder.** `AgentUsage/macOS/Services/SandboxFolderAccessService.swift:137`.
  - Fix: check `hasHomeFolderAccess` first in `statusText`, or probe a path outside the home folder.
- **The Launch at Login toggle can show a stale state.** `AgentUsage/macOS/Services/LaunchAtLoginService.swift:26` reads the status once and swallows errors.
  - Fix: re-read `SMAppService.mainApp.status` when the pane appears and when the app becomes active.
- **LiteLLM price lookup order changes on every launch.** `AgentUsage/Models/TokenUsage.swift:512` uses `Array(Set(keys))`.
  - Fix: remove duplicates while keeping order, with `provider/model` first.
- **One unreadable `.jsonl` file aborts the whole Claude import.** `AgentUsage/Services/TokenUsageService.swift:196`. `findJSONLFiles` (:692-698) also never checks `isRegularFile`.
  - Fix: catch errors per file, and filter on `isRegularFile`.
- **A full backfill holds every parsed entry in memory, and a full reprice fetches all rows at once.** `AgentUsage/Services/TokenUsageService.swift:192`, and `TokenUsageRepository.swift:317`.
  - Fix: import file by file, reprice with `enumerate(batchSize:)`, and add a byte prefilter before JSON decoding.
- **The V2 SwiftData schema uses the live `@Model` classes.** `AgentUsage/Models/TokenLogEntry.swift:172`. The next model change would make migration fail, and the app would silently fall back to an in-memory store (`AgentUsageApp.swift:77-93`), losing history that can't be rebuilt.
  - Fix: freeze V2 as snapshot types before 1.0, and consider telling the user when the store falls back to memory.
- **Gemini rewinds and removed messages remove billed usage.** `AgentUsage/Services/GeminiLogSource.swift:88`.
  - Fix: keep removed messages for usage counting, and apply rewinds only to conversation display.
- **`fetchLatest` falls back to a legacy default-zone `latest` record that nothing writes or deletes.** `AgentUsageKit/.../UsageSyncService.swift:301`.
  - Fix: remove the fallback, or delete the record once in `revokeAll()`.
- **Reset alerts are armed for one-time credits and windows with no reset date.** `AgentUsageKit/.../Models/UsageWaitingRoom.swift:76`.
  - Fix: add `guard !window.isOneTime, window.hasResetDate`, plus a test.
- **Ledger day keys use `Calendar.current`.** `AgentUsageKit/.../Models/DeviceUsageLedger.swift:172`. Devices on non-Gregorian calendars misplace spend.
  - Fix: use `Calendar(identifier: .gregorian)` in both `dayKey` and `dayOffset`.
- **The silent-push handler always reports `.newData` and has no time limit.** `AgentUsage/iOS/iOSAppDelegate.swift:49`.
  - Fix: map the refresh outcome to the result, and add a deadline of about 25 seconds.
- **Widget timelines reload on every sync, even when nothing changed.** `AgentUsage/ViewModels/UsageViewModel.swift:1651`, and `Shared/Services/WidgetDataManager.swift:26`. The acknowledgement loop listed under Medium makes this worse.
  - Fix: skip the reload when `fetchedAt` and `syncGeneration` haven't changed.
- **The widget configuration query crashes if two windows share an ID.** `AgentUsageWidgets/AppIntent.swift:100` uses `Dictionary(uniqueKeysWithValues:)`.
  - Fix: use `uniquingKeysWith: { first, _ in first }`.
- **The widget gallery preview shows "No usage data" instead of a sample.** `AgentUsageWidgets/TimelineProvider.swift:71`.
  - Fix: when `context.isPreview` is true and the cache is empty, return a sample entry that ships in Release.
- **The "Resets in" timer counts up after the reset time passes.** `AgentUsageWidgets/Views/WidgetUsageComponents.swift:98`.
  - Fix: use `Text(timerInterval:countsDown: true)`.
- **The Large single-provider widget layout clips when a provider publishes many windows.** `AgentUsageWidgets/Views/LargeWidgetView.swift:92`.
  - Fix: cap the rows with `.prefix(n)`, or add a `ViewThatFits` fallback.
- **The Mac Spend footer says "Usage from" also applies to Year in review, but Mac Wrapped always shows this Mac's data.** `AgentUsage/Shared/Views/SpendView.swift:144`.
  - Fix: correct the copy, or make Mac Wrapped follow the selected source.
- **The shipped not-affiliated disclaimer is still marked as needing legal sign-off.** `AgentUsage/Utilities/Constants.swift:40`. The share card heading "Claude Wrapped" (`WrappedShareCard.swift:52`) leads with another company's mark, which is a Guideline 5.2.1 risk.
  - Fix: get the wording approved and remove the comment. Consider renaming the share card heading.
- **The Continuity link animation redraws at 30 fps even when idle or with Reduce Motion on.** `AgentUsage/Shared/Views/AppConnectionStatusView.swift:248`.
  - Fix: pass `paused: !isActive || reduceMotion`.
- **The copyright string still says 2025.** `AgentUsage.xcodeproj/project.xcproj:146`.
  - Fix: update the year in that same build setting.
- **An unused widget entitlements file doesn't match the one that is actually signed.** `AgentUsageWidgets/AgentUsageWidgets.entitlements:1`.
  - Fix: delete it, so `AgentUsageWidgetsExtension.entitlements` is the only one.
- **The version is still 0.33.0 (build 83).** `Config/Version.xcconfig:4`.
  - Fix: set `MARKETING_VERSION = 1.0.0` and increase `CURRENT_PROJECT_VERSION`, only in this file.
- **SwiftLint reports 32 errors and 166 warnings.** `.swiftlint.yml`. All are style or size rules, and every force unwrap in app code was checked and is safe. Lint isn't wired into any build, so nothing is needed for 1.0.

## Checked and clean

- **Credentials and logging:** the Claude Keychain read never writes. No tokens are logged, and the raw response dumps are DEBUG-only.
- **Sandbox bookmarks:** resolving and holding them behaves as intended.
- **Debug-only code:** the debug UI, previews, fixtures and `--show-onboarding` are all inside `#if DEBUG`, and every DEBUG-only symbol is referenced only from DEBUG blocks.
- **Disabled features:** Sparkle and OpenCode are disabled exactly as AGENTS.md documents.
- **SwiftData:** the store is still pinned to the App Group.
- **Log parsing:** Codex fork/revert subtraction, daily bucketing and Gemini format ordering are correct.
- **AgentUsageKit Sources:** no `try!`, `fatalError`, force unwraps or TODOs.
- **Sync:** older payloads decode in newer builds. The CKSyncEngine conflict handling, pagination cap and revoke paths were reviewed.
- **Background work and Live Activities:**
  - The BGTask identifier matches the Info.plist.
  - The `fetch` and `remote-notification` background modes are both justified.
  - `NSSupportsLiveActivities` is present, and Live Activities start only in the foreground.
- **Notifications:** the permission flow and threshold de-duplication are sound.
- **Widgets:**
  - Every family has an empty state, and the timeline reload policy is sensible.
  - CKSyncEngine is disabled in the extension.
  - Expired Live Activities move to "Awaiting refresh" via `staleDate`.
- **Accessibility:** icon-only controls have labels.
- **Onboarding:** the Mac onboarding can't get stuck.
- **Identifiers:** bundle IDs, App Group and iCloud container are consistent everywhere.
- **Info.plist:** `ITSAppUsesNonExemptEncryption=false`. The iPad supports all orientations, and the category is set.
- **Build settings:**
  - Deployment targets are consistent (iOS 18 / macOS 15).
  - Release has no DEBUG define or testability, and hardened runtime is on.
  - Nothing outside `Version.xcconfig` overrides the version.
- **Privacy manifests:** the required-reason API declarations match the code. There are no analytics SDKs, consistent with empty collected-data types.
- **macOS sandbox:** no temporary-exception entitlements.
- **App icon:** configured for both iOS and macOS.

## Not covered

- **Release-configuration builds:** not run (a hook blocks `xcodebuild` from Bash). Run both Release `xcodebuild` commands yourself before archiving.
- **CloudKit Production schema:** not checked. `UsageSnapshot`, `ContinuityReceipt` and `DeviceUsageLedger` and their fields must be deployed in CloudKit Console.
- **Developer portal and App Store Connect:** provisioning profiles, capabilities and App ID Data Protection were not checked.
- **CKSyncEngine:** its behaviour on account change and on failed saves was taken from memory, not checked against the docs.
- **Widget timeout:** not verified whether `CKDatabase.records(for:)` honours cancellation, which affects the 8-second timeout in `TimelineProvider.swift:46-63`.
- **Silent pushes:** not verified at runtime whether CloudKit suppresses the push to the device that made the change.
- **Not reviewed in depth:**
  - `CursorUsageService` response mapping (lines 584-900)
  - `UsageHistoryView` chart internals
  - the first 100 lines of `DataAccessOnboardingView`
  - the macOS paths of `UsageViewModel`
  - the `AgentUsageKit` `UsagePeriod` definitions and the Codex/OpenAI fallback pricing table
  - `AgentUsageWidgetsExtension.xcscheme`
  - the xcstrings catalog contents
  - the macOS and iOS settings panes beyond the cited lines
- **Not profiled:** widget memory use.
- **Possible App Review discussion points, not filed because they are deliberate:**
  - reading other apps' Keychain items through `/usr/bin/security`
  - client impersonation: none left in 1.0. The `claude-cli/<version>` User-Agent and the Codex and Grok client headers were removed on 12 December 2026. Antigravity, which only answers to its own client identity, is commented out and unshipped
- **Out-of-date docs:** AGENTS.md's provider list (gemini and antigravity are missing) and its DependencyContainer line numbers.
