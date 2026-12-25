# AGENTS.md

Guidance for coding agents working in this repository. This file covers what you
cannot infer by reading the code — everything else, read the code.

AgentUsage is a multi-platform SwiftUI app (macOS menu bar + iOS/iPadOS
dashboard + widgets) that monitors usage across several AI coding CLIs.

## Layout

This is a monorepo. The Xcode project and everything it builds (app, widgets,
tests, `AgentUsageKit`, `Config/`, `Design/`, `.swiftlint.yml`) live in
`apps/apple/`. Source paths below are relative to `apps/apple/`; the build
commands run from the repository root.

## Design system

There is no design document; the code is the source of truth. The palette lives
in `AgentUsageKit/Sources/AgentUsageKit/Design/AgentUsageColors.swift` (aliased
in `Utilities/Constants.swift`), not `Assets.xcassets`.

## Build

`AgentUsage` is one destination-aware scheme for macOS, iOS, and iPadOS.
The simulator destination strings that are actually used:

```bash
xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage -configuration Debug build
xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage test

xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M3)' build
```

## Commits and pull requests

- Conventional Commits: `type(scope): imperative summary`, lower-case, no trailing period.
  Types in use: `feat`, `fix`, `refactor`, `test`, `docs`, `build`, `ci`, `chore`.
- Scope is optional; use it when a change is confined to one area: `ios`, `macos`,
  `kit`, `widgets`, `notifications`.
- Mark breaking changes with `!` after the type/scope and a `BREAKING CHANGE:` footer.
- PRs land as merge commits; squash merging is not used, so keep each commit clean.
- For a user-visible change, add an imperative bullet under `## [Unreleased]` in `CHANGELOG.md`.

## Releasing a version

After both platforms are submitted to App Review:

1. In `CHANGELOG.md`, move `## [Unreleased]` into `## [X.Y.Z] - <date>` and add the
   `[X.Y.Z]` compare link. Commit this as `docs: release X.Y.Z in the changelog`.
2. Tag the commit the submitted build was made from, not the changelog commit:
   `git tag -a vX.Y.Z <commit> -m "AgentUsage X.Y.Z (build N)"`. Push the tag.
   Pushing a `v*` tag starts the Production workflow on Xcode Cloud: a new build goes to the
   external TestFlight group, and that uses a Beta App Review submission.
3. Create the GitHub release "AgentUsage X.Y.Z" on that tag, marked latest. It starts with one
   line naming the build number and the submission date, then a short "What's new" list in
   plain language, then a link to the changelog.

The App Store listing text lives in `apps/apple/AppStore/Listing/iOS` and `macOS`, in the layout
`asc metadata pull --no-media` writes. Edit it there, then run
`asc metadata push <app-id> <folder> --platform IOS|MAC_OS --dry-run` and read the plan before
pushing for real. The name, subtitle and privacy links are shared by both platforms, so change
them in both folders. A `null` field is cleared on push. Never pass `--sync-screenshots`: the
screenshots are only in App Store Connect, so it would delete all of them. A live version accepts
only promotional text; everything else needs a new version.

`asc versions submit` refuses a version that is already in a draft review submission, for
example after the first in-app purchase was added for review on the website. Then submit the
draft with `asc api PATCH /v1/reviewSubmissions/<id>` and `{"attributes":{"submitted":true}}`.

After a rejection, the submission stays `UNRESOLVED_ISSUES` and `asc versions submit` refuses
the version. Resubmitting the submission directly fails with HTTP 409 ("Version is not ready").
First mark the rejected item resolved with `asc api PATCH /v1/reviewSubmissionItems/<item-id>`
and `{"attributes":{"resolved":true}}` (item ids come from `/v1/reviewSubmissions/<id>/items`).
Then patch the submission with `submitted: true`. This keeps the same submission and Apple's
message thread. The API does not return App Review's rejection messages, so read them in App
Store Connect.

The app is sold only in territories where every shipped provider is supported: if one provider
is unsupported there, remove the whole territory with `asc availability set --no-available`.
Re-check availability whenever a provider is enabled.

