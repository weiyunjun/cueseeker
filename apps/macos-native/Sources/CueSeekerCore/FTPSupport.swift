import CSMBClient
import Foundation

public enum FTPError: LocalizedError, Equatable, Sendable {
    case invalidInput(String)
    case invalidAddress
    case invalidPort
    case authenticationFailed
    case directoryNotFound
    case notADirectory
    case targetAlreadyExists
    case invalidFileName
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidInput(let message):
            return message
        case .invalidAddress:
            return "Invalid FTP folder address."
        case .invalidPort:
            return "Invalid FTP port."
        case .authenticationFailed:
            return "FTP authentication failed. Check username and password."
        case .directoryNotFound:
            return "FTP folder was not found."
        case .notADirectory:
            return "The specified FTP address is not a folder."
        case .targetAlreadyExists:
            return "An item with the same name already exists on the FTP server."
        case .invalidFileName:
            return "Invalid FTP file or folder name."
        case .networkError(let message):
            return message
        }
    }
}

extension FTPError: RemoteBridgeMappableError {
    static var defaultConnectionErrorMessage: String { "FTP connection failed." }
}

public struct FTPRootConfig: RemoteRootConfigurable, Codable, Equatable, Sendable {
    public var rootPath: String
    public var name: String
    public var address: String
    public var port: Int
    public var username: String
    public var password: String

    public init(
        rootPath: String,
        name: String,
        address: String,
        port: Int = FTPAddress.defaultPort,
        username: String,
        password: String
    ) {
        let normalizedPort = (1...65535).contains(port) ? port : FTPAddress.defaultPort
        let canonical = FTPAddress.parseURL(from: rootPath, portOverride: normalizedPort)?.mediaPath
            ?? URL.fromMediaPath(rootPath).mediaPath
        self.rootPath = canonical
        self.name = name
        self.address = FTPAddress.decodedDisplayAddress(address)
        self.port = normalizedPort
        self.username = username
        self.password = password
    }

    public init(
        name: String,
        address: String,
        port: Int = FTPAddress.defaultPort,
        username: String,
        password: String
    ) {
        let normalizedPort = (1...65535).contains(port) ? port : FTPAddress.defaultPort
        let canonical = FTPAddress.parseURL(from: address, portOverride: normalizedPort)?.mediaPath
            ?? URL.fromMediaPath(address).mediaPath
        self.rootPath = canonical
        self.name = name
        self.address = FTPAddress.decodedDisplayAddress(canonical)
        self.port = normalizedPort
        self.username = username
        self.password = password
    }

    public func scopedConfig(for folderURL: URL) -> FTPRootConfig {
        let canonicalFolder = (FTPAddress.parseURL(from: folderURL.mediaPath, portOverride: port) ?? folderURL.standardizedMediaURL).mediaPath
        let resolvedURL = URL.fromMediaPath(canonicalFolder)
        return FTPRootConfig(
            rootPath: canonicalFolder,
            name: FTPAddress.defaultDisplayName(for: resolvedURL),
            address: FTPAddress.decodedDisplayAddress(canonicalFolder),
            port: port,
            username: username,
            password: password
        )
    }
}

public enum FTPAddress {
    public static let defaultPort: Int = 21
    public static let defaultPortString: String = "21"

    public static func decodedDisplayAddress(_ rawAddress: String) -> String {
        RemoteAddressParser.decodedDisplayAddress(rawAddress)
    }

    public static func decodedHost(for url: URL) -> String? {
        RemoteAddressParser.decodedHost(for: url)
    }

    public static func parsePort(_ rawPort: String) -> Int? {
        RemoteAddressParser.parsePort(rawPort)
    }

    public static func parseURL(from rawAddress: String, portOverride: Int? = nil) -> URL? {
        RemoteAddressParser.parseURL(
            from: rawAddress,
            scheme: "ftp",
            defaultPort: defaultPort,
            portOverride: portOverride
        )
    }

    public static func effectivePort(for url: URL, fallbackConfig: FTPRootConfig? = nil) -> Int {
        RemoteAddressParser.effectivePort(
            for: url,
            defaultPort: defaultPort,
            fallbackPort: fallbackConfig?.port
        )
    }

    public static func relativePath(for url: URL) -> String {
        RemoteAddressParser.relativePath(for: url)
    }

