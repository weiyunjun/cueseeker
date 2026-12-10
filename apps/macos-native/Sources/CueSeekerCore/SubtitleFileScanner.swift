import Darwin
import Foundation
import Network

public enum IndexIOError: LocalizedError, Equatable, Sendable {
    case networkOffline
    case idleReadTimeout(isRemote: Bool, protocolKind: RemoteMediaProtocol?)

    public var errorDescription: String? {
        switch self {
        case .networkOffline:
            return "Network connection failed. Connect to a network and try again."
        case .idleReadTimeout(true, let proto):
            let name = proto.map { switch $0 { case .webdav: "WebDAV"; case .smb: "SMB"; case .ftp: "FTP"; case .nfs: "NFS" } } ?? "Remote"
            return "Failed to connect to \(name) server. Check the server and try again."
        case .idleReadTimeout(false, _):
            return "Failed to read local folder. Make sure the folder is accessible and try again."
        }
    }
}

/// Lightweight per-task watchdog for indexing Stages 1–4.
public final class IndexReadWatchdog: @unchecked Sendable {
    public static let defaultIdleTimeoutSeconds: TimeInterval = 15.0
    private static let threadContextKey = "com.cueseeker.index.watchdog.context"
    private static let detachedIOQueue = DispatchQueue(label: "com.cueseeker.index.detached-io", qos: .userInitiated, attributes: .concurrent)

    private final class ThreadContext: NSObject {
        let watchdog: IndexReadWatchdog
        let opID: UInt64
        init(_ watchdog: IndexReadWatchdog, _ opID: UInt64) { self.watchdog = watchdog; self.opID = opID }
    }

    private struct OpSlot {
        var ioActive = false
        var lastProgress = ProcessInfo.processInfo.systemUptime
        var cancelHooks: [UInt64: @Sendable () -> Void] = [:]
        var detach: (@Sendable (Error) -> Void)?
    }