## Multi-provider architecture

The app is not Claude-only. Usage is collected per provider through two seams:

- `AgentUsageKit/Sources/AgentUsageKit/Models/Provider.swift` — `Provider` enum
  (`claude`, `codex`, `openCode`, `openCodeGo`, `grok`, `antigravity`). Each carries a `Capability` set
  (`.rateWindows` for live quota windows, `.tokenCost` for token/cost from local
  logs), a `pricingProviderKey` ("anthropic" / "openai" / "xai"), and a `family` rollup.
  Check capabilities before assuming a provider surfaces a given kind of data.
- `AgentUsage/Shared/Protocols/UsageLogSource.swift` — `protocol UsageLogSource: Actor`,
  which normalizes each CLI's local logs into `ProviderUsageEntry` (provider,
  model, tokens, `dedupKey`, optional `precomputedCostUSD`, `fastMode`).
- `AgentUsage/Shared/Protocols/APIServiceProtocol.swift:24` —
  `ProviderUsageServiceProtocol` for live quota snapshots fetched from a provider's API.
- `AgentUsage/DependencyContainer.swift` wires the concrete implementations.
  Start here when adding a provider.

A subsystem that is easy to miss: provider outage tracking (`OutageIncident`).

## Gotchas

These are non-obvious and have caused wrong changes before.

**OpenCode is deliberately disabled.** `DependencyContainer.swift:46` and `:87`
have `OpenCodeLogSource()` and `.openCodeGo: OpenCodeGoLocalUsageService()`
commented out — "OpenCode usage is currently unreliable". Tests exist for code
paths the app does not wire up. Uncommenting these reverts a deliberate
decision; don't do it to make a provider "work".

**Credentials come from the Keychain, not the filesystem.**
`macOS/Services/MacOSCredentialService.swift` shells out to `/usr/bin/security`
to read Claude Code's Keychain entry, which is why the App Sandbox doesn't block
it and why no folder grant is needed for auth.

**The app never renews Claude's login or poses as Claude Code to get its banked resets; an
opt-in script has Claude Code do both.**
`ClaudeLoginRenewalService` runs `renew-claude.applescript` from the app's
Application Scripts folder through `NSUserAppleScriptTask`. The user drags the file
in, because App Review has rejected apps that write scripts there. It must stay an
AppleScript: a file dragged out of a sandboxed app is quarantined, and macOS refuses
to run a shell script with that mark. Its text lives in Swift because Xcode compiles
`.applescript` resources. Stopping Claude Code while it renews can sign the user out,
so never add a timeout or cancel, keep the `lockf` in the script (it stops a second run
even after the app quits), and keep one automatic try per lapse. The renewal must stay
`claude -p /usage`, which waits until the new login is saved: `claude update` and
`claude auth status` can quit first when Anthropic is slow to answer (seen from 7 and 10
seconds on 2.1.357), and the next `claude` command then signs the user out. Changing
the script's text makes every user set it up again.
Anthropic gives banked limit resets only to Claude Code, and only its interactive usage
screen asks for them: `-p /usage` leaves them out and hides them for about a minute. So the
script's `findResets` opens that screen, waits for the answer in `~/.claude.json`, passes the
app only the resets, and closes it. Run it only while the login is far from expiring, because
closing it stops Claude Code. The Mac can still sleep past that, so keep the wait for
`~/.claude/.oauth_refresh.lock`, which Claude Code holds until a renewed login is saved, and
never put a time limit on it. Never have it press a key, which could use a reset; that is why
it starts in a folder the user already trusts instead of answering the trust question. Keep
Remote Control off in it, or every check connects the Mac to the user's Claude account.
Several Macs overwrite one shared record, so a report carries `checkedAt`: iPhone keeps the
newest one for a day, a count of 0 means none are left, and nothing means that Mac does not know.
Resets typed in by hand on a Mac are the fallback and carry `enteredAt` instead: iPhone keeps the
list changed last, from whichever Mac. A report replaces it, because it knows which resets were used;
once that is a day old, the list returns when its Mac shares again.