    public static func isHostRoot(_ url: URL) -> Bool {
        guard url.isFTPURL else { return false }
        return relativePath(for: url).isEmpty
    }

    public static func defaultDisplayName(for url: URL) -> String {
        RemoteAddressParser.defaultDisplayName(for: url)
    }
}

public final class FTPConfigurationStore: RemoteRootConfigurationStoreProtocol, @unchecked Sendable {
    public static let shared = FTPConfigurationStore()

    private let store: RemoteRootConfigStore<FTPRootConfig>

    public init(userDefaults: UserDefaults? = nil) {
        self.store = RemoteRootConfigStore(
            defaultsKey: "ftpRootConfigs",
            defaultPort: FTPAddress.defaultPort,
            isSchemePath: { $0.isFTPPath },
            userDefaults: userDefaults
        )
    }

    public func save(_ config: FTPRootConfig) { store.save(config) }
    public func upsert(_ config: FTPRootConfig) { store.upsert(config) }
    public func remove(url: URL) { store.remove(url: url) }
    public func remove(forRootPath rootPath: String) { store.remove(forRootPath: rootPath) }
    public func config(for url: URL) -> FTPRootConfig? { store.config(for: url) }
    public func config(forRootPath rootPath: String) -> FTPRootConfig? { store.config(forRootPath: rootPath) }
    public func matchingConfig(forMediaPath mediaPath: String) -> FTPRootConfig? { store.matchingConfig(forMediaPath: mediaPath) }
    public func allConfigs() -> [FTPRootConfig] { store.allConfigs() }
    public func rewriteFolderPathPrefix(from oldPath: String, to newPath: String) {
        store.rewriteFolderPathPrefix(from: oldPath, to: newPath)
    }
    func configuredDisplayName(for url: URL) -> String? { store.configuredDisplayName(for: url) }
    func configuredAddress(for url: URL) -> String? { store.configuredAddress(for: url) }
}

public typealias FTPDirectoryEntry = RemoteDirectoryEntry

public protocol FTPBackendProtocol: Sendable {
    func listDirectory(
        host: String,
        port: Int,
        relativePath: String,
        username: String,
        password: String
    ) throws -> [FTPDirectoryEntry]

    func stat(
        host: String,
        port: Int,
        relativePath: String,
        username: String,
        password: String
    ) throws -> (isDirectory: Bool, fileSize: Int64, modifiedAt: Date)

    func readRange(
        host: String,
        port: Int,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64,
        username: String,
        password: String
    ) throws -> (data: Data, totalSize: UInt64)

    func streamRange(
        host: String,
        port: Int,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64,
        username: String,
        password: String,
        writeChunk: (UnsafeRawPointer, Int) -> Bool
    ) throws

    func rename(
        host: String,
        port: Int,
        oldRelativePath: String,
        newRelativePath: String,
        username: String,
        password: String
    ) throws
}

public final class NativeFTPBackend: FTPBackendProtocol, @unchecked Sendable {
    public static let shared = NativeFTPBackend()

    public init() {}

    public func listDirectory(
        host: String,
        port: Int,
        relativePath: String,
        username: String,
        password: String
    ) throws -> [FTPDirectoryEntry] {
        try RemoteCBridge.listDirectory(
            errorType: FTPError.self,
            decodeName: Self.decodeEntryName
        ) { dirList, errOut in
            host.withCString { hostC in
                relativePath.withCString { relC in
                    username.withCString { userC in
                        password.withCString { passC in
                            cftp_list_directory(hostC, Int32(port), relC, userC, passC, dirList, errOut)
                        }
                    }
                }
            }
        }
    }

    public func stat(
        host: String,
        port: Int,
        relativePath: String,
        username: String,
        password: String
    ) throws -> (isDirectory: Bool, fileSize: Int64, modifiedAt: Date) {
        try RemoteCBridge.stat(errorType: FTPError.self) { isDir, sizeBytes, modifiedEpoch, errOut in
            host.withCString { hostC in
                relativePath.withCString { relC in
                    username.withCString { userC in
                        password.withCString { passC in
                            cftp_stat(hostC, Int32(port), relC, userC, passC, isDir, sizeBytes, modifiedEpoch, errOut)
                        }
                    }
                }
            }
        }
    }

