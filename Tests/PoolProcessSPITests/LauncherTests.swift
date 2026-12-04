import Darwin
import Foundation
@testable import PoolProcessSPI
import Synchronization
import Testing

@Suite struct LauncherTests {
    /// SIGKILL cannot be forwarded or caught: only the relaunched copy watching its launcher sees it go.
    @Test(arguments: [SIGKILL, SIGALRM, SIGTERM])
    func theRelaunchedCopyHearsItsLauncherEndHoweverItEnds(signal: Int32) async throws {
        let launcher = Process()
        launcher.executableURL = URL(filePath: "/bin/sleep")
        launcher.arguments = ["30"]
        try launcher.run()
        let stopped = Mutex(false)
        let watch = Launcher.watch(launcher.processIdentifier) { stopped.withLock { $0 = true } }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!stopped.withLock { $0 })

        kill(launcher.processIdentifier, signal)
        let deadline = ContinuousClock.now + .seconds(5)
        while !stopped.withLock({ $0 }), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(stopped.withLock { $0 })
        withExtendedLifetime(watch) { }
    }
}
