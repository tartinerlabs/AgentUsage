# Changelog

All notable changes to AgentUsage will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Keep Claude limits updated on the Mac when only the Claude desktop app is in use: an optional setting under Settings › Tracking has Claude Code renew its login, through a script you add once
- Show Claude's banked limit resets and when they expire again, on the Mac, iPhone and iPad: with Keep Claude Limits Updated on, the Mac app has Claude Code look them up every few hours. Without it, you can add the expiry date and time yourself on Claude's page on the Mac, and iPhone and iPad show it too
- Show under the expiry of a banked Codex reset, or of a Claude one that Claude Code reported, how much of the weekly limit you will have used by then, or that you will run out first, on the Mac, iPhone and iPad
- Say on Claude's page on iPhone and iPad when Agent Usage on the Mac needs an update to share banked limit resets
- Choose where alerts start for each limit, from 25%, 50% or 75%, only at the limit, or off, on the Mac and separately on iPhone and iPad
- Use the iPad menu bar and keyboard to refresh (⌘R) and open Usage, Spend, Settings (⌘1 to ⌘3) or a provider's page
- Refresh from a button on iPad, and by pulling down on Spend and provider pages on iPhone and iPad
- Pin a limit to the Lock Screen from the provider's page

### Changed

- Show lifetime Pro access in Settings on iPhone and iPad and group restore and refund options under Purchase Details
- Use Walnut for the Pro invitation and paywall on iPhone and iPad, with widget previews and the one-time price on the upgrade button
- Use green for limits on track, orange for limits projected to run out early, red for reached limits and grey for stale usage across Mac, iPhone and iPad
- Show every limit in the Mac menu bar popover without opening anything, each with its pace and reset time, and use the same rows in the Mac window and on iPhone and iPad. Your plan and today's API cost are beside them, and each screen says how old the limits are
- Show banked limit resets in a blue box above each provider's limits, with every expiry, instead of in small grey text, in the Mac menu bar popover, the Mac window and on iPhone and iPad
- Measure the weekly pace against a banked reset in its last 24 hours, when it expires before the limit renews, and say "Use reset by" with the time instead of the weekly reset, on the Mac, iPhone and iPad and in widgets
- Look up Claude's banked resets again as soon as the weekly limit empties early, so one you have used does not stay listed for hours
- Say in the headline when you can use a banked reset for the limit that is running out, and use the same headline on the Mac, iPhone and iPad
- Select a day, week or month in the Spend chart to see its cost
- Remove the test notification button from Settings
- Say that a limit is "On track" instead of "Lasts to reset", which could be read as the last one to reset
- Use large titles on Usage, Spend and Settings on iPhone, and move Wrapped's Share button to the top of the page on iPhone and iPad

### Fixed

- Explain on the Mac why Claude limits pause when only the Claude desktop app is in use, with a button to copy the command that resumes them
- Unlock Pro immediately after a verified purchase without requiring Restore Purchases
- Warn that a limit runs out early as soon as half of it is used, instead of showing "Too early to estimate" for the first quarter of the window
- Send usage alerts again after a limit resets, including levels it had already passed before the reset or before a banked reset was used, and for limits that a provider only reports once you use them
- Stop repeating a usage alert when a provider moves a limit's reset time
- Keep the newest Codex limits on iPhone and iPad, and in their widgets, when another Mac shares older ones
- Open the provider's page when you select a usage alert, on the Mac, iPhone and iPad
- Send the extra usage alert when money is spent while a limit is full, not only when a limit goes past 100%, and say how much you have spent
- Scroll to Continuity Sync in Settings when you tap the sync bar on iPhone
- Stop saying that your Mac has nothing newer when a refresh on iPhone or iPad could not read iCloud, or when sync is off
- Turn usage alerts back on by themselves when you allow notifications again after blocking them
- Keep the time a limit runs out where it was until usage is read again, instead of moving it later every minute, in the app, widgets and Live Activities. Once that time has passed, the app and widgets say that the limit may have run out
- Give the Mac menu bar popover a solid background and stronger grey text, so it stays readable whatever is behind it
- Send one usage alert for the highest threshold reached when usage jumps past several thresholds between refreshes, instead of one alert for each

## [1.0.0] - 2026-12-12

The first App Store release, for Mac, iPhone and iPad. Tracks Claude Code and Codex; Grok and Antigravity are held back.

