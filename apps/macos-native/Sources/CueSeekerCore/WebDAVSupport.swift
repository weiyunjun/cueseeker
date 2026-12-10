import CryptoKit
import Foundation

public enum WebDAVError: LocalizedError, Equatable, Sendable {
    case invalidInput(String)
    case invalidAddress
    case authenticationFailed
    case directoryNotFound
    case notADirectory
    case httpError(statusCode: Int)
    case invalidResponse
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidInput(let message):
            return message
        case .invalidAddress:
            return "Invalid WebDAV folder address."
        case .authenticationFailed:
            return "WebDAV authentication failed. Check username and password."
        case .directoryNotFound:
            return "WebDAV folder was not found."
        case .notADirectory:
            return "The specified WebDAV address is not a folder."
        case .httpError(let statusCode):
            return "WebDAV server returned HTTP \(statusCode)."
        case .invalidResponse:
            return "Invalid response from WebDAV server."
        case .networkError(let message):
            return message
        }
    }
}

public struct WebDAVRootConfig: RemoteRootConfigurable, Codable, Equatable, Sendable {
    public var rootPath: String
    public var davRootPath: String
    public var name: String
    public var address: String
    public var username: String
    public var password: String

    public var port: Int {
        get { 80 }
        set {}
    }

    public init(
        rootPath: String,
        davRootPath: String? = nil,
        name: String,
        address: String,
        username: String,
        password: String
    ) {
        self.rootPath = rootPath
        self.davRootPath = davRootPath ?? rootPath
        self.name = name
        self.address = WebDAVAddress.decodedDisplayAddress(address)
        self.username = username
        self.password = password
    }

    public init(
        name: String,
        address: String,
        username: String,
        password: String
    ) {
        let canonical = WebDAVAddress.parseURL(from: address)?.mediaPath
            ?? URL.fromMediaPath(address).mediaPath
        self.rootPath = canonical
        self.davRootPath = canonical
        self.name = name
        self.address = WebDAVAddress.decodedDisplayAddress(canonical)
        self.username = username
        self.password = password
    }

    public mutating func normalizeForStorage(canonicalRootPath: String) {
        rootPath = canonicalRootPath
        davRootPath = URL.fromMediaPath(davRootPath).mediaPath
        address = WebDAVAddress.decodedDisplayAddress(address)
    }

    public mutating func applyFolderPathPrefixRewrite(
        from canonicalOldPath: String,
        to canonicalNewPath: String,
        newLeafName: String
    ) -> Bool {
        if rootPath == canonicalOldPath {
            rootPath = canonicalNewPath
            davRootPath = LibraryRenamer.replacingLastPathComponent(
                of: davRootPath,
                with: newLeafName
            )
            address = WebDAVAddress.decodedDisplayAddress(canonicalNewPath)
            name = newLeafName
            return true
        }
        if rootPath.hasPrefix(canonicalOldPath + "/") {
            let suffix = String(rootPath.dropFirst(canonicalOldPath.count))
            let rewrittenRoot = canonicalNewPath + suffix
            if davRootPath.hasSuffix(suffix) {
                let davOldPrefix = String(davRootPath.dropLast(suffix.count))
                let rewrittenDAVPrefix = LibraryRenamer.replacingLastPathComponent(
                    of: davOldPrefix,
                    with: newLeafName
                )
                davRootPath = rewrittenDAVPrefix + suffix
            } else {
                davRootPath = rewrittenRoot
            }
            rootPath = rewrittenRoot
            address = WebDAVAddress.decodedDisplayAddress(rewrittenRoot)
            return true
        }
        return false
    }

    public var basicAuthorizationValue: String? {
        guard !username.isEmpty || !password.isEmpty else { return nil }
        let raw = "\(username):\(password)"
        guard let data = raw.data(using: .utf8) else { return nil }
        return "Basic \(data.base64EncodedString())"
    }

    public var ffmpegHTTPHeaders: String? {
        WebDAVClient.ffmpegHTTPHeaders(includingAuthorizationFrom: self)
    }

    public func scopedConfig(for folderURL: URL) -> WebDAVRootConfig {
        let canonicalFolder = folderURL.standardizedMediaURL.mediaPath
        let canonicalRoot = URL.fromMediaPath(rootPath).mediaPath
        let canonicalDAVRoot = URL.fromMediaPath(davRootPath).mediaPath
        let scopedDAVRoot: String
        if canonicalDAVRoot == canonicalRoot {
            scopedDAVRoot = canonicalFolder
        } else if canonicalFolder == canonicalRoot {
            scopedDAVRoot = canonicalDAVRoot
        } else if canonicalFolder.hasPrefix(canonicalRoot + "/") {
            let suffix = String(canonicalFolder.dropFirst(canonicalRoot.count))
            scopedDAVRoot = canonicalDAVRoot + suffix
        } else {
            scopedDAVRoot = canonicalFolder
        }

        let resolvedURL = URL.fromMediaPath(canonicalFolder)
        return WebDAVRootConfig(
            rootPath: canonicalFolder,
            davRootPath: scopedDAVRoot,
            name: WebDAVAddress.defaultDisplayName(for: resolvedURL),
            address: WebDAVAddress.decodedDisplayAddress(canonicalFolder),
            username: username,
            password: password
        )
    }
}

public enum WebDAVBrowserItemKind: String, Codable, Equatable, Sendable {
    case folder
    case video
    case subtitle
}

public struct WebDAVBrowserItem: Identifiable, Equatable, Sendable {
    public let url: URL
    public let name: String
    public let kind: WebDAVBrowserItemKind

    public var id: String {
        url.mediaPath
    }

    public init(url: URL, name: String, kind: WebDAVBrowserItemKind) {
        self.url = url.standardizedMediaURL
        self.name = name
        self.kind = kind
    }
}

public struct WebDAVRemoteFile: Equatable, Sendable {
    public let url: URL
    public let fileSize: Int64
    public let modifiedAt: Date

    public init(url: URL, fileSize: Int64, modifiedAt: Date) {
        self.url = url
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
    }
}

public struct WebDAVPlayableInput: Equatable, Sendable {
    public let url: String
    public let httpHeaders: String?

    public var inputPath: String {
        url
    }

    public init(url: String, httpHeaders: String?) {
        self.url = url
        self.httpHeaders = httpHeaders
    }
}

