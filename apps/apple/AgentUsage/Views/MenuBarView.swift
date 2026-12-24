//
//  MenuBarView.swift
//  AgentUsage
//

#if os(macOS)
import SwiftUI
import AgentUsageKit
internal import Combine

struct MenuBarView: View {
    @Environment(UsageViewModel.self) private var viewModel
    // Direct-distribution updater support is dormant while releases use App Store/TestFlight.
    // @EnvironmentObject private var updaterController: UpdaterController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("selectedMainWindowTab") private var selectedTab: NavigationTarget = .section(.dashboard)
    @AppStorage(Constants.commandQClosesWindowKey) private var commandQClosesWindow = false

    /// Shared, so which groups are open survives the popover closing.
    private let expansionStore = MenuBarExpansionStore.shared
    @State private var lastRefreshTap: Date?
    @State private var now = Date()
    private let uiThrottle: TimeInterval = 5
    private typealias Layout = MenuBarPopoverLayout

    var body: some View {
        VStack(spacing: 0) {
            // Restore with the updater integration for a future direct-distribution build.
            /*
            if updaterController.updateAvailable {
                updateBanner.padding([.horizontal, .top], 16)
            }
            */

            if !viewModel.availableProviderSnapshots.isEmpty {
                VStack(spacing: 0) {
                    UsageOutlook(snapshots: viewModel.availableProviderSnapshots, now: now, font: .title3)
                        .padding(16)
                    Divider()
                }
            }

            ViewThatFits(in: .vertical) {
                providerList.padding(16).fixedSize(horizontal: false, vertical: true)
                ScrollView { providerList.padding(16) }
                    .frame(height: 420)
            }
            .frame(maxHeight: 420)

            Divider()
            footer
        }
        // Keep the footer in reach even with several expanded providers.
        .frame(width: Layout.width)
        .fixedSize(horizontal: false, vertical: true)
        .background { closeWindowShortcut }
        .task {
            await viewModel.refreshIfStale()
        }
        .onAppear { syncExpansion() }
        .onChange(of: availableProviders) { syncExpansion() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { date in
            now = date
        }
    }

    // MARK: - Data

    /// Providers in a fixed order, so an open group doesn't jump on refresh.
    private var availableProviders: [Provider] {
        Provider.allCases.filter(viewModel.availableProviders.contains)
    }

    private func syncExpansion() {
        expansionStore.state.sync(available: availableProviders)
    }

    private func isExpanded(_ provider: Provider) -> Binding<Bool> {
        Binding(
            get: { expansionStore.state.isExpanded(provider) },
            set: { expanded in
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                    expansionStore.state.setExpanded(provider, expanded)
                }
            }
        )
    }

    // MARK: - Provider list

