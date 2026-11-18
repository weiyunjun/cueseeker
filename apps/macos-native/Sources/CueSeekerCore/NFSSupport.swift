import CSMBClient
import Foundation

public enum NFSError: LocalizedError, Equatable, Sendable {
    case invalidInput(String)
    case invalidAddress
    case authenticationFailed
    case directoryNotFound
    case notADirectory
    case targetAlreadyExists
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidInput(let message):
            return message
        case .invalidAddress:
            return "Invalid NFS folder address."
        case .authenticationFailed:
            return "NFS access denied. Check NAS NFS permissions for this device."
        case .directoryNotFound:
            return "NFS folder was not found."
        case .notADirectory:
            return "The specified NFS address is not a folder."
        case .targetAlreadyExists:
            return "An item with the same name already exists on the NFS share."
        case .networkError(let message):
            return message
        }
    }
}

public struct NFSRootConfig: RemoteRootConfigurable, Codable, Equatable, Sendable {
    public var rootPath: String
    public var name: String
    public var address: String

    public var port: Int {
        get { NFSAddress.defaultPort }
        set {}
    }

    public init(
        rootPath: String,
        name: String,
        address: String
    ) {
        let canonical = NFSAddress.parseURL(from: rootPath)?.mediaPath
            ?? URL.fromMediaPath(rootPath).mediaPath
        self.rootPath = canonical
        self.name = name
        self.address = NFSAddress.decodedDisplayAddress(address)
    }

    public init(
        name: String,
        address: String
    ) {
        let canonical = NFSAddress.parseURL(from: address)?.mediaPath
            ?? URL.fromMediaPath(address).mediaPath
        self.rootPath = canonical
        self.name = name
        self.address = NFSAddress.decodedDisplayAddress(canonical)
    }

    public func scopedConfig(for folderURL: URL) -> NFSRootConfig {
        let canonicalFolder = (NFSAddress.parseURL(from: folderURL.mediaPath) ?? folderURL.standardizedMediaURL).mediaPath
        let resolvedURL = URL.fromMediaPath(canonicalFolder)
        return NFSRootConfig(
            rootPath: canonicalFolder,
            name: NFSAddress.defaultDisplayName(for: resolvedURL),
            address: NFSAddress.decodedDisplayAddress(canonicalFolder)
        )
    }
}

public enum NFSAddress {
    public static let defaultPort: Int = 2049

    public static func decodedDisplayAddress(_ rawAddress: String) -> String {
        RemoteAddressParser.decodedDisplayAddress(rawAddress)
    }

    public static func decodedHost(for url: URL) -> String? {
        RemoteAddressParser.decodedHost(for: url)
    }

    public static func parseURL(from rawAddress: String) -> URL? {
        RemoteAddressParser.parseURL(
            from: rawAddress,
            scheme: "nfs",
            defaultPort: defaultPort,
            portOverride: nil,
            allowCustomPort: false
        )
    }

    public static func relativePath(for url: URL) -> String {
        RemoteAddressParser.relativePath(for: url)
    }

    public static func isHostRoot(_ url: URL) -> Bool {
        guard url.isNFSURL else { return false }
        return relativePath(for: url).isEmpty
    }

    public static func defaultDisplayName(for url: URL) -> String {
        RemoteAddressParser.defaultDisplayName(for: url)
    }
}

public final class NFSConfigurationStore: RemoteRootConfigurationStoreProtocol, @unchecked Sendable {
    public static let shared = NFSConfigurationStore()

    private let store: RemoteRootConfigStore<NFSRootConfig>

    public init(userDefaults: UserDefaults? = nil) {
        self.store = RemoteRootConfigStore(
            defaultsKey: "nfsRootConfigs",
            defaultPort: NFSAddress.defaultPort,
            isSchemePath: { $0.isNFSPath },
            userDefaults: userDefaults
        )
    }

