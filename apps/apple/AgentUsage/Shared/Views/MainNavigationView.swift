//
//  MainNavigationView.swift
//  AgentUsage
//
//  The app's single top-level navigation container. The Mac and regular-width
//  iPad share one `NavigationSplitView`, whose sidebar floats as Liquid Glass on
//  macOS 26 and iPadOS 26. Compact width (iPhone, narrow iPad) has no room for a
//  sidebar, so it uses a bottom tab bar.
//
//  - Mac: Usage, Spend, History, one row per provider under "Providers", then
//    one row per Settings pane under "Settings". About is the standard About panel.
//  - iPad: Usage, Spend, Settings, then the Providers section.
//  - iPhone: Usage, Spend and Settings tabs. Providers are reached from Usage.
//
//  Only the Liquid Glass tab-bar behaviours are iOS 26, and those sit behind an
//  availability check in `LiquidGlassTabBarBehaviour`.
//

import AgentUsageKit
import SwiftUI

// MARK: - Destinations

/// A fixed top-level destination.
///
/// Raw values persist in `UserDefaults` under `selectedMainWindowTab`; renaming
/// one silently resets the tab people last had open. Cases without a tab
/// (`hasTab == false`) are kept so values written by earlier builds still
/// decode, and they resolve to Usage.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    /// The Usage screen. The raw value predates the rename and must stay.
    case dashboard
    /// What token use would cost at API list prices, by period and provider.
    case spend
    /// Daily peak utilization per provider window. Mac only: the history is
    /// recorded locally and never synced.
    case history
    /// Year in review. No longer a tab: it lives at the bottom of Spend.
    case wrapped
    /// The old compact-width provider list. No longer a tab.
    case providers
    /// A tab on iOS only. The Mac lists each Settings pane in the sidebar instead.
    case settings
    /// No longer a tab: the Mac uses the standard About panel, and iOS folds
    /// About into Settings.
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Usage"
        case .spend: "Spend"
        case .history: "History"
        case .wrapped: "Wrapped"
        case .providers: "Providers"
        case .settings: "Settings"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.50percent"
        case .spend: "dollarsign.circle"
        case .history: "chart.bar"
        case .wrapped: "gift"
        case .providers: "square.stack.3d.up"
        case .settings: "gear"
        case .about: "info.circle"
        }
    }

    /// Whether this section is a tab on the current platform.
    var hasTab: Bool {
        switch self {
        case .dashboard, .spend:
            true
        case .history:
            #if os(macOS)
            true
            #else
            false
            #endif
        case .settings:
            #if os(macOS)
            false
            #else
            true
            #endif
        case .wrapped, .providers, .about:
            false
        }
    }
}

/// Everything the top-level navigation can select: a fixed section, one
/// provider's usage detail, or (on the Mac) one Settings pane.
///
/// String-backed so `@AppStorage` can persist it, and so the values written by
/// earlier builds ("dashboard", "settings", "about", "wrapped", "providers")
/// still decode.
enum NavigationTarget: Hashable, RawRepresentable {
    case section(AppSection)
    case provider(Provider)
    #if os(macOS)
    case settings(SettingsPane)
    #endif

    private static let providerPrefix = "provider."
    private static let settingsPrefix = "settings."

    init?(rawValue: String) {
        if let section = AppSection(rawValue: rawValue) {
            self = .section(section)
            return
        }
        #if os(macOS)
        if rawValue.hasPrefix(Self.settingsPrefix),
           let pane = SettingsPane(rawValue: String(rawValue.dropFirst(Self.settingsPrefix.count))) {
            self = .settings(pane)
            return
        }
        #endif
        guard rawValue.hasPrefix(Self.providerPrefix),
              let provider = Provider(rawValue: String(rawValue.dropFirst(Self.providerPrefix.count)))
        else {
            return nil
        }
        self = .provider(provider)
    }

    var rawValue: String {
        switch self {
        case .section(let section): section.rawValue
        case .provider(let provider): Self.providerPrefix + provider.rawValue
        #if os(macOS)
        case .settings(let pane): Self.settingsPrefix + pane.rawValue
        #endif
        }
    }

