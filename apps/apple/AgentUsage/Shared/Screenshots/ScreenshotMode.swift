#if DEBUG
import AgentUsageKit
import Foundation
#if os(macOS)
import AppKit
#endif

/// `--screenshot-data` launches the app on fictional sample data for App Store
/// screenshots (Guideline 2.3.9): no provider calls, no iCloud publishing and an
/// in-memory store, so the user's real usage is never read or overwritten.
///
/// On the Mac, the argument after it names the section to open (a
/// `NavigationTarget` raw value), and `--screenshot-light` forces light mode.
enum ScreenshotMode {
    nonisolated static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("--screenshot-data")
    }

    #if os(iOS)
    /// The usage preview's providers plus two Macs' ledgers, as iPhone and iPad receive them.
    static func makeViewModel() -> UsageViewModel {
        OnboardingStore(platform: .mobile).complete()
        let viewModel = usageDashboardPreviewModel()
        viewModel.seedDeviceLedgersForPreview(phonePreviewLedgers())
        return viewModel
    }
    #endif

    #if os(macOS)
    /// The usage preview's providers plus this Mac's spend.
    static func makeViewModel() -> UsageViewModel {
        let viewModel = usageDashboardPreviewModel()
        seedPreviewSpend(viewModel, [.claude: 1, .codex: 0.25, .grok: 0.05])
        return viewModel
    }

    /// Opens the main window on the requested section at 1440×900 points,
    /// the Mac App Store's 2880×1800 at 2x.
    static func presentMainWindow(open: (NavigationTarget) -> Void) async {
        let arguments = ProcessInfo.processInfo.arguments
        let target = arguments.firstIndex(of: "--screenshot-data")
            .map { $0 + 1 }
            .flatMap { arguments.indices.contains($0) ? NavigationTarget(rawValue: arguments[$0]) : nil }
        if arguments.contains("--screenshot-light") {
            NSApp.appearance = NSAppearance(named: .aqua)
        }
        open(target ?? .section(.dashboard))
        try? await Task.sleep(for: .milliseconds(500))
        if let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
            window.setContentSize(NSSize(width: 1440, height: 900))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    #endif
}
#endif
