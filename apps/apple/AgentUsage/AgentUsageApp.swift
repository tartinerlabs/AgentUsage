//
//  AgentUsageApp.swift
//  AgentUsage
//
//  Created by Tartiner Labs on 31/12/25.
//

import AgentUsageKit
import SwiftUI
#if os(macOS)
import OSLog
import SwiftData
#endif

@main
struct AgentUsageApp: App {
    @State private var viewModel: UsageViewModel

    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // Direct-distribution updater support is dormant while releases use App Store/TestFlight.
    // @StateObject private var updaterController = UpdaterController()
    @AppStorage("selectedMainWindowTab") private var selectedTab: NavigationTarget = .section(.dashboard)
    @AppStorage(Constants.commandQClosesWindowKey) private var commandQClosesWindow = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var onboardingStore = OnboardingStore(platform: .mac)

    let modelContainer: ModelContainer
    #else
    @UIApplicationDelegateAdaptor(iOSAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var backgroundRefreshCoordinator: BackgroundRefreshCoordinator
    @State private var proStore: ProStore
    private static var didCaptureLaunch = false
    #endif

    init() {
        // One-time migration; unsuccessful Keychain cleanup retries on a later launch.
        if !Self.isRunningTests {
            KeychainHelper.deleteLegacyClaudeCredentials()
            Analytics.setUp()
        }
        #if os(macOS)
        // Resolve any user-granted folder bookmarks and begin holding their security
        // scope before any log-reading service runs, so reads under the sandbox succeed.
        _ = SandboxFolderAccessService.shared

        // Initialize SwiftData container
        let schema = Schema(versionedSchema: TokenUsageSchemaV3.self)
        let modelConfiguration: ModelConfiguration
        #if DEBUG
        // Screenshots must not read or write the user's real token history.
        let inMemoryStore = Self.isRunningTests || ScreenshotMode.isActive
        #else
        let inMemoryStore = Self.isRunningTests
        #endif
        if inMemoryStore {
            modelConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        } else {
            // Pin the store to the App Group container explicitly. SwiftData otherwise
            // defaults into the group container only implicitly (because the app-groups
            // entitlement is present); making it explicit ensures the existing store is
            // never relocated/orphaned by entitlement changes.
            //
            // `cloudKitDatabase: .none` disables SwiftData's automatic iCloud mirroring.
            // The app now carries a CloudKit entitlement (for `UsageSyncService`), which
            // SwiftData would otherwise take as a cue to sync this store — failing at
            // launch because these @Model types have non-optional attributes without
            // defaults. This local token/history store must stay local; only
            // `UsageSyncService` uses CloudKit, via its own container and records.
            modelConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                groupContainer: .identifier(Constants.appGroupIdentifier),
                cloudKitDatabase: .none
            )
        }

        // A corrupt store or a failed migration must not be an unrecoverable launch
        // crash: the persisted token/history data is a local cache rebuilt from the
        // CLI logs, so fall back to an in-memory store and let the app run degraded.
        do {
            modelContainer = try ModelContainer(
                for: schema,
                migrationPlan: TokenUsageMigrationPlan.self,
                configurations: [modelConfiguration]
            )
        } catch {
            Logger.viewModel.error("Persistent ModelContainer unavailable, falling back to in-memory: \(error.localizedDescription)")
            do {
                modelContainer = try ModelContainer(
                    for: schema,
                    configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
                )
            } catch {
                fatalError("Could not initialize an in-memory ModelContainer: \(error)")
            }
        }

        // Use DependencyContainer for view model creation
        #if DEBUG
        _viewModel = State(initialValue: ScreenshotMode.isActive
            ? ScreenshotMode.makeViewModel()
            : DependencyContainer.createUsageViewModel(modelContext: modelContainer.mainContext))
        #else
        _viewModel = State(initialValue: DependencyContainer.createUsageViewModel(
            modelContext: modelContainer.mainContext
        ))
        #endif
        #else
        #if DEBUG
        let viewModel = ScreenshotMode.isActive
            ? ScreenshotMode.makeViewModel()
            : DependencyContainer.createUsageViewModel()
        #else
        let viewModel = DependencyContainer.createUsageViewModel()
        #endif
        _viewModel = State(initialValue: viewModel)

        let coordinator = BackgroundRefreshCoordinator(
            scheduler: SystemBackgroundRefreshScheduler(),
            refresh: { await viewModel.refresh(force: true) },
            refreshFrequency: { viewModel.refreshInterval }
        )
        _backgroundRefreshCoordinator = State(initialValue: coordinator)

        let proStore = ProStore()
        proStore.onChange = { unlocked in
            await viewModel.setProUnlocked(unlocked)
        }
        _proStore = State(initialValue: proStore)

        // Silent CloudKit pushes can relaunch iOS without a scene. Wire the
        // view model at process start so `didReceiveRemoteNotification` can
        // refresh Live Activities without waiting for WindowGroup.onAppear.
        appDelegate.viewModel = viewModel
        if !Self.isRunningTests {
            coordinator.start()
            // Started at process start, not from a view, so a refund that
            // arrives during a background launch still ends Live Activities.
            proStore.start()
            Task { await viewModel.ensureSilentPushSubscription() }
        }
        #endif
    }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    #if os(macOS)
    /// Show setup on a new install. Completion and skipping are persisted separately
    /// so dismissing the window does not silently mark setup as finished.
    private var shouldPresentOnboardingAtLaunch: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--show-onboarding") {
            return true
        }
        if ScreenshotMode.isActive { return false }
        #endif
        guard !Self.isRunningTests else { return false }
        return onboardingStore.shouldPresent
    }

    /// Selects `target` in the main window, then opens and activates it — the
    /// same steps the popover's Settings button takes.
    private func openMainWindow(to target: NavigationTarget) {
        selectedTab = target
        openWindow(id: Constants.mainWindowID)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Opens the provider's page, or Usage without one that has data: an old alert can be about
    /// a provider that has since been turned off.
    private func openPage(of provider: Provider?) {
        appDelegate.openedAlertProvider = nil
        if let provider, viewModel.hasProviderData(provider) {
            openMainWindow(to: .provider(provider))
        } else {
            openMainWindow(to: .section(.dashboard))
        }
    }

    #endif

    @SceneBuilder
    var body: some Scene {
        #if os(macOS)
        // Main window (opened from menu bar)
        Window(Constants.appDisplayName, id: Constants.mainWindowID) {
            MainNavigationView()
                .environment(viewModel)
                // .environmentObject(updaterController)
                .task {
                    // The unit-test host launches the full app; don't let it hit the real
                    // usage endpoint with the user's credentials on every test run.
                    guard !Self.isRunningTests else { return }
                    await viewModel.initializeIfNeeded()
                }
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)
        .commands {
            // Standard About panel with the app's credits (also in the status item menu).
            CommandGroup(replacing: .appInfo) {
                Button("About \(Constants.appDisplayName)") {
                    AppDelegate.showAboutPanel()
                }
            }

            // Settings lives in the window's sidebar, so ⌘, opens the window there.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    openMainWindow(to: .settings(.general))
                }
                .keyboardShortcut(",")
            }

            if commandQClosesWindow {
                CommandGroup(replacing: .appTermination) {
                    Button("Close Window") {
                        AppDelegate.closeMainWindows()
                    }
                    .keyboardShortcut("q")

                    Button("Quit \(Constants.appDisplayName)") {
                        NSApp.terminate(nil)
                    }
                }
            }
        }

        // First-run local data access setup. Presented at launch while pending
        // and reopened on demand from Settings via `.showOnboarding`.
        Window(Constants.appDisplayName, id: Constants.onboardingWindowID) {
            DataAccessOnboardingView(
                onComplete: {
                    onboardingStore.complete()
                    dismissWindow(id: Constants.onboardingWindowID)
                },
                onOpenDashboard: {
                    onboardingStore.complete()
                    dismissWindow(id: Constants.onboardingWindowID)
                    openMainWindow(to: .section(.dashboard))
                },
                onSkip: {
                    onboardingStore.skip()
                    dismissWindow(id: Constants.onboardingWindowID)
                }
            )
            .windowMinimizeBehavior(.disabled)
            .windowResizeBehavior(.disabled)
            .onAppear { onboardingStore.present() }
            // Closing with the window button must not count as finishing setup.
            .onDisappear { onboardingStore.dismissWithoutCompleting() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        // `.presented` is not honoured alongside a MenuBarExtra, so launch
        // presentation is driven explicitly from the menu bar label's task.
        .defaultLaunchBehavior(.suppressed)

        // Menu bar popover
        MenuBarExtra {
            MenuBarView()
                .environment(viewModel)
                // .environmentObject(updaterController)
        } label: {
            MenuBarIconView()
                .environment(viewModel)
                .task {
                    guard !Self.isRunningTests else { return }
                    await viewModel.initializeIfNeeded()
                }
                .task {
                    // Refresh immediately when the user grants local data access
                    // from the first-run onboarding, without waiting for the next cycle.
                    for await _ in NotificationCenter.default.notifications(named: .localDataAccessGranted) {
                        _ = await viewModel.refresh(force: true)
                    }
                }
                .task {
                    // Present first-run setup on launch, and again whenever
                    // "Run Setup Again" in Settings posts `.showOnboarding`.
                    #if DEBUG
                    if ScreenshotMode.isActive {
                        await ScreenshotMode.presentMainWindow { openMainWindow(to: $0) }
                    }
                    #endif
                    if shouldPresentOnboardingAtLaunch {
                        openWindow(id: Constants.onboardingWindowID)
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    for await _ in NotificationCenter.default.notifications(named: .showOnboarding) {
                        openWindow(id: Constants.onboardingWindowID)
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
                .task {
                    // Status item right-click menu: Refresh.
                    for await _ in NotificationCenter.default.notifications(named: .refreshUsageRequested) {
                        _ = await viewModel.refresh(force: true)
                    }
                }
                .task {
                    // Status item right-click menu: Open Window. An alert the user opens names
                    // its provider as the object.
                    let requests = NotificationCenter.default.notifications(named: .showDashboard)
                    if let provider = appDelegate.openedAlertProvider { openPage(of: provider) }
                    for await request in requests { openPage(of: request.object as? Provider) }
                }
                .task {
                    // Status item right-click menu: Settings…. A pane can be named as the object.
                    for await notification in NotificationCenter.default.notifications(named: .showSettings) {
                        openMainWindow(to: .settings(notification.object as? SettingsPane ?? .general))
                    }
                }
        }
        .menuBarExtraStyle(.window)
        #else
        WindowGroup {
            MainNavigationView()
                .environment(viewModel)
                .environment(proStore)
                .task {
                    await viewModel.handleScenePhase(scenePhase)
                }
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    // Silent pushes and background tasks also launch the app; count a
                    // launch only when the user first sees it.
                    guard newPhase == .active, !Self.didCaptureLaunch else { return }
                    Self.didCaptureLaunch = true
                    let platform = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
                    Analytics.capture(.appLaunched, ["platform": platform])
                }
                .onChange(of: scenePhase) { _, newPhase in
                    Task { await viewModel.handleScenePhase(newPhase) }
                    if newPhase == .active {
                        Task {
                            await viewModel.refreshNotificationPermissionState()
                            await viewModel.refreshContinuitySync()
                        }
                        if !Self.isRunningTests {
                            Task { await proStore.refreshEntitlement() }
                        }
                    } else if newPhase == .background {
                        backgroundRefreshCoordinator.schedule()
                    }
                }
                .onChange(of: viewModel.refreshInterval) { _, _ in
                    // The pending request carries the old interval — and switching
                    // away from Manual has to submit one, since Manual cancels
                    // without re-submitting.
                    backgroundRefreshCoordinator.schedule()
                }
        }
        .commands { MobileCommands(viewModel: viewModel) }
        #endif
    }
}

#if os(iOS)
extension FocusedValues {
    /// Where a menu command puts the page to open in the active window.
    @Entry var requestedPage: Binding<NavigationTarget?>?
}

/// The iPad menu bar, and the shortcuts listed while Command is held. Everything here is also
/// in the app itself, because the menu bar is usually hidden.
private struct MobileCommands: Commands {
    let viewModel: UsageViewModel
    @FocusedValue(\.requestedPage) private var requestedPage

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Refresh", systemImage: "arrow.clockwise") {
                Task { await viewModel.refreshOnRequest() }
            }
            .keyboardShortcut("r")
            .disabled(requestedPage == nil || viewModel.isRefreshing)
        }

        // The system's own Settings item opens the app's page in the Settings app.
        CommandGroup(after: .appSettings) {
            pageButton("In-App Settings…", systemImage: "gear", page: .section(.settings))
        }

        CommandGroup(before: .sidebar) {
            // Without a section, the items are listed in reverse.
            Section {
                sectionButton(.dashboard).keyboardShortcut("1")
                sectionButton(.spend).keyboardShortcut("2")
                sectionButton(.settings).keyboardShortcut("3")
                Menu(AppSection.providers.title, systemImage: AppSection.providers.systemImage) {
                    ForEach(Provider.allCases.filter(viewModel.availableProviders.contains)) { provider in
                        Button(provider.displayName) { requestedPage?.wrappedValue = .provider(provider) }
                    }
                }
                .disabled(requestedPage == nil || viewModel.availableProviders.isEmpty)
            }
        }
    }

    private func sectionButton(_ section: AppSection) -> some View {
        pageButton(section.title, systemImage: section.systemImage, page: .section(section))
    }

    private func pageButton(_ title: String, systemImage: String, page: NavigationTarget) -> some View {
        Button(title, systemImage: systemImage) { requestedPage?.wrappedValue = page }
            .disabled(requestedPage == nil)
    }
}
#endif