    public func readRange(
        host: String,
        port: Int,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64,
        username: String,
        password: String
    ) throws -> (data: Data, totalSize: UInt64) {
        try RemoteCBridge.readRange(errorType: FTPError.self) { bufPtr, bytesRead, totalSize, errOut in
            host.withCString { hostC in
                relativePath.withCString { relC in
                    username.withCString { userC in
                        password.withCString { passC in
                            cftp_read_file_range(
                                hostC,
                                Int32(port),
                                relC,
                                offset,
                                maxLength,
                                userC,
                                passC,
                                bufPtr,
                                bytesRead,
                                totalSize,
                                errOut
                            )
                        }
                    }
                }
            }
        }
    }

    public func streamRange(
        host: String,
        port: Int,
        relativePath: String,
        offset: UInt64,
        maxLength: UInt64,
        username: String,
        password: String,
        writeChunk: (UnsafeRawPointer, Int) -> Bool
    ) throws {
        try RemoteCBridge.streamRange(
            errorType: FTPError.self,
            maxLength: maxLength,
            writeChunk: writeChunk
        ) { callback, userData, errOut in
            host.withCString { hostC in
                relativePath.withCString { relC in
                    username.withCString { userC in
                        password.withCString { passC in
                            cftp_stream_file_range(
                                hostC,
                                Int32(port),
                                relC,
                                offset,
                                maxLength,
                                userC,
                                passC,
                                callback,
                                userData,
                                errOut
                            )
                        }
                    }
                }
            }
        }
    }

    public func rename(
        host: String,
        port: Int,
        oldRelativePath: String,
        newRelativePath: String,
        username: String,
        password: String
    ) throws {
        try RemoteCBridge.perform(errorType: FTPError.self) { errOut in
            host.withCString { hostC in
                oldRelativePath.withCString { oldC in
                    newRelativePath.withCString { newC in
                        username.withCString { userC in
                            password.withCString { passC in
                                cftp_rename(hostC, Int32(port), oldC, newC, userC, passC, errOut)
                            }
                        }
                    }
                }
            }
        }
    }

    static func decodeEntryName(_ ptr: UnsafePointer<CChar>) -> String {
        if let utf8 = String(validatingUTF8: ptr) {
            return utf8.precomposedStringWithCanonicalMapping
        }
        let byteCount = strlen(ptr)
        let data = Data(bytes: ptr, count: byteCount)
        let gb18030Encoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        if let gbDecoded = String(data: data, encoding: gb18030Encoding) {
            return gbDecoded.precomposedStringWithCanonicalMapping
        }
        return String(cString: ptr).precomposedStringWithCanonicalMapping
    }
}

public final class FTPClient: RemoteProtocolClient, @unchecked Sendable {
    public static let shared = FTPClient()

    private let configurationStore: FTPConfigurationStore
    private let customBackend: (any FTPBackendProtocol)?
    private let fileSizeCache = RemoteFileSizeCache()

    public init(
        configurationStore: FTPConfigurationStore = .shared,
        customBackend: (any FTPBackendProtocol)? = nil
    ) {
        self.configurationStore = configurationStore
        self.customBackend = customBackend
    }

    var activeBackend: any FTPBackendProtocol {
        customBackend ?? NativeFTPBackend.shared
    }

    public func connectAndBrowseDirectory(
        address: String,
        port: String,
        username: String,
        password: String
    ) async throws -> (config: FTPRootConfig, items: [WebDAVBrowserItem]) {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedAddress.isEmpty else {
            throw FTPError.invalidInput("Address is required.")
        }
        guard !trimmedPort.isEmpty else {
            throw FTPError.invalidInput("Port is required.")
        }
        guard let parsedPort = FTPAddress.parsePort(trimmedPort) else {
            throw FTPError.invalidPort
        }
        guard let rootURL = FTPAddress.parseURL(from: trimmedAddress, portOverride: parsedPort) else {
            throw FTPError.invalidAddress
        }

        try Task.checkCancellation()

        let effectiveName = FTPAddress.defaultDisplayName(for: rootURL)
        let rootMediaPath = rootURL.mediaPath
        let initialConfig = FTPRootConfig(
            rootPath: rootMediaPath,
            name: effectiveName,
            address: rootMediaPath,
            port: parsedPort,
            username: trimmedUsername,
            password: password
        )

        return try await Task.detached(priority: .userInitiated) { [self] in
            try Task.checkCancellation()
            let items = try self.listBrowserItems(at: rootURL, config: initialConfig)
            return (initialConfig, items)
        }.value
    }