**Reading CLI logs does need a folder grant.**
`macOS/Services/SandboxFolderAccessService.swift` resolves security-scoped
bookmarks for `~/.claude`, `~/.codex`, `~/.local/share/opencode`, and `~/.grok` at launch and
holds them for the process lifetime; the
user grants these paths in Settings → Local Data Access. Under the sandbox,
`NSHomeDirectory()` returns the container — use
`Constants.realHomeDirectory`, which resolves the true home via
`getpwuid(getuid())` (`Constants.swift:133`).

**Cursor was removed, not disabled.** Cursor became Grok Build on 30 November
2026, so `Provider.cursor` and `CursorUsageService` were deleted. Older builds
may have stored `"cursor"` snapshots: the widget payload and
`UsageSnapshotStore` decode through `LossyArray`, which drops them instead of
failing the whole cache. Keep those decoders lossy.

**Grok subscription windows come from Grok Build's billing API.** `Provider.grok`
is `.rateWindows` and `.tokenCost`. Live quota is `GET`
`https://cli-chat-proxy.grok.com/v1/billing?format=credits` with the session
token in `~/.grok/auth.json` — the same JSON Grok Build `/usage` uses, not a
grok.com HTML scrape. Grok Build still does not log billable input/output
tokens; `GrokLogSource` estimates spend from the per-turn context-fill curve in
`updates.jsonl`.

**The SwiftData store is pinned to the App Group.** `AgentUsageApp.swift:66`
passes `ModelConfiguration(groupContainer: .identifier(Constants.appGroupIdentifier))`
explicitly, with an in-memory fallback when `isRunningTests`. Dropping the
`groupContainer:` argument silently moves the store and orphans existing data.

**Live Activities start in the foreground.** Auto-pin at limit calls
`Activity.request` only while the iOS scene is active. Background refresh may
update an existing activity but cannot start one (`pushType` remains `nil`). Do
not add ActivityKit push or a grok.com scrape to make pocket auto-start "work".
Reset alerts are local `UNTimeIntervalNotificationTrigger`s armed from
`resetsAt`. Waiting-room activities are only for short rate windows (≤ 8 hours
remaining); weekly/monthly limits stay on notifications and widgets.

**iOS never fetches provider usage directly.** It consumes snapshots the Mac
publishes over CloudKit
(`AgentUsageKit/Sources/AgentUsageKit/Services/UsageSyncService.swift`).
The iOS view model has no provider credential or API dependencies, and Claude
provider requests compile only on macOS. Never mirror provider credentials into
iCloud Keychain; iOS needs only the published usage snapshots.

**Several Macs can publish to Continuity Sync.** All Macs are assumed to use the
same provider accounts, so the quota snapshot stays one last-writer-wins
`latest` record. Local token and cost usage is per machine: each Mac also writes
a `DeviceUsageLedger` record (`device-<id>`, id stored under
`continuityDeviceID` in defaults), and `UsageViewModel.providerDetail(for:)`
combines or filters ledgers according to the "Usage from" picker
(`usageSource`). Ledgers carry 30 days of per-provider token and cost totals
plus effort summaries; effort session counts add up across Macs, and
`effortSummary(for:period:)` follows the same source once any other Mac has
published. A new CloudKit record type or field must be deployed
from the Development to the Production schema in CloudKit Console before a
TestFlight or App Store build uses it.
Each ledger also carries the publishing Mac's `featureLevel`
(`ContinuityFeature` in `DeviceUsageLedger.swift`; missing decodes as 0). When a
Mac starts publishing data an iPhone or iPad feature needs, raise
`ContinuityFeature.currentLevel` and that feature's `requiredLevel`, so iOS
points at the Mac to update beside that feature only, never app-wide.

**New types are MainActor-isolated by default** —
`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` is set project-wide. Mark types
`nonisolated` when they need to cross actor boundaries.

