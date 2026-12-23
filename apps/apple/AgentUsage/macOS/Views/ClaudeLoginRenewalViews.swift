//
//  ClaudeLoginRenewalViews.swift
//  AgentUsage
//

#if os(macOS)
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
                    + "desktop app. When this is on, \(Constants.appDisplayName) runs a script you add to renew it. "
                    + "The script also installs Claude Code updates."
            )
        }
        .sheet(isPresented: $renewal.isPresentingSetup) {
            ClaudeLoginRenewalSetupView(renewal: renewal) {
                Task { await viewModel.refresh(force: true) }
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
        if renewal.isRunning {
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

/// Drag the script into its folder, then run it once to turn the setting on.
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
                Text("Only Claude Code can renew its login, and macOS needs you to add the script that runs it. You only do this once.")
                    .foregroundStyle(.secondary)
            }
            dragArea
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

    private var dragArea: some View {
        GroupBox {
            VStack(spacing: 10) {
                HStack(spacing: 20) {
                    file(NSWorkspace.shared.icon(for: .appleScript), name: ClaudeLoginRenewalService.scriptName)
                        .opacity(isReady ? 0.35 : 1)
                        // A file URL, so Finder makes the copy.
                        .onDrag {
                            guard let file = ClaudeLoginRenewalService.scriptFileForDragging() else { return NSItemProvider() }
                            return NSItemProvider(object: file as NSURL)
                        }
                        .help("Drag into the Scripts folder")
                    Image(systemName: isReady ? "checkmark" : "arrow.right")
                        .font(.title.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    file(NSWorkspace.shared.icon(for: .folder), name: "Scripts folder")
                }
                Text(instruction)
                    .font(.callout)
                    .foregroundStyle(isReady ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private var scriptDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What the script does")
                .font(.headline)
            GroupBox {
                Text(verbatim: ClaudeLoginRenewalService.scriptSource.trimmingCharacters(in: .newlines))
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            }
            Text(
                "It runs outside \(Constants.appDisplayName)’s sandbox, once now to check it and then only when the "
                    + "login has lapsed. Turn this off or delete the script to stop it."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if renewal.isRunning {
                ProgressView().controlSize(.small)
                Text("Running the script once to check it…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if !isReady {
                Button("Copy Script") { renewal.copyScriptFile() }
                    .help("Copy the script file, to paste into the folder instead of dragging")
            }
            Spacer()
            Button("Cancel", role: .cancel) { renewal.isPresentingSetup = false }
                .keyboardShortcut(.cancelAction)
            if isReady {
                Button("Turn On") {
                    Task { if await renewal.finishSetup() { onScriptRun() } }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(renewal.isRunning)
            } else {
                Button("Open Folder") { renewal.openScriptsFolder() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }

    private var instruction: String {
        switch renewal.scriptState {
        case .missing: "Open the folder, then drag the script into it, or copy and paste it."
        case .changed: "The script in the folder is different from this one. Drag this one in to replace it."
        case .ready: "Script added"
        }
    }

    private func file(_ icon: NSImage, name: String) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 64, height: 64)
            Text(name)
                .font(.callout)
        }
        .frame(width: 170)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Setup") {
    ClaudeLoginRenewalSetupView(renewal: ClaudeLoginRenewalService(scriptsFolder: nil)) {}
}
#endif
#endif
