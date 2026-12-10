//
//  DataAccessOnboardingView.swift
//  AgentUsage
//

#if os(macOS)
import AgentUsageKit
import AppKit
import SwiftUI

/// First run on the Mac: one folder grant, then where to find the app.
struct DataAccessOnboardingView: View {
    let onComplete: () -> Void
    let onOpenDashboard: () -> Void
    let onSkip: () -> Void
    private let detectsExistingAccess: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var folderAccess = SandboxFolderAccessService.shared
    @State private var isConnected = false
    @State private var showsFullDiskAccessHelp = false
    @State private var choseWrongFolder = false

    init(
        onComplete: @escaping () -> Void,
        onOpenDashboard: @escaping () -> Void,
        onSkip: @escaping () -> Void,
        detectsExistingAccess: Bool = true,
        startsConnected: Bool = false
    ) {
        self.onComplete = onComplete
        self.onOpenDashboard = onOpenDashboard
        self.onSkip = onSkip
        self.detectsExistingAccess = detectsExistingAccess
        _isConnected = State(initialValue: startsConnected)
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if isConnected {
                    doneContent
                } else {
                    accessContent
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 8)

            buttons
                .padding(20)
                .padding(.top, 12)
        }
        .frame(width: 600)
        .fixedSize(horizontal: false, vertical: true)
        .animation(reduceMotion ? nil : .smooth, value: isConnected)
        .task {
            guard detectsExistingAccess else { return }
            if folderAccess.hasAnyAccess {
                isConnected = true
            }
            await monitorAccessChanges()
        }
    }

    // MARK: Folder access

    private var accessContent: some View {
        VStack(spacing: 18) {
            header(
                title: "Connect your coding agents",
                message: "\(Constants.appDisplayName) reads the usage logs your CLIs already keep. "
                    + "Choose your home folder so it can find them."
            ) {
                Image("AgentUsageMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
            }

            GroupBox {
                VStack(spacing: 0) {
                    ForEach(Array(readableProviders.enumerated()), id: \.element) { index, provider in
                        if index > 0 {
                            Divider()
                        }
                        HStack(spacing: 12) {
                            Label(provider)
                                .layoutPriority(1)
                            Spacer(minLength: 0)
                            Text(displayPath(folderAccess.defaultDirectory(for: provider)))
                                .font(.callout.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 6) {
                if choseWrongFolder {
                    Label("Choose your home folder, the one named after you.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                Label(
                    "Read-only. Logs stay on this Mac; only usage totals sync to your iPhone through your private iCloud.",
                    systemImage: "lock.fill"
                )
                .foregroundStyle(.secondary)
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Done

    private var doneContent: some View {
        VStack(spacing: 18) {
            header(title: "\(Constants.appDisplayName) is in your menu bar", message: foundProvidersText) {
                Image(systemName: "menubar.arrow.up.rectangle")
                    .font(.system(size: 56))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }

            GroupBox {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Check your limits on iPhone and iPad")
                            .fontWeight(.semibold)
                        Text("Usage totals sync there through your private iCloud.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "ipad.and.iphone")
                        .font(.title2)
                        .foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }
        }
    }

    /// Names the tools whose folders exist, so the end of setup shows it worked.
    private var foundProvidersText: String {
        let found = readableProviders.filter {
            FileManager.default.fileExists(atPath: folderAccess.defaultDirectory(for: $0).path)
        }
        guard !found.isEmpty else {
            return "No usage logs yet. They show up once you use \(ProviderSettings.displayList(readableProviders))."
        }
        return "It found \(ProviderSettings.displayList(found)) on this Mac. Click its icon any time to check your limits."
    }

    // MARK: Shared pieces

    private func header(title: String, message: String, @ViewBuilder image: () -> some View) -> some View {
        VStack(spacing: 8) {
            image()
            Text(title)
                .font(.title2.bold())
                .padding(.top, 4)
                .accessibilityIdentifier("onboarding.title")
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)
        }
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: 12) {
            if isConnected {
                Spacer()
                Button("Done", action: onComplete)
                Button("Open Dashboard", action: onOpenDashboard)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            } else {
                HelpLink {
                    showsFullDiskAccessHelp = true
                }
                .popover(isPresented: $showsFullDiskAccessHelp, arrowEdge: .top) {
                    fullDiskAccessHelp
                }
                Spacer()
                Button("Set Up Later", action: onSkip)
                Button("Choose Home Folder…", action: chooseHomeFolder)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }

    /// Full Disk Access is the fallback. Since macOS 27.3 turning it on warns that
    /// the app bypasses system protections, and it only takes effect after a
    /// relaunch, so there is no live "connecting" state for it.
    private var fullDiskAccessHelp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Rather not choose a folder?")
                .font(.headline)
            Text(
                "You can turn on Full Disk Access for \(Constants.appDisplayName) in Privacy & Security instead. "
                    + "macOS then asks you to quit and reopen \(Constants.appDisplayName) before it takes effect."
            )
            .fixedSize(horizontal: false, vertical: true)
            Button("Open Privacy & Security…") {
                showsFullDiskAccessHelp = false
                folderAccess.requestFullAccess()
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    // MARK: Access

    /// Grantable providers the app ships.
    private var readableProviders: [Provider] {
        SandboxFolderAccessService.shippedGrantableProviders
    }

    /// The real home directory shown as `~`. `abbreviatingWithTildeInPath`
    /// would use the sandbox container instead.
    private func displayPath(_ url: URL) -> String {
        let home = Constants.realHomeDirectory.path
        let path = url.path
        guard path.hasPrefix(home) else { return path }
        return "~" + path.dropFirst(home.count)
    }

    private func chooseHomeFolder() {
        if folderAccess.requestHomeFolderAccess() {
            choseWrongFolder = false
            markConnected()
        } else {
            // Cancelling also lands here; the hint only names what's needed.
            choseWrongFolder = true
        }
    }

    private func markConnected() {
        NotificationCenter.default.post(name: .localDataAccessGranted, object: nil)
        isConnected = true
    }

    /// Picks up access granted while away, on macOS versions where Full Disk
    /// Access applies without a relaunch.
    private func monitorAccessChanges() async {
        for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
            folderAccess.refreshAccessStatus()
            if folderAccess.hasAnyAccess, !isConnected {
                markConnected()
            }
        }
    }
}

#if DEBUG
#Preview("Folder access") {
    DataAccessOnboardingView(onComplete: {}, onOpenDashboard: {}, onSkip: {}, detectsExistingAccess: false)
}

#Preview("Done") {
    DataAccessOnboardingView(
        onComplete: {}, onOpenDashboard: {}, onSkip: {}, detectsExistingAccess: false, startsConnected: true
    )
}
#endif
#endif