    private final class OnceBox<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var cont: CheckedContinuation<T, Error>?
        func install(_ c: CheckedContinuation<T, Error>) { lock.withLock { cont = c } }
        func resume(_ result: Result<T, Error>) {
            let c = lock.withLock { defer { cont = nil }; return cont }
            c?.resume(with: result)
        }
    }

    public let isRemote: Bool
    public let protocolKind: RemoteMediaProtocol?
    public let idleTimeoutSeconds: TimeInterval

    private let lock = NSLock()
    private let monitorQueue = DispatchQueue(label: "com.cueseeker.index.watchdog.monitor", qos: .utility)
    private var pathMonitor: NWPathMonitor?
    private var initialPathSem: DispatchSemaphore?
    private var hasInitialPath = false
    private var networkOffline = false
    private var timer: DispatchSourceTimer?
    private var nextID: UInt64 = 1
    private var ops: [UInt64: OpSlot] = [:]
    private var abortErrorValue: Error?
    private var stopped = false

    public init(folder: URL, idleTimeoutSeconds: TimeInterval = defaultIdleTimeoutSeconds) {
        self.isRemote = folder.isRemoteMediaURL
        self.protocolKind = folder.remoteMediaProtocol
        self.idleTimeoutSeconds = max(0.05, idleTimeoutSeconds)
    }

    deinit { stop() }

    public func start() {
        let startedTimer: DispatchSourceTimer? = lock.withLock {
            guard !stopped, timer == nil else { return nil }
            if isRemote {
                let monitor = NWPathMonitor()
                initialPathSem = DispatchSemaphore(value: 0)
                monitor.pathUpdateHandler = { [weak self] path in
                    self?.handleNetworkUpdate(path.availableInterfaces.contains { $0.type != .loopback })
                }
                pathMonitor = monitor
                monitor.start(queue: monitorQueue)
            }
            let src = DispatchSource.makeTimerSource(queue: monitorQueue)
            let ms = max(25, min(250, Int((idleTimeoutSeconds * 250.0).rounded())))
            src.schedule(deadline: .now() + .milliseconds(ms), repeating: .milliseconds(ms))
            src.setEventHandler { [weak self] in self?.checkIdleTimeouts() }
            timer = src
            return src
        }
        startedTimer?.resume()
    }

    public func stop() {
        let (t, m, sem): (DispatchSourceTimer?, NWPathMonitor?, DispatchSemaphore?) = lock.withLock {
            stopped = true
            let pair = (timer, pathMonitor, hasInitialPath ? nil : initialPathSem)
            timer = nil; pathMonitor = nil; hasInitialPath = true
            return pair
        }
        sem?.signal(); t?.cancel(); m?.cancel()
    }

    public func cancel() { abort(with: CancellationError()) }
    public func currentAbortError() -> Error? { lock.withLock { abortErrorValue } }

    public func isNetworkOfflineNow() -> Bool {
        guard isRemote else { return false }
        let (offline, sem): (Bool, DispatchSemaphore?) = lock.withLock { (networkOffline, hasInitialPath ? nil : initialPathSem) }
        if offline { return true }
        if let sem { _ = sem.wait(timeout: .now() + .milliseconds(100)) }
        return lock.withLock { networkOffline }
    }

    public func runDetached<T: Sendable>(
        on queue: DispatchQueue? = nil,
        _ work: @escaping @Sendable () throws -> T
    ) async throws -> T {
        if let err = currentAbortError() { throw err }
        try Task.checkCancellation()
        let opID: UInt64 = lock.withLock { let id = nextID; nextID &+= 1; ops[id] = OpSlot(); return id }
        let box = OnceBox<T>()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                box.install(cont)
                let existing: Error? = lock.withLock {
                    if let err = abortErrorValue { ops.removeValue(forKey: opID); return err }
                    ops[opID]?.detach = { box.resume(.failure($0)) }
                    return nil
                }
                if let existing { box.resume(.failure(existing)); return }

                (queue ?? Self.detachedIOQueue).async { [weak self] in
                    guard let self else { box.resume(.failure(CancellationError())); return }
                    let dict = Thread.current.threadDictionary
                    let prev = dict[Self.threadContextKey]
                    dict[Self.threadContextKey] = ThreadContext(self, opID)
                    defer {
                        if let prev { dict[Self.threadContextKey] = prev } else { dict.removeObject(forKey: Self.threadContextKey) }
                        self.lock.withLock { _ = self.ops.removeValue(forKey: opID) }
                    }
                    do {
                        let value = try work()
                        box.resume(self.currentAbortError().map(Result.failure) ?? .success(value))
                    } catch {
                        if let abortErr = self.currentAbortError() {
                            box.resume(.failure(abortErr))
                        } else if self.isRemote, self.isNetworkOfflineNow() {
                            self.abort(with: IndexIOError.networkOffline)
                            box.resume(.failure(IndexIOError.networkOffline))
                        } else {
                            box.resume(.failure(error))
                        }
                    }
                }
            }
        } onCancel: { self.abort(with: CancellationError()) }
    }

    private static var currentContext: ThreadContext? { Thread.current.threadDictionary[threadContextKey] as? ThreadContext }
    public static var current: IndexReadWatchdog? { currentContext?.watchdog }
    public static var currentIdleTimeoutSeconds: TimeInterval { currentContext?.watchdog.idleTimeoutSeconds ?? defaultIdleTimeoutSeconds }
    public static var isCurrentAborted: Bool { currentContext?.watchdog.currentAbortError() != nil }

    public static func checkCurrentAborted() throws {
        if let err = currentContext?.watchdog.currentAbortError() { throw err }
        try Task.checkCancellation()
    }

    public static func withActiveIO<R>(_ body: () throws -> R) rethrows -> R { try withIOState(true, body) }
    public static func withLocalCompute<R>(_ body: () throws -> R) rethrows -> R { try withIOState(false, body) }

    private static func withIOState<R>(_ active: Bool, _ body: () throws -> R) rethrows -> R {
        guard let ctx = currentContext else { return try body() }
        let prev = ctx.watchdog.setIOActive(active, for: ctx.opID, resetProgress: active)
        defer { _ = ctx.watchdog.setIOActive(prev, for: ctx.opID, resetProgress: !active && prev) }
        return try body()
    }

    public static func reportCurrentIOProgress() {
        guard let ctx = currentContext else { return }
        ctx.watchdog.reportIOProgress(for: ctx.opID)
    }

    public static func currentIOStateUpdater() -> (@Sendable (Bool, Bool) -> Void)? {
        guard let ctx = currentContext else { return nil }
        return { [wd = ctx.watchdog, opID = ctx.opID] active, didReadBytes in
            if didReadBytes { wd.reportIOProgress(for: opID) }
            else { _ = wd.setIOActive(active, for: opID, resetProgress: active) }
        }
    }

    public static func currentProgressReporter() -> (@Sendable () -> Void)? {
        guard let ctx = currentContext else { return nil }
        return { [wd = ctx.watchdog, opID = ctx.opID] in wd.reportIOProgress(for: opID) }
    }

    public static func registerCurrentCancelHook(_ hook: @escaping @Sendable () -> Void) -> (@Sendable () -> Void)? {
        guard let ctx = currentContext else { return nil }
        let opID = ctx.opID
        let wd = ctx.watchdog
        let hookID: UInt64? = wd.lock.withLock {
            guard wd.abortErrorValue == nil else { return nil }
            let id = wd.nextID; wd.nextID &+= 1
            wd.ops[opID]?.cancelHooks[id] = hook
            return id
        }
        guard let hookID else { hook(); return {} }
        return { [weak wd] in wd?.lock.withLock { _ = wd?.ops[opID]?.cancelHooks.removeValue(forKey: hookID) } }
    }

    private func handleNetworkUpdate(_ hasInterface: Bool) {
        let sem: DispatchSemaphore? = lock.withLock {
            let s = hasInitialPath ? nil : initialPathSem
            hasInitialPath = true; networkOffline = !hasInterface
            return s
        }
        sem?.signal()
        if !hasInterface { abort(with: IndexIOError.networkOffline) }
    }

    private func checkIdleTimeouts() {
        let now = ProcessInfo.processInfo.systemUptime
        let timedOut = lock.withLock {
            abortErrorValue == nil && ops.values.contains { $0.ioActive && now - $0.lastProgress >= idleTimeoutSeconds }
        }
        if timedOut { abort(with: IndexIOError.idleReadTimeout(isRemote: isRemote, protocolKind: protocolKind)) }
    }

    func abort(with error: Error) {
        let (hooks, detachers): ([@Sendable () -> Void], [@Sendable (Error) -> Void]) = lock.withLock {
            guard abortErrorValue == nil else { return ([], []) }
            abortErrorValue = error
            var h: [@Sendable () -> Void] = []; var d: [@Sendable (Error) -> Void] = []
            for id in ops.keys {
                h.append(contentsOf: ops[id]!.cancelHooks.values)
                if let detach = ops[id]!.detach { d.append(detach); ops[id]!.detach = nil }
            }
            return (h, d)
        }
        hooks.forEach { $0() }
        detachers.forEach { $0(error) }
    }

    private func setIOActive(_ active: Bool, for opID: UInt64, resetProgress: Bool) -> Bool {
        lock.withLock {
            let prev = ops[opID]?.ioActive ?? false
            ops[opID]?.ioActive = active
            if resetProgress { ops[opID]?.lastProgress = ProcessInfo.processInfo.systemUptime }
            return prev
        }
    }

    private func reportIOProgress(for opID: UInt64) {
        lock.withLock { ops[opID]?.lastProgress = ProcessInfo.processInfo.systemUptime }
    }
}

