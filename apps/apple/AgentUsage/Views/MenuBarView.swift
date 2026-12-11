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
    /// Natural height of the provider list (padding included); `nil` until measured.
    @State private var listContentHeight: CGFloat?
    /// The verdict and the divider under it.
    @State private var topChromeHeight: CGFloat = 0
    /// The footer and the divider above it.
    @State private var bottomChromeHeight: CGFloat = 0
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

            if !availableProviders.isEmpty {
                VStack(spacing: 0) {
                    VerdictView(
                        verdict: verdict,
                        now: now,
                        font: .title3,
                        showExtraUsage: viewModel.showExtraUsageIndicators
                    )
                    .padding(16)
                    Divider()
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topChromeHeight = $0 }
            }

            // A ScrollView has no natural height inside a `.window` MenuBarExtra, so
            // measure the list it holds and give it that height, up to the cap.
            ScrollView {
                providerList
                    .padding(16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { updateListContentHeight($0) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: scrollHeight)

            VStack(spacing: 0) {
                Divider()
                footer
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomChromeHeight = $0 }
        }
        // An explicit height: a `.window` MenuBarExtra sizes to its content, and a
        // ScrollView has no natural height of its own (see `scrollHeight`).
        .frame(width: Layout.width, height: popoverHeight, alignment: .top)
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

    // MARK: - Layout

    private var scrollHeight: CGFloat {
        Layout.scrollHeight(
            listContentHeight: listContentHeight,
            chromeHeight: visibleTopChromeHeight + bottomChromeHeight
        )
    }

    private var popoverHeight: CGFloat {
        visibleTopChromeHeight + scrollHeight + bottomChromeHeight
    }

    /// The last measurement lingers after the verdict hides, so gate it here.
    private var visibleTopChromeHeight: CGFloat {
        availableProviders.isEmpty ? 0 : topChromeHeight
    }

    /// Animates later changes; the first measurement lands without animation so
    /// the popover opens at its size.
    private func updateListContentHeight(_ height: CGFloat) {
        guard let current = listContentHeight else {
            listContentHeight = height
            return
        }
        guard abs(current - height) > 0.5 else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            listContentHeight = height
        }
    }

    // MARK: - Data

    /// Providers in a fixed order, so an open group doesn't jump on refresh.
    private var availableProviders: [Provider] {
        Provider.allCases.filter(viewModel.availableProviders.contains)
    }

    private var verdict: UsageVerdict {
        UsageCalculations.verdict(for: viewModel.availableProviderSnapshots, asOf: now)
    }

    /// Seeds the verdict's provider as open the first time there is data, and
    /// drops providers that are no longer shown.
    private func syncExpansion() {
        expansionStore.state.sync(available: availableProviders, verdictProvider: verdict.provider)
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
            if let error = viewModel.errorMessage {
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
                    status: status,
                    now: now,
                    showExtraUsage: viewModel.showExtraUsageIndicators,
                    planAndSpend: planAndSpendText(for: provider, planName: snapshot?.planName),
                    showDetails: { showDetails(for: provider) }
                )
                .padding(.top, 10)
            } label: {
                ProviderPaceSummary(snapshot: snapshot ?? .placeholder(for: provider), now: now)
                    .contentShape(Rectangle())
                    .onTapGesture { expanded.wrappedValue.toggle() }
            }
            // Collapsed: the caption sits under the row, so the chevron stays
            // level with the name. Open: the group body starts with it instead.
            if status != .fresh, !expanded.wrappedValue {
                ProviderFreshnessCaption(status: status, fetchedAt: snapshot?.fetchedAt, now: now)
                    // Past the chevron and the 20 pt icon, under the name.
                    .padding(.leading, 40)
            }
        }
    }

    /// "Max 20x plan · $18.40 today · $412 in 30 days, all Macs".
    private func planAndSpendText(for provider: Provider, planName: String?) -> String? {
        let detail = viewModel.providerDetail(for: provider)
        let costs = detail.flatMap { $0.hasTokenUsage ? $0 : nil }
        return Layout.planAndSpendText(
            planName: planName,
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

            HStack {
                Button("Refresh", action: refresh)
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(isRefreshing)
                Button("Open Window", action: openMainWindow)
                Button("Settings…", action: openSettings)
                    .keyboardShortcut(",", modifiers: .command)
                Spacer()
                quitButton
            }
        }
        .padding(16)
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
                    Text(freshnessDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ForEach(snapshot?.windows ?? []) { window in
                UsageRowView(title: window.limitName, usage: window, now: now, showExtraUsage: showExtraUsage)
            }

            if showExtraUsage, let extraUsage = snapshot?.extraUsage {
                ExtraUsageRow(extraUsage: extraUsage, capResetsAt: snapshot?.extraUsageCapResetsAt)
            }
            if let credits = snapshot?.rateLimitResetCredits {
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

/// Which provider groups are open. The verdict's provider opens the first time
/// there is data; after that the user's choices stand while the app runs, and
/// providers that disappear are dropped.
nonisolated struct MenuBarExpansionState: Equatable {
    private(set) var expanded: Set<Provider> = []
    private(set) var isSeeded = false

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

    /// With no verdict provider (all clear), the first provider in the list opens.
    mutating func sync(available: [Provider], verdictProvider: Provider?) {
        expanded.formIntersection(available)
        guard !isSeeded, let first = available.first else { return }
        let seed = verdictProvider.flatMap { available.contains($0) ? $0 : nil } ?? first
        expanded.insert(seed)
        isSeeded = true
    }
}

/// Holds the expansion for the app's lifetime, outside the popover's views.
@Observable
final class MenuBarExpansionStore {
    static let shared = MenuBarExpansionStore()
    var state = MenuBarExpansionState()
}

private extension UsageVerdict {
    var provider: Provider? {
        switch self {
        case .noData, .allClear: nil
        case let .runsOutEarly(provider, _, _), let .limitReached(provider, _): provider
        }
    }
}

private extension ProviderUsageSnapshot {
    /// A provider with local token usage but no live windows yet.
    static func placeholder(for provider: Provider) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(provider: provider, windows: [], fetchedAt: .distantPast)
    }
}

// MARK: - Layout

/// Sizing and copy for the menu bar popover. The provider list fits its content,
/// never taller than `maxHeight` with the verdict and footer (taller lists scroll).
nonisolated enum MenuBarPopoverLayout {
    static let width: CGFloat = 372
    static let maxHeight: CGFloat = 560

    /// Height for the list's ScrollView: its natural height, capped so the popover
    /// (list + chrome) stays within `maxHeight`. An unmeasured list takes the cap.
    static func scrollHeight(listContentHeight: CGFloat?, chromeHeight: CGFloat) -> CGFloat {
        let available = max(maxHeight - chromeHeight, 0)
        return min(listContentHeight ?? available, available)
    }

    /// "Max 20x plan · $18.40 today · $412 in 30 days", with ", all Macs" (or the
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
    ScrollView {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureGroup(isExpanded: .constant(true)) {
                MenuBarProviderGroupBody(
                    provider: .claude,
                    snapshot: snapshot,
                    status: .rateLimited(until: now.addingTimeInterval(2_520)),
                    now: now,
                    showExtraUsage: true,
                    planAndSpend: MenuBarPopoverLayout.planAndSpendText(
                        planName: "Max 20x", today: 18.40, last30Days: 412.30, source: "all Macs"
                    ),
                    showDetails: {}
                )
                .padding(.top, 10)
            } label: {
                ProviderPaceSummary(snapshot: snapshot, now: now)
            }
        }
        .padding(16)
    }
    .frame(width: MenuBarPopoverLayout.width, height: 420)
}
#endif