    public func browseDirectory(
        at folderURL: URL,
        baseConfig: FTPRootConfig
    ) async throws -> [WebDAVBrowserItem] {
        let normalizedURL = FTPAddress.parseURL(from: folderURL.mediaPath, portOverride: baseConfig.port)
            ?? folderURL.standardizedMediaURL
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) { [self] in
            try Task.checkCancellation()
            return try self.listBrowserItems(at: normalizedURL, config: baseConfig)
        }.value
    }

    public func scanDirectoryTree(
        rootURL: URL,
        onFolderScanned: ((Int) -> Void)? = nil
    ) throws -> [WebDAVRemoteFile] {
        let endpoint = resolveEndpoint(for: rootURL.mediaPath)
        guard !endpoint.host.isEmpty else {
            throw FTPError.invalidAddress
        }

        var results: [WebDAVRemoteFile] = []
        var visitedDirectories: Set<String> = []
        let backend = activeBackend
        let port = endpoint.port

        try RemoteDirectoryListingHelper.scanDirectoryRecursive(
            directoryURL: endpoint.url,
            relativePath: endpoint.relativePath,
            isRoot: true,
            appendChild: { dirURL, name in
                RemoteAddressParser.appendingChildComponent(name, to: dirURL) {
                    FTPAddress.parseURL(from: $0, portOverride: port)
                }
            },
            listEntries: { relPath in
                try backend.listDirectory(
                    host: endpoint.host,
                    port: endpoint.port,
                    relativePath: relPath,
                    username: endpoint.config.username,
                    password: endpoint.config.password
                )
            },
            shouldSkipError: RemoteMediaRouter.isSkippableDirectoryScanError,
            cacheFileSize: { [fileSizeCache] size, path in
                fileSizeCache.store(size, forMediaPath: path)
            },
            visitedDirectories: &visitedDirectories,
            results: &results,
            onFolderScanned: onFolderScanned
        )

        return results.sorted { $0.url.mediaPath < $1.url.mediaPath }
    }

    public func downloadData(from url: URL) throws -> Data {
        guard url.isFTPURL else { return try SubtitleFileScanner.readLocalFileDataChunked(from: url) }
        return try RemoteCBridge.downloadData(
            useReadRange: customBackend != nil,
            readRange: { try readRange(from: url, offset: 0, maxLength: UInt64(Int.max)).data },
            stream: { writeChunk in
                let endpoint = resolveEndpoint(for: url.mediaPath)
                guard !endpoint.host.isEmpty, !endpoint.relativePath.isEmpty else { throw FTPError.directoryNotFound }
                try activeBackend.streamRange(host: endpoint.host, port: endpoint.port, relativePath: endpoint.relativePath, offset: 0, maxLength: UInt64(Int.max), username: endpoint.config.username, password: endpoint.config.password, writeChunk: writeChunk)
            }
        )
    }

    public func readRange(
        from url: URL,
        offset: UInt64,
        maxLength: UInt64
    ) throws -> (data: Data, totalSize: UInt64) {
        let endpoint = resolveEndpoint(for: url.mediaPath)
        guard !endpoint.host.isEmpty, !endpoint.relativePath.isEmpty else {
            throw FTPError.directoryNotFound
        }
        let result = try activeBackend.readRange(
            host: endpoint.host,
            port: endpoint.port,
            relativePath: endpoint.relativePath,
            offset: offset,
            maxLength: maxLength,
            username: endpoint.config.username,
            password: endpoint.config.password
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
            throw FTPError.directoryNotFound
        }
        let st = try activeBackend.stat(
            host: endpoint.host,
            port: endpoint.port,
            relativePath: endpoint.relativePath,
            username: endpoint.config.username,
            password: endpoint.config.password
        )
        guard !st.isDirectory else {
            throw FTPError.notADirectory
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
        return try statExists(.file, endpoint: endpoint, requiresRelativePath: true)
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
        endpoint: ResolvedEndpoint,
        requiresRelativePath: Bool = false
    ) throws -> Bool {
        let validEndpoint = !endpoint.host.isEmpty
            && (!requiresRelativePath || !endpoint.relativePath.isEmpty)
        return try RemoteStatProbe.exists(
            target,
            isValidEndpoint: validEndpoint,
            isMissingError: { error in
                switch error {
                case FTPError.directoryNotFound:
                    return true
                case FTPError.notADirectory:
                    return target != .any
                default:
                    return false
                }
            },
            stat: {
                try activeBackend.stat(
                    host: endpoint.host,
                    port: endpoint.port,
                    relativePath: endpoint.relativePath,
                    username: endpoint.config.username,
                    password: endpoint.config.password
                )
            }
        )
    }

    public func listDirectoryItemsInParent(of childPath: String) throws -> [String: Bool]? {
        try RemoteDirectoryListingHelper.parentDirectoryItems(of: childPath) { parentPath in
            let endpoint = resolveEndpoint(for: parentPath, peerPathInSameDirectory: childPath)
            guard !endpoint.host.isEmpty else {
                return nil
            }
            return try activeBackend.listDirectory(
                host: endpoint.host,
                port: endpoint.port,
                relativePath: endpoint.relativePath,
                username: endpoint.config.username,
                password: endpoint.config.password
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
            throw FTPError.invalidAddress
        }
        try activeBackend.rename(
            host: source.host,
            port: source.port,
            oldRelativePath: source.relativePath,
            newRelativePath: destination.relativePath,
            username: source.config.username,
            password: source.config.password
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
            throw FTPError.directoryNotFound
        }
        try activeBackend.streamRange(
            host: endpoint.host,
            port: endpoint.port,
            relativePath: endpoint.relativePath,
            offset: offset,
            maxLength: maxLength,
            username: endpoint.config.username,
            password: endpoint.config.password,
            writeChunk: writeChunk
        )
    }

    public func resolvePlayableInput(for url: URL) -> WebDAVPlayableInput {
        RemoteMediaStreamServer.shared.resolveLoopbackPlayableInput(
            for: url,
            routePrefix: "ftp",
            matchesScheme: url.isFTPURL,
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
        let port: Int
        let relativePath: String
        let config: FTPRootConfig
    }

    func resolveEndpoint(
        for targetPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) -> ResolvedEndpoint {
        let matchedConfig = configurationStore.matchingConfig(forMediaPath: targetPath)
            ?? peerPath.flatMap { configurationStore.matchingConfig(forMediaPath: $0) }
        let targetURL = FTPAddress.parseURL(from: targetPath, portOverride: matchedConfig?.port)
            ?? URL.fromMediaPath(targetPath)
        let host = FTPAddress.decodedHost(for: targetURL) ?? ""
        let port = FTPAddress.effectivePort(for: targetURL, fallbackConfig: matchedConfig)
        let relativePath = FTPAddress.relativePath(for: targetURL)
        let config = matchedConfig ?? FTPRootConfig(
            rootPath: targetURL.mediaPath,
            name: FTPAddress.defaultDisplayName(for: targetURL),
            address: targetURL.mediaPath,
            port: port,
            username: "",
            password: ""
        )
        return ResolvedEndpoint(
            url: targetURL,
            host: host,
            port: port,
            relativePath: relativePath,
            config: config
        )
    }

    private func listBrowserItems(
        at directoryURL: URL,
        config: FTPRootConfig
    ) throws -> [WebDAVBrowserItem] {
        guard let host = FTPAddress.decodedHost(for: directoryURL), !host.isEmpty else {
            throw FTPError.invalidAddress
        }
        let port = FTPAddress.effectivePort(for: directoryURL, fallbackConfig: config)
        let relativePath = FTPAddress.relativePath(for: directoryURL)
        let entries = try activeBackend.listDirectory(
            host: host,
            port: port,
            relativePath: relativePath,
            username: config.username,
            password: config.password
        )

        return try RemoteDirectoryListingHelper.buildBrowserItems(
            entries: entries,
            directoryURL: directoryURL,
            appendChild: { dirURL, name in
                RemoteAddressParser.appendingChildComponent(name, to: dirURL) {
                    FTPAddress.parseURL(from: $0, portOverride: port)
                }
            },
            cacheFileSize: { [fileSizeCache] size, path in
                fileSizeCache.store(size, forMediaPath: path)
            }
        )
    }
}