public struct LocalVolumeIdentity: Equatable, Sendable {
    public let mountPoint: String
    public let fileSystemType: String
    public let volumeUUID: String?

    public init(
        mountPoint: String,
        fileSystemType: String,
        volumeUUID: String? = nil
    ) {
        self.mountPoint = Self.normalizedMountPoint(mountPoint)
        self.fileSystemType = fileSystemType
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let trimmedUUID = volumeUUID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.volumeUUID = (trimmedUUID?.isEmpty == false) ? trimmedUUID : nil
    }

    public func matches(_ other: LocalVolumeIdentity) -> Bool {
        guard mountPoint == other.mountPoint,
              fileSystemType == other.fileSystemType
        else {
            return false
        }
        if let expectedUUID = volumeUUID {
            return other.volumeUUID == expectedUUID
        }
        return true
    }

    public static func capture(for url: URL) throws -> LocalVolumeIdentity? {
        guard !url.isRemoteMediaURL else {
            return nil
        }
        return try defaultVolumeProbe(url.standardizedMediaURL.path)
    }

    static func normalizedMountPoint(_ rawMountPoint: String) -> String {
        let precomposed = rawMountPoint.precomposedStringWithCanonicalMapping
        if precomposed.isEmpty {
            return "/"
        }
        return MediaFolderPathMatching.normalizedFolderPath(precomposed)
    }

