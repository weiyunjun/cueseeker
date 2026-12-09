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

    public func scanSubtitleFilesWithVolume(
        in folder: URL,
        expectedVolume: LocalVolumeIdentity? = nil
    ) throws -> (subtitleFiles: [URL], volumeIdentity: LocalVolumeIdentity) {
        let standardizedFolder = folder.standardizedFileURL
        let resolvedVolume = try validateLocalVolumeOnline(
            for: standardizedFolder,
            expectedVolume: expectedVolume
        )
        let activeExpectedVolume = expectedVolume ?? resolvedVolume

        func verifyVolumeOnline() throws {
            _ = try validateLocalVolumeOnline(
                for: standardizedFolder,
                expectedVolume: activeExpectedVolume
            )
        }

        var rootStat = stat()
        if stat(standardizedFolder.path, &rootStat) != 0 {
            let err = errno
            if let blocking = Self.blockingError(fromPOSIXErrno: err, path: standardizedFolder.path) {
                throw blocking
            }
            try verifyVolumeOnline()
            if err == EACCES || err == EPERM {
                throw SubtitleFileScanningError.permissionDenied(standardizedFolder.path)
            }
            throw SubtitleFileScanningError.folderNotFound(standardizedFolder.path)
        }

        guard (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            try verifyVolumeOnline()
            throw SubtitleFileScanningError.folderNotFound(standardizedFolder.path)
        }

        if let dir = Darwin.opendir(standardizedFolder.path) {
            Darwin.closedir(dir)
        } else {
            let err = errno
            if let blocking = Self.blockingError(fromPOSIXErrno: err, path: standardizedFolder.path) {
                throw blocking
            }
            try verifyVolumeOnline()
            if err == EACCES || err == EPERM {
                throw SubtitleFileScanningError.permissionDenied(standardizedFolder.path)
            }
            if err == ENOENT || err == ENOTDIR {
                throw SubtitleFileScanningError.folderNotFound(standardizedFolder.path)
            }
            throw SubtitleFileScanningError.diskIOError(standardizedFolder.path)
        }

        let resourceKeys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey
        ]
        let resourceKeySet = Set(resourceKeys)

        var blockingError: SubtitleFileScanningError?
        guard let enumerator = fileManager.enumerator(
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
        ) else {
            try verifyVolumeOnline()
            throw SubtitleFileScanningError.permissionDenied(standardizedFolder.path)
        }

        var subtitleFiles: [URL] = []

        for case let fileURL as URL in enumerator {
            // A removed Index task stops between files. Returning what was
            // found so far would read as a complete scan and drop the rest.
            try Task.checkCancellation()
            let values: URLResourceValues
            do {
                values = try fileURL.resourceValues(forKeys: resourceKeySet)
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

            if values.isRegularFile == true,
               Self.supportedSubtitleExtensions.contains(fileURL.pathExtension.lowercased())
            {
                subtitleFiles.append(fileURL)
            }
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

    /// Returns `(fileSize, modifiedAt)` if `file` exists and is a readable local
    /// regular file (and non-empty when `requireNonEmpty` is true). Returns `nil`
    /// for missing, unreadable, non-regular, or empty files on an online volume,
    /// and throws `SubtitleFileScanningError` on blocking I/O or disconnect errors.
    public static func readableLocalRegularFileAttributes(
        _ file: URL,
        requireNonEmpty: Bool = true
    ) throws -> (fileSize: Int64, modifiedAt: Date)? {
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
        let seconds = Double(st.st_mtimespec.tv_sec)
            + Double(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
        return (Int64(st.st_size), Date(timeIntervalSince1970: seconds))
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
