//
//  LiveActivityPinMenu.swift
//  AgentUsage
//
//  The toolbar pin on Usage and on each provider's page: a stock Menu that starts,
//  switches or stops the Live Activity. Usage lists provider › window. The standing
//  "Pin at Limit" preference lives in Settings.
//

#if os(iOS)
import AgentUsageKit
import SwiftUI
import UIKit

struct LiveActivityPinMenu: View {
    @ObservedObject var manager: LiveActivityManager

    let snapshots: [ProviderUsageSnapshot]
    let now: Date
    let isProUnlocked: Bool
    let onUnlock: () -> Void
    /// On a provider's own page, its windows come without a submenu that repeats its name.
    var listsWindowsDirectly = false

    @Environment(\.openURL) private var openURL
    @State private var isPerformingAction = false
    /// The failure of a pin the user picked from this menu. Automatic pins
    /// (Pin at Limit) also set `manager.startError`, but must never raise a modal.
    @State private var pinError: String?

    var body: some View {
        Menu {
            if manager.isRunning {
                Section(pinnedSectionTitle) {
                    // Not destructive: stopping ends a display and deletes nothing.
                    Button("Stop Pinning", systemImage: "pin.slash") {
                        stop()
                    }
                }
            }

            if !isProUnlocked {
                // Provider sections stay hidden while locked, so nothing
                // looks broken.
                Section("Pin to Lock Screen") {
                    Button {
                        onUnlock()
                    } label: {
                        Label("Pin with Pro…", systemImage: "lock")
                        Text("Keep a window on your Lock Screen until it resets")
                    }
                }
            } else if !manager.activitiesEnabled {
                Section("Live Activities are off in iOS Settings") {
                    Button("Open Settings", systemImage: "gear") {
                        openSystemSettings()
                    }
                }
            } else if eligibleSnapshots.isEmpty {
                Section("Nothing to pin until a window has usage") {
                    Button("No Current Windows") {}
                        .disabled(true)
                }
            } else {
                Section("Pin to Lock Screen") {
                    ForEach(eligibleSnapshots) { snapshot in
                        if listsWindowsDirectly {
                            windowButtons(snapshot)
                        } else {
                            providerMenu(snapshot)
                        }
                    }
                }
            }
        } label: {
            Label(
                manager.isRunning ? "Pinned to Lock Screen" : "Pin to Lock Screen",
                systemImage: manager.isRunning ? "pin.fill" : "pin"
            )
        }
        .disabled(isPerformingAction)
        .alert("Couldn't Pin to Lock Screen", isPresented: pinErrorBinding) {
            if !manager.activitiesEnabled {
                Button("Open Settings") {
                    openSystemSettings()
                }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text(pinError ?? "")
        }
    }

    // MARK: - Menu content

    private func providerMenu(_ snapshot: ProviderUsageSnapshot) -> some View {
        Menu {
            windowButtons(snapshot)
        } label: {
            Label {
                Text(snapshot.provider.displayName)
            } icon: {
                snapshot.provider.markImage
            }
        }
    }

    private func windowButtons(_ snapshot: ProviderUsageSnapshot) -> some View {
        ForEach(Self.eligibleWindows(in: snapshot, now: now)) { window in
            let selection = UsageActivitySelection(provider: snapshot.provider, windowID: window.windowID)
            let isPinnable = Self.isPinnable(window, now: now)
            Button {
                activate(selection)
            } label: {
                if manager.activeSelection == selection {
                    Label(window.limitName, systemImage: "checkmark")
                } else {
                    Text(window.limitName)
                }
                Text(isPinnable ? subtitle(for: window) : tooLongSubtitle(for: window))
            }
            .disabled(!isPinnable)
        }
    }

    /// "82% · Runs out early", "$112 of $250 · On track", or "Locked".
    private func subtitle(for window: UsageWindow) -> String {
        if window.lockedReason != nil { return "Locked" }
        let value = window.budget.map { "\($0.formattedUsed) of \($0.formattedLimit)" }
            ?? "\(window.percentUsed)%"
        guard let words = window.paceLabel(at: now) else { return value }
        return "\(value) · \(words)"
    }

    /// "Resets Thu 09:00. Too long to pin; add a widget".
    private func tooLongSubtitle(for window: UsageWindow) -> String {
        "\(window.resetClockText(at: now)). Too long to pin; add a widget"
    }

    private var pinnedSectionTitle: String {
        guard let selection = manager.activeSelection else { return "On Lock Screen" }
        let windowName = manager.activeWindowDisplayName ?? selection.windowID.rawValue
        return "On Lock Screen: \(selection.provider.displayName) · \(windowName)"
    }

    // MARK: - Eligibility

    private var eligibleSnapshots: [ProviderUsageSnapshot] {
        Self.eligibleSnapshots(in: snapshots, now: now)
    }

    /// Providers with at least one window that has not reset, in the given order.
    static func eligibleSnapshots(in snapshots: [ProviderUsageSnapshot], now: Date) -> [ProviderUsageSnapshot] {
        snapshots.filter { !eligibleWindows(in: $0, now: now).isEmpty }
    }

    /// The windows the menu lists: those that have not reset yet. Only the
    /// `isPinnable` ones are enabled; the rest show why they cannot be pinned.
    static func eligibleWindows(in snapshot: ProviderUsageSnapshot, now: Date) -> [UsageWindow] {
        snapshot.windows.filter { !$0.isExpired(from: now) }
    }

    /// Whether a Live Activity can follow `window` to its reset: the same
    /// eight-hour rule as auto-pin (`UsageWaitingRoom.liveActivityMaxDuration`),
    /// because iOS ends a Live Activity after about eight hours.
    static func isPinnable(_ window: UsageWindow, now: Date) -> Bool {
        guard window.hasResetDate, !window.isExpired(from: now) else { return false }
        return window.resetsAt.timeIntervalSince(now) <= UsageWaitingRoom.liveActivityMaxDuration
    }

    // MARK: - Actions

    private var pinErrorBinding: Binding<Bool> {
        Binding(
            get: { pinError != nil },
            set: { isPresented in
                if !isPresented { pinError = nil }
            }
        )
    }

    private func activate(_ selection: UsageActivitySelection) {
        guard isProUnlocked, manager.activeSelection != selection else { return }
        isPerformingAction = true
        Task {
            await manager.activate(selection: selection, from: snapshots)
            pinError = manager.startError
            if manager.startError == nil, manager.activeSelection == selection {
                Analytics.capture(.liveActivityPinned, ["provider": selection.provider.rawValue, "automatic": false])
            }
            isPerformingAction = false
        }
    }

    private func stop() {
        isPerformingAction = true
        Task {
            await manager.stop()
            isPerformingAction = false
        }
    }

    private func openSystemSettings() {
        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(settingsURL)
    }
}
#endif
