//
//  ClaudeLoginRenewalViews.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import SwiftUI
import UniformTypeIdentifiers

/// "Keep Claude Limits Updated" in Settings › Tracking, and the sheet that sets it up.
struct ClaudeLoginRenewalSection: View {
    @Environment(UsageViewModel.self) private var viewModel
    @State private var renewal = ClaudeLoginRenewalService.shared

    var body: some View {
        Section {
            Toggle("Keep Claude Limits Updated", isOn: Binding(
                get: { renewal.isEnabled || renewal.isPresentingSetup },
                set: { $0 ? renewal.beginSetup() : renewal.turnOff() }
            ))
            if renewal.isEnabled {
                switch renewal.scriptState {
                case .ready:
                    statusRow
                    LabeledContent("Script") {
                        Button("Show in Finder") { renewal.showScriptInFinder() }
                    }
                case .missing:
                    setUpAgainRow("Script Missing")
                case .changed:
                    setUpAgainRow("Script Changed")
                }
            }
        } header: {
            Text("Claude Code")
        } footer: {
            Text(
                "Claude’s limits pause when Claude Code’s login lapses, which happens if you only use the Claude "
                    + "desktop app. When this is on, \(Constants.appDisplayName) runs a script you add to renew it, and "
                    + "to find your banked limit resets every few hours."
            )
        }
        .sheet(isPresented: $renewal.isPresentingSetup) {
            ClaudeLoginRenewalSetupView(renewal: renewal) {
                Task {
                    await viewModel.refresh(force: true)
                    // Setup may have found banked resets, which a refresh can wait minutes to share.
                    await viewModel.refreshContinuitySync()
                }
            }
        }
        .task {
            // Again on return from Finder, where the script may have been deleted.
            renewal.refreshScriptState()
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                renewal.refreshScriptState()
            }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        if renewal.runningAction == .renew {
            LabeledContent("Renewing…") {
                ProgressView().controlSize(.small)
            }
        } else if let failure = renewal.lastFailure {
            LabeledContent {
                Button("Try Again") {
                    renewal.allowRetry()
                    Task { await viewModel.refresh(force: true) }
                }
            } label: {
                Text("Couldn’t Renew \(failure.date, format: .relative(presentation: .named))")
                Text(failure.reason ?? "Open claude in Terminal. You may need to sign in again.")
            }
        } else {
            LabeledContent("Last Renewed") {
                if let renewedAt = renewal.lastRenewedAt {
                    Text(renewedAt, format: .relative(presentation: .named))
                } else {
                    Text("Not needed yet")
                }
            }
        }
    }

    private func setUpAgainRow(_ title: String) -> some View {
        LabeledContent {
            Button("Set Up…") { renewal.beginSetup() }
        } label: {
            Text(title)
            Text("Add it again to keep renewing.")
        }
    }
}

/// Open the folder, drag the script into it, then run it once to turn the setting on.
///
/// The app cannot write to that folder, so it cannot take the drop itself. Don't draw the
/// folder here: it looks like an installer window, and people drop the script on the picture.
struct ClaudeLoginRenewalSetupView: View {
    let renewal: ClaudeLoginRenewalService
    /// The script may have renewed the login, even if setup did not finish.
    let onScriptRun: () -> Void

    private var isReady: Bool { renewal.scriptState == .ready }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Keep Claude Limits Updated")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(
                    "Only Claude Code can renew its login and see your banked limit resets, and macOS needs you to add "
                        + "the script that runs it. You only do this once."
                )
                    .foregroundStyle(.secondary)
            }
            steps
            scriptDetails
            if let error = renewal.setupError {
                Label("The script didn’t run. \(error)", systemImage: "exclamationmark.triangle")
                    .font(.callout)
            }
            buttons
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 500)
        .task {
            // Finder makes the copy, so look for the file while the sheet is open.
            while !Task.isCancelled {
                renewal.refreshScriptState()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var steps: some View {
        GroupBox {
            VStack(spacing: 0) {
                step(1, "Open the Scripts folder", detail: "It opens in Finder.") {
                    Button("Open Folder") { renewal.openScriptsFolder() }
                }
                Divider()
                step(2, "Drag this script into that Finder window", detail: dragDetail) {
                    if !isReady {
                        Button("Copy") { renewal.copyScriptFile() }
                            .help("Copy the script file, to paste into the folder instead of dragging")
                    }
                    Image(nsImage: NSWorkspace.shared.icon(for: .appleScript))
                        .resizable()
                        .frame(width: 48, height: 48)
                        .opacity(isReady ? 0.35 : 1)
                        // A file URL, so Finder makes the copy.
                        .onDrag {
                            guard let file = ClaudeLoginRenewalService.scriptFileForDragging() else { return NSItemProvider() }
                            return NSItemProvider(object: file as NSURL)
                        }
                        .help("Drag into the Finder window")
                        .accessibilityLabel(ClaudeLoginRenewalService.scriptName)
                }
            }
        }
    }

    private func step(
        _ number: Int, _ title: String, detail: String, @ViewBuilder trailing: () -> some View
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isReady ? "checkmark.circle.fill" : "\(number).circle.fill")
                .font(.title2)
                .foregroundStyle(isReady ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
                .accessibilityLabel(isReady ? "Done" : "Step \(number)")
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            trailing()
        }
        .frame(minHeight: 48)
        .padding(10)
    }

    private var scriptDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What the script does")
                .font(.headline)
            GroupBox {
                ScrollView {
                    Text(verbatim: ClaudeLoginRenewalService.scriptSource.trimmingCharacters(in: .newlines))
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                }
                .frame(height: 170)
            }
            Text(
                "It runs outside \(Constants.appDisplayName)’s sandbox: now to check it, then when the login has lapsed "
                    + "and every few hours to find resets. It can’t use a reset. Turn this off or delete the script to stop it."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if renewal.isRunning {
                ProgressView().controlSize(.small)
                Text("Running the script to check it…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel", role: .cancel) { renewal.isPresentingSetup = false }
                .keyboardShortcut(.cancelAction)
            Button("Turn On") {
                Task { if await renewal.finishSetup() { onScriptRun() } }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!isReady || renewal.isRunning)
        }
        .controlSize(.large)
    }

    private var dragDetail: String {
        switch renewal.scriptState {
        case .missing: "Or copy it here and paste it there."
        case .changed: "The one in the folder is different. Replace it with this one."
        case .ready: "Script added."
        }
    }
}

