import Darwin
import Foundation
import SwiftMacros
import Synchronization

/// macOS charges a child process's privacy access to the app that launched it (Terminal, an
/// editor, an agent). Relaunching with responsibility disclaimed makes `pool` its own TCC client,
/// so the Photos grant belongs to `day.pool.cli` whichever app runs it.
public enum Responsibility: Sendable {
    private static let marker = "POOL_RESPONSIBILITY_DISCLAIMED"
    /// The original process's pid, read once by the copy it relaunched; what that copy starts never sees it.
    private static let launcherKey = "POOL_LAUNCHER_PID"
    private static let launcherWatch = Mutex<(any DispatchSourceProcess)?>(nil)

    /// Returns in the relaunched process; the original process waits for it and exits with its status.
    /// The relaunched process ends when the original one does, however it ended.
    public static func disclaimIfNeeded() {
        let current = ProcessInfo.processInfo.environment
        guard current[marker] == nil else {
            guard let launcher = current[launcherKey].flatMap(pid_t.init) else { return }
            unsetenv(launcherKey)
            let stop: @Sendable () -> Void = { exit(128 + SIGHUP) }
            launcherWatch.withLock { $0 = Launcher.watch(launcher, then: stop) }
            // Gone before the watch began: launchd adopted this process.
            if getppid() != launcher { stop() }
            return
        }
        guard let path = Bundle.main.executablePath else { return }

        var attributes: posix_spawnattr_t?
        guard posix_spawnattr_init(&attributes) == 0 else { return }
        defer { posix_spawnattr_destroy(&attributes) }
        guard let disclaim = Self.setDisclaim(), disclaim(&attributes, 1) == 0 else { return }

        let environment = current.merging([marker: "1", launcherKey: "\(getpid())"]) { $1 }
            .map { "\($0.key)=\($0.value)" }
        let arguments = [path] + CommandLine.arguments.dropFirst()
        var argv = arguments.map { strdup($0) } + [nil]
        var envp = environment.map { strdup($0) } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }

        var child: pid_t = 0
        guard posix_spawn(&child, path, nil, &attributes, &argv, &envp) == 0 else { return }
        // Signals sent to this pid (a harness's SIGINT, `timeout`'s SIGTERM) must reach the child,
        // which does the work. A terminal's Ctrl-C reaches both; the child ignores the repeat.
        let forwarded = [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { [child] in kill(child, number) }
            source.resume()
            return source
        }
        defer { forwarded.forEach { $0.cancel() } }
        var status: Int32 = 0
        while waitpid(child, &status, 0) == -1, errno == EINTR { }
        let signalNumber = status & 0x7F
        exit(signalNumber == 0 ? (status >> 8) & 0xFF : 128 + signalNumber)
    }
}

/// A launcher killed by a signal it cannot forward (SIGKILL, or SIGALRM from a harness's deadline) would
/// otherwise leave its relaunched copy working for nobody, holding the index lock.
enum Launcher {
    static func watch(_ launcher: pid_t, then stop: @escaping @Sendable () -> Void) -> any DispatchSourceProcess {
        let source = DispatchSource.makeProcessSource(identifier: launcher, eventMask: .exit, queue: .global())
        source.setEventHandler(handler: stop)
        source.resume()
        return source
    }
}

extension Responsibility {
    private typealias SetDisclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32

    /// Private libsystem SPI that terminal apps use for the same purpose, looked up by an
    /// obfuscated name; without it `pool` runs in place and its Photos access falls to the parent app.
    private static func setDisclaim() -> SetDisclaim? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), #Obfuscate("responsibility_spawnattrs_setdisclaim")) else { return nil }
        return unsafeBitCast(symbol, to: SetDisclaim.self)
    }
}
