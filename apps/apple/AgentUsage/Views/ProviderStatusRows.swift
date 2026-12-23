//
//  ProviderStatusRows.swift
//  AgentUsage
//
//  Rows that sit beside the pace rows: the neutral freshness caption, the
//  extra-usage meter, and name-and-value rows such as banked limit resets and
//  Codex credits. One design for every surface that shows a provider.
//

import SwiftUI
import AgentUsageKit

// MARK: - Freshness

extension ProviderStatus {
    /// Neutral symbols for the freshness caption. Unlike `systemImage`, never a
    /// filled warning shape, because only pace is green, orange or red.
    var freshnessSymbol: String {
        switch self {
        case .fresh: "checkmark.circle"
        case .cached: "clock.arrow.circlepath"
        case .offline: "wifi.slash"
        case .rateLimited: "hourglass"
        case .serviceDown: "exclamationmark.icloud"
        case .tokenExpired: "pause.circle"
        case .renewingLogin: "arrow.triangle.2.circlepath"
        case .failed: "xmark.circle"
        }
    }

    /// Why the data is not fresh, without the age: "No internet connection."
    func reason(now: Date) -> String {
        detail(fetchedAt: nil, now: now)
    }
}

/// "Cached, updated 18m ago" under a provider's name: the status words and
/// symbol, secondary and without a severity colour.
struct ProviderFreshnessCaption: View {
    let status: ProviderStatus
    var fetchedAt: Date?
    var now: Date = Date()

    var body: some View {
        #if os(macOS)
        if status == .tokenExpired {
            VStack(alignment: .leading, spacing: 6) {
                caption
                Text(status.reason(now: now))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PausedClaudeActions()
                    .controlSize(.small)
            }
        } else {
            caption
        }
        #else
        caption
        #endif
    }

    private var caption: some View {
        // An HStack, not a Label, so a List row does not indent it as a row icon.
        HStack(spacing: 4) {
            Image(systemName: status.freshnessSymbol)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help(status.detail(fetchedAt: fetchedAt, now: now))
        .accessibilityElement(children: .combine)
        .accessibilityHint(status.detail(fetchedAt: fetchedAt, now: now))
    }

    private var text: String {
        guard let fetchedAt else { return status.title }
        return "\(status.title), updated \(DateFormatters.relativeDescription(from: fetchedAt, to: now))"
    }
}

#if os(macOS)
/// Ways to resume paused Claude limits: by hand, or by letting the app do it from now on.
struct PausedClaudeActions: View {
    private let renewal = ClaudeLoginRenewalService.shared

    var body: some View {
        HStack(spacing: 8) {
            CopyClaudeCommandButton()
            // On, but the script was deleted or an app update changed it.
            if !renewal.isEnabled || renewal.scriptState != .ready {
                Button(renewal.isEnabled ? "Set Up Again…" : "Keep Updated…") {
                    renewal.beginSetup()
                    NotificationCenter.default.post(name: .showSettings, object: SettingsPane.providers)
                }
                .help("Let \(Constants.appDisplayName) renew Claude Code’s login for you")
            }
        }
    }
}

/// Copies the command that renews Claude's token. A session renews the token, or asks
/// to log in if that lapsed too.
private struct CopyClaudeCommandButton: View {
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Copy Command") {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString("claude", forType: .string)
        }
        .help("Copy “claude” to paste in Terminal")
    }
}
#endif

// MARK: - Extra usage

/// On-demand spend on top of the plan: dollars of the cap, a plum progress
/// view (spend, not pace), and what the cap is.
struct ExtraUsageRow: View {
    let extraUsage: ExtraUsageCost
    /// When the cap starts again, if the provider reports it. nil leaves the
    /// "Cap resets" sentence out rather than guessing a date.
    var capResetsAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Extra usage")
                    .font(.subheadline)
                Spacer()
                Text(valueText)
                    .font(.headline)
                    .monospacedDigit()
            }
            ProgressView(value: extraUsage.normalized) { Text("Extra usage") }
                .labelsHidden()
                .tint(AgentUsageColors.extraUsageAccent)
                .accessibilityHidden(true)
            Text(Self.caption(capResetsAt: capResetsAt))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Extra usage")
        .accessibilityValue("\(valueText) used")
    }

    /// "$12.40 of $50".
    private var valueText: String {
        let used = FloatingPointFormatStyle<Double>.Currency(code: extraUsage.currencyCode).presentation(.narrow)
        let limit = used.precision(.fractionLength(0))
        return "\(extraUsage.used.formatted(used)) of \(extraUsage.limit.formatted(limit))"
    }

    /// "Billed after a limit is reached. Cap resets 1 Jan."
    nonisolated static func caption(capResetsAt: Date?) -> String {
        let billed = "Billed after a limit is reached."
        guard let capResetsAt else { return billed }
        return "\(billed) Cap resets \(capResetsAt.formatted(.dateTime.day().month(.abbreviated)))."
    }
}

extension ProviderUsageSnapshot {
    /// When the extra-usage cap starts again: the end of the billing cycle for
    /// providers whose on-demand spend follows one. Claude reports no reset
    /// date for its monthly limit, so it gets nil.
    nonisolated var extraUsageCapResetsAt: Date? {
        switch provider {
        case .grok:
            windows.first { $0.windowID.rawValue == "grok.monthly" }?.resetsAt
        default:
            nil
        }
    }
}

// MARK: - Name and value

/// A name and value with no bar ("Limit resets", "Credits"), in the pace rows'
/// type styles, with an optional neutral caption.
struct UsageValueRow: View {
    let name: String
    let value: String
    var note: String?
    var noteSymbol = "clock"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(name)
                    .font(.subheadline)
                Spacer()
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
            }
            if let note {
                // An HStack, so a List row does not indent it as a row icon.
                HStack(spacing: 4) {
                    Image(systemName: noteSymbol)
                    Text(note)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension RateLimitResetCredits {
    /// "1 expires Fri 9 am": how many banked resets lapse first, and when.
    nonisolated func expiryNote(now: Date) -> String? {
        guard let soonest = soonestExpiration else { return nil }
        let count = expirations.filter { $0 == soonest }.count
        return "\(count) \(count == 1 ? "expires" : "expire") \(UsageWindow.resetClockLabel(for: soonest, now: now))"
    }
}

#if DEBUG
#Preview("Status rows") {
    let now = Date()
    VStack(alignment: .leading, spacing: 16) {
        ForEach([
            ProviderStatus.cached, .offline, .rateLimited(until: now.addingTimeInterval(2_520)),
            .serviceDown, .tokenExpired, .renewingLogin, .failed(message: "Sign in again with the Grok CLI."),
        ], id: \.title) { status in
            ProviderFreshnessCaption(status: status, fetchedAt: now.addingTimeInterval(-1_080), now: now)
        }
        ExtraUsageRow(
            extraUsage: ExtraUsageCost(used: 12.40, limit: 50, currencyCode: "USD"),
            capResetsAt: now.addingTimeInterval(1_900_000)
        )
        UsageValueRow(name: "Limit resets", value: "2 available", note: "1 expires Fri 9 am")
        UsageValueRow(name: "Credits", value: "1,250 available")
    }
    .padding()
    .frame(width: 340)
}
#endif