    static func defaultVolumeProbe(_ path: String) throws -> LocalVolumeIdentity {
        var currentPath = path
        while true {
            var statBuf = statfs()
            if statfs(currentPath, &statBuf) == 0 {
                let mountPoint = withUnsafeBytes(of: statBuf.f_mntonname) { raw -> String in
                    let ptr = raw.bindMemory(to: CChar.self).baseAddress!
                    return Self.normalizedMountPoint(String(cString: ptr))
                }
                let fsType = withUnsafeBytes(of: statBuf.f_fstypename) { raw -> String in
                    let ptr = raw.bindMemory(to: CChar.self).baseAddress!
                    return String(cString: ptr)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                }
                let isLocalVolume = (statBuf.f_flags & UInt32(MNT_LOCAL)) != 0
                let uuid: String?
                if isLocalVolume {
                    let mountURL = URL(fileURLWithPath: mountPoint, isDirectory: true)
                    uuid = try? mountURL
                        .resourceValues(forKeys: [.volumeUUIDStringKey])
                        .volumeUUIDString
                } else {
                    uuid = nil
                }
                return LocalVolumeIdentity(
                    mountPoint: mountPoint,
                    fileSystemType: fsType,
                    volumeUUID: uuid
                )
            }

            let err = errno
            if let blocking = SubtitleFileScanner.blockingError(fromPOSIXErrno: err, path: path) {
                throw blocking
            }

            if currentPath == "/" || currentPath.isEmpty {
                throw SubtitleFileScanningError.volumeDisconnected(path)
            }
            let parent = (currentPath as NSString).deletingLastPathComponent
            if parent.isEmpty || parent == currentPath {
                currentPath = "/"
            } else {
                currentPath = parent
            }
        }
    }
}

public enum SubtitleFileScanningError: LocalizedError, Equatable, Sendable {
    case volumeDisconnected(String)
    case diskIOError(String)
    case folderNotFound(String)
    case permissionDenied(String)

    public var errorDescription: String? {
        switch self {
        case .volumeDisconnected:
            return "The disk containing this folder is not connected."
        case .diskIOError:
            return "A disk error occurred while reading files."
        case .folderNotFound:
            return "Folder does not exist."
        case .permissionDenied:
            return "No permission to read this folder."
        }
    }
}

public struct SubtitleFileScanner: @unchecked Sendable {
    public static let supportedSubtitleExtensions: Set<String> = ["srt", "ass", "ssa", "vtt"]

    public typealias LocalVolumeProbe = @Sendable (String) throws -> LocalVolumeIdentity