public enum WebDAVAddress {
    public static func decodedDisplayAddress(_ rawAddress: String) -> String {
        RemoteAddressParser.decodedDisplayAddress(rawAddress)
    }

    public static func parseURL(from rawAddress: String) -> URL? {
        RemoteAddressParser.parseURL(
            from: rawAddress,
            scheme: "http",
            allowedSchemes: ["http", "https"],
            defaultPort: nil,
            portOverride: nil,
            allowCustomPort: true
        )
    }

    public static func defaultDisplayName(for url: URL) -> String {
        RemoteAddressParser.defaultDisplayName(for: url)
    }
}

public final class WebDAVConfigurationStore: RemoteRootConfigurationStoreProtocol, @unchecked Sendable {
    public static let shared = WebDAVConfigurationStore()

    private let store: RemoteRootConfigStore<WebDAVRootConfig>

    public init(userDefaults: UserDefaults? = nil) {
        self.store = RemoteRootConfigStore(
            defaultsKey: "webdavRootConfigs",
            defaultPort: 80,
            isSchemePath: { $0.isWebDAVPath },
            allowHostPortFallback: false,
            userDefaults: userDefaults
        )
    }

    public func save(_ config: WebDAVRootConfig) { store.save(config) }
    public func upsert(_ config: WebDAVRootConfig) { store.upsert(config) }
    public func remove(url: URL) { store.remove(url: url) }
    public func remove(forRootPath rootPath: String) { store.remove(forRootPath: rootPath) }
    public func config(for url: URL) -> WebDAVRootConfig? { store.config(for: url) }
    public func config(forRootPath rootPath: String) -> WebDAVRootConfig? { store.config(forRootPath: rootPath) }
    public func httpHeaders(forMediaPath mediaPath: String) -> String? {
        matchingConfig(forMediaPath: mediaPath)?.ffmpegHTTPHeaders
    }
    public func matchingConfig(forMediaPath mediaPath: String) -> WebDAVRootConfig? { store.matchingConfig(forMediaPath: mediaPath) }
    public func allConfigs() -> [WebDAVRootConfig] { store.allConfigs() }
    public func rewriteFolderPathPrefix(from oldPath: String, to newPath: String) {
        store.rewriteFolderPathPrefix(from: oldPath, to: newPath)
    }
    func configuredDisplayName(for url: URL) -> String? { store.configuredDisplayName(for: url) }
    func configuredAddress(for url: URL) -> String? { store.configuredAddress(for: url) }
}

public final class WebDAVSubtitleCache: @unchecked Sendable {
    public static let shared = WebDAVSubtitleCache()

    private let fileManager: FileManager
    private let cacheDirectoryURL: URL

    public init(
        cacheDirectoryURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        self.cacheDirectoryURL = cacheDirectoryURL ?? Self.defaultCacheDirectoryURL(fileManager: fileManager)
    }

    var standardizedCacheDirectoryPath: String {
        cacheDirectoryURL.standardizedFileURL.path
    }

