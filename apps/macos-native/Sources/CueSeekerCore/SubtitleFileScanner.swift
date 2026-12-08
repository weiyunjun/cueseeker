import Darwin
import Foundation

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

    public var errorDescription: String? {
        switch self {
        case .volumeDisconnected(let path):
            return "Storage volume is not connected or has been disconnected: \(path)"
        case .diskIOError(let path):
            return "Disk read/write error: \(path)"
        }
    }
}

public struct SubtitleFileScanner: @unchecked Sendable {
    public static let supportedSubtitleExtensions: Set<String> = ["srt", "ass", "ssa", "vtt"]

    public typealias LocalVolumeProbe = @Sendable (String) throws -> LocalVolumeIdentity
    public typealias MountPointExistsProbe = @Sendable (String) throws -> Bool

    private let fileManager: FileManager
    private let volumeProbe: LocalVolumeProbe
    private let mountPointExistsProbe: MountPointExistsProbe

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.volumeProbe = { try LocalVolumeIdentity.defaultVolumeProbe($0) }
        self.mountPointExistsProbe = { try SubtitleFileScanner.defaultMountPointExistsProbe($0) }
    }

    init(
        fileManager: FileManager = .default,
        volumeProbe: @escaping LocalVolumeProbe,
        mountPointExistsProbe: @escaping MountPointExistsProbe = {
            try SubtitleFileScanner.defaultMountPointExistsProbe($0)
        }
    ) {
        self.fileManager = fileManager
        self.volumeProbe = volumeProbe
        self.mountPointExistsProbe = mountPointExistsProbe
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

        if expectedVolume == nil,
           let legacyVolumeRoot = Self.legacyVolumesMountRoot(forPath: standardizedPath)
        {
            let mountExists = try mountPointExistsProbe(legacyVolumeRoot)
            if !mountExists {
                throw SubtitleFileScanningError.volumeDisconnected(standardizedPath)
            }
        }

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

    public func scanSubtitleFilesWithVolume(
        in folder: URL,
        expectedVolume: LocalVolumeIdentity? = nil
    ) throws -> (subtitleFiles: [URL], volumeIdentity: LocalVolumeIdentity) {
        let standardizedFolder = folder.standardizedFileURL
        let resolvedVolume = try validateLocalVolumeOnline(
            for: standardizedFolder,
            expectedVolume: expectedVolume
        )

        var rootStat = stat()
        if stat(standardizedFolder.path, &rootStat) != 0 {
            let err = errno
            if let blocking = Self.blockingError(fromPOSIXErrno: err, path: standardizedFolder.path) {
                throw blocking
            }
            _ = try validateLocalVolumeOnline(
                for: standardizedFolder,
                expectedVolume: expectedVolume ?? resolvedVolume
            )
            return ([], resolvedVolume)
        }

        guard (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            return ([], resolvedVolume)
        }

        if let dir = Darwin.opendir(standardizedFolder.path) {
            Darwin.closedir(dir)
        } else {
            let err = errno
            if let blocking = Self.blockingError(fromPOSIXErrno: err, path: standardizedFolder.path) {
                throw blocking
            }
            _ = try validateLocalVolumeOnline(
                for: standardizedFolder,
                expectedVolume: expectedVolume ?? resolvedVolume
            )
            return ([], resolvedVolume)
        }

        let resourceKeys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey
        ]

        var blockingError: SubtitleFileScanningError?
        let activeExpectedVolume = expectedVolume ?? resolvedVolume
        guard let enumerator = fileManager.enumerator(
            at: standardizedFolder,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles],
            errorHandler: { url, error in
                if let blocking = Self.blockingError(from: error, path: url.path) {
                    blockingError = blocking
                    return false
                }
                do {
                    _ = try self.validateLocalVolumeOnline(
                        for: standardizedFolder,
                        expectedVolume: activeExpectedVolume
                    )
                } catch let volumeError as SubtitleFileScanningError {
                    blockingError = volumeError
                    return false
                } catch {
                    blockingError = .volumeDisconnected(standardizedFolder.path)
                    return false
                }
                // Permission-denied or vanished subdirectory on an online volume:
                // skip only this subtree and continue scanning sibling directories.
                return true
            }
        ) else {
            _ = try validateLocalVolumeOnline(
                for: standardizedFolder,
                expectedVolume: activeExpectedVolume
            )
            return ([], resolvedVolume)
        }

        var subtitleFiles: [URL] = []

        for case let fileURL as URL in enumerator {
            // A removed Index task stops between files. Returning what was
            // found so far would read as a complete scan and drop the rest.
            try Task.checkCancellation()
            let values: URLResourceValues
            do {
                values = try fileURL.resourceValues(forKeys: Set(resourceKeys))
            } catch {
                if let blocking = Self.blockingError(from: error, path: fileURL.path) {
                    throw blocking
                }
                _ = try validateLocalVolumeOnline(
                    for: standardizedFolder,
                    expectedVolume: activeExpectedVolume
                )
                continue
            }

            if values.isSymbolicLink == true {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            guard values.isRegularFile == true,
                  Self.supportedSubtitleExtensions.contains(fileURL.pathExtension.lowercased())
            else {
                continue
            }

            subtitleFiles.append(fileURL)
        }

        if let blockingError {
            throw blockingError
        }

        _ = try validateLocalVolumeOnline(
            for: standardizedFolder,
            expectedVolume: activeExpectedVolume
        )

        return (subtitleFiles.sorted { $0.path < $1.path }, resolvedVolume)
    }

    public static func checkLocalRegularFileReadable(_ file: URL) throws -> Bool {
        let path = file.standardizedFileURL.path
        var st = stat()
        if stat(path, &st) != 0 {
            let err = errno
            if let blocking = blockingError(fromPOSIXErrno: err, path: path) {
                throw blocking
            }
            return false
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return false
        }
        if Darwin.access(path, R_OK) != 0 {
            let err = errno
            if let blocking = blockingError(fromPOSIXErrno: err, path: path) {
                throw blocking
            }
            return false
        }
        return true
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

    static func legacyVolumesMountRoot(forPath path: String) -> String? {
        let normalized = MediaFolderPathMatching.normalizedFolderPath(path)
        let prefix = "/Volumes/"
        guard normalized.hasPrefix(prefix) else {
            return nil
        }
        let remainder = normalized.dropFirst(prefix.count)
        let volumeName = remainder.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true).first
        guard let volumeName, !volumeName.isEmpty else {
            return nil
        }
        return "/Volumes/\(volumeName)"
    }

    private static func defaultMountPointExistsProbe(_ mountPath: String) throws -> Bool {
        var st = stat()
        if Darwin.lstat(mountPath, &st) == 0 {
            var fs = statfs()
            if statfs(mountPath, &fs) != 0 {
                let err = errno
                if let blocking = blockingError(fromPOSIXErrno: err, path: mountPath) {
                    throw blocking
                }
            }
            return true
        }
        let err = errno
        if let blocking = blockingError(fromPOSIXErrno: err, path: mountPath) {
            throw blocking
        }
        if err == ENOENT || err == ENOTDIR {
            return false
        }
        return true
    }
}
