# AgentUsage

A multi-platform app (macOS + iOS) that monitors your Claude Code API usage in real-time.

## Overview

Multi-platform app that monitors Claude Code API usage in real-time. Tracks session (5-hour) and weekly (7-day) rate limits for Opus and Sonnet models, plus token usage and cost from local logs.

**Platforms:**
- **macOS 15+**: Menu bar app with local notifications
- **iOS 18+**: Dashboard app with local notifications, widgets, and Live Activity

## Features

**Core (macOS & iOS):**
- Real-time usage monitoring with auto-refresh (1, 2, 5, or 15 min intervals)
- Session (5hr) and weekly (7-day) rate limits for Opus and Sonnet
- Token usage tracking with cost calculation (today and last 30 days)
- Local alerts for each limit, starting from 25%, 50% or 75%, or only at the limit, plus reset and extra-usage alerts
- Color-coded indicators (green/orange/red) and countdown timers
- Native Swift/SwiftUI with Claude brand colors

**macOS Only:**
- Menu bar app with dynamic color-coded icon
- Launch at login option
<!-- Dormant until a direct-distribution build returns:
- Auto-updates via Sparkle
- Orange badge when update available
-->
- Keyboard shortcuts (⌘, for Settings)

**iOS Only:**
- Home Screen widgets (Small, Medium, Large)
- Lock Screen widget
- Live Activity for Dynamic Island
- Full dashboard app with tabs

For Antigravity setup and supported data, see [Antigravity](docs/google-providers.md).

## Requirements

- **macOS**: 15.0+ (Sequoia), Claude CLI authenticated
- **iOS**: 18.0+, iPhone with Dynamic Island (for Live Activity)
- Active Claude Code subscription

## Installation

**macOS:**
1. Download `AgentUsage.zip` from [Releases](https://github.com/tartinerlabs/AgentUsage/releases)
2. Move `Agent Usage.app` to Applications
3. Open Agent Usage. Because current releases are ad-hoc signed, macOS will initially block the app as coming from an unidentified developer.
4. Open **System Settings → Privacy & Security**, scroll to the security message for Agent Usage, click **Open Anyway**, then confirm **Open**. See [Apple's guidance](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).
5. Agent Usage appears in the menu bar.

**iOS:** Currently in development. Build from source (see below).

**Prerequisites:**
```bash
# Install and authenticate Claude CLI (stores credentials in the macOS Keychain)
claude auth login
```

**Building from Source:**
```bash
git clone https://github.com/tartinerlabs/AgentUsage.git
cd AgentUsage
open apps/apple/AgentUsage.xcodeproj
# Select AgentUsage for macOS/iOS/iPadOS, or AgentUsageWidgetsExtension for widgets
# Press ⌘B to build, ⌘R to run

# Or via command line:
xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage -configuration Release build
```

## Usage

**macOS:**
- Click menu bar icon to view every limit with its pace and reset time, today's API cost and any banked resets, and click a provider for more
- Icon color indicates status: Green (on track), Orange (75-89%), Red (≥90%)
- Access Refresh, Settings (⌘,), About, and Quit from menu

**iOS:**
- Dashboard tab shows usage stats
- Add widgets: Long-press Home Screen → "+" → "Agent Usage"
- Lock Screen widget: Customize Lock Screen → widget area

**Token Usage:**
- Analyzes local JSONL logs (`~/.claude/projects/`) for token counts and costs
- Tracks input, output, cache creation/read tokens for all Claude models
- Shows today and last 30 days usage with Anthropic pricing
- All processing is local

## Configuration

**Settings (macOS - ⌘,):**
- **Refresh**: Manual, 1, 2, 5 (default), or 15 minutes
- **Notifications**: Where alerts start for each limit, and reset and extra-usage alerts
- **Launch at Login**: Auto-start on macOS startup
<!-- Dormant until a direct-distribution build returns:
- **Updates**: Manual check or automatic background checks (orange badge when available)
-->

**Settings (iOS):**
- Refresh intervals, usage notifications, and version info via Settings tab
- iOS alerts are best-effort and are evaluated when the device receives a fresh Mac-synced snapshot during foreground or background refresh

**Credentials:**
- Reads Claude Code's `Claude Code-credentials` Keychain entry for API access
- Token usage from `~/.claude/projects/` JSONL logs
- Manual file selection if not found

## Architecture

MVVM with Swift Actors for thread safety, @Observable for reactive UI, and async/await concurrency.

## Troubleshooting

**Credentials not found:** Run `claude auth login` to authenticate

**Unauthorized error:** Re-authenticate with `claude auth login`

**App not in menu bar:** Check Activity Monitor for "Agent Usage" and restart if needed

**macOS cannot verify the developer:** Follow the **Open Anyway** steps under Installation. Do not disable Gatekeeper globally.

**Token usage zero:** Verify logs exist at `~/.claude/projects/` (created when using Claude Code)

## Development

**Structure:** a monorepo. The Apple app lives in apps/apple/: AgentUsage/ (multiplatform app), AgentUsageWidgets/ (iOS widgets and Live Activity), AgentUsageTests/ and AgentUsageUITests/ (multiplatform tests), AgentUsageKit/ (shared package)

**Build:**
```bash
xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage -configuration Release build
xcodebuild -project apps/apple/AgentUsage.xcodeproj -scheme AgentUsage test
```

## Privacy & Security

Usage data, credentials and logs stay on your devices; all processing is local. Release builds send anonymous product analytics (such as app launches and which settings change) to PostHog's EU region, with no person profiles, no session replay and no tracking; turn it off with "Share Anonymous Analytics" in Settings. Reads credentials from the Keychain. HTTPS API requests only. Runs under the App Sandbox; reading CLI log directories requires you to grant folder access in Settings.

## Technical Details

**Stack:** Swift/SwiftUI, macOS 15+, iOS 18+, MVVM + Actors

**Updates:** Distributed through the App Store (macOS)

**Data:** Anthropic OAuth API for rate limits, local JSONL logs for tokens, [Anthropic pricing](https://anthropic.com/pricing)

**Releases:** Built, tested, and distributed by Xcode Cloud to App Store Connect. See [releases](https://github.com/tartinerlabs/AgentUsage/releases).

## Support

Report bugs and request features in [GitHub Issues](https://github.com/tartinerlabs/AgentUsage/issues).

**Releases:** https://github.com/tartinerlabs/AgentUsage/releases