    public static func defaultCacheDirectoryURL(
        for configuration: AppBuildConfiguration = .current,
        baseApplicationSupportDirectoryURL: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL {
        if ApplicationInfo.isRunningInUnitTestProcess && baseApplicationSupportDirectoryURL == nil {
            return ApplicationInfo.unitTestSubtitleCacheDirectoryURL
        }
        return ApplicationInfo.applicationSupportDirectoryURL(
            for: configuration,
            baseApplicationSupportDirectoryURL: baseApplicationSupportDirectoryURL,
            fileManager: fileManager
        )
        .appendingPathComponent("WebDAVSubtitleCache", isDirectory: true)
    }

    public func cachedFileURL(for remoteURL: URL) -> URL {
        let canonical = remoteURL.mediaPath
        let digest = SHA256.hash(data: Data(canonical.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        let ext = remoteURL.pathExtension.lowercased()
        let filename = ext.isEmpty ? hex : "\(hex).\(ext)"
        return cacheDirectoryURL.appendingPathComponent(filename, isDirectory: false)
    }

    public func storeSubtitleData(_ data: Data, for remoteURL: URL) throws -> URL {
        let destination = cachedFileURL(for: remoteURL)
        let directory = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    public func readSubtitleData(
        from url: URL,
        client: WebDAVClient = .shared,
        smbClient: SMBClient = .shared,
        ftpClient: FTPClient = .shared,
        nfsClient: NFSClient = .shared
    ) throws -> Data {
        guard url.isRemoteMediaURL else {
            return try Data(contentsOf: url, options: .mappedIfSafe)
        }

        let localFile = cachedFileURL(for: url)
        if fileManager.fileExists(atPath: localFile.path),
           let cached = try? Data(contentsOf: localFile, options: .mappedIfSafe) {
            return cached
        }

        let downloaded = try RemoteMediaRouter(
            webdavClient: client,
            smbClient: smbClient,
            ftpClient: ftpClient,
            nfsClient: nfsClient,
            subtitleCache: self
        ).downloadData(from: url)
        _ = try? storeSubtitleData(downloaded, for: url)
        return downloaded
    }

    public func ensureSubtitleAvailable(
        for url: URL,
        client: WebDAVClient = .shared,
        smbClient: SMBClient = .shared,
        ftpClient: FTPClient = .shared,
        nfsClient: NFSClient = .shared
    ) -> Bool {
        guard url.isRemoteMediaURL else {
            return fileManager.isReadableFile(atPath: url.path)
        }

        let localFile = cachedFileURL(for: url)
        if fileManager.isReadableFile(atPath: localFile.path) {
            return true
        }

        return (try? readSubtitleData(
            from: url,
            client: client,
            smbClient: smbClient,
            ftpClient: ftpClient,
            nfsClient: nfsClient
        )) != nil
    }

    public func moveCachedSubtitle(from oldRemoteURL: URL, to newRemoteURL: URL) {
        let source = cachedFileURL(for: oldRemoteURL)
        let destination = cachedFileURL(for: newRemoteURL)
        guard source != destination, fileManager.fileExists(atPath: source.path) else {
            return
        }
        try? fileManager.removeItem(at: destination)
        try? fileManager.moveItem(at: source, to: destination)
    }

    public func removeCachedSubtitle(for remoteURL: URL) {
        let localFile = cachedFileURL(for: remoteURL)
        try? fileManager.removeItem(at: localFile)
    }
}

public final class WebDAVClient: RemoteProtocolClient, @unchecked Sendable {
    public typealias HTTPHandler = @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)

    public static let defaultUserAgent = "pan.baidu.com"
    public static let shared = WebDAVClient()

    public static func ffmpegHTTPHeaders(includingAuthorizationFrom config: WebDAVRootConfig?) -> String {
        var lines: [String] = []
        if let auth = config?.basicAuthorizationValue {
            lines.append("Authorization: \(auth)")
        }
        lines.append("User-Agent: \(defaultUserAgent)")
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private struct ResolvedCacheEntry {
        let input: WebDAVPlayableInput
        let expiresAt: Date
    }

    private static let sharedSessionDelegate = NoRedirectSessionDelegate()
    private static let sharedURLSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        config.httpAdditionalHeaders = ["User-Agent": defaultUserAgent]
        return URLSession(configuration: config, delegate: sharedSessionDelegate, delegateQueue: nil)
    }()

    private let configurationStore: WebDAVConfigurationStore
    private let lock = NSLock()
    private let customHTTPHandler: HTTPHandler?
    private var resolvedPlayableCache: [String: ResolvedCacheEntry] = [:]
    private var knownAListDAVOrigins: Set<String> = []
    private let resolvedCacheTTL: TimeInterval = 60

    public init(
        configurationStore: WebDAVConfigurationStore = .shared,
        customHTTPHandler: HTTPHandler? = nil
    ) {
        self.configurationStore = configurationStore
        self.customHTTPHandler = customHTTPHandler
    }

    public func clearResolvedPlayableCache() {
        lock.lock()
        resolvedPlayableCache.removeAll()
        knownAListDAVOrigins.removeAll()
        lock.unlock()
    }

    public func connectAndBrowseDirectory(
        address: String,
        username: String,
        password: String
    ) async throws -> (config: WebDAVRootConfig, items: [WebDAVBrowserItem]) {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedAddress.isEmpty else {
            throw WebDAVError.invalidInput("Address is required.")
        }
        guard let rootURL = WebDAVAddress.parseURL(from: trimmedAddress) else {
            throw WebDAVError.invalidAddress
        }

        try Task.checkCancellation()

        let effectiveName = WebDAVAddress.defaultDisplayName(for: rootURL)
        let rootMediaPath = rootURL.mediaPath
        let initialConfig = WebDAVRootConfig(
            rootPath: rootMediaPath,
            davRootPath: rootMediaPath,
            name: effectiveName,
            address: rootMediaPath,
            username: trimmedUsername,
            password: password
        )

        return try await Task.detached(priority: .userInitiated) { [self] in
            try Task.checkCancellation()
            if self.prefersAListDAVFallback(for: rootURL),
               let davFallbackURL = Self.alistDAVFallbackURL(for: rootURL) {
                var fallbackConfig = initialConfig
                fallbackConfig.davRootPath = davFallbackURL.mediaPath
                do {
                    let items = try self.listBrowserItems(at: rootURL, config: fallbackConfig)
                    return (fallbackConfig, items)
                } catch let fallbackError as WebDAVError {
                    try Task.checkCancellation()
                    if case .authenticationFailed = fallbackError {
                        throw fallbackError
                    }
                }
            }
            do {
                let items = try self.listBrowserItems(at: rootURL, config: initialConfig)
                return (initialConfig, items)
            } catch let firstError as WebDAVError {
                try Task.checkCancellation()
                if case .authenticationFailed = firstError {
                    throw firstError
                }
                if let davFallbackURL = Self.alistDAVFallbackURL(for: rootURL) {
                    var fallbackConfig = initialConfig
                    fallbackConfig.davRootPath = davFallbackURL.mediaPath
                    if let items = try? self.listBrowserItems(at: rootURL, config: fallbackConfig) {
                        self.recordAListDAVFallbackOrigin(for: rootURL)
                        return (fallbackConfig, items)
                    }
                }
                throw firstError
            }
        }.value
    }

    public func browseDirectory(
        at folderURL: URL,
        baseConfig: WebDAVRootConfig
    ) async throws -> [WebDAVBrowserItem] {
        let normalizedURL = folderURL.standardizedMediaURL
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
        let rootMediaPath = rootURL.mediaPath
        let config = configurationStore.matchingConfig(forMediaPath: rootMediaPath)
            ?? WebDAVRootConfig(
                rootPath: rootMediaPath,
                davRootPath: rootMediaPath,
                name: rootURL.lastPathComponent,
                address: rootMediaPath,
                username: "",
                password: ""
            )

        let effectiveRootURL = effectiveDAVURL(for: rootURL, config: config)
        var results: [WebDAVRemoteFile] = []
        var visitedDirectories: Set<String> = []
        var scannedFolderCount = 0
        try scanDirectoryRecursive(
            davDirectoryURL: effectiveRootURL,
            effectiveRootMediaPath: effectiveRootURL.mediaPath,
            logicalRootMediaPath: rootMediaPath,
            isRoot: true,
            config: config,
            visitedDirectories: &visitedDirectories,
            results: &results,
            scannedFolderCount: &scannedFolderCount,
            onFolderScanned: onFolderScanned
        )
        return results.sorted { $0.url.mediaPath < $1.url.mediaPath }
    }

    public func downloadData(from url: URL) throws -> Data {
        guard url.isWebDAVURL else {
            return try SubtitleFileScanner.readLocalFileDataChunked(from: url)
        }
        let config = configurationStore.matchingConfig(forMediaPath: url.mediaPath)
        let requestURL = config.map { effectiveDAVURL(for: url, config: $0) } ?? url
        let resolved = try resolvePlayableInput(for: url, requestURL: requestURL, config: config)
        guard let targetURL = URL(string: resolved.url) ?? WebDAVAddress.parseURL(from: resolved.url) else {
            throw WebDAVError.invalidAddress
        }

        var request = URLRequest(url: targetURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        if let headers = resolved.httpHeaders {
            for rawLine in headers.components(separatedBy: "\r\n") {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty, let colon = line.firstIndex(of: ":") else { continue }
                let field = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if !field.isEmpty && !value.isEmpty {
                    request.setValue(value, forHTTPHeaderField: field)
                }
            }
        }

        let (data, response) = try performHTTPRequest(request, followRedirectsWithConfig: config)
        guard (200...299).contains(response.statusCode) else {
            throw mapHTTPError(statusCode: response.statusCode)
        }
        return data
    }

    public func resolvePlayableInput(for url: URL) -> WebDAVPlayableInput {
        guard url.isWebDAVURL else {
            return WebDAVPlayableInput(url: url.path, httpHeaders: nil)
        }
        let config = configurationStore.matchingConfig(forMediaPath: url.mediaPath)
        let requestURL = config.map { effectiveDAVURL(for: url, config: $0) } ?? url
        if let resolved = try? resolvePlayableInput(
            for: url,
            requestURL: requestURL,
            config: config,
            strictErrorChecking: false
        ) {
            return resolved
        }
        return WebDAVPlayableInput(
            url: requestURL.absoluteString,
            httpHeaders: Self.ffmpegHTTPHeaders(includingAuthorizationFrom: config)
        )
    }

    public func resolvePlayableInputThrowing(for url: URL) throws -> WebDAVPlayableInput {
        guard url.isWebDAVURL else {
            return WebDAVPlayableInput(url: url.path, httpHeaders: nil)
        }
        let config = configurationStore.matchingConfig(forMediaPath: url.mediaPath)
        let requestURL = config.map { effectiveDAVURL(for: url, config: $0) } ?? url
        return try resolvePlayableInput(
            for: url,
            requestURL: requestURL,
            config: config,
            strictErrorChecking: true
        )
    }

    public func directoryExists(
        at directoryPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        try propfindFirstEntry(at: directoryPath, peerPath: peerPath, addsTrailingSlash: true)?.isCollection == true
    }

    public func fileExists(
        at filePath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        guard let first = try propfindFirstEntry(at: filePath, peerPath: peerPath, addsTrailingSlash: false) else {
            return false
        }
        return !first.isCollection
    }

    public func resourceExists(
        at targetPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        if (try? propfindFirstEntry(at: targetPath, peerPath: peerPath, addsTrailingSlash: false)) != nil {
            return true
        }
        return try propfindFirstEntry(at: targetPath, peerPath: peerPath, addsTrailingSlash: true) != nil
    }

    public func listDirectoryItemsInParent(of childPath: String) throws -> [String: Bool]? {
        let childEndpoint = resolveDAVEndpoint(for: childPath)
        let childDAVMediaPath = childEndpoint.davURL.mediaPath
        let parentDAVMediaPath = LibraryRenamer.parentPath(of: childDAVMediaPath)
        guard parentDAVMediaPath != childDAVMediaPath else {
            return nil
        }
        return try listDirectoryItems(
            atDAVURL: URL.fromMediaPath(parentDAVMediaPath),
            config: childEndpoint.config
        )
    }

    private func propfindFirstEntry(
        at targetPath: String,
        peerPath: String?,
        addsTrailingSlash: Bool
    ) throws -> WebDAVPropfindEntry? {
        let endpoint = resolveDAVEndpoint(for: targetPath, peerPathInSameDirectory: peerPath)
        do {
            let entries = try propfind(
                at: endpoint.davURL,
                depth: "0",
                config: endpoint.config,
                addsTrailingSlash: addsTrailingSlash
            )
            return entries.first
        } catch WebDAVError.directoryNotFound {
            return nil
        }
    }

    public func moveItem(
        fromPath: String,
        toPath: String,
        isDirectory: Bool
    ) throws {
        let source = resolveDAVEndpoint(for: fromPath, peerPathInSameDirectory: toPath)
        let destination = resolveDAVEndpoint(for: toPath, peerPathInSameDirectory: fromPath)
        let config = source.config

        let requestURL = isDirectory
            ? ensureTrailingSlash(forDirectoryURL: source.davURL)
            : source.davURL
        let destinationURL = isDirectory
            ? ensureTrailingSlash(forDirectoryURL: destination.davURL)
            : destination.davURL

        var request = URLRequest(url: requestURL)
        request.httpMethod = "MOVE"
        request.timeoutInterval = 30
        request.setValue(destinationURL.absoluteString, forHTTPHeaderField: "Destination")
        let oldLeaf = LibraryRenamer.lastPathComponent(of: fromPath).precomposedStringWithCanonicalMapping
        let newLeaf = LibraryRenamer.lastPathComponent(of: toPath).precomposedStringWithCanonicalMapping
        let isCaseOrNormalizationRename = oldLeaf.caseInsensitiveCompare(newLeaf) == .orderedSame
        request.setValue(isCaseOrNormalizationRename ? "T" : "F", forHTTPHeaderField: "Overwrite")
        if let auth = config.basicAuthorizationValue {
            request.setValue(auth, forHTTPHeaderField: "Authorization")
        }

        let (_, response) = try performHTTPRequest(request, followRedirectsWithConfig: config)
        let status = response.statusCode
        guard (200...299).contains(status), status != 207 else {
            throw mapHTTPError(statusCode: status)
        }
    }

    // MARK: - Internal Helpers

    private func resolveDAVEndpoint(
        for targetPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) -> (davURL: URL, config: WebDAVRootConfig) {
        let targetURL = URL.fromMediaPath(targetPath)
        if let config = configurationStore.matchingConfig(forMediaPath: targetPath) {
            return (effectiveDAVURL(for: targetURL, config: config), config)
        }
        if let peerPath,
           let config = configurationStore.matchingConfig(forMediaPath: peerPath) {
            let peerDAVURL = effectiveDAVURL(for: URL.fromMediaPath(peerPath), config: config)
            let targetLeaf = LibraryRenamer.lastPathComponent(of: targetPath)
            let targetDAVMediaPath = LibraryRenamer.replacingLastPathComponent(
                of: peerDAVURL.mediaPath,
                with: targetLeaf
            )
            return (URL.fromMediaPath(targetDAVMediaPath), config)
        }
        let fallbackPath = targetURL.mediaPath
        let fallbackConfig = WebDAVRootConfig(
            rootPath: fallbackPath,
            davRootPath: fallbackPath,
            name: targetURL.lastPathComponent,
            address: fallbackPath,
            username: "",
            password: ""
        )
        return (targetURL, fallbackConfig)
    }

    private func listDirectoryItems(
        atDAVURL davDirectoryURL: URL,
        config: WebDAVRootConfig
    ) throws -> [String: Bool] {
        let entries = try propfind(at: davDirectoryURL, depth: "1", config: config)
        let baseComponents = URLComponents(url: davDirectoryURL, resolvingAgainstBaseURL: false)
        let expectedSelfPath = normalizeDAVPath(davDirectoryURL.path)
        var items: [String: Bool] = [:]
        for entry in entries {
            guard let resolvedDAVURL = resolveHref(
                entry.href,
                against: davDirectoryURL,
                baseComponents: baseComponents
            ) else {
                continue
            }
            let entryPath = normalizeDAVPath(resolvedDAVURL.path)
            if entryPath == expectedSelfPath {
                continue
            }
            let name = resolvedDAVURL.lastPathComponent.precomposedStringWithCanonicalMapping
            guard !name.isEmpty else {
                continue
            }
            items[name] = entry.isCollection
        }
        return items
    }

    private func resolvePlayableInput(
        for logicalURL: URL,
        requestURL: URL,
        config: WebDAVRootConfig?,
        strictErrorChecking: Bool = false
    ) throws -> WebDAVPlayableInput {
        let startTime = CFAbsoluteTimeGetCurrent()
        let cacheKey = logicalURL.mediaPath
        let now = Date()
        lock.lock()
        if let cached = resolvedPlayableCache[cacheKey], cached.expiresAt > now {
            lock.unlock()
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            AppLogger.shared.info(
                .network,
                "WebDAV playable URL resolved",
                details: "cached=1 elapsed_ms=\(String(format: "%.1f", elapsedMs)) target_host=\"\(URL(string: cached.input.url)?.host ?? "unknown")\""
            )
            return cached.input
        }
        let hasCustomHandler = customHTTPHandler != nil
        lock.unlock()

        let defaultInput = WebDAVPlayableInput(
            url: requestURL.absoluteString,
            httpHeaders: Self.ffmpegHTTPHeaders(includingAuthorizationFrom: config)
        )

        var currentURL = requestURL
        var includeAuth = true
        let maxRedirects = 5

        for hop in 0..<maxRedirects {
            var request = URLRequest(url: currentURL)
            request.httpMethod = "GET"
            request.timeoutInterval = 15
            request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            request.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
            if includeAuth, let auth = config?.basicAuthorizationValue {
                request.setValue(auth, forHTTPHeaderField: "Authorization")
            }

            let response: HTTPURLResponse
            do {
                (_, response) = try performSingleHopRequest(request)
            } catch {
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
                AppLogger.shared.warn(
                    .network,
                    "WebDAV redirect resolution failed",
                    details: "hop=\(hop) elapsed_ms=\(String(format: "%.1f", elapsedMs)) error=\"\(error.localizedDescription)\""
                )
                if hasCustomHandler || strictErrorChecking {
                    throw error
                }
                return defaultInput
            }

            let status = response.statusCode
            if (300...399).contains(status),
               let location = response.value(forHTTPHeaderField: "Location"),
               let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL {
                let sameOrigin = Self.isSameOrigin(currentURL, nextURL)
                if !sameOrigin {
                    let resolved = WebDAVPlayableInput(
                        url: nextURL.absoluteString,
                        httpHeaders: Self.ffmpegHTTPHeaders(includingAuthorizationFrom: nil)
                    )
                    cacheResolvedInput(resolved, forKey: cacheKey)
                    let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
                    AppLogger.shared.info(
                        .network,
                        "WebDAV playable URL resolved",
                        details: "cached=0 status=\(status) cross_origin=1 elapsed_ms=\(String(format: "%.1f", elapsedMs)) target_host=\"\(nextURL.host ?? "unknown")\""
                    )
                    return resolved
                }
                currentURL = nextURL
                includeAuth = sameOrigin
                continue
            }

            if status == 401 {
                throw WebDAVError.authenticationFailed
            }
            if status == 403 {
                throw WebDAVError.httpError(statusCode: 403)
            }
            if strictErrorChecking, !(200...299).contains(status), status != 416 {
                throw mapHTTPError(statusCode: status)
            }

            let resolved = WebDAVPlayableInput(
                url: currentURL.absoluteString,
                httpHeaders: Self.ffmpegHTTPHeaders(includingAuthorizationFrom: includeAuth ? config : nil)
            )
            cacheResolvedInput(resolved, forKey: cacheKey)
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            AppLogger.shared.info(
                .network,
                "WebDAV playable URL resolved",
                details: "cached=0 status=\(status) cross_origin=0 elapsed_ms=\(String(format: "%.1f", elapsedMs)) target_host=\"\(currentURL.host ?? "unknown")\""
            )
            return resolved
        }

        return defaultInput
    }

    private func cacheResolvedInput(_ input: WebDAVPlayableInput, forKey key: String) {
        lock.lock()
        resolvedPlayableCache[key] = ResolvedCacheEntry(
            input: input,
            expiresAt: Date().addingTimeInterval(resolvedCacheTTL)
        )
        lock.unlock()
    }

    private func listBrowserItems(
        at logicalDirectoryURL: URL,
        config: WebDAVRootConfig
    ) throws -> [WebDAVBrowserItem] {
        let davDirectoryURL = effectiveDAVURL(for: logicalDirectoryURL, config: config)
        let entries: [WebDAVPropfindEntry]
        do {
            entries = try propfind(at: davDirectoryURL, depth: "1", config: config)
        } catch WebDAVError.httpError(statusCode: 403) {
            throw WebDAVError.authenticationFailed
        }
        let baseComponents = URLComponents(url: davDirectoryURL, resolvingAgainstBaseURL: false)
        let expectedSelfPath = normalizeDAVPath(davDirectoryURL.path)
        let fallbackSelfPath = Self.alistDAVFallbackURL(for: davDirectoryURL).map { normalizeDAVPath($0.path) }
        let effectiveRootMediaPath = URL.fromMediaPath(config.davRootPath).mediaPath
        let logicalRootMediaPath = URL.fromMediaPath(config.rootPath).mediaPath

        var sawSelfCollection = false
        var sawFallbackSelfCollection = false
        var foldersByPath: [String: WebDAVBrowserItem] = [:]
        var filesByPath: [String: WebDAVBrowserItem] = [:]

        for entry in entries {
            try Task.checkCancellation()
            guard let resolvedDAVURL = resolveHref(
                entry.href,
                against: davDirectoryURL,
                baseComponents: baseComponents
            ) else {
                continue
            }
            let entryPath = normalizeDAVPath(resolvedDAVURL.path)
            if entryPath == expectedSelfPath {
                guard entry.isCollection else {
                    throw WebDAVError.notADirectory
                }
                sawSelfCollection = true
                continue
            }
            if let fallbackSelfPath, entryPath == fallbackSelfPath {
                sawFallbackSelfCollection = true
            }

            let requiredPrefix = expectedSelfPath == "/" ? "/" : expectedSelfPath + "/"
            guard entryPath.hasPrefix(requiredPrefix) else {
                continue
            }
            let relativeRemainder = String(entryPath.dropFirst(requiredPrefix.count))
            guard !relativeRemainder.isEmpty, !relativeRemainder.contains("/") else {
                continue
            }

            let rawName = resolvedDAVURL.lastPathComponent
            let name = (rawName.removingPercentEncoding ?? rawName).precomposedStringWithCanonicalMapping
            if name.isEmpty || name.hasPrefix(".") {
                continue
            }

            let logicalURL = mapDAVURLToLogicalURL(
                resolvedDAVURL,
                effectiveRootMediaPath: effectiveRootMediaPath,
                logicalRootMediaPath: logicalRootMediaPath
            )

            if entry.isCollection {
                let item = WebDAVBrowserItem(url: logicalURL, name: name, kind: .folder)
                foldersByPath[item.id] = item
            } else {
                let ext = resolvedDAVURL.pathExtension.lowercased()
                if VideoMatcher.defaultVideoExtensions.contains(ext) {
                    let item = WebDAVBrowserItem(url: logicalURL, name: name, kind: .video)
                    filesByPath[item.id] = item
                } else if SubtitleFileScanner.supportedSubtitleExtensions.contains(ext) {
                    let item = WebDAVBrowserItem(url: logicalURL, name: name, kind: .subtitle)
                    filesByPath[item.id] = item
                }
            }
        }

        if !sawSelfCollection {
            if sawFallbackSelfCollection {
                throw WebDAVError.directoryNotFound
            }
            if entries.count == 1, entries[0].isCollection == false {
                throw WebDAVError.notADirectory
            }
        }

        return RemoteDirectoryListingHelper.sortBrowserItems(
            folders: Array(foldersByPath.values),
            files: Array(filesByPath.values)
        )
    }

    private func scanDirectoryRecursive(
        davDirectoryURL: URL,
        effectiveRootMediaPath: String,
        logicalRootMediaPath: String,
        isRoot: Bool,
        config: WebDAVRootConfig,
        visitedDirectories: inout Set<String>,
        results: inout [WebDAVRemoteFile],
        scannedFolderCount: inout Int,
        onFolderScanned: ((Int) -> Void)?
    ) throws {
        try IndexReadWatchdog.checkCurrentAborted()
        let dirMediaPath = davDirectoryURL.mediaPath
        guard visitedDirectories.insert(dirMediaPath).inserted else {
            return
        }

        let entries: [WebDAVPropfindEntry]
        do {
            entries = try propfind(at: davDirectoryURL, depth: "1", config: config)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as IndexIOError {
            throw error
        } catch WebDAVError.httpError(statusCode: 403) {
            if isRoot {
                throw WebDAVError.authenticationFailed
            }
            return
        } catch let error as WebDAVError {
            if let abortError = IndexReadWatchdog.current?.currentAbortError() {
                throw abortError
            }
            if RemoteMediaRouter.isSkippableDirectoryScanError(error, isRoot: isRoot) {
                return
            }
            throw error
        }
        scannedFolderCount += 1
        onFolderScanned?(scannedFolderCount)
        let baseComponents = URLComponents(url: davDirectoryURL, resolvingAgainstBaseURL: false)
        let expectedSelfPath = normalizeDAVPath(davDirectoryURL.path)
        var sawSelfCollection = false

        for entry in entries {
            try IndexReadWatchdog.checkCurrentAborted()
            guard let resolvedDAVURL = resolveHref(entry.href, against: davDirectoryURL, baseComponents: baseComponents) else {
                continue
            }
            let entryPath = normalizeDAVPath(resolvedDAVURL.path)
            if entryPath == expectedSelfPath {
                if !entry.isCollection {
                    if isRoot {
                        throw WebDAVError.notADirectory
                    }
                    return
                }
                sawSelfCollection = true
                continue
            }

            let name = resolvedDAVURL.lastPathComponent
            if name.isEmpty || name.hasPrefix(".") {
                continue
            }

            if entry.isCollection {
                try scanDirectoryRecursive(
                    davDirectoryURL: resolvedDAVURL,
                    effectiveRootMediaPath: effectiveRootMediaPath,
                    logicalRootMediaPath: logicalRootMediaPath,
                    isRoot: false,
                    config: config,
                    visitedDirectories: &visitedDirectories,
                    results: &results,
                    scannedFolderCount: &scannedFolderCount,
                    onFolderScanned: onFolderScanned
                )
            } else {
                let logicalURL = mapDAVURLToLogicalURL(
                    resolvedDAVURL,
                    effectiveRootMediaPath: effectiveRootMediaPath,
                    logicalRootMediaPath: logicalRootMediaPath
                )
                results.append(
                    WebDAVRemoteFile(
                        url: logicalURL,
                        fileSize: entry.contentLength ?? 0,
                        modifiedAt: entry.lastModified ?? Date(timeIntervalSince1970: 0)
                    )
                )
            }
        }

        if isRoot, !sawSelfCollection, entries.count == 1, entries[0].isCollection == false {
            throw WebDAVError.notADirectory
        }
    }

    private func propfind(
        at url: URL,
        depth: String,
        config: WebDAVRootConfig,
        addsTrailingSlash: Bool = true
    ) throws -> [WebDAVPropfindEntry] {
        let targetURL = addsTrailingSlash ? ensureTrailingSlash(forDirectoryURL: url) : url
        var request = URLRequest(url: targetURL)
        request.httpMethod = "PROPFIND"
        request.timeoutInterval = 15
        request.setValue(depth, forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let auth = config.basicAuthorizationValue {
            request.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        let body = """
        <?xml version="1.0" encoding="utf-8" ?>
        <D:propfind xmlns:D="DAV:">
          <D:prop>
            <D:resourcetype/>
            <D:getcontentlength/>
            <D:getlastmodified/>
          </D:prop>
        </D:propfind>
        """
        request.httpBody = Data(body.utf8)

        let (data, response) = try performHTTPRequest(request, followRedirectsWithConfig: config)
        let status = response.statusCode
        if status == 401 {
            throw WebDAVError.authenticationFailed
        }
        if status == 403 {
            throw WebDAVError.httpError(statusCode: 403)
        }
        if status == 404 {
            throw WebDAVError.directoryNotFound
        }
        guard status == 207 || (200...299).contains(status) else {
            throw mapHTTPError(statusCode: status)
        }

        let entries = WebDAVPropfindXMLParser.parse(data: data)
        guard !entries.isEmpty else {
            throw WebDAVError.invalidResponse
        }
        return entries
    }

    private func effectiveDAVURL(for logicalURL: URL, config: WebDAVRootConfig) -> URL {
        let logicalMediaPath = logicalURL.mediaPath
        guard config.davRootPath != config.rootPath else {
            return logicalURL
        }
        if logicalMediaPath == config.rootPath {
            return URL.fromMediaPath(config.davRootPath)
        }
        if logicalMediaPath.hasPrefix(config.rootPath + "/") {
            let suffix = String(logicalMediaPath.dropFirst(config.rootPath.count))
            return URL.fromMediaPath(config.davRootPath + suffix)
        }
        return logicalURL
    }

    private func mapDAVURLToLogicalURL(
        _ davURL: URL,
        effectiveRootMediaPath: String,
        logicalRootMediaPath: String
    ) -> URL {
        let davMediaPath = davURL.mediaPath
        guard effectiveRootMediaPath != logicalRootMediaPath else {
            return davURL.standardizedMediaURL
        }
        if davMediaPath == effectiveRootMediaPath {
            return URL.fromMediaPath(logicalRootMediaPath)
        }
        if davMediaPath.hasPrefix(effectiveRootMediaPath + "/") {
            let suffix = String(davMediaPath.dropFirst(effectiveRootMediaPath.count))
            return URL.fromMediaPath(logicalRootMediaPath + suffix)
        }
        return davURL.standardizedMediaURL
    }

    private static func alistDAVFallbackURL(for url: URL) -> URL? {
        let path = url.path
        if path == "/dav" || path.hasPrefix("/dav/") {
            return nil
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let normalizedSuffix = path.hasPrefix("/") ? path : "/" + path
        components?.path = "/dav" + (normalizedSuffix == "/" ? "" : normalizedSuffix)
        return components?.url
    }

    private func ensureTrailingSlash(forDirectoryURL url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        if components.path.isEmpty {
            components.path = "/"
        } else if !components.path.hasSuffix("/") {
            components.path += "/"
        }
        return components.url ?? url
    }

    private func normalizeDAVPath(_ path: String) -> String {
        var decoded = (path.removingPercentEncoding ?? path).precomposedStringWithCanonicalMapping
        if decoded.isEmpty {
            decoded = "/"
        }
        while decoded.count > 1 && decoded.hasSuffix("/") {
            decoded.removeLast()
        }
        return decoded
    }

    private func resolveHref(
        _ href: String,
        against baseURL: URL,
        baseComponents: URLComponents?
    ) -> URL? {
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.isWebDAVPath {
            return WebDAVAddress.parseURL(from: trimmed)
        }
        guard var components = baseComponents else {
            return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
        }
        let decodedPath = (trimmed.removingPercentEncoding ?? trimmed).precomposedStringWithCanonicalMapping
        components.path = decodedPath.hasPrefix("/") ? decodedPath : "/" + decodedPath
        components.query = nil
        components.fragment = nil
        return components.url
    }

    private func performHTTPRequest(
        _ initialRequest: URLRequest,
        followRedirectsWithConfig config: WebDAVRootConfig?
    ) throws -> (Data, HTTPURLResponse) {
        var currentRequest = initialRequest
        var includeAuth = true
        let maxRedirects = 5

        for _ in 0..<maxRedirects {
            let (data, response) = try performSingleHopRequest(currentRequest)
            let status = response.statusCode
            if (300...399).contains(status),
               let currentURL = currentRequest.url,
               let location = response.value(forHTTPHeaderField: "Location"),
               let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL {
                let sameOrigin = Self.isSameOrigin(currentURL, nextURL)
                var nextRequest = currentRequest
                nextRequest.url = nextURL
                if status == 301 || status == 302 || status == 303 {
                    if currentRequest.httpMethod != "GET"
                        && currentRequest.httpMethod != "HEAD"
                        && currentRequest.httpMethod != "PROPFIND"
                        && currentRequest.httpMethod != "MOVE" {
                        nextRequest.httpMethod = "GET"
                        nextRequest.httpBody = nil
                    }
                }
                includeAuth = includeAuth && sameOrigin
                if includeAuth, let auth = config?.basicAuthorizationValue {
                    nextRequest.setValue(auth, forHTTPHeaderField: "Authorization")
                } else {
                    nextRequest.setValue(nil, forHTTPHeaderField: "Authorization")
                }
                currentRequest = nextRequest
                continue
            }
            return (data, response)
        }

        throw WebDAVError.invalidResponse
    }

    private func performSingleHopRequest(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        try IndexReadWatchdog.checkCurrentAborted()
        var prepared = request
        prepared.cachePolicy = .reloadIgnoringLocalCacheData
        prepared.httpShouldHandleCookies = false
        if prepared.value(forHTTPHeaderField: "User-Agent") == nil { prepared.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent") }
        if let handler = customHTTPHandler {
            let result = try IndexReadWatchdog.withActiveIO { try handler(prepared) }
            IndexReadWatchdog.reportCurrentIOProgress()
            try IndexReadWatchdog.checkCurrentAborted()
            return result
        }
        return try IndexReadWatchdog.withActiveIO {
            let box = SynchronousHTTPBox(onProgress: IndexReadWatchdog.currentProgressReporter())
            let task = Self.sharedURLSession.dataTask(with: prepared)
            Self.sharedSessionDelegate.register(box, for: task.taskIdentifier)
            let unregister = IndexReadWatchdog.registerCurrentCancelHook { task.cancel() }
            defer { unregister?() }
            task.resume()
            do { let result = try box.wait(); try IndexReadWatchdog.checkCurrentAborted(); return result }
            catch { throw IndexReadWatchdog.current?.currentAbortError() ?? error }
        }
    }

    private func prefersAListDAVFallback(for url: URL) -> Bool {
        let key = Self.originKey(for: url)
        lock.lock()
        defer { lock.unlock() }
        return knownAListDAVOrigins.contains(key)
    }

    private func recordAListDAVFallbackOrigin(for url: URL) {
        let key = Self.originKey(for: url)
        lock.lock()
        knownAListDAVOrigins.insert(key)
        lock.unlock()
    }

    private static func originKey(for url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? "http"
        let host = url.host?.lowercased() ?? ""
        let port = effectivePort(for: url)
        return "\(scheme)://\(host):\(port)"
    }

    private func mapHTTPError(statusCode: Int) -> WebDAVError {
        switch statusCode {
        case 401:
            return .authenticationFailed
        case 404:
            return .directoryNotFound
        default:
            return .httpError(statusCode: statusCode)
        }
    }

    private static func isSameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.scheme?.lowercased() == rhs.scheme?.lowercased()
            && lhs.host?.lowercased() == rhs.host?.lowercased()
            && effectivePort(for: lhs) == effectivePort(for: rhs)
    }

    private static func effectivePort(for url: URL) -> Int {
        if let port = url.port { return port }
        return url.scheme?.lowercased() == "https" ? 443 : 80
    }
}

private final class NoRedirectSessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var boxes: [Int: SynchronousHTTPBox] = [:]

    func register(_ box: SynchronousHTTPBox, for taskID: Int) { lock.withLock { boxes[taskID] = box } }
    private func box(for taskID: Int, remove: Bool = false) -> SynchronousHTTPBox? {
        lock.withLock { remove ? boxes.removeValue(forKey: taskID) : boxes[taskID] }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        box(for: task.taskIdentifier)?.receive(response: response); completionHandler(nil)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        box(for: dataTask.taskIdentifier)?.receive(response: response); completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        box(for: dataTask.taskIdentifier)?.append(data)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        box(for: task.taskIdentifier, remove: true)?.complete(error: error)
    }
}

private final class SynchronousHTTPBox: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private let onProgress: (@Sendable () -> Void)?
    private var data = Data()
    private var response: URLResponse?
    private var error: Error?

    init(onProgress: (@Sendable () -> Void)? = nil) { self.onProgress = onProgress }
    func receive(response: URLResponse) { lock.withLock { self.response = response }; onProgress?() }
    func append(_ chunk: Data) { lock.withLock { data.append(chunk) }; onProgress?() }
    func complete(error: Error?) { lock.withLock { self.error = error }; semaphore.signal() }

    func wait() throws -> (Data, HTTPURLResponse) {
        semaphore.wait()
        let (finalData, finalResponse, finalError) = lock.withLock { (data, response, error) }
        if let finalError { throw WebDAVError.networkError(finalError.localizedDescription) }
        guard let httpResponse = finalResponse as? HTTPURLResponse else { throw WebDAVError.invalidResponse }
        return (finalData, httpResponse)
    }
}

struct WebDAVPropfindEntry: Equatable {
    var href: String = ""
    var isCollection: Bool = false
    var contentLength: Int64?
    var lastModified: Date?
}

private final class WebDAVPropfindXMLParser: NSObject, XMLParserDelegate {
    private var entries: [WebDAVPropfindEntry] = []
    private var currentEntry: WebDAVPropfindEntry?
    private var currentPropstatIsCollection = false
    private var currentPropstatContentLength: Int64?
    private var currentPropstatLastModified: Date?
    private var currentPropstatStatus: String = ""
    private var elementStack: [String] = []
    private var textBuffer: String = ""

    static func parse(data: Data) -> [WebDAVPropfindEntry] {
        guard !data.isEmpty else { return [] }
        let delegate = WebDAVPropfindXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse() else { return [] }
        return delegate.entries
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let local = Self.localName(of: elementName)
        elementStack.append(local)
        textBuffer = ""

        switch local {
        case "response":
            currentEntry = WebDAVPropfindEntry()
        case "propstat":
            currentPropstatIsCollection = false
            currentPropstatContentLength = nil
            currentPropstatLastModified = nil
            currentPropstatStatus = ""
        case "collection":
            if elementStack.contains("resourcetype") {
                if elementStack.contains("propstat") {
                    currentPropstatIsCollection = true
                } else {
                    currentEntry?.isCollection = true
                }
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = Self.localName(of: elementName)
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        switch local {
        case "href":
            if currentEntry?.href.isEmpty == true {
                currentEntry?.href = trimmed
            }
        case "getcontentlength":
            if let length = Int64(trimmed) {
                if elementStack.contains("propstat") {
                    currentPropstatContentLength = length
                } else {
                    currentEntry?.contentLength = length
                }
            }
        case "getlastmodified":
            if let date = Self.parseHTTPDate(trimmed) {
                if elementStack.contains("propstat") {
                    currentPropstatLastModified = date
                } else {
                    currentEntry?.lastModified = date
                }
            }
        case "status":
            if elementStack.contains("propstat") {
                currentPropstatStatus = trimmed
            }
        case "propstat":
            let isSuccess = currentPropstatStatus.isEmpty || currentPropstatStatus.contains(" 200 ")
            if isSuccess {
                if currentPropstatIsCollection {
                    currentEntry?.isCollection = true
                }
                if let length = currentPropstatContentLength {
                    currentEntry?.contentLength = length
                }
                if let modified = currentPropstatLastModified {
                    currentEntry?.lastModified = modified
                }
            }
        case "response":
            if let entry = currentEntry, !entry.href.isEmpty {
                entries.append(entry)
            }
            currentEntry = nil
        default:
            break
        }

        textBuffer = ""
        if !elementStack.isEmpty {
            elementStack.removeLast()
        }
    }

    private static func localName(of name: String) -> String {
        if let colon = name.lastIndex(of: ":") {
            return String(name[name.index(after: colon)...]).lowercased()
        }
        return name.lowercased()
    }

    private static let httpDateFormatters: [DateFormatter] = {
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEEE, dd-MMM-yy HH:mm:ss zzz",
            "EEE MMM d HH:mm:ss yyyy"
        ]
        return formats.map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            return formatter
        }
    }()

    private static func parseHTTPDate(_ value: String) -> Date? {
        guard !value.isEmpty else { return nil }
        for formatter in httpDateFormatters {
            if let date = formatter.date(from: value) {
                return date
            }
        }
        return ISO8601DateFormatter().date(from: value)
    }
}