    /// The tab to show for this stored selection. A section without a tab, or a
    /// provider while the Providers section is hidden, falls back to Usage, so
    /// the content area is never blank. On the Mac, the old Settings tab opens
    /// the General pane.
    func visibleTab(providersVisible: Bool) -> NavigationTarget {
        switch self {
        #if os(macOS)
        case .section(.settings):
            .settings(.general)
        case .settings:
            self
        #endif
        case .section(let section):
            section.hasTab ? self : .section(.dashboard)
        case .provider:
            providersVisible ? self : .section(.dashboard)
        }
    }
}

// MARK: - Container

struct MainNavigationView: View {
    @Environment(UsageViewModel.self) private var viewModel
    @AppStorage("selectedMainWindowTab") private var selection: NavigationTarget = .section(.dashboard)
    /// The split view's detail stack. Cleared whenever the sidebar selection
    /// changes, so a pushed view never outlives the row that opened it.
    @State private var detailPath = NavigationPath()

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// What each tab has pushed, so an alert can push a page and the sync bar can pop one.
    @State private var tabPaths: [AppSection: NavigationPath] = [:]
    @State private var scrollsToContinuitySync = false
    /// Set by the iPad menu bar, and cleared once the page is open.
    @State private var requestedPage: NavigationTarget?
    @State private var onboardingStore = OnboardingStore(platform: .mobile)
    @Environment(ProStore.self) private var proStore
    @State private var isPresentingPaywall = false
    @State private var paywallSource = PaywallSource.settings
    #endif

    /// Whether the sidebar's Providers section is shown. iPhone and compact
    /// iPad have no sidebar, so providers are reached from Usage instead.
    private var showsProviders: Bool {
        #if os(macOS)
        return true
        #else
        return horizontalSizeClass == .regular
        #endif
    }

    /// `TabView` needs a selection that always matches a visible tab. Resolving on
    /// read rather than rewriting `selection` means a provider stays selected in
    /// storage while the window is narrow, and comes back when it widens again.
    private var tabSelection: Binding<NavigationTarget> {
        Binding(
            get: { selection.visibleTab(providersVisible: showsProviders) },
            set: { selection = $0 }
        )
    }

    var body: some View {
        platformContainer
            .onChange(of: viewModel.availableProviders) { _, providers in
                // A provider's data can go away between refreshes. Without this the
                // selection would point at a tab that no longer exists, leaving the
                // content area blank.
                if case .provider(let provider) = selection, !providers.contains(provider) {
                    selection = .section(.dashboard)
                }
            }
    }