- Hold Grok back from this release: Grok Build now signs in through Cursor, which the Grok billing API rejects, and no longer writes the session logs token estimates read
- Hold Antigravity back from this release: Google only shares its quotas with Antigravity's own client, and Agent Usage no longer poses as one
- Identify Claude, Codex and Grok requests as Agent Usage instead of as Claude Code, the Codex app or Grok Build. Claude banked limit resets are no longer shown, because Anthropic only shares them with Claude Code
- Credit Tartiner Labs in the copyright line in Settings › About on iPhone and iPad and in About Agent Usage on the Mac
- Link the privacy policy from Settings › About on iPhone and iPad and from About Agent Usage on the Mac
- Count Codex and Grok Build in Year in review alongside Claude Code, and call it Wrapped rather than Claude Wrapped
- Stop the Wrapped share image cutting off its footer
- Close Wrapped on iPad when you pick another section in the sidebar, instead of leaving it on screen
- Name Grok's monthly limit in Settings › Menu Bar instead of showing "grok.monthly"
- Tell iPhone and iPad which Mac needs an Agent Usage update, next to the features it affects: Spend, Year in review, newer providers and the Macs list in Settings; everything else keeps working
- Size the menu bar popover to its content as provider groups open and close, instead of scrolling once it reached a fixed height
- Point Pro refunds to Apple's Report a Problem, from Settings on iPhone and iPad and from the privacy policy
- Label Spend as what your usage would cost on the API, not what your subscription charged
- Say on Antigravity's card and detail that it reports quota only, so its missing token usage and cost is not mistaken for an error
- Remove Gemini CLI, which Google retired for personal accounts in favour of Antigravity; Antigravity quotas are unchanged
- Remove Cursor, which is now Grok Build
- Say when Antigravity's local session has expired and how to renew it, instead of asking you to sign in again
- Make Adaptive the default refresh interval and have it follow your usage on the Mac: refresh faster while a limit is filling, closer to alert thresholds and just after a reset, back off while nothing changes, refresh within two minutes of a CLI session starting, and stretch in Low Power Mode; Settings explains how it works
- Add Agent Usage Pro, a one-time purchase on iPhone and iPad that unlocks Home Screen and Lock Screen widgets, pinning to the Lock Screen, and Pin at Limit; without it, widgets show your own providers and bars with the figures hidden (or a labelled sample until your Mac shares usage) and open the purchase screen, which previews the widgets and Live Activity and keeps the price in view
- Show one main Mac's Spend, effort and Year in review on iPhone and iPad without Agent Usage Pro; other Macs and All Macs come with Pro, and the Mac app still shows every Mac
- Redesign the widgets and Live Activity around one status vocabulary: the percent leads, the bar marks where you should be, and each status names when you run out, when you are back, or when the data was last fresh
- Pin only limits that reset within eight hours as a Live Activity; weekly and monthly limits point you to a widget instead
- Stop the Mac app freezing for several seconds whenever it refreshed local token usage
- Keep the Mac app under about 160 MB while it refreshes local token usage, instead of climbing past 1 GB and staying there
- Show token cost in Spend on iPhone and iPad again, instead of "No Spend Yet" while a Mac is sharing usage
- Refresh local token usage, Spend and Wrapped from daily totals instead of rereading a year of requests each time; the first launch after updating builds the totals once
- Stop the iPhone and iPad connection status from redrawing 30 times a second while it shows no motion
- Show a sample in the widget gallery instead of "No usage data"
- Count the widget reset timer down to zero instead of back up once the reset passes
- Stop the widget settings and iPhone dashboard from crashing when synced usage repeats a provider or limit
- Stop refreshing the Cursor and Grok sign-in tokens, which could sign those tools out; an expired session now waits for you to sign in again there
- Show a link to Settings instead of an endless spinner when no provider reports usage
- Stop showing usage in iPhone and iPad widgets after you disconnect Continuity Sync
- Keep a dismissed or stopped Live Activity from coming back after the app relaunches
- Stop reporting a failed Continuity Sync upload as shared when two uploads overlap
- Keep token imports moving when the pricing download fails, instead of retrying it for every file
- Show Codex and Grok spend on the day it happened, instead of putting a multi-day session's whole cost on its last day
- Show Grok's weekly limit in the menu bar by default
- Keep showing usage on iPhone, iPad and widgets when a newer Mac syncs a provider or limit this version does not know
- Count every Claude Code message added between refreshes, instead of dropping the first one each time
- Stop refreshing the Codex sign-in token, which signed the Codex CLI out; an expired session now asks you to run `codex`
- Rebuild first-run setup: iPhone and iPad list the steps to take on your Mac and move on by themselves when usage arrives; the Mac lists the folders it reads, asks for the home folder, and ends by pointing to the menu bar
- Say that Full Disk Access needs Agent Usage to be quit and reopened before it takes effect
- Add a Spend screen with cost by period and by provider, the "Usage from" picker, and a Year in review link to Wrapped at the bottom
- Move usage trends from the Mac dashboard to a History section in the sidebar, after Spend
- Redesign the Usage screen around a one-line verdict on which limit, if any, runs out before it resets, with each provider as a grouped section
- Redesign provider detail as a grouped form with status, limits, spend, models and effort sections
- Simplify navigation to Usage, Spend and History, and fold Wrapped into Spend instead of its own tab
- Pin a limit to the Lock Screen from the iPhone toolbar, move "Pin at Limit" to Settings, and show About in iPhone and iPad Settings
- Redesign the menu bar popover as a list of providers with pace bars, opening the provider that needs attention first
- Move Mac Settings into the window's sidebar, with panes for General, Menu Bar, Tracking, Notifications, Sync and Data Access, and open them with ⌘, or Settings… from the menu bar
- Use the standard About panel on the Mac, opened from the app menu or "About Agent Usage" in the menu bar icon's right-click menu, and rename "Open Dashboard" to "Open Window"
- Show pace bars and pace words in widgets and the Live Activity
- Replace the app icon with a blue token stack topped by sparkles and a usage ring, and match the onboarding brand mark to it
- Show Cursor plan spend in dollars, such as "$112 of $250"
- Use the system colours for toggles and buttons on iPhone and iPad instead of grey, and shorten the iPhone and iPad Settings notes
- Say "No Mac connected" once on iPhone instead of repeating "Open Agent Usage on your Mac" in the bar, the Usage screen and setup
- Send anonymous product analytics to PostHog's EU region, with a "Share Anonymous Analytics" switch in Mac and iPhone/iPad Settings to turn it off

