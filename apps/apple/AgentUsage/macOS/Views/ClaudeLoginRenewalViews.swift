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
                    + "desktop app. When this is on, \(Constants.appDisplayName) runs a script you add to renew it."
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
                Text("Only Claude Code can renew its login, and macOS needs you to add the script that runs it. You only do this once.")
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

#if DEBUG
#Preview("Setup") {
    ClaudeLoginRenewalSetupView(renewal: ClaudeLoginRenewalService(scriptsFolder: nil)) {}
}
#endif
#endif
