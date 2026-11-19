import Foundation
import os
import Testing

/// The tests here run one at a time. They share the main thread, its queue and
/// AppKit's focus: side by side, one test's queued focus change lands in the
/// middle of another while the first one waits.
@Suite(.serialized, .failsIfTheProcessEndsEarly)
enum OnTheMainThread {}

/// The test runner waits in the main run loop, and the process exits with status 0
/// when anything stops that loop. AppKit stops it to deliver events, so a test can
/// end the run halfway and still look green. This turns such an exit into a failure.
struct EndsEarlyGuard: SuiteTrait, TestScoping {
    private static let running = OSAllocatedUnfairLock(initialState: false)
    private static let registered: Void = {
        atexit {
            guard EndsEarlyGuard.running.withLock({ $0 }) else { return }
            fputs("error: the process exited while the UI tests were still running, so the rest never ran.\n", stderr)
            _exit(1)
        }
    }()

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        Self.registered
        Self.running.withLock { $0 = true }
        defer { Self.running.withLock { $0 = false } }
        try await function()
    }
}

extension Trait where Self == EndsEarlyGuard {
    static var failsIfTheProcessEndsEarly: Self { EndsEarlyGuard() }
}