- Show usage limits as pace bars that mark how much of the window has passed, say whether each limit lasts to its reset or runs out early, and give the reset clock time instead of Low, Moderate and High
- Hide the Claude "Current session" bar for accounts that no longer have a 5-hour limit, such as verified Ultra, instead of showing it at 0%
- Share Wrapped as a story-sized image with a monthly chart, model breakdown, active-days ring and highlights
- Show Wrapped on iPhone and iPad once a Mac has shared its year through Continuity Sync
- Add Wrapped to the Mac dashboard: a year in review of Claude Code tokens, spend, top models, busiest month and streaks, with a card to share
- Show the Claude plan name that Claude itself reports, such as "Ultra", instead of a name worked out from the rate-limit tier
- Show plan tags on provider cards as written, such as "Max 5x" and "SuperGrok", instead of "Max 5X" and "Supergrok"
- Show why a provider card is stale and when its data was fetched, and base "Updated" on the stalest provider instead of the freshest
- Show a usage limit that has reset since the last fetch as waiting for an update instead of its old percentage
- Stop iPhone and iPad from repeatedly reading iCloud after each Continuity update, which drained battery in the background
- Keep the button label and progress spinner visible while iPhone and iPad setup checks for your Mac
- Reuse usage from the last 5 minutes when opening the menu bar popover, reducing the chance of provider rate limits
- Show Antigravity quotas for the `agy` CLI by reading its Keychain session and requesting the shared Gemini and Claude pools
- Add Gemini CLI and Antigravity model quotas, and track Gemini CLI local tokens and estimated API cost

- Keep Claude credentials local to the Mac and make iOS depend only on CloudKit usage snapshots

- Show the time a limit resets alongside the countdown in the Live Activity
- Redesign the Lock Screen Live Activity as a clear glance: a large percentage, a live reset countdown, and a usage bar instead of a small circular gauge
- Keep sharing usage from a Mac after another Mac shares first, instead of showing "Not sharing yet"
- Keep Home Screen widgets showing usage in Today View and StandBy while iPhone is locked, instead of a blank tile
- Name the app bundle "Agent Usage.app" so Finder, Spotlight, and Activity Monitor show "Agent Usage"
- Make small widget text on the Mac desktop at least 11 points, as Apple's guidelines recommend
- Lay out the Medium widget's windows side by side as glances instead of stacked rows for a single provider
- Rename remaining "AgentUsage" mentions to "Agent Usage" in onboarding and error text
- Show the token stack app icon in the Mac and iPhone onboarding headers, with a dark version in Dark Mode
- Stop iPhone and iPad from repeating usage alerts when a Mac shares older usage than another Mac already did
- Stop reset notifications from saying "limit" twice or lowercasing model names
- Send usage alerts for Codex, Cursor, and Grok as well as Claude, naming the provider and limit and saying when it resets
- Show Codex code review and model-specific limits after the 5-hour and weekly limits, and the Codex credit balance when the account has one
- Turn individual providers off in macOS Settings; they are no longer checked, are hidden on the Mac, and stop syncing to iPhone and iPad
- Add Refresh, Open Dashboard, and Settings to the menu bar icon's right-click menu
- Size the menu bar popover to the selected page, up to its previous height, and scroll taller pages
- Show when the next automatic refresh runs in the menu bar popover footer
- Stop counting the same Codex or Grok session twice in local token and cost totals
- Count only a forked or reverted Codex session's own usage in local token and cost totals
- Stop mentioning OpenCode in Settings and About while it is unavailable
- Add privacy manifests for the app and widget
- Count the tokens Codex spends compacting long conversations in Codex token and cost totals
- Replace the app icon with a new token-stack design

## [0.33.0] - 2026-09-24

Consolidates the untagged 0.29.1–0.32.1 builds.