    @ViewBuilder
    private var providerList: some View {
        let providers = availableProviders
        if providers.isEmpty {
            if viewModel.status(for: .claude) == .renewingLogin {
                ProgressView("Renewing Claude Code’s login…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else if let error = viewModel.errorMessage {
                errorSection(error: error)
            } else if viewModel.isNoUsageData {
                noUsageSection
            } else if !viewModel.isProviderEnabled(.claude) {
                // Only Claude reports a first-fetch error, so with it off the
                // list would show Loading forever.
                noProvidersSection
            } else {
                loadingSection
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(providers, id: \.self) { provider in
                    if provider != providers.first { Divider() }
                    providerGroup(provider)
                }
            }
        }
    }

    private func providerGroup(_ provider: Provider) -> some View {
        let snapshot = viewModel.usageSnapshot(for: provider)
        let status = viewModel.status(for: provider, now: now)
        let expanded = isExpanded(provider)
        return VStack(alignment: .leading, spacing: 2) {
            DisclosureGroup(isExpanded: expanded) {
                MenuBarProviderGroupBody(
                    provider: provider,
                    snapshot: snapshot,
                    // A banked reset's deadline holds even while Claude has no live limits.
                    resetCredits: provider == .claude
                        ? viewModel.claudeBankedResets(now: now)
                        : snapshot?.rateLimitResetCredits,
                    status: status,
                    now: now,
                    showExtraUsage: viewModel.showExtraUsageIndicators,
                    planAndSpend: planAndSpendText(for: provider),
                    showDetails: { showDetails(for: provider) }
                )
                .padding(.top, 10)
            } label: {
                ProviderPaceHeader(provider: provider, planName: snapshot?.planName)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { expanded.wrappedValue.toggle() }
            }
            if !expanded.wrappedValue {
                if status != .fresh {
                    ProviderFreshnessCaption(status: status, fetchedAt: snapshot?.fetchedAt, now: now)
                        .padding(.leading, 40)
                }
                if let snapshot, let window = UsageCalculations.tightestWindow(in: snapshot, asOf: now) ?? snapshot.windows.first {
                    Button { showDetails(for: provider) } label: {
                        UsageRowView(title: window.limitName, usage: window, now: now,
                                     showExtraUsage: viewModel.showExtraUsageIndicators, isCurrent: status == .fresh, showsElapsedRegion: false)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Show \(provider.displayName) details")
                    .padding(.top, 6)
                } else {
                    Text("No live limits reported.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The header already shows the plan. "$18.40 today · $412 in 30 days, all Macs".
    private func planAndSpendText(for provider: Provider) -> String? {
        let detail = viewModel.providerDetail(for: provider)
        let costs = detail.flatMap { $0.hasTokenUsage ? $0 : nil }
        return Layout.planAndSpendText(
            planName: nil,
            today: costs?.today.costUSD,
            last30Days: costs?.last30Days.costUSD,
            source: viewModel.showsUsageSourcePicker ? usageSourceName : nil
        )
    }

    /// Read-only here; the "Usage from" picker lives in Spend.
    private var usageSourceName: String {
        switch viewModel.effectiveUsageSource {
        case .allMacs:
            return "all Macs"
        case .mac(let id) where id == viewModel.localDeviceID:
            return "this Mac"
        case .mac:
            let selection = viewModel.effectiveUsageSource
            return viewModel.usageSourceOptions.first { $0.selection == selection }?.title ?? "one Mac"
        }
    }

    // MARK: - Actions

    private func showDetails(for provider: Provider) {
        selectedTab = .provider(provider)
        openMainWindow()
    }

    private func openMainWindow() {
        openWindow(id: Constants.mainWindowID)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refresh() {
        let tapped = Date()
        if let last = lastRefreshTap, tapped.timeIntervalSince(last) < uiThrottle { return }
        lastRefreshTap = tapped
        Task { await viewModel.refresh(force: true) }
    }

    /// Settings in the main window, through the same route as the status item menu,
    /// which also brings the window in front of other apps.
    private func openSettings() {
        NotificationCenter.default.post(name: .showSettings, object: nil)
    }

    /// The popover is its own key window, so the app menu's ⌘Q does not reach it.
    @ViewBuilder
    private var closeWindowShortcut: some View {
        if commandQClosesWindow {
            Button("Close Window") {
                AppDelegate.closeMainWindows()
            }
            .keyboardShortcut("q", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: - States

    private func errorSection(error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Error", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(error)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if viewModel.isClaudeTokenExpired {
                PausedClaudeActions()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var noUsageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No usage data", systemImage: "chart.bar.xaxis")
            Text("Usage limits will appear when a connected provider reports a new window.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var noProvidersSection: some View {
        ContentUnavailableView {
            Label("No Usage Yet", systemImage: "switch.2")
        } description: {
            Text("Turn on a provider or allow access to its data in Settings.")
        } actions: {
            Button("Open Settings") {
                selectedTab = .settings(.providers)
                openMainWindow()
            }
        }
    }

    private var loadingSection: some View {
        HStack {
            Spacer()
            ProgressView()
            Text("Loading…")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 40)
    }

    // Restore with the updater integration for a future direct-distribution build.
    /*
    private var updateBanner: some View {
        HStack {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(.white)
            Text("Update Available")
                .font(.callout)
                .fontWeight(.medium)
                .foregroundStyle(.white)
            Spacer()
            Button("View") {
                updaterController.checkForUpdates()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange))
    }
    */

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Ticks faster than the list's minute clock so the refresh countdown
            // steps close to its minute boundaries.
            TimelineView(.periodic(from: .now, by: 5)) { context in
                HStack(spacing: 6) {
                    if isRefreshing {
                        ProgressView().controlSize(.mini)
                        Text("Updating…")
                    } else if let status = footerStatus(now: context.date) {
                        Text(status)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                // Fixed height, so the popover does not jump when the spinner shows.
                .frame(height: 16)
            }

            HStack(spacing: 12) {
                Button(action: openMainWindow) {
                    Label("Open AgentUsage", systemImage: "macwindow")
                }
                Spacer()
                Button(action: refresh) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .labelStyle(.iconOnly)
                .help("Refresh usage")
                .keyboardShortcut("r", modifiers: .command)
                .disabled(isRefreshing)
                Menu {
                    Button("Settings…", action: openSettings)
                        .keyboardShortcut(",", modifiers: .command)
                    Divider()
                    quitButton
                } label: {
                    Label("More actions", systemImage: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .labelStyle(.iconOnly)
                .fixedSize()
                .help("More actions")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// ⌘Q quits unless the setting gives it to Close Window (see `closeWindowShortcut`).
    @ViewBuilder
    private var quitButton: some View {
        let quit = Button("Quit") { NSApplication.shared.terminate(nil) }
        if commandQClosesWindow {
            quit
        } else {
            quit.keyboardShortcut("q", modifiers: .command)
        }
    }

    private var isRefreshing: Bool {
        viewModel.isLoading || viewModel.isLoadingTokenUsage
    }

    /// "Updated 2m ago. Next update in 3m."
    private func footerStatus(now: Date) -> String? {
        let updated = viewModel.displayedFetchDate(now: now)
            .map { DateFormatters.relativeDescription(from: $0, to: now) }
        let next = viewModel.refreshInterval == .manual
            ? nil
            : RefreshCountdown.text(until: viewModel.nextScheduledRefresh, now: now)
        return Layout.footerStatusText(updated: updated, nextRefresh: next)
    }
}

// MARK: - Provider group body

/// An open provider group: why its data may be old, its pace rows, extra usage,
/// banked resets and credits, then the plan and spend line and a link to the
/// provider's page in the main window.
private struct MenuBarProviderGroupBody: View {
    let provider: Provider
    let snapshot: ProviderUsageSnapshot?
    var resetCredits: RateLimitResetCredits?
    let status: ProviderStatus
    let now: Date
    let showExtraUsage: Bool
    let planAndSpend: String?
    let showDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Why the bars below may be old, before the bars themselves.
            if status != .fresh {
                VStack(alignment: .leading, spacing: 2) {
                    ProviderFreshnessCaption(status: status, fetchedAt: snapshot?.fetchedAt, now: now)
                    // The paused caption already gives its reason.
                    if status != .tokenExpired {
                        Text(freshnessDetail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            ForEach(snapshot?.windows ?? []) { window in
                UsageRowView(title: window.limitName, usage: window, now: now, showExtraUsage: showExtraUsage, isCurrent: status == .fresh, showsElapsedRegion: false)
            }

            if showExtraUsage, let extraUsage = snapshot?.extraUsage {
                ExtraUsageRow(extraUsage: extraUsage, capResetsAt: snapshot?.extraUsageCapResetsAt)
            }
            if let credits = resetCredits {
                UsageValueRow(
                    name: "Limit resets",
                    value: "\(credits.availableCount) available",
                    note: credits.expiryNote(now: now)
                )
                .help(credits.tooltipText(now: now) ?? "")
            }
            if let balance = snapshot?.creditBalance?.displayValue {
                UsageValueRow(name: "Credits", value: balance)
            }

            VStack(alignment: .trailing, spacing: 4) {
                if let planAndSpend {
                    Text(planAndSpend)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Show \(provider.displayName) Details", action: showDetails)
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
    }

    /// "No internet connection. The limits below are from 18m ago."
    private var freshnessDetail: String {
        let reason = status.reason(now: now)
        guard let fetchedAt = snapshot?.fetchedAt, snapshot?.windows.isEmpty == false else { return reason }
        let age = DateFormatters.relativeDescription(from: fetchedAt, to: now)
        return "\(reason) The limits below are from \(age)."
    }
}

// MARK: - Expansion

/// Start compact and remember explicit choices until the provider disappears.
nonisolated struct MenuBarExpansionState: Equatable {
    private(set) var expanded: Set<Provider> = []

    func isExpanded(_ provider: Provider) -> Bool {
        expanded.contains(provider)
    }

    mutating func setExpanded(_ provider: Provider, _ isExpanded: Bool) {
        if isExpanded {
            expanded.insert(provider)
        } else {
            expanded.remove(provider)
        }
    }

    mutating func sync(available: [Provider]) {
        expanded.formIntersection(available)
    }
}

/// Holds the expansion for the app's lifetime, outside the popover's views.
@Observable
final class MenuBarExpansionStore {
    static let shared = MenuBarExpansionStore()
    var state = MenuBarExpansionState()
}

// MARK: - Layout

/// Sizing and copy for the menu bar popover. Its height follows its content.
nonisolated enum MenuBarPopoverLayout {
    static let width: CGFloat = 360

    /// The header already shows the plan. "$18.40 today · $412 in 30 days", with ", all Macs" (or the
    /// chosen Mac) when several Macs publish usage. Nil when there is nothing to say.
    static func planAndSpendText(
        planName: String?,
        today: Double?,
        last30Days: Double?,
        source: String?,
        locale: Locale = .current
    ) -> String? {
        let cents = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale).presentation(.narrow)
        var parts: [String] = []
        if let planName, !planName.isEmpty {
            parts.append("\(planName) plan")
        }
        if let today {
            parts.append("\(today.formatted(cents)) today")
        }
        if let last30Days {
            parts.append("\(last30Days.formatted(cents.precision(.fractionLength(0)))) in 30 days")
        }
        guard !parts.isEmpty else { return nil }
        let line = parts.joined(separator: " · ")
        guard let source, today != nil || last30Days != nil else { return line }
        return "\(line), \(source)"
    }

    /// "Updated 2m ago. Next update in 3m." from the relative age and
    /// `RefreshCountdown`'s "next in 3m".
    static func footerStatusText(updated: String?, nextRefresh: String?) -> String? {
        var sentences: [String] = []
        if let updated {
            sentences.append("Updated \(updated).")
        }
        if let nextRefresh {
            let interval = nextRefresh.hasPrefix("next ") ? String(nextRefresh.dropFirst("next ".count)) : nextRefresh
            sentences.append("Next update \(interval).")
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}

#Preview {
    MenuBarView()
        .environment(UsageViewModel(credentialProvider: PreviewCredentialProvider()))
        // .environmentObject(UpdaterController())
}

#if DEBUG
#Preview("Popover · sample data") {
    MenuBarView()
        .environment(usageDashboardPreviewModel())
}
#endif

#Preview("Provider group") {
    let now = Date()
    let session = UsageWindow(
        utilization: 82,
        resetsAt: now.addingTimeInterval(7_500),
        windowID: "session",
        displayName: "Current session",
        totalDuration: 5 * 3_600
    )
    let weekly = UsageWindow(
        utilization: 44,
        resetsAt: now.addingTimeInterval(3 * 86_400),
        windowID: "opus",
        displayName: "All models",
        totalDuration: 7 * 86_400
    )
    let snapshot = ProviderUsageSnapshot(
        provider: .claude,
        windows: [session, weekly],
        planName: "Max 20x",
        fetchedAt: now.addingTimeInterval(-1_080)
    )
    VStack(alignment: .leading, spacing: 12) {
        DisclosureGroup(isExpanded: .constant(true)) {
            MenuBarProviderGroupBody(
                provider: .claude,
                snapshot: snapshot,
                status: .rateLimited(until: now.addingTimeInterval(2_520)),
                now: now,
                showExtraUsage: true,
                planAndSpend: MenuBarPopoverLayout.planAndSpendText(
                    planName: nil, today: 18.40, last30Days: 412.30, source: "all Macs"
                ),
                showDetails: {}
            )
            .padding(.top, 10)
        } label: {
            ProviderPaceHeader(provider: snapshot.provider, planName: snapshot.planName)
        }
    }
    .padding(16)
    .frame(width: MenuBarPopoverLayout.width)
}
#endif