    public func save(_ config: NFSRootConfig) { store.save(config) }
    public func upsert(_ config: NFSRootConfig) { store.upsert(config) }
    public func remove(url: URL) { store.remove(url: url) }
    public func remove(forRootPath rootPath: String) { store.remove(forRootPath: rootPath) }
    public func config(for url: URL) -> NFSRootConfig? { store.config(for: url) }
    public func config(forRootPath rootPath: String) -> NFSRootConfig? { store.config(forRootPath: rootPath) }
    public func matchingConfig(forMediaPath mediaPath: String) -> NFSRootConfig? { store.matchingConfig(forMediaPath: mediaPath) }
    public func allConfigs() -> [NFSRootConfig] { store.allConfigs() }
    public func rewriteFolderPathPrefix(from oldPath: String, to newPath: String) {
        store.rewriteFolderPathPrefix(from: oldPath, to: newPath)
    }
    func configuredDisplayName(for url: URL) -> String? { store.configuredDisplayName(for: url) }
    func configuredAddress(for url: URL) -> String? { store.configuredAddress(for: url) }
}

public typealias NFSDirectoryEntry = RemoteDirectoryEntry

public protocol NFSBackendProtocol: Sendable {
    func listExports(host: String) throws -> [String]

    func listDirectory(
        host: String,
        relativePath: String
    ) throws -> [NFSDirectoryEntry]

    func stat(
        host: String,
        relativePath: String
    ) throws -> (isDirectory: Bool, fileSize: Int64, modifiedAt: Date)

    func readRange(
        host: String,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64
    ) throws -> (data: Data, totalSize: UInt64)

    func streamRange(
        host: String,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64,
        writeChunk: (UnsafeRawPointer, Int) -> Bool
    ) throws

    func rename(
        host: String,
        oldRelativePath: String,
        newRelativePath: String
    ) throws
}

public final class NativeNFSBackend: NFSBackendProtocol, @unchecked Sendable {
    public static let shared = NativeNFSBackend()

    public init() {}

    public func listExports(host: String) throws -> [String] {
        var exportList = csmb_share_list_t(names: nil, count: 0)
        var errPtr: UnsafeMutablePointer<CChar>?
        let code = host.withCString { hostC in
            cnfs_list_exports(hostC, &exportList, &errPtr)
        }
        defer {
            csmb_free_share_list(&exportList)
            if let errPtr { csmb_free_buffer(errPtr) }
        }
        if code != CSMB_OK {
            throw Self.mapError(code, errPtr: errPtr)
        }
        var exports: [String] = []
        if let rawNames = exportList.names {
            for idx in 0..<exportList.count {
                if let ptr = rawNames[idx] {
                    let cleaned = Self.cleanRelativePath(String(cString: ptr)).precomposedStringWithCanonicalMapping
                    if !cleaned.isEmpty && !exports.contains(cleaned) {
                        exports.append(cleaned)
                    }
                }
            }
        }
        return exports
    }

    public func listDirectory(
        host: String,
        relativePath: String
    ) throws -> [NFSDirectoryEntry] {
        var dirList = csmb_dir_list_t(entries: nil, count: 0)
        var errPtr: UnsafeMutablePointer<CChar>?
        let code = host.withCString { hostC in
            relativePath.withCString { relC in
                cnfs_list_directory(hostC, relC, &dirList, &errPtr)
            }
        }
        defer {
            csmb_free_dir_list(&dirList)
            if let errPtr { csmb_free_buffer(errPtr) }
        }
        if code != CSMB_OK {
            throw Self.mapError(code, errPtr: errPtr)
        }
        var results: [NFSDirectoryEntry] = []
        if let entries = dirList.entries {
            results.reserveCapacity(dirList.count)
            for idx in 0..<dirList.count {
                let raw = entries[idx]
                guard let namePtr = raw.name else { continue }
                let name = String(cString: namePtr).precomposedStringWithCanonicalMapping
                results.append(
                    NFSDirectoryEntry(
                        name: name,
                        isDirectory: raw.is_directory != 0,
                        fileSize: Int64(bitPattern: raw.size_bytes),
                        modifiedAt: Date(timeIntervalSince1970: TimeInterval(raw.modified_at_epoch))
                    )
                )
            }
        }
        return results
    }