- Support several Macs: each shares its local token cost, and a "Usage from" picker shows every Mac combined or one Mac on its own
- Show local token cost on iPhone and iPad provider cards
- Remove a Mac that no longer runs AgentUsage from Continuity Sync settings
- Share effort summaries per Mac and follow the Usage from picker for effort levels
- Show Mac sync freshness and a refresh control in the iOS tab-bar accessory
- Remove blog usage sync
- Sort usage lists by most recently used local session, then live utilization
- Surface SuperGrok weekly usage limits on Grok from the Grok Build billing API
- Use official provider marks instead of SF Symbols for provider attribution
- Split the iOS dashboard into Usage, Activity, and Effort segments
- Sync usage from the Mac to iPhone, iPad, and widgets over CloudKit Continuity Sync, with macOS as the source of truth
- Move Continuity Sync to CKSyncEngine and refresh iOS in the background via silent push
- Add Continuity Sync controls to Settings
- Add Cursor as a provider, reading usage from Cursor's local session database
- Add Grok as a provider, estimating token cost from Grok Build session logs
- Run the macOS app in the App Sandbox and ask once for access to local CLI logs in Local Data Access, with Full Disk Access as a fallback
- Include Claude Code and Codex sessions run from Xcode's coding assistant
- Stop the recurring Keychain permission prompt when reading Claude Code credentials
- Track reasoning effort levels per session across dashboards
- Show usage trends for every provider
- Auto-pin a waiting-room Live Activity when a short rate window hits its limit, and end it when the window resets
- Schedule local notifications for when a usage window resets
- Redesign Home Screen widgets around the most urgent window per provider
- Show Claude banked limit resets, dollar-denominated and locked windows, and this week's usage by surface
- Colour usage gauges by status, switch to a neutral theme, and redesign the app icon as a usage ring
- Show any provider in the macOS menu bar strip
- Add a setting to make ⌘Q close the window instead of quitting
- Show the most urgent usage window in the iOS tab-bar accessory
- Show the build number next to the version on macOS and iOS
- Persist rate-limit cooldowns across relaunches and scope them per provider
- Replace placeholder data with empty states when no usage is available
- Hide OpenCode and OpenCode Go while their usage data is unreliable
- Remove the Claude token auto-refresh option
- Remove Sparkle from the App Store build; updates come through the App Store and TestFlight
- Set the user-facing name to "Agent Usage"
- Adopt Swift 6 language mode
- Move CI, archiving, and distribution to Xcode Cloud

## [0.29.0] - 2026-07-13

- Pre-resolve Swift package dependencies for parallel CI builds
- Parallelize independent CI steps
- Pin macOS destinations in release and CI
- Fix Codex window classification by duration
- Redesign macOS main window
- Refactor usage tracking and simplify app workflows
- Update design docs for provider-neutral Timefold identity
- Record completed provider-core and shadow-engine issues

## [0.28.0] - 2026-07-11

- Add AppIcon.icon to project resources

## [0.27.0] - 2026-07-11

- Remove xcode-skills. Not used
- rebrand ClaudeMeter as AgentUsage

## [0.26.1] - 2026-07-11

- Restore opt-in Claude token refresh
- Close unsigned release task

## [0.26.0] - 2026-07-10

- refactor provider usage orchestration
- Add Sparkle fullReleaseNotesLink for Version History button

## [0.25.0] - 2026-07-09

- Auto-detect OpenCode Go usage from local database
- Close ClaudeMeter-edc (appcast history accumulation + backfill)
- Accumulate Sparkle appcast history instead of regenerating a single-item feed
- chore: upgrade GitHub Actions to Node.js 24 compatible versions

## [0.24.0] - 2026-07-09

- Serve Sparkle appcast from GitHub Pages instead of rate-limited raw.githubusercontent.com

## [0.23.0] - 2026-07-09

- Fix unclosed Blog Usage Sync card brace and add missing syncOpenCodeGoService
- Fix test failures: remove @private from blogUsageSyncStatusText, resultColor, and settingsCard functions
- Add OpenCode Go configuration UI and settings

## [0.22.0] - 2026-07-09

- Auto-refresh expired Claude OAuth token instead of showing stale usage

## [0.21.0] - 2026-07-08

- Add allWindowsExpired tests to AgentUsageKit

## [0.20.0] - 2026-07-08

- Handle no-usage-data state after Claude window resets
- Add DESIGN.md documenting the app's design system

## [0.19.0] - 2026-07-07

- Decouple Claude provider fetch from Codex and OpenCode in refresh

## [0.18.0] - 2026-07-07

- bd: update sync.remote
- Simplify usage history persistence and fix iOS build

## [0.17.0] - 2026-07-03

- Persist usage history with SwiftData

## [0.16.0] - 2026-07-02

- Cut redundant per-refresh SwiftData work for token usage

## [0.15.0] - 2026-07-02

- Default release bump to minor instead of patch
- Show cached/offline indicator on macOS usage surfaces

## [0.14.20] - 2026-07-02

- Add Fable weekly usage limit window

## [0.14.19] - 2026-07-02

- feat: add Codex rate-limit reset credits display

## [0.14.18] - 2026-07-02

- feat: show Rolling/Weekly/Monthly Usage for OpenCode Go in menu bar

## [0.14.17] - 2026-07-02

- fix: route OpenCode ChatGPT-subscription usage to Codex bucket

## [0.14.16] - 2026-07-01

- fix: keep OpenCode logs in OpenCode bucket

## [0.14.15] - 2026-07-01

