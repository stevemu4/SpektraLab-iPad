//  HelperProcess.swift — the little of Foundation's `Process` that LibraryHost uses, on
//  posix_spawn, because `Process` is unavailable in Mac Catalyst. The Mac app is not
//  sandboxed, so it may start the helper in its bundle as the desktop app does.
//
//  **The iPad build** starts no process: iPadOS does not let an app spawn one. spklib is
//  linked into the app there (tools/build_engine_ios.sh), and `run()` serves the helper's
//  protocol on a thread of its own (`spklib_serve_fds`, vendor/spklib/ios/spklib_serve.cpp)
//  over the same three pipes, so LibraryHost cannot tell the two apart: the "ready" line
//  first, one reply per request, and the pipes closing when it ends.

import Darwin
import Foundation

final class HelperProcess: @unchecked Sendable {
    var executableURL: URL?
    var arguments: [String] = []
    var standardInput: Pipe?
    var standardOutput: Pipe?
    var standardError: Pipe?

    private let lock = NSLock()
    private var pid: pid_t = 0
    private var exited = false

    var isRunning: Bool { lock.withLock { pid != 0 && !exited } }

    #if os(iOS) && !targetEnvironment(macCatalyst) && SPK_ENGINE
    /// The helper as a thread: `arguments`' `--store DIR` is its store, as on the command line.
    func run() throws {
        guard let input = standardInput, let output = standardOutput else { throw POSIXError(.EINVAL) }
        let store = arguments.firstIndex(of: "--store").flatMap { arguments.dropFirst($0 + 1).first } ?? ""
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        // The loop's own copies of the far ends; ours are closed below, as after a spawn, so the loop's
        // closing them is what the reader sees as the helper exiting.
        let inFD = dup(input.fileHandleForReading.fileDescriptor)
        let outFD = dup(output.fileHandleForWriting.fileDescriptor)
        let errFD = standardError.map { dup($0.fileHandleForWriting.fileDescriptor) } ?? -1
        guard inFD >= 0, outFD >= 0, standardError == nil || errFD >= 0 else {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EMFILE)
            if inFD >= 0 { close(inFD) }
            if outFD >= 0 { close(outFD) }
            if errFD >= 0 { close(errFD) }
            throw error
        }
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        try? standardError?.fileHandleForWriting.close()
        lock.withLock { pid = 1; exited = false }
        let thread = Thread { [weak self] in
            _ = store.withCString { spklib_serve_fds(inFD, outFD, errFD, $0) }
            self?.lock.withLock { self?.exited = true }
        }
        thread.name = "spklib (in-app library helper)"
        thread.stackSize = 8 << 20          // SQLite and the JSON parser recurse; a thread's default is 512 KB
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// Wake a worker waiting for input after a failed startup or a cancelled connection.
    func terminate() { try? standardInput?.fileHandleForWriting.close() }
    #elseif targetEnvironment(macCatalyst) || os(macOS)
    func run() throws {
        guard let executableURL else { throw POSIXError(.ENOENT) }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if let p = standardInput { posix_spawn_file_actions_adddup2(&actions, p.fileHandleForReading.fileDescriptor, 0) }
        if let p = standardOutput { posix_spawn_file_actions_adddup2(&actions, p.fileHandleForWriting.fileDescriptor, 1) }
        if let p = standardError { posix_spawn_file_actions_adddup2(&actions, p.fileHandleForWriting.fileDescriptor, 2) }
        let argv = [executableURL.path] + arguments
        var cargs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        defer { cargs.forEach { free($0) } }
        var child: pid_t = 0
        // Only the three descriptors above, nothing else of the app's: without this the helper
        // inherits the write end of its own stdin, never reads EOF, and outlives a killed app.
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        let rc = posix_spawn(&child, executableURL.path, &actions, &attributes, &cargs, environ)
        guard rc == 0 else { throw POSIXError(POSIXErrorCode(rawValue: rc) ?? .EPERM) }
        // The child holds its ends now; ours are closed, so its exit closes stdout for the reader.
        try? standardInput?.fileHandleForReading.close()
        try? standardOutput?.fileHandleForWriting.close()
        try? standardError?.fileHandleForWriting.close()
        lock.withLock { pid = child }
        Thread.detachNewThread { [weak self] in
            var status: Int32 = 0
            while waitpid(child, &status, 0) == -1 && errno == EINTR {}
            self?.lock.withLock { self?.exited = true }
        }
    }

    func terminate() {
        let p = lock.withLock { exited ? 0 : pid }
        if p != 0 { kill(p, SIGTERM) }
    }
    #else
    func run() throws { throw POSIXError(.ENOTSUP) }
    func terminate() {}
    #endif
}