**Sparkle is dormant and unlinked.** There are zero Sparkle references in
`AgentUsage.xcodeproj`. The complete implementation remains inside an outer
comment in `UpdaterController.swift`, and its app wiring, settings UI, debug
action, and update banners are commented at their former call sites. The
`SUFeedURL`, `SUPublicEDKey`, `SUEnableAutomaticChecks`, and
`SUScheduledCheckInterval` entries remain XML-commented in `AgentUsage/Info.plist`.
Restore these pieces only for a separate direct-distribution build; App Store and
TestFlight builds must continue using Apple's update path.

**The GitHub Actions workflows cannot trigger.** `.github/workflows/release.yml`
and `pages.yml` contain zero non-comment lines, and a fully commented file
registers no workflow. They and `.github/actions` and `.github/scripts` are the
remains of the Sparkle release pipeline (GitHub Release, appcast, `gh-pages`),
kept for a future direct-distribution build. Signing and notarisation were
removed from it because Xcode Cloud now notarises; `release.yml` still references
the deleted steps and must be rewritten to start from the notarised zip before
it is re-enabled. CI, archiving, and distribution run on Xcode
Cloud, configured in App Store Connect: PR Validation (pull requests to `main`; turned
off since 24 December 2026, so no tests run on pull requests), Main → App Store Connect
(pushes to `main`; builds can go to TestFlight and App Review, and a post-action delivers
each one to the Internal group), and Production (`v*` tags:
external TestFlight group on both platforms, plus a Notarize post-action on the
macOS archive; download the notarised app from the build's Artifacts). External
testing lives only on Production so that ordinary merges don't spend Beta App
Review submissions.

**Version lives only in `Config/Version.xcconfig`**, wired as the project-level
base configuration for Debug and Release, so every target inherits
`MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`. Adding either to a target's
build settings overrides the xcconfig — never do that. Bump by hand.

**The PostHog token is a build secret.** `Version.xcconfig` ends with
`#include? "Secrets.xcconfig"`, a gitignored file that sets `POSTHOG_PROJECT_TOKEN`
(read through the `PostHogProjectToken` Info.plist key). Xcode Cloud writes it from the
`POSTHOG_PROJECT_TOKEN` secret in `ci_scripts/ci_post_clone.sh`. Never commit the token or
set it in `project.xcproj`; a target build setting would also override the xcconfig. With
no token, Release builds send no analytics.

**Shipping macOS builds are a menu bar agent; Debug is not.** Release sets
`INFOPLIST_KEY_LSUIElement[sdk=macosx*] = YES` so archived/TestFlight builds stay
out of the Dock. Debug and DebugCloud leave it `NO` so Xcode Cloud and local
XCTest can launch the test host. Putting `LSUIElement` back in
`AgentUsage/Info.plist` wins over the generated key and, together with
restricted DebugCloud entitlements, brings back `Runningboard error 5`
(`Could not launch “AgentUsageTests”`). Xcode Cloud does not embed a Mac
development profile for Keychain Sharing or iCloud on the test host — the shared
scheme’s Test action uses the `DebugCloud` configuration, whose macOS
entitlements are `AgentUsage/AgentUsage-Debug.entitlements` (no
`keychain-access-groups` or iCloud). The name must keep a `Debug` prefix so
Swift packages still emit Debug modules; a name like `CloudTest` builds
`AgentUsageKit` as Release and tests fail with `Unable to resolve Swift module
dependency`. Debug local runs keep `AgentUsage/AgentUsage.entitlements` so
CloudKit continuity still works. Release uses the same full file. Do not add
Keychain Sharing or iCloud to the DebugCloud entitlements file. Xcode Cloud
test actions must use scheme settings (or explicitly select `DebugCloud`).

**The shared scheme’s default test plan is unit tests only**
(`AgentUsage.xctestplan`). Xcode Cloud “Use Scheme Settings” follows that plan,
and so does PR Validation if it is turned back on. UI tests live in
`AgentUsageUI.xctestplan` — run them locally (and optionally point the
iOS Cloud test action at that plan). A menu bar extra is not a reliable Cloud
macOS UI destination. Much of the unit suite is `#if os(macOS)` (credentials,
Codex/OpenCode log sources). While PR Validation is off nothing else runs the tests, so run
`xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage test` locally
before merging macOS changes.