- fix: show Max 5x/20x tier in plan display
- add menu bar right-click planning issues

## [0.14.14] - 2026-07-01

- fix OpenCode provider attribution

## [0.14.13] - 2026-07-01

- Add claude-fable-5 pricing to ModelPricing fallback table

## [0.14.12] - 2026-07-01

- Add claude-sonnet-5 pricing to ModelPricing fallback table

## [0.14.11] - 2026-06-26

- revert: 200k tiered pricing applied to daily aggregates (aeea0f7) (#15)
- ci: add pull request workflow

## [0.14.10] - 2026-06-24

- Add opt-in Claude OAuth token auto-refresh (macOS)
- Improve token/cost accuracy and coverage
- Improve Claude token cost accuracy: 1h cache tier, fast mode, sidechain dedup

## [0.14.9] - 2026-06-24

- add xcode skills for security, SwiftUI, UIKit, and device interaction

## [0.14.8] - 2026-06-14

- Fix blog account Sign Out silently doing nothing

## [0.14.7] - 2026-06-14

- Trim verbose blog OAuth debug logging
- Fix blog OAuth client re-registration and Better Auth CSRF/audience requirements
- Add OAuth 2.1/PKCE blog sign-in for usage sync

## [0.14.6] - 2026-06-13

- Revert "fix menu bar focus jump"

## [0.14.5] - 2026-06-13

- fix menu bar focus jump

## [0.14.4] - 2026-06-10

- Sign release bot commits via the GitHub API

## [0.14.3] - 2026-06-10

- Trigger release after CI signing fix
- Document the usage endpoint URL constant
- Extract release logic into local composite actions
- Address PR review: abort on moved main, create release after signing, pin checkout SHA
- Automate releases on push to main

## [0.14.2] - 2026-06-10

### Changed
- Rebuilt and verified against Xcode 27 / macOS 27 (build and full test suite pass on the new SDK).

### Fixed
- Two environment-dependent test failures: `returnsNilForUnknownModel` raced the live LiteLLM pricing map (which now legitimately prices `gpt-4`) and asserts the static fallback instead; `initialStateIsCorrect` leaked the real app's cached usage snapshot from the shared UserDefaults domain and now stashes and restores it.

## [0.14.1] - 2026-06-10

### Fixed
- Use LiteLLM pricing data as the source of truth for token cost calculations, preferring a configured LiteLLM proxy's `/model/info` pricing and falling back to LiteLLM's hosted model cost map.
- Refresh LiteLLM pricing before local token imports, zero-cost recalculation, live provider aggregation, and blog usage sync so newly released models such as Claude Mythos/Fable 5 can be priced without hardcoded app updates.

## [0.14.0] - 2026-06-08

### Added
- Per-provider service outage detection. When a provider's usage fetch fails with an HTTP 5xx / service-unavailable error, AgentUsage now tracks an outage and shows a "Service down" indicator on that provider's card (menu bar popover) and a banner on its detail page (menu bar + Dashboard), while continuing to show cached data. Covers Claude, Codex, and OpenCode; the indicator clears automatically on the next successful fetch.

### Fixed
- OpenCode Go dashboard usage windows never parsed due to a malformed regex (raw-string delimiter bug), so OpenCode rate-limit windows were always missing. The parser now extracts rolling/weekly/monthly usage correctly.
- Manual refresh is no longer throttled — pressing refresh always fetches immediately (the 5-second cooldown only applied to forced refreshes and is removed).

## [0.13.5] - 2026-06-07

### Fixed
- Stop the remaining macOS keychain authorization prompt on launch, caused by blog usage sync reading its bearer token in-process. The token is now stored and read via the `/usr/bin/security` CLI — whose stable Apple-signed binary lets the keychain "Always Allow" grant persist — instead of in-process keychain APIs that re-prompt on every launch for the unsigned app. After updating, re-enter the blog sync token once in Settings.

## [0.13.4] - 2026-06-07

### Fixed
- Stop a recurring macOS keychain authorization prompt on launch. The app no longer writes a copy of the Claude credentials into its own keychain on every refresh — that write was unused (macOS reads the token directly from Claude Code via the `security` CLI, and iCloud sync is not enabled) and was the source of the repeated "AgentUsage wants to use your confidential information" dialog.

## [0.13.3] - 2026-06-07

### Fixed
- Codex 5-hour and weekly windows now read live usage from the ChatGPT backend (`/wham/usage`) using the `~/.codex/auth.json` token, instead of stale local rollout logs. Usage consumed via OpenCode/ChatGPT is now reflected, fixing the menu bar showing 0% when the local Codex CLI logs were stale. Falls back to hiding the Codex column on any error rather than showing a fabricated 0%.

## [0.13.2] - 2026-06-07

### Fixed
- Skip Claude Code `<synthetic>` placeholder rows during blog usage sync so zero-token internal messages are not stored as Anthropic model usage.

## [0.13.1] - 2026-06-07

### Removed
- Credentials status section from Settings (no longer needed).

## [0.13.0] - 2026-06-07

### Added
- Multi-provider usage monitoring (macOS): track **OpenAI Codex CLI** and **OpenCode** alongside Claude.
- Codex rate-limit windows (5-hour + weekly) and plan, read from local Codex rollout logs — no login required.
- Token usage & cost for Codex and OpenCode, computed from local logs (OpenCode via its SQLite database) using built-in pricing.
- Menu-bar popover with a provider sidebar that switches between an overview and per-provider detail pages, each with Status/Console links, window status dots, Today/Yesterday/30-day cost, a usage-trend sparkline, and a per-model breakdown.
- Shared per-provider cards across the menu bar and Dashboard.
- "Codex (5h)" menu-bar display toggle in Settings.

## [0.12.2] - 2026-06-06

### Fixed
- Fix synced usage pricing
- Align blog usage sync contract

## [0.12.1] - 2026-06-06

### Changed
- Removed the external CLI backend; the native Claude JSONL parser is now the sole source of token usage and cost. Displayed totals are Claude-only and priced at Anthropic rates, fixing discrepancies caused by the external tool running unscoped across all coding agents with LiteLLM pricing.

## [0.12.0] - 2026-06-06

### Added
- Add passive blog usage sync for local agent usage.
- Add blog sync settings for endpoint URL, bearer token, manual sync, and sync status.

### Fixed
- Fix release metadata and Sparkle appcast release notes so updater notes render correctly.

## [0.11.0] - 2026-04-18

### Added
- Track Claude Design usage as a third weekly window (alongside All models and Sonnet)
- Show Claude Design in macOS menu bar icon, popover, and Dashboard; iOS Dashboard; and Medium/Large widgets
- Add `menuBarShowDesign` toggle in macOS Settings (Menu Bar Display)
- Add `notifyDesign` threshold notifications in macOS Settings (Notifications)
- Add Claude Design as a Live Activity metric on iOS

## [0.10.9] - 2026-03-18

### Fixed
- Add missing GITHUB_TOKEN for gh CLI in release workflow

## [0.10.8] - 2026-03-18

### Fixed
- Fix release workflow failing on asset upload by replacing softprops/action-gh-release with gh CLI

## [0.10.7] - 2026-03-18

### Fixed
- Fix repeated keychain access prompts on every launch by using security CLI instead of SecItemCopyMatching
- Remove obsolete file-based credential fallback (credentials file no longer exists in newer Claude Code)

### Changed
- Use update-or-add pattern in KeychainHelper to avoid unnecessary delete-then-add churn

## [0.10.6] - 2026-03-14

### Fixed
- Fix 1-second timers running continuously in MenuBarView, DashboardTabView, and MenuBarIconView (reduced to 60s)
- Fix stale countdown in menu bar icon when usage drops below 100%
- Fix period selector not fetching data when selection changes in Dashboard
- Fix fallback period label showing hardcoded "30 Days" regardless of selected period
- Fix NotificationSettings loading from UserDefaults on every toggle interaction
- Fix menu bar icon render failure producing silent empty image

### Changed
- Make API service injectable in UsageViewModel for improved testability

## [0.10.5] - 2026-02-08

### Fixed
- Fix repeating credential file dialog appearing on every auto-refresh cycle when credentials are missing

## [0.10.4] - 2026-02-08

### Fixed
- Fix credential loading after Claude Code moved from file to macOS Keychain

## [0.10.3] - 2026-02-08

### Fixed
- Fix Opus 4.6 token usage and costs showing as $0 (add pricing support for new model)

## [0.10.2] - 2026-02-07

### Added
- Display app version in menu bar popover footer

### Changed
- Allow multiple app instances to run simultaneously (reverted single-instance enforcement)

## [0.10.1] - 2026-02-07

### Fixed
- Prevent multiple app instances from running simultaneously (activates existing instance)

## [0.10.0] - 2026-02-07

### Added
- Extra usage tracking for paid accounts (cache creation and extra input tokens)
- New settings to control extra usage indicators and notifications
- Account requirement hint for extra usage feature (requires paid plan with OAuth)

### Changed
- Extra usage cost display now uses dusty plum color for better visual distinction
- CMD+Q now quits the app completely (restored standard macOS behavior)

## [0.9.3] - 2026-02-06

### Fixed
- CMD+Q now closes main window instead of quitting app, keeping menu bar alive

## [0.9.2] - 2026-02-06

### Fixed
- Fix token usage and costs not updating in background when offline or between API refreshes

## [0.9.1] - 2026-01-30

### Fixed
- Fix background refresh not starting on app launch (broke in 0.9.0 refactor)

## [0.9.0] - 2026-01-29

### Added
- Service protocols for dependency injection and improved testability
- DependencyContainer for centralized service creation
- TokenRefreshService for automatic OAuth token refresh
- Shared utilities in AgentUsageKit (DateFormatters, UsageCalculations, WidgetDataStorage)
- Mock implementations for unit testing (MockAPIService, MockCredentialProvider, MockNotificationService)
- Comprehensive unit tests for utilities and edge cases (16+ new tests)
- Human-readable keychain error messages for better debugging

### Changed
- Refactor architecture with protocol-based services
- Consolidate duplicated code into AgentUsageKit package
- Extract RefreshScheduler and MenuBarSettingsManager from UsageViewModel
- Unified WidgetDataManager between app and widget extension

### Fixed
- TokenUsageService now continues processing when individual JSONL files fail (partial success)
- Improved error handling with descriptive keychain status messages

## [0.8.3] - 2026-01-23

### Fixed
- Fix Sparkle auto-update not triggering background checks for menu bar apps
- Add comprehensive logging for update check debugging (viewable in Console.app)
- Add "Last Checked" display in Settings to verify update checks are occurring
- Schedule automatic background check 30 seconds after app launch

### Added
- Debug tool to force background update check (DEBUG builds only)

## [0.8.2] - 2026-01-12

### Fixed
- Fix false usage reset notifications when at 90%+ capacity

## [0.8.1] - 2026-01-12

### Fixed
- Fix "Check Now" button disappearing after update check (now stays visible with result text)
- Fix update check results not auto-dismissing for all result types
- Fix initial canCheckForUpdates state not syncing on app launch

### Changed
- Increase automatic update check frequency from 24 hours to 4 hours

## [0.8.0] - 2026-01-12

### Changed
- Redesign menu bar display with multi-line layout showing labels above percentages
- Add labels (CURR, ALL, SONNET) for better usage window identification
- Improve rendering with Retina display support via ImageRenderer

## [0.7.1] - 2026-01-10

### Fixed
- Token usage errors now display to users instead of failing silently

## [0.7.0] - 2026-01-05

### Added
- Token usage persistence with SwiftData for faster startup and historical tracking (macOS)
- AgentUsageKit Swift Package for shared models across macOS, iOS, and widgets

### Changed
- Bump iOS deployment target to iOS 18.0
- Refactor usage data models into shared AgentUsageKit package

### Fixed
- Pin GitHub Action to commit hash for improved CI security

## [0.6.3] - 2026-01-04

### Changed
- Style subscription tier as brand badge for better visual distinction
- Update labels and fonts to follow Apple Human Interface Guidelines

### Fixed
- Fix Check for Updates button state not updating correctly

## [0.6.2] - 2026-01-04

### Fixed
- Fix markdown links not rendering as clickable in Sparkle update dialog

## [0.6.1] - 2026-01-04

### Fixed
- Enable automatic update checks by default for menu bar app (fixes update prompts not appearing)

## [0.6.0] - 2026-01-04

### Added
- Launch at Login option in Settings to start AgentUsage automatically on login

### Changed
- Load usage stats immediately on app launch instead of waiting for menu bar click
- Improved update checking with better feedback UI and state management

## [0.5.2] - 2026-01-04

### Added
- Countdown timer in menu bar when usage reaches 100%
- Reset notifications when usage window resets after being near/at limit
- Keyboard shortcut tooltips on menu bar action buttons (Refresh, Settings, Quit)

### Changed
- Menu bar now shows time remaining until reset when at capacity

## [0.5.1] - 2026-01-04

### Fixed
- Restore Liquid Glass effect in release builds by updating CI runner to macOS 26

## [0.5.0] - 2026-01-04

### Added
- Usage threshold notifications with customizable alert levels
- Test notification button in Settings for verifying notification permissions
- Visual progress bar dividers at 25%, 50%, 75% markers

### Changed
- Updated deployment targets to macOS 15 and iOS 17

## [0.4.0] - 2026-01-03

### Added
- Popover menu with quick access to Settings, About, and Quit
- Dynamic dock icon behavior (shows when main window is open, hides otherwise)
- TabView navigation for iOS and macOS platforms

### Changed
- Improved Settings and About tab layouts with better visual hierarchy
- Added hover effect to menu items for better interactivity
- Main window no longer shows on launch (menu bar-first experience)

## [0.3.0] - 2026-01-03

### Added
- Gentle reminders for Sparkle updates in menu bar apps
  - Orange badge dot on menu bar icon when update available
  - "Update Available" banner in popover with View button
  - System notification posted when scheduled update is found
  - State resets when user engages with update or session ends

## [0.2.3] - 2026-01-03

### Fixed
- Fix invalid code signature in release builds preventing Sparkle updates

## [0.2.2] - 2026-01-03

### Fixed
- Fix Sparkle update dialog showing raw GitHub page instead of formatted release notes

## [0.2.1] - 2026-01-03

### Fixed
- Fix Sparkle signature validation for auto-updates

## [0.2.0] - 2026-01-03

### Added
- Colored status bar icon that dynamically changes based on usage status
  - Green: On track (usage < 75% and within expected pace)
  - Orange: Warning (usage 75-89% or moderately ahead of pace)
  - Red: Critical (usage ≥ 90% or significantly ahead of pace)
- Icon displays worst status across all usage windows for at-a-glance monitoring

### Changed
- Improved status calculation to check absolute usage levels in addition to consumption rate
- Status thresholds now prioritize high absolute usage (≥90% always critical, ≥75% always warning)

## [0.1.1] - 2026-01-03

### Fixed
- Fix token usage and cost calculation being ~2.8x higher than actual
- Add deduplication of streaming response entries by message.id + requestId (one entry per message and request)

## [0.1.0] - 2026-01-02

### Added
- macOS menu bar app displaying Claude Code usage limits
- Session (5-hour) and weekly (7-day) usage windows with visual progress bars
- Opus and Sonnet usage tracking with separate indicators
- Reset time countdown showing when limits refresh
- Auto-refresh with configurable intervals (1, 5, 15, 30 minutes)
- Settings window for refresh interval configuration
- About window with app information
- Automatic updates via Sparkle framework
- Token usage tracking from local Claude Code JSONL logs
- Cost calculation based on model pricing (Opus, Sonnet, Haiku)
- iOS app with widget support (in development)
- Live Activity for Dynamic Island on iOS

### Technical
- MVVM architecture with Swift Actors for thread safety
- OAuth token authentication from `~/.claude/.credentials.json`
- xcconfig-based versioning with GitHub Actions automation

[Unreleased]: https://github.com/tartinerlabs/AgentUsage/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.33.0...v1.0.0
[0.33.0]: https://github.com/tartinerlabs/AgentUsage/compare/2dd14fe...v0.33.0
[0.29.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.28.0...v0.29.0
[0.28.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.27.0...v0.28.0
[0.27.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.26.1...v0.27.0
[0.26.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.26.0...v0.26.1
[0.26.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.25.0...v0.26.0
[0.25.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.24.0...v0.25.0
[0.24.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.23.0...v0.24.0
[0.23.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.22.0...v0.23.0
[0.22.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.21.0...v0.22.0
[0.21.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.20.0...v0.21.0
[0.20.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.19.0...v0.20.0
[0.19.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.18.0...v0.19.0
[0.18.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.17.0...v0.18.0
[0.17.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.16.0...v0.17.0
[0.16.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.20...v0.15.0
[0.14.20]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.19...v0.14.20
[0.14.19]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.18...v0.14.19
[0.14.18]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.17...v0.14.18
[0.14.17]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.16...v0.14.17
[0.14.16]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.15...v0.14.16
[0.14.15]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.14...v0.14.15
[0.14.14]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.13...v0.14.14
[0.14.13]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.12...v0.14.13
[0.14.12]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.11...v0.14.12
[0.14.11]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.10...v0.14.11
[0.14.10]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.9...v0.14.10
[0.14.9]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.8...v0.14.9
[0.14.8]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.7...v0.14.8
[0.14.7]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.6...v0.14.7
[0.14.6]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.5...v0.14.6
[0.14.5]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.4...v0.14.5
[0.14.4]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.3...v0.14.4
[0.14.3]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.2...v0.14.3
[0.14.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.1...v0.14.2
[0.14.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.14.0...v0.14.1
[0.14.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.13.5...v0.14.0
[0.13.5]: https://github.com/tartinerlabs/AgentUsage/compare/v0.13.4...v0.13.5
[0.13.4]: https://github.com/tartinerlabs/AgentUsage/compare/v0.13.3...v0.13.4
[0.13.3]: https://github.com/tartinerlabs/AgentUsage/compare/v0.13.2...v0.13.3
[0.13.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.13.1...v0.13.2
[0.13.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.13.0...v0.13.1
[0.13.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.12.2...v0.13.0
[0.12.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.12.1...v0.12.2
[0.12.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.12.0...v0.12.1
[0.12.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.9...v0.11.0
[0.10.9]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.8...v0.10.9
[0.10.8]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.7...v0.10.8
[0.10.7]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.6...v0.10.7
[0.10.6]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.5...v0.10.6
[0.10.5]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.4...v0.10.5
[0.10.4]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.3...v0.10.4
[0.10.3]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.2...v0.10.3
[0.10.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.1...v0.10.2
[0.10.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.10.0...v0.10.1
[0.10.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.9.3...v0.10.0
[0.9.3]: https://github.com/tartinerlabs/AgentUsage/compare/v0.9.2...v0.9.3
[0.9.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.9.1...v0.9.2
[0.9.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.9.0...v0.9.1
[0.9.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.8.3...v0.9.0
[0.8.3]: https://github.com/tartinerlabs/AgentUsage/compare/v0.8.2...v0.8.3
[0.8.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.8.1...v0.8.2
[0.8.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.8.0...v0.8.1
[0.8.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.7.1...v0.8.0
[0.7.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.7.0...v0.7.1
[0.7.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.6.3...v0.7.0
[0.6.3]: https://github.com/tartinerlabs/AgentUsage/compare/v0.6.2...v0.6.3
[0.6.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.5.2...v0.6.0
[0.5.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.2.3...v0.3.0
[0.2.3]: https://github.com/tartinerlabs/AgentUsage/compare/v0.2.2...v0.2.3
[0.2.2]: https://github.com/tartinerlabs/AgentUsage/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/tartinerlabs/AgentUsage/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/tartinerlabs/AgentUsage/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/tartinerlabs/AgentUsage/releases/tag/v0.1.0