    public func stat(
        host: String,
        relativePath: String
    ) throws -> (isDirectory: Bool, fileSize: Int64, modifiedAt: Date) {
        var isDir: Int32 = 0
        var sizeBytes: UInt64 = 0
        var modifiedEpoch: Int64 = 0
        var errPtr: UnsafeMutablePointer<CChar>?
        let code = host.withCString { hostC in
            relativePath.withCString { relC in
                cnfs_stat(hostC, relC, &isDir, &sizeBytes, &modifiedEpoch, &errPtr)
            }
        }
        defer {
            if let errPtr { csmb_free_buffer(errPtr) }
        }
        if code != CSMB_OK {
            throw Self.mapError(code, errPtr: errPtr)
        }
        return (
            isDirectory: isDir != 0,
            fileSize: Int64(bitPattern: sizeBytes),
            modifiedAt: Date(timeIntervalSince1970: TimeInterval(modifiedEpoch))
        )
    }

    public func readRange(
        host: String,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64
    ) throws -> (data: Data, totalSize: UInt64) {
        var bufPtr: UnsafeMutablePointer<UInt8>?
        var bytesRead: Int = 0
        var totalSize: UInt64 = 0
        var errPtr: UnsafeMutablePointer<CChar>?
        let code = host.withCString { hostC in
            relativePath.withCString { relC in
                cnfs_read_file_range(
                    hostC,
                    relC,
                    offset,
                    maxLength,
                    &bufPtr,
                    &bytesRead,
                    &totalSize,
                    &errPtr
                )
            }
        }
        defer {
            if let bufPtr { csmb_free_buffer(bufPtr) }
            if let errPtr { csmb_free_buffer(errPtr) }
        }
        if code != CSMB_OK {
            throw Self.mapError(code, errPtr: errPtr)
        }
        let data: Data
        if let bufPtr, bytesRead > 0 {
            data = Data(bytes: bufPtr, count: bytesRead)
        } else {
            data = Data()
        }
        return (data, totalSize)
    }

    private final class StreamBox {
        let writeChunk: (UnsafeRawPointer, Int) -> Bool
        init(_ writeChunk: @escaping (UnsafeRawPointer, Int) -> Bool) {
            self.writeChunk = writeChunk
        }
    }

    public func streamRange(
        host: String,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64,
        writeChunk: (UnsafeRawPointer, Int) -> Bool
    ) throws {
        guard maxLength > 0 else { return }
        var errPtr: UnsafeMutablePointer<CChar>?
        let code = withoutActuallyEscaping(writeChunk) { escapingWrite in
            let box = StreamBox(escapingWrite)
            let userData = Unmanaged.passUnretained(box).toOpaque()
            let cb: csmb_stream_write_fn = { dataPtr, length, rawUser in
                guard let dataPtr, let rawUser else { return 0 }
                let streamBox = Unmanaged<StreamBox>.fromOpaque(rawUser).takeUnretainedValue()
                return streamBox.writeChunk(UnsafeRawPointer(dataPtr), length) ? 1 : 0
            }
            return host.withCString { hostC in
                relativePath.withCString { relC in
                    cnfs_stream_file_range(
                        hostC,
                        relC,
                        offset,
                        maxLength,
                        cb,
                        userData,
                        &errPtr
                    )
                }
            }
        }
        defer {
            if let errPtr { csmb_free_buffer(errPtr) }
        }
        if code != CSMB_OK {
            throw Self.mapError(code, errPtr: errPtr)
        }
    }

    public func rename(
        host: String,
        oldRelativePath: String,
        newRelativePath: String
    ) throws {
        var errPtr: UnsafeMutablePointer<CChar>?
        let code = host.withCString { hostC in
            oldRelativePath.withCString { oldC in
                newRelativePath.withCString { newC in
                    cnfs_rename(hostC, oldC, newC, &errPtr)
                }
            }
        }
        defer {
            if let errPtr { csmb_free_buffer(errPtr) }
        }
        if code != CSMB_OK {
            throw Self.mapError(code, errPtr: errPtr)
        }
    }