    private let fileManager: FileManager
    private let volumeProbe: LocalVolumeProbe

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.volumeProbe = { try LocalVolumeIdentity.defaultVolumeProbe($0) }
    }

    init(
        fileManager: FileManager = .default,
        volumeProbe: @escaping LocalVolumeProbe
    ) {
        self.fileManager = fileManager
        self.volumeProbe = volumeProbe
    }

    public func scanSRTFiles(in folder: URL) -> [URL] {
        scanSubtitleFiles(in: folder).filter { $0.pathExtension.lowercased() == "srt" }
    }

    public func scanSubtitleFiles(in folder: URL) -> [URL] {
        (try? scanSubtitleFilesSafely(in: folder)) ?? []
    }

    public func validateLocalVolumeOnline(
        for folder: URL,
        expectedVolume: LocalVolumeIdentity? = nil
    ) throws -> LocalVolumeIdentity {
        let standardizedPath = folder.standardizedMediaURL.path
        let currentVolume = try volumeProbe(standardizedPath)
        if let expectedVolume, !expectedVolume.matches(currentVolume) {
            throw SubtitleFileScanningError.volumeDisconnected(standardizedPath)
        }
        return currentVolume
    }

    public func scanSubtitleFilesSafely(
        in folder: URL,
        expectedVolume: LocalVolumeIdentity? = nil
    ) throws -> [URL] {
        try scanSubtitleFilesWithVolume(in: folder, expectedVolume: expectedVolume).subtitleFiles
    }

    public func validateLocalRootOnlineAndReadable(
        for folder: URL,
        expectedVolume: LocalVolumeIdentity? = nil
    ) throws -> LocalVolumeIdentity {
        try IndexReadWatchdog.withActiveIO {
            let root = folder.standardizedFileURL
            let resolvedVolume = try validateLocalVolumeOnline(for: root, expectedVolume: expectedVolume)
            let activeExpected = expectedVolume ?? resolvedVolume

            func mapRootFailure(_ err: Int32, fallbackToNotFound: Bool) throws -> Never {
                if let blocking = Self.blockingError(fromPOSIXErrno: err, path: root.path) { throw blocking }
                _ = try validateLocalVolumeOnline(for: root, expectedVolume: activeExpected)
                if err == EACCES || err == EPERM { throw SubtitleFileScanningError.permissionDenied(root.path) }
                if fallbackToNotFound || err == ENOENT || err == ENOTDIR { throw SubtitleFileScanningError.folderNotFound(root.path) }
                throw SubtitleFileScanningError.diskIOError(root.path)
            }

            var rootStat = stat()
            if stat(root.path, &rootStat) != 0 { try mapRootFailure(errno, fallbackToNotFound: true) }
            guard (rootStat.st_mode & S_IFMT) == S_IFDIR else {
                _ = try validateLocalVolumeOnline(for: root, expectedVolume: activeExpected)
                throw SubtitleFileScanningError.folderNotFound(root.path)
            }
            guard let dir = Darwin.opendir(root.path) else { try mapRootFailure(errno, fallbackToNotFound: false) }
            Darwin.closedir(dir)
            IndexReadWatchdog.reportCurrentIOProgress()
            return resolvedVolume
        }
    }

    public func scanSubtitleFilesWithVolume(
        in folder: URL,
        expectedVolume: LocalVolumeIdentity? = nil,
        onFolderScanned: ((Int) -> Void)? = nil
    ) throws -> (subtitleFiles: [URL], volumeIdentity: LocalVolumeIdentity) {
        let standardizedFolder = folder.standardizedFileURL
        let resolvedVolume = try validateLocalRootOnlineAndReadable(
            for: standardizedFolder,
            expectedVolume: expectedVolume
        )
        let activeExpectedVolume = expectedVolume ?? resolvedVolume

        var scannedFolders = 1
        onFolderScanned?(scannedFolders)

        let resourceKeys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey
        ]
        let resourceKeySet = Set(resourceKeys)

        var blockingError: SubtitleFileScanningError?
        guard let enumerator = IndexReadWatchdog.withActiveIO({
            fileManager.enumerator(
                at: standardizedFolder,
                includingPropertiesForKeys: resourceKeys,
                options: [.skipsHiddenFiles],
                errorHandler: { url, error in
                    if let blocking = Self.blockingError(from: error, path: url.path) {
                        blockingError = blocking
                        return false
                    }
                    // Permission-denied or vanished subdirectory on an online volume:
                    // skip only this subtree; the end-of-scan volume check catches disconnects.
                    return true
                }
            )
        }) else {
            _ = try validateLocalVolumeOnline(
                for: standardizedFolder,
                expectedVolume: activeExpectedVolume
            )
            throw SubtitleFileScanningError.permissionDenied(standardizedFolder.path)
        }

        var subtitleFiles: [URL] = []

        while true {
            try IndexReadWatchdog.checkCurrentAborted()
            guard let fileURL = IndexReadWatchdog.withActiveIO({ enumerator.nextObject() as? URL }) else {
                break
            }
            IndexReadWatchdog.reportCurrentIOProgress()

            let values: URLResourceValues
            do {
                values = try IndexReadWatchdog.withActiveIO {
                    try fileURL.resourceValues(forKeys: resourceKeySet)
                }
                IndexReadWatchdog.reportCurrentIOProgress()
            } catch {
                if let blocking = Self.blockingError(from: error, path: fileURL.path) {
                    throw blocking
                }
                continue
            }

            if values.isSymbolicLink == true {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            if values.isDirectory == true {
                scannedFolders += 1
                onFolderScanned?(scannedFolders)
            } else if values.isRegularFile == true,
                      Self.supportedSubtitleExtensions.contains(fileURL.pathExtension.lowercased())
            {
                subtitleFiles.append(fileURL)
            }
        }

        if let blockingError {
            throw blockingError
        }

        _ = try IndexReadWatchdog.withActiveIO {
            try validateLocalVolumeOnline(
                for: standardizedFolder,
                expectedVolume: activeExpectedVolume
            )
        }

        return (subtitleFiles.sorted { $0.path < $1.path }, resolvedVolume)
    }

    public static func readLocalFileDataChunked(from file: URL) throws -> Data {
        try IndexReadWatchdog.withActiveIO {
            let path = file.standardizedFileURL.path
            let fd = Darwin.open(path, O_RDONLY)
            guard fd >= 0 else { throw blockingError(fromPOSIXErrno: errno, path: path) ?? NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            defer { Darwin.close(fd) }
            IndexReadWatchdog.reportCurrentIOProgress()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while true {
                try IndexReadWatchdog.checkCurrentAborted()
                let n = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
                if n > 0 { data.append(buffer, count: n); IndexReadWatchdog.reportCurrentIOProgress() }
                else if n == 0 { break }
                else if errno != EINTR { throw blockingError(fromPOSIXErrno: errno, path: path) ?? NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            }
            return data
        }
    }

    /// Returns `(fileSize, modifiedAt)` if `file` exists and is a readable local
    /// regular file (and non-empty when `requireNonEmpty` is true). Returns `nil`
    /// for missing, unreadable, non-regular, or empty files on an online volume,
    /// and throws `SubtitleFileScanningError` on blocking I/O or disconnect errors.
    public static func readableLocalRegularFileAttributes(
        _ file: URL,
        requireNonEmpty: Bool = true
    ) throws -> (fileSize: Int64, modifiedAt: Date)? {
        try IndexReadWatchdog.withActiveIO {
            let path = file.standardizedFileURL.path
            var st = stat()
            if stat(path, &st) != 0 {
                if let blocking = blockingError(fromPOSIXErrno: errno, path: path) {
                    throw blocking
                }
                return nil
            }
            guard (st.st_mode & S_IFMT) == S_IFREG,
                  !requireNonEmpty || st.st_size > 0
            else {
                return nil
            }
            if Darwin.access(path, R_OK) != 0 {
                if let blocking = blockingError(fromPOSIXErrno: errno, path: path) {
                    throw blocking
                }
                return nil
            }
            IndexReadWatchdog.reportCurrentIOProgress()
            let seconds = Double(st.st_mtimespec.tv_sec)
                + Double(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
            return (Int64(st.st_size), Date(timeIntervalSince1970: seconds))
        }
    }

    public static func blockingError(
        from error: Error,
        path: String
    ) -> SubtitleFileScanningError? {
        if let scanningError = error as? SubtitleFileScanningError {
            return scanningError
        }
        var current: NSError? = error as NSError
        var depth = 0
        while let nsError = current, depth < 5 {
            if nsError.domain == NSPOSIXErrorDomain {
                if let blocking = blockingError(fromPOSIXErrno: Int32(nsError.code), path: path) {
                    return blocking
                }
            }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return nil
    }

    public static func blockingError(
        fromPOSIXErrno code: Int32,
        path: String
    ) -> SubtitleFileScanningError? {
        switch code {
        case EIO:
            return .diskIOError(path)
        case ENOTCONN, ESTALE, ETIMEDOUT, EHOSTDOWN, EHOSTUNREACH,
             ENXIO, ENETDOWN, ENETUNREACH, ECONNRESET, ECONNABORTED, EPIPE:
            return .volumeDisconnected(path)
        default:
            return nil
        }
    }
}