    /// Platform chrome that wraps the shared navigation: window sizing on the
    /// Mac, the neutral control tint and first-run onboarding on iOS. The Mac keeps
    /// the system accent colour.
    @ViewBuilder
    private var platformContainer: some View {
        #if os(macOS)
        splitView
            .frame(minWidth: 760, idealWidth: 920, minHeight: 560, idealHeight: 680)
            // No opaque title band or divider over the grouped forms.
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #else
        Group {
            if horizontalSizeClass == .regular {
                splitView
            } else {
                tabView
            }
        }
        // Nothing to open pages in while setup or the paywall covers the window.
        .focusedSceneValue(\.requestedPage, onboardingStore.isPresented || isPresentingPaywall ? nil : $requestedPage)
        .onChange(of: requestedPage) { _, page in
            guard let page else { return }
            requestedPage = nil
            showPage(page)
        }
        .onAppear {
            presentOnboardingIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showOnboarding)) { _ in
            onboardingStore.present()
        }
        .fullScreenCover(isPresented: onboardingPresentation) {
            ContinuityOnboardingView(
                onComplete: { onboardingStore.complete() },
                onSkip: { onboardingStore.skip() }
            )
            .environment(viewModel)
        }
        .environment(\.presentProPaywall, PresentProPaywallAction { source in
            paywallSource = source
            isPresentingPaywall = true
        })
        .sheet(isPresented: $isPresentingPaywall) {
            ProPaywallView(source: paywallSource)
                .environment(proStore)
        }
        .onChange(of: viewModel.openedAlertProvider, initial: true) { _, provider in
            guard let provider else { return }
            viewModel.openedAlertProvider = nil
            // Either would cover the page.
            isPresentingPaywall = false
            onboardingStore.dismissWithoutCompleting()
            // An old alert can be about a provider that is no longer shared.
            showPage(viewModel.hasProviderData(provider) ? .provider(provider) : .section(.dashboard))
        }
        // Locked widgets open agentusage://pro.
        .onOpenURL { url in
            guard url.scheme == "agentusage", url.host() == "pro", !proStore.isUnlocked else { return }
            paywallSource = .lockedWidget
            isPresentingPaywall = true
        }
        #endif
    }

    /// The fixed sections, in sidebar and tab order.
    private var sections: [AppSection] {
        AppSection.allCases.filter(\.hasTab)
    }

    /// Fixed order, so rows don't move under the pointer between refreshes.
    private var providers: [Provider] {
        Provider.allCases.filter(viewModel.availableProviders.contains)
    }

    /// `List` selection is optional; a deselect keeps the current destination.
    private var sidebarSelection: Binding<NavigationTarget?> {
        Binding(
            get: { tabSelection.wrappedValue },
            set: { if let target = $0 { selection = target } }
        )
    }

    // MARK: Sidebar (Mac, regular-width iPad)

    private var splitView: some View {
        NavigationSplitView {
            List(selection: sidebarSelection) {
                ForEach(sections) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(NavigationTarget.section(section))
                }

                // No heading over an empty list before any usage has arrived.
                if !providers.isEmpty {
                    Section(AppSection.providers.title) {
                        ForEach(providers) { provider in
                            // An explicit size, so the sidebar keeps the logo rather
                            // than ProviderIcon's hidden placeholder symbol.
                            Label {
                                Text(provider.displayName)
                            } icon: {
                                #if os(macOS)
                                ProviderIcon(provider, size: 16)
                                #else
                                ProviderIcon(provider, size: 18)
                                #endif
                            }
                            .tag(NavigationTarget.provider(provider))
                        }
                    }
                }

                #if os(macOS)
                Section(AppSection.settings.title) {
                    ForEach(SettingsPane.sidebarCases) { pane in
                        Label(pane.title, systemImage: pane.systemImage)
                            .tag(NavigationTarget.settings(pane))
                    }
                }
                #endif
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            // `.id` alone doesn't pop the detail column on iPad: the split view
            // keeps the pushed view, so the path is cleared explicitly too.
            NavigationStack(path: $detailPath) {
                destination(for: tabSelection.wrappedValue)
                    #if os(iOS)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { RefreshButton(isCovered: !detailPath.isEmpty) }
                    }
                    #endif
            }
            .id(tabSelection.wrappedValue)
        }
        .onChange(of: tabSelection.wrappedValue) {
            detailPath = NavigationPath()
            #if os(iOS)
            // Picking a row here also leaves what the tabs had pushed in a narrower window.
            tabPaths = [:]
            #endif
        }
    }

    // MARK: Tab bar (compact width)

    #if os(iOS)
    /// Shows the page itself, without anything that was pushed onto it. A provider's page is a
    /// sidebar row at regular width and is pushed from Usage in the tabs.
    private func showPage(_ page: NavigationTarget) {
        detailPath = NavigationPath()
        if case .provider(let provider) = page, horizontalSizeClass != .regular {
            selection = .section(.dashboard)
            tabPaths[.dashboard] = NavigationPath([provider])
        } else {
            selection = page
            if case .section(let section) = page { tabPaths[section] = nil }
        }
    }

    private var tabView: some View {
        TabView(selection: tabSelection) {
            ForEach(sections) { section in
                Tab(section.title, systemImage: section.systemImage, value: NavigationTarget.section(section)) {
                    NavigationStack(path: Binding(
                        get: { tabPaths[section, default: NavigationPath()] },
                        set: { tabPaths[section] = $0 }
                    )) {
                        destination(for: .section(section))
                            .navigationDestination(for: Provider.self) { ProviderDetailView(provider: $0) }
                    }
                }
            }
        }
        .modifier(LiquidGlassTabBarBehaviour(
            onOpenSyncSettings: {
                selection = .section(.settings)
                tabPaths[.settings] = nil
                scrollsToContinuitySync = true
            }
        ))
    }
    #endif

    // MARK: Section content

    @ViewBuilder
    private func destination(for target: NavigationTarget) -> some View {
        switch target {
        case .section(.spend):
            SpendView()
        #if os(macOS)
        case .section(.history):
            historyContent
        #else
        case .section(.settings):
            SettingsView(scrollsToContinuitySync: $scrollsToContinuitySync)
        #endif
        case .provider(let provider):
            ProviderDetailView(provider: provider)
        #if os(macOS)
        case .settings(let pane):
            pane.content
                .navigationTitle(pane.title)
        #endif
        default:
            UsageDashboardView()
                .navigationTitle(AppSection.dashboard.title)
        }
    }

    #if os(macOS)
    /// Hosts the existing trends chart, which carries its own provider and
    /// period pickers and its own empty state.
    private var historyContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Daily peak usage").font(.title.bold())
                Text("Recorded on this Mac.").foregroundStyle(.secondary)
                UsageHistoryView(history: viewModel.usageHistory)
            }
            .frame(maxWidth: 1080, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(AppSection.history.title)
    }
    #endif

    // MARK: Onboarding

    #if os(iOS)
    private func presentOnboardingIfNeeded() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--show-onboarding") {
            onboardingStore.present()
        } else {
            onboardingStore.presentIfNeeded()
        }
        #else
        onboardingStore.presentIfNeeded()
        #endif
    }

    private var onboardingPresentation: Binding<Bool> {
        Binding(
            get: { onboardingStore.isPresented },
            set: { isPresented in
                if !isPresented {
                    onboardingStore.dismissWithoutCompleting()
                }
            }
        )
    }
    #endif
}