// MARK: - Claude resets

/// Claude's banked limit resets and when each expires, as Claude Code reports them. Until the
/// user lets the app ask it, they can add the dates by hand.
struct ClaudeResetsSection: View {
    let now: Date
    var renewal = ClaudeLoginRenewalService.shared

    @Environment(UsageViewModel.self) private var viewModel
    @State private var isAdding = false
    @State private var newExpiry = Date()

    var body: some View {
        let credits = viewModel.claudeBankedResets(now: now)
        let isReported = viewModel.claudeCodeResets != nil
        let expirations = credits?.expirations ?? []
        let paceNote = credits.flatMap { viewModel.resetPaceNote(for: $0, provider: .claude, now: now) }
        // Only the first to expire: using it changes the estimate for the others.
        let notedIndex = credits?.weeklyExpirations.first.flatMap { expirations.firstIndex(of: $0) }
        Section {
            ForEach(Array(expirations.enumerated()), id: \.offset) { index, expiry in
                LabeledContent {
                    Text(expiry, format: Self.expiryFormat)
                        .bold()
                        .foregroundStyle(.primary)
                    if !isReported {
                        Button("Remove", systemImage: "minus.circle") {
                            viewModel.removeCustomClaudeReset(expiringAt: expiry)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Remove this reset")
                    }
                } label: {
                    Text("Expires")
                    if let paceNote, index == notedIndex {
                        Text(paceNote)
                    }
                }
                .help(credits?.tooltipText(now: now) ?? "")
            }
            if let credits, credits.availableCount > expirations.count {
                LabeledContent("No expiry given", value: "\(credits.availableCount - expirations.count) available")
            }
            if isReported, credits == nil {
                Text("None banked")
                    .foregroundStyle(.secondary)
            }
            if isAdding, !isReported {
                // No `in:` range: it clamps each field as it is typed, which ends on a wrong date.
                DatePicker("Custom expiry", selection: $newExpiry, displayedComponents: [.date, .hourAndMinute])
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { isAdding = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Add") {
                        viewModel.addCustomClaudeReset(expiringAt: newExpiry)
                        isAdding = false
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(newExpiry <= now)
                }
            } else {
                HStack {
                    if canLookUp {
                        Button("Check Now") {
                            Task { await viewModel.findClaudeResets(userAsked: true) }
                        }
                        .disabled(!renewal.canLookUpResets(now: now))
                        .help("Waits until Claude Code’s login has a while left, and a few minutes after renewing it")
                        if renewal.runningAction == .findResets {
                            ProgressView().controlSize(.small)
                        }
                    } else {
                        Button(renewal.isEnabled ? "Set Up Again…" : "Find Automatically…") {
                            renewal.beginSetup()
                            NotificationCenter.default.post(name: .showSettings, object: SettingsPane.providers)
                        }
                    }
                    if !isReported {
                        Button("Add Reset…") {
                            newExpiry = Self.defaultExpiry(from: now)
                            isAdding = true
                        }
                    }
                }
            }
        } header: {
            Text("Limit resets")
        } footer: {
            Text(footer)
        }
    }

    private var canLookUp: Bool { renewal.isEnabled && renewal.scriptState == .ready }

    private var footer: String {
        let checkedAt = viewModel.claudeCodeResets?.checkedAt
        let checked = checkedAt.map { "Claude Code checked \(DateFormatters.relativeDescription(from: $0, to: now)). " } ?? ""
        if !canLookUp {
            return checkedAt != nil
                ? checked + "Set this up again to keep checking."
                : "Claude tells only Claude Code about these. \(Constants.appDisplayName) can ask it for you, "
                    + "or you can add the date and time a reset expires."
        }
        if renewal.hasNoTrustedFolder {
            return checked + "Claude Code needs a project folder you have trusted, other than your home folder, Desktop, "
                + "Documents or Downloads. Open claude in Terminal in one, then choose Check Now."
        }
        let failed = renewal.didResetsLookupFail ? "It reported nothing the last time. " : ""
        return checked + failed + "\(Constants.appDisplayName) asks Claude Code every few hours, when it refreshes."
    }

    /// "Fri, 25 Dec 2026 at 3:59 PM GMT+8": the time zone too, because a deadline is
    /// often quoted in another one.
    private static let expiryFormat = Date.FormatStyle()
        .weekday(.abbreviated).day().month(.abbreviated).year().hour().minute().timeZone()

    /// 11:59 PM a week from now.
    private static func defaultExpiry(from now: Date) -> Date {
        let nextWeek = now.addingTimeInterval(7 * 86_400)
        return Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: nextWeek) ?? nextWeek
    }
}

#if DEBUG
#Preview("Setup") {
    ClaudeLoginRenewalSetupView(renewal: ClaudeLoginRenewalService(scriptsFolder: nil)) {}
}
#endif
#endif