    static func cleanRelativePath(_ raw: String) -> String {
        raw.split(separator: "/", omittingEmptySubsequences: true).map(String.init).joined(separator: "/")
    }

    private static func mapError(
        _ code: csmb_error_code_t,
        errPtr: UnsafeMutablePointer<CChar>?
    ) -> NFSError {
        let message = errPtr.map { String(cString: $0) } ?? "NFS connection failed."
        switch code {
        case CSMB_ERR_AUTH:
            return .authenticationFailed
        case CSMB_ERR_NOT_FOUND:
            return .directoryNotFound
        case CSMB_ERR_NOT_DIR:
            return .notADirectory
        case CSMB_ERR_EXISTS:
            return .targetAlreadyExists
        default:
            return .networkError(message)
        }
    }
}

public final class NFSClient: RemoteProtocolClient, @unchecked Sendable {
    public static let shared = NFSClient()

    private let configurationStore: NFSConfigurationStore
    private let customBackend: (any NFSBackendProtocol)?
    private let fileSizeCache = RemoteFileSizeCache()

    public init(
        configurationStore: NFSConfigurationStore = .shared,
        customBackend: (any NFSBackendProtocol)? = nil
    ) {
        self.configurationStore = configurationStore
        self.customBackend = customBackend
    }

    var activeBackend: any NFSBackendProtocol {
        customBackend ?? NativeNFSBackend.shared
    }

    public func connectAndBrowseDirectory(
        address: String
    ) async throws -> (config: NFSRootConfig, items: [WebDAVBrowserItem]) {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAddress.isEmpty else {
            throw NFSError.invalidInput("Address is required.")
        }
        guard let rootURL = NFSAddress.parseURL(from: trimmedAddress) else {
            throw NFSError.invalidAddress
        }

        try Task.checkCancellation()

        let effectiveName = NFSAddress.defaultDisplayName(for: rootURL)
        let rootMediaPath = rootURL.mediaPath
        let initialConfig = NFSRootConfig(
            rootPath: rootMediaPath,
            name: effectiveName,
            address: rootMediaPath
        )

        return try await Task.detached(priority: .userInitiated) { [self] in
            try Task.checkCancellation()
            let items = try self.listBrowserItems(at: rootURL, config: initialConfig)
            return (initialConfig, items)
        }.value
    }