// MARK: - Refresh button

#if os(iOS)
/// Checks for newer usage at regular width, which has no sync bar.
private struct RefreshButton: View {
    private struct Note: Identifiable {
        let text: String
        var id: String { text }
    }

    /// Whether a pushed page hides the button, so there is nothing to show a note beside.
    let isCovered: Bool

    @Environment(UsageViewModel.self) private var viewModel
    @State private var note: Note?

    var body: some View {
        Button("Refresh", systemImage: "arrow.clockwise") {
            Task { await viewModel.refreshOnRequest() }
        }
        .disabled(viewModel.isRefreshing)
        .accessibilityLabel("Check for new usage from your Mac")
        .popover(item: $note) { note in
            Text(note.text)
                .font(.subheadline)
                .padding()
                .presentationCompactAdaptation(.popover)
        }
        .onChange(of: viewModel.refreshNote) { _, text in
            note = isCovered ? nil : text.map(Note.init)
        }
    }
}
#endif

// MARK: - Liquid Glass behaviours

/// The iOS 26 tab-bar behaviour: the bar minimizes as content scrolls away, and
/// `SyncStatusTabAccessory` rides above it on every tab. A no-op on older
/// systems, which keep the standard bar and the dashboard's offline banner.
private struct LiquidGlassTabBarBehaviour: ViewModifier {
    #if os(iOS)
    var onOpenSyncSettings: () -> Void = {}
    #endif

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26, *) {
            content
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory {
                    SyncStatusTabAccessory(onOpenSyncSettings: onOpenSyncSettings)
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if DEBUG
#Preview("Navigation root") {
    #if os(iOS)
    // Past first-run onboarding, so the preview shows the tabs.
    let _ = OnboardingStore(platform: .mobile).complete()
    MainNavigationView()
        .environment(usageDashboardPreviewModel())
        .environment(ProStore())
    #else
    // Always open the overview without changing the app's saved sidebar selection.
    let defaults = UserDefaults(suiteName: "AgentUsage.NavigationPreview")!
    let _ = defaults.set(NavigationTarget.section(.dashboard).rawValue, forKey: "selectedMainWindowTab")
    MainNavigationView()
        .defaultAppStorage(defaults)
        .environment(ScreenshotMode.makeViewModel())
        .frame(width: 1120, height: 740)
    #endif
}
#endif
