//
//  CLIActivityMonitor.swift
//  AgentUsage
//
//  Watches the CLIs' session logs so Adaptive refresh notices a session starting
//

#if os(macOS)
import CoreServices
import Foundation

/// Reports writes under the agent CLIs' session-log folders. Reading these is
/// free, unlike a provider quota request, so a write is the cheapest early sign
/// that usage is about to move. Needs the same folder access as the log sources.
nonisolated final class CLIActivityMonitor: @unchecked Sendable {
    /// Session-log folders whose writes mean an agent is running.
    static var watchedDirectories: [URL] {
        Constants.claudeProjectsDirectories
            + Constants.codexSessionsDirectories
            + Constants.grokSessionsDirectories
            + [Constants.geminiSessionsDirectory]
    }

    /// FSEvents coalesces writes over this window into one callback.
    private static let latency: CFTimeInterval = 5

    /// Holds the handler for the C callback; retained by the stream itself.
    private final class Handler {
        let onActivity: @Sendable () -> Void
        init(onActivity: @escaping @Sendable () -> Void) { self.onActivity = onActivity }
    }

    private let handler: Handler
    private let queue = DispatchQueue(label: "com.tartinerlabs.AgentUsage.CLIActivityMonitor")
    /// Touched only from the caller's actor (`start`/`stop`).
    private var stream: FSEventStreamRef?
    private var watchedPaths: [String] = []

    init(onActivity: @escaping @Sendable () -> Void) {
        handler = Handler(onActivity: onActivity)
    }

    deinit {
        stop()
    }

    /// Watch whichever of `directories` exist and are readable now. Cheap to call
    /// again: the stream is only rebuilt when that set has changed, such as after
    /// a folder grant or a CLI's first run.
    func start(directories: [URL] = CLIActivityMonitor.watchedDirectories) {
        let paths = directories.map(\.path).filter { FileManager.default.isReadableFile(atPath: $0) }
        guard stream == nil || paths != watchedPaths else { return }
        stop()
        guard !paths.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                _ = Unmanaged<AnyObject>.fromOpaque(info).retain()
                return info
            },
            release: { info in
                guard let info else { return }
                Unmanaged<AnyObject>.fromOpaque(info).release()
            },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue().onActivity()
        }
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            Self.latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)
        ) else { return }

        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return
        }
        self.stream = stream
        watchedPaths = paths
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        watchedPaths = []
    }
}
#endif