    public func browseDirectory(
        at folderURL: URL,
        baseConfig: NFSRootConfig
    ) async throws -> [WebDAVBrowserItem] {
        let normalizedURL = NFSAddress.parseURL(from: folderURL.mediaPath)
            ?? folderURL.standardizedMediaURL
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) { [self] in
            try Task.checkCancellation()
            return try self.listBrowserItems(at: normalizedURL, config: baseConfig)
        }.value
    }

    public func scanDirectoryTree(rootURL: URL) throws -> [WebDAVRemoteFile] {
        let endpoint = resolveEndpoint(for: rootURL.mediaPath)
        guard !endpoint.host.isEmpty, !endpoint.relativePath.isEmpty else {
            throw NFSError.invalidAddress
        }

        var results: [WebDAVRemoteFile] = []
        var visitedDirectories: Set<String> = []
        let backend = activeBackend

        try RemoteDirectoryListingHelper.scanDirectoryRecursive(
            directoryURL: endpoint.url,
            relativePath: endpoint.relativePath,
            appendChild: { dirURL, name in
                RemoteAddressParser.appendingChildComponent(name, to: dirURL) {
                    NFSAddress.parseURL(from: $0)
                }
            },
            listEntries: { relPath in
                try backend.listDirectory(
                    host: endpoint.host,
                    relativePath: relPath
                )
            },
            cacheFileSize: { [fileSizeCache] size, path in
                fileSizeCache.store(size, forMediaPath: path)
            },
            visitedDirectories: &visitedDirectories,
            results: &results
        )

        return results.sorted { $0.url.mediaPath < $1.url.mediaPath }
    }

    public func downloadData(from url: URL) throws -> Data {
        guard url.isNFSURL else {
            return try Data(contentsOf: url, options: .mappedIfSafe)
        }
        let (data, _) = try readRange(from: url, offset: 0, maxLength: UInt64(Int.max))
        return data
    }

    public func readRange(
        from url: URL,
        offset: UInt64,
        maxLength: UInt64
    ) throws -> (data: Data, totalSize: UInt64) {
        let endpoint = resolveEndpoint(for: url.mediaPath)
        guard !endpoint.host.isEmpty, !endpoint.relativePath.isEmpty else {
            throw NFSError.directoryNotFound
        }
        let result = try activeBackend.readRange(
            host: endpoint.host,
            relativePath: endpoint.relativePath,
            offset: offset,
            maxLength: maxLength
        )
        fileSizeCache.store(result.totalSize, forMediaPath: endpoint.url.mediaPath)
        return result
    }

    public func statFileSize(for url: URL) throws -> UInt64 {
        let canonical = url.mediaPath
        if let cached = fileSizeCache.size(forMediaPath: canonical) {
            return cached
        }

        let endpoint = resolveEndpoint(for: canonical)
        guard !endpoint.host.isEmpty, !endpoint.relativePath.isEmpty else {
            throw NFSError.directoryNotFound
        }
        let st = try activeBackend.stat(
            host: endpoint.host,
            relativePath: endpoint.relativePath
        )
        guard !st.isDirectory else {
            throw NFSError.notADirectory
        }
        let size = UInt64(max(0, st.fileSize))
        fileSizeCache.store(size, forMediaPath: canonical)
        return size
    }

    public func directoryExists(
        at directoryPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        let endpoint = resolveEndpoint(for: directoryPath, peerPathInSameDirectory: peerPath)
        return try statExists(.directory, endpoint: endpoint)
    }

    public func fileExists(
        at filePath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        let endpoint = resolveEndpoint(for: filePath, peerPathInSameDirectory: peerPath)
        return try statExists(.file, endpoint: endpoint)
    }

    public func resourceExists(
        at targetPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        let endpoint = resolveEndpoint(for: targetPath, peerPathInSameDirectory: peerPath)
        return try statExists(.any, endpoint: endpoint)
    }

    private func statExists(
        _ target: RemoteStatProbe.Target,
        endpoint: ResolvedEndpoint
    ) throws -> Bool {
        let validEndpoint = !endpoint.host.isEmpty && !endpoint.relativePath.isEmpty
        return try RemoteStatProbe.exists(
            target,
            isValidEndpoint: validEndpoint,
            isMissingError: { error in
                switch error {
                case NFSError.directoryNotFound:
                    return true
                case NFSError.notADirectory:
                    return target != .any
                default:
                    return false
                }
            },
            stat: {
                try activeBackend.stat(
                    host: endpoint.host,
                    relativePath: endpoint.relativePath
                )
            }
        )
    }

    public func listDirectoryItemsInParent(of childPath: String) throws -> [String: Bool]? {
        try RemoteDirectoryListingHelper.parentDirectoryItems(of: childPath) { parentPath in
            let endpoint = resolveEndpoint(for: parentPath, peerPathInSameDirectory: childPath)
            guard !endpoint.host.isEmpty, !endpoint.relativePath.isEmpty else {
                return nil
            }
            return try activeBackend.listDirectory(
                host: endpoint.host,
                relativePath: endpoint.relativePath
            )
        }
    }

    public func moveItem(
        fromPath: String,
        toPath: String,
        isDirectory _: Bool
    ) throws {
        let source = resolveEndpoint(for: fromPath, peerPathInSameDirectory: toPath)
        let destination = resolveEndpoint(for: toPath, peerPathInSameDirectory: fromPath)
        guard !source.host.isEmpty,
              !source.relativePath.isEmpty,
              !destination.relativePath.isEmpty else {
            throw NFSError.invalidAddress
        }
        try activeBackend.rename(
            host: source.host,
            oldRelativePath: source.relativePath,
            newRelativePath: destination.relativePath
        )
        fileSizeCache.moveEntry(from: source.url.mediaPath, to: destination.url.mediaPath)
    }

    public func streamRange(
        from url: URL,
        offset: UInt64,
        maxLength: UInt64,
        writeChunk: (UnsafeRawPointer, Int) -> Bool
    ) throws {
        let endpoint = resolveEndpoint(for: url.mediaPath)
        guard !endpoint.host.isEmpty, !endpoint.relativePath.isEmpty else {
            throw NFSError.directoryNotFound
        }
        try activeBackend.streamRange(
            host: endpoint.host,
            relativePath: endpoint.relativePath,
            offset: offset,
            maxLength: maxLength,
            writeChunk: writeChunk
        )
    }

    public func resolvePlayableInput(for url: URL) -> WebDAVPlayableInput {
        RemoteMediaStreamServer.shared.resolveLoopbackPlayableInput(
            for: url,
            routePrefix: "nfs",
            matchesScheme: url.isNFSURL,
            statFileSize: { [self] in try self.statFileSize(for: url) },
            streamRange: { [self] offset, maxLength, writeChunk in
                try self.streamRange(from: url, offset: offset, maxLength: maxLength, writeChunk: writeChunk)
            }
        )
    }

    // MARK: - Internal Helpers

    struct ResolvedEndpoint {
        let url: URL
        let host: String
        let relativePath: String
        let config: NFSRootConfig
    }

    func resolveEndpoint(
        for targetPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) -> ResolvedEndpoint {
        let matchedConfig = configurationStore.matchingConfig(forMediaPath: targetPath)
            ?? peerPath.flatMap { configurationStore.matchingConfig(forMediaPath: $0) }
        let targetURL = NFSAddress.parseURL(from: targetPath)
            ?? URL.fromMediaPath(targetPath)
        let host = NFSAddress.decodedHost(for: targetURL) ?? ""
        let relativePath = NFSAddress.relativePath(for: targetURL)
        let config = matchedConfig ?? NFSRootConfig(
            rootPath: targetURL.mediaPath,
            name: NFSAddress.defaultDisplayName(for: targetURL),
            address: targetURL.mediaPath
        )
        return ResolvedEndpoint(
            url: targetURL,
            host: host,
            relativePath: relativePath,
            config: config
        )
    }

    private func listBrowserItems(
        at directoryURL: URL,
        config _: NFSRootConfig
    ) throws -> [WebDAVBrowserItem] {
        guard let host = NFSAddress.decodedHost(for: directoryURL), !host.isEmpty else {
            throw NFSError.invalidAddress
        }
        let relativePath = NFSAddress.relativePath(for: directoryURL)
        let backend = activeBackend
        let appendChild: (URL, String) -> URL = { dirURL, name in
            RemoteAddressParser.appendingChildComponent(name, to: dirURL) {
                NFSAddress.parseURL(from: $0)
            }
        }

        if relativePath.isEmpty {
            let exports = try backend.listExports(host: host)
            return try RemoteDirectoryListingHelper.buildRootFolderBrowserItems(
                names: exports,
                directoryURL: directoryURL,
                normalizeName: { NativeNFSBackend.cleanRelativePath($0).precomposedStringWithCanonicalMapping },
                appendChild: appendChild
            )
        }

        let entries = try backend.listDirectory(
            host: host,
            relativePath: relativePath
        )

        return try RemoteDirectoryListingHelper.buildBrowserItems(
            entries: entries,
            directoryURL: directoryURL,
            appendChild: appendChild,
            cacheFileSize: { [fileSizeCache] size, path in
                fileSizeCache.store(size, forMediaPath: path)
            }
        )
    }
}
