import CoreServices
import Foundation
import RedeployCore

/// Calls back on the main queue whenever a deploy, wherever it was started, saves its run.
final class RunWatcher {
    private let onChange: @MainActor () -> Void
    private var stream: FSEventStreamRef?

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        try? FileManager.default.createDirectory(at: Locations.runs, withIntermediateDirectories: true)

        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        stream = FSEventStreamCreate(nil, { _, info, _, paths, _, _ in
            let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            guard let info, paths.contains(where: { $0.hasSuffix("/\(RunStore.recordName)") }) else { return }
            let onChange = Unmanaged<RunWatcher>.fromOpaque(info).takeUnretainedValue().onChange
            MainActor.assumeIsolated { onChange() }
        }, &context, [Locations.runs.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2,
        FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
