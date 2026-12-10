import CSMBClient
import CryptoKit
import Darwin
import Foundation

// MARK: - Remote Media Protocol & URL Normalization

public enum RemoteMediaProtocol: String, CaseIterable, Sendable {
    case webdav
    case smb
    case ftp
    case nfs
}

extension String {
    public var remoteMediaProtocol: RemoteMediaProtocol? {
        let lower = trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return .webdav
        }
        if lower.hasPrefix("smb://") {
            return .smb
        }
        if lower.hasPrefix("ftp://") {
            return .ftp
        }
        if lower.hasPrefix("nfs://") {
            return .nfs
        }
        return nil
    }

    public var isWebDAVPath: Bool {
        remoteMediaProtocol == .webdav
    }

    public var isSMBPath: Bool {
        remoteMediaProtocol == .smb
    }

    public var isFTPPath: Bool {
        remoteMediaProtocol == .ftp
    }

    public var isNFSPath: Bool {
        remoteMediaProtocol == .nfs
    }

    public var isRemoteMediaPath: Bool {
        remoteMediaProtocol != nil
    }
}

extension URL {
    public var remoteMediaProtocol: RemoteMediaProtocol? {
        switch scheme?.lowercased() {
        case "http", "https":
            return .webdav
        case "smb":
            return .smb
        case "ftp":
            return .ftp
        case "nfs":
            return .nfs
        default:
            return nil
        }
    }

    public var isWebDAVURL: Bool {
        remoteMediaProtocol == .webdav
    }

    public var isSMBURL: Bool {
        remoteMediaProtocol == .smb
    }

    public var isFTPURL: Bool {
        remoteMediaProtocol == .ftp
    }

    public var isNFSURL: Bool {
        remoteMediaProtocol == .nfs
    }

    public var isRemoteMediaURL: Bool {
        remoteMediaProtocol != nil
    }

    public var mediaPath: String {
        if let protocolKind = remoteMediaProtocol {
            guard let scheme = scheme?.lowercased(),
                  let rawHost = host, !rawHost.isEmpty else {
                return absoluteString
            }
            let decodedHost = RemoteAddressParser.decodedDisplayAddress(rawHost)
            let formattedHost = (decodedHost.contains(":") && !decodedHost.hasPrefix("["))
                ? "[\(decodedHost)]"
                : decodedHost
            let portSegment: String
            switch protocolKind {
            case .smb:
                portSegment = (port != nil && port != SMBAddress.defaultPort) ? ":\(port!)" : ""
            case .ftp:
                portSegment = (port != nil && port != FTPAddress.defaultPort) ? ":\(port!)" : ""
            case .nfs:
                portSegment = ""
            case .webdav:
                portSegment = port.map { ":\($0)" } ?? ""
            }
            var decodedPath = RemoteAddressParser.decodedDisplayAddress(path)
            if decodedPath.isEmpty {
                decodedPath = "/"
            } else if !decodedPath.hasPrefix("/") {
                decodedPath = "/" + decodedPath
            }
            while decodedPath.count > 1 && decodedPath.hasSuffix("/") {
                decodedPath.removeLast()
            }
            if decodedPath == "/" {
                return "\(scheme)://\(formattedHost)\(portSegment)"
            }
            return "\(scheme)://\(formattedHost)\(portSegment)\(decodedPath)"
        }

        return Self.lexicallyNormalizedLocalFilePath(path)
    }

    public var standardizedMediaURL: URL {
        if isRemoteMediaURL {
            return URL.fromMediaPath(mediaPath)
        }
        return URL(
            fileURLWithPath: Self.lexicallyNormalizedLocalFilePath(path),
            isDirectory: hasDirectoryPath
        )
    }

    public static func fromMediaPath(_ rawPath: String) -> URL {
        let trimmed = RemoteAddressParser.trimOuterNewlinesAndLeadingWhitespace(rawPath)
        let parsed: URL?
        switch trimmed.remoteMediaProtocol {
        case .smb:
            parsed = SMBAddress.parseURL(from: trimmed) ?? URL(string: trimmed)
        case .ftp:
            parsed = FTPAddress.parseURL(from: trimmed) ?? URL(string: trimmed)
        case .nfs:
            parsed = NFSAddress.parseURL(from: trimmed) ?? URL(string: trimmed)
        case .webdav:
            parsed = WebDAVAddress.parseURL(from: trimmed) ?? URL(string: trimmed)
        case nil:
            parsed = nil
        }
        return parsed
            ?? URL(fileURLWithPath: Self.lexicallyNormalizedLocalFilePath(rawPath), isDirectory: false)
    }

    private static func lexicallyNormalizedLocalFilePath(_ rawPath: String) -> String {
        if rawPath.hasPrefix("/"),
           !rawPath.hasPrefix("/private/var/"),
           rawPath != "/private/var",
           !rawPath.hasPrefix("/private/tmp/"),
           rawPath != "/private/tmp",
           !(rawPath.count > 1 && rawPath.hasSuffix("/")),
           !rawPath.hasSuffix("/."),
           !rawPath.hasSuffix("/.."),
           !rawPath.contains("//"),
           !rawPath.contains("/./"),
           !rawPath.contains("/../") {
            return rawPath
        }

        var working = rawPath
        if working.hasPrefix("~") {
            working = (working as NSString).expandingTildeInPath
        }
        if !working.hasPrefix("/") {
            working = FileManager.default.currentDirectoryPath + "/" + working
        }

        var stack: [Substring] = []
        stack.reserveCapacity(8)
        for part in working.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." {
                continue
            }
            if part == ".." {
                if !stack.isEmpty {
                    stack.removeLast()
                }
                continue
            }
            stack.append(part)
        }

        if stack.count >= 2,
           stack[0] == "private",
           (stack[1] == "var" || stack[1] == "tmp") {
            stack.removeFirst()
        }

        return "/" + stack.joined(separator: "/")
    }
}

// MARK: - Shared Address Parsing & Validation

public enum RemoteAddressParser {
    public enum HostKind: Equatable, Sendable {
        case ipv4(String)
        case ipv6(String)
        case friendlyName(String)
    }

    public static func decodedDisplayAddress(_ rawAddress: String) -> String {
        var result = rawAddress
        for _ in 0..<2 where containsPercentEncodingPattern(result) {
            guard let decoded = result.removingPercentEncoding, decoded != result else {
                break
            }
            result = decoded
        }
        return result.precomposedStringWithCanonicalMapping
    }

    public static func decodedHost(for url: URL) -> String? {
        guard let rawHost = url.host, !rawHost.isEmpty else {
            return nil
        }
        return decodedDisplayAddress(rawHost)
    }

    public static func isIPv4Address(_ rawHost: String) -> Bool {
        let trimmed = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
                return false
            }
            if part.count > 1 && part.first == "0" {
                return false
            }
            guard let octet = Int(part), (0...255).contains(octet) else {
                return false
            }
        }
        var addr = in_addr()
        return trimmed.withCString { inet_pton(AF_INET, $0, &addr) == 1 }
    }

    public static func isIPv6Address(_ rawHost: String) -> Bool {
        var candidate = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.hasPrefix("[") && candidate.hasSuffix("]") && candidate.count > 2 {
            candidate.removeFirst()
            candidate.removeLast()
        }
        guard !candidate.isEmpty, candidate.contains(":") else { return false }
        let addressOnly: String
        if let percentIndex = candidate.firstIndex(of: "%") {
            let zone = candidate[candidate.index(after: percentIndex)...]
            guard !zone.isEmpty, !zone.contains("%"), !zone.contains("/") else {
                return false
            }
            addressOnly = String(candidate[..<percentIndex])
        } else {
            addressOnly = candidate
        }
        guard !addressOnly.isEmpty else { return false }
        var addr6 = in6_addr()
        return addressOnly.withCString { inet_pton(AF_INET6, $0, &addr6) == 1 }
    }

    public static func classifyHost(_ rawHost: String) -> HostKind {
        let trimmed = decodedDisplayAddress(rawHost).trimmingCharacters(in: .whitespacesAndNewlines)
        if isIPv4Address(trimmed) {
            return .ipv4(trimmed)
        }
        if isIPv6Address(trimmed) {
            var bare = trimmed
            if bare.hasPrefix("[") && bare.hasSuffix("]") && bare.count > 2 {
                bare.removeFirst()
                bare.removeLast()
            }
            return .ipv6(bare)
        }
        return .friendlyName(trimmed)
    }

    public static func parsePort(_ rawPort: String) -> Int? {
        let trimmed = rawPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed), (1...65535).contains(value) else {
            return nil
        }
        return value
    }

    /// Removes leading whitespace/newlines and trailing newlines while keeping
    /// trailing spaces in path components intact.
    static func trimOuterNewlinesAndLeadingWhitespace(_ value: String) -> String {
        var slice = value[...]
        while let first = slice.first, first.isWhitespace || first.isNewline {
            slice.removeFirst()
        }
        while let last = slice.last, last.isNewline {
            slice.removeLast()
        }
        return String(slice)
    }

    public static func parseURL(
        from rawAddress: String,
        scheme: String,
        allowedSchemes: [String]? = nil,
        defaultPort: Int? = nil,
        portOverride: Int? = nil,
        allowCustomPort: Bool = true
    ) -> URL? {
        let decodedInput = decodedDisplayAddress(rawAddress)
        let trimmed = trimOuterNewlinesAndLeadingWhitespace(decodedInput)
        guard !trimmed.isEmpty else {
            return nil
        }

        let normalizedDefaultScheme = scheme.lowercased()
        let normalizedAllowedSchemes = Set((allowedSchemes ?? [normalizedDefaultScheme]).map { $0.lowercased() })

        let resolvedScheme: String
        let afterScheme: Substring
        if let schemeRange = trimmed.range(of: "://") {
            let candidateScheme = String(trimmed[..<schemeRange.lowerBound]).lowercased()
            guard normalizedAllowedSchemes.contains(candidateScheme) else {
                return nil
            }
            resolvedScheme = candidateScheme
            afterScheme = trimmed[schemeRange.upperBound...]
        } else {
            resolvedScheme = normalizedDefaultScheme
            afterScheme = trimmed[...]
        }

        guard !afterScheme.isEmpty,
              !afterScheme.hasPrefix("/"),
              !afterScheme.contains("://") else {
            return nil
        }

        let authority: Substring
        let rawPathSlice: Substring
        if let slashIndex = afterScheme.firstIndex(of: "/") {
            authority = afterScheme[..<slashIndex]
            rawPathSlice = afterScheme[slashIndex...]
        } else {
            var hostOnly = afterScheme
            while let last = hostOnly.last, last.isWhitespace || last.isNewline {
                hostOnly.removeLast()
            }
            authority = hostOnly
            rawPathSlice = ""
        }
        guard !authority.isEmpty else { return nil }

        var hostWithoutUser: Substring
        if let atIndex = authority.lastIndex(of: "@") {
            let userPart = authority[..<atIndex]
            guard !userPart.isEmpty else { return nil }
            hostWithoutUser = authority[authority.index(after: atIndex)...]
        } else {
            hostWithoutUser = authority
        }
        guard !hostWithoutUser.isEmpty else { return nil }

        if !allowCustomPort && hostWithoutUser.hasSuffix(":") && !isIPv6Address(String(hostWithoutUser)) {
            hostWithoutUser = hostWithoutUser.dropLast()
            guard !hostWithoutUser.isEmpty else { return nil }
        }

        let hostPart: String
        var isIPv6Host = false
        var portInAddress: Int?
        if hostWithoutUser.hasPrefix("[") {
            guard let closeBracket = hostWithoutUser.firstIndex(of: "]") else { return nil }
            let nextIndex = hostWithoutUser.index(after: closeBracket)
            let insideBrackets = String(
                hostWithoutUser[hostWithoutUser.index(after: hostWithoutUser.startIndex)..<closeBracket]
            )
            guard isIPv6Address(insideBrackets) else { return nil }
            hostPart = insideBrackets
            isIPv6Host = true
            if nextIndex < hostWithoutUser.endIndex {
                let remainder = hostWithoutUser[nextIndex...]
                guard remainder.hasPrefix(":"),
                      let parsedPort = Int(remainder.dropFirst()),
                      (1...65535).contains(parsedPort) else {
                    return nil
                }
                portInAddress = parsedPort
            }
        } else if isIPv6Address(String(hostWithoutUser)) {
            hostPart = String(hostWithoutUser)
            isIPv6Host = true
        } else if let colonIndex = hostWithoutUser.lastIndex(of: ":") {
            hostPart = String(hostWithoutUser[..<colonIndex])
            let portString = hostWithoutUser[hostWithoutUser.index(after: colonIndex)...]
            guard let parsedPort = Int(portString), (1...65535).contains(parsedPort) else {
                return nil
            }
            portInAddress = parsedPort
        } else {
            hostPart = String(hostWithoutUser)
        }

        let trimmedHost = hostPart.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty, trimmedHost == hostPart else { return nil }

        if !isIPv6Host {
            guard isValidNonIPv6Host(trimmedHost) else { return nil }
        }

        let effectivePort: Int?
        if allowCustomPort {
            if let portOverride {
                guard (1...65535).contains(portOverride) else { return nil }
                if let defaultPort, portOverride == defaultPort, let portInAddress, portInAddress != defaultPort {
                    effectivePort = portInAddress
                } else {
                    effectivePort = portOverride
                }
            } else {
                effectivePort = portInAddress ?? defaultPort
            }
        } else {
            effectivePort = defaultPort
        }

        let rawPath = String(rawPathSlice)

        var normalizedPath = decodedDisplayAddress(rawPath)
        if normalizedPath.isEmpty {
            normalizedPath = "/"
        } else if !normalizedPath.hasPrefix("/") {
            normalizedPath = "/" + normalizedPath
        }
        while normalizedPath.count > 1 && normalizedPath.hasSuffix("/") {
            normalizedPath.removeLast()
        }

        let hostComponent: String
        if isIPv6Host {
            let escapedZone = trimmedHost.replacingOccurrences(of: "%", with: "%25")
            hostComponent = "[\(escapedZone)]"
        } else {
            var allowed = CharacterSet.urlHostAllowed
            allowed.remove(charactersIn: ":[]/?#@")
            guard let encoded = trimmedHost.addingPercentEncoding(withAllowedCharacters: allowed) else {
                return nil
            }
            hostComponent = encoded
        }

        let portComponent: String
        if !allowCustomPort {
            portComponent = ""
        } else if let effectivePort {
            if let defaultPort, effectivePort == defaultPort {
                portComponent = ""
            } else {
                portComponent = ":\(effectivePort)"
            }
        } else {
            portComponent = ""
        }
        let pathComponent: String
        if normalizedPath.isEmpty || normalizedPath == "/" {
            pathComponent = ""
        } else {
            var allowedPathSegment = CharacterSet.urlPathAllowed
            allowedPathSegment.remove(charactersIn: "/?#")
            let encodedSegments = normalizedPath
                .split(separator: "/", omittingEmptySubsequences: true)
                .compactMap { segment in
                    String(segment).addingPercentEncoding(withAllowedCharacters: allowedPathSegment)
                }
            pathComponent = "/" + encodedSegments.joined(separator: "/")
        }

        return URL(string: "\(resolvedScheme)://\(hostComponent)\(portComponent)\(pathComponent)")
    }

    public static func effectivePort(for url: URL, defaultPort: Int, fallbackPort: Int?) -> Int {
        if let urlPort = url.port, (1...65535).contains(urlPort) {
            return urlPort
        }
        if let fallbackPort, (1...65535).contains(fallbackPort) {
            return fallbackPort
        }
        return defaultPort
    }

    public static func relativePath(for url: URL) -> String {
        let decodedPath = decodedDisplayAddress(url.path)
        return decodedPath
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
            .joined(separator: "/")
    }

    public static func defaultDisplayName(for url: URL) -> String {
        let trimmedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let lastSegment = trimmedPath.split(separator: "/").last, !lastSegment.isEmpty {
            return decodedDisplayAddress(String(lastSegment))
        }
        if let host = url.host, !host.isEmpty {
            let decoded = decodedDisplayAddress(host)
            return (decoded.contains(":") && !decoded.hasPrefix("[")) ? "[\(decoded)]" : decoded
        }
        return url.mediaPath
    }

    static func appendingChildComponent(
        _ name: String,
        to directoryURL: URL,
        parse: (String) -> URL?
    ) -> URL {
        let baseMediaPath = directoryURL.mediaPath
        let combined = baseMediaPath.hasSuffix("/") ? "\(baseMediaPath)\(name)" : "\(baseMediaPath)/\(name)"
        return parse(combined) ?? directoryURL.appendingPathComponent(name)
    }

    private static func containsPercentEncodingPattern(_ value: String) -> Bool {
        let utf8 = Array(value.utf8)
        guard utf8.count >= 3 else { return false }
        for index in 0..<(utf8.count - 2) where utf8[index] == UInt8(ascii: "%") {
            if isHexDigit(utf8[index + 1]) && isHexDigit(utf8[index + 2]) {
                return true
            }
        }
        return false
    }

    private static func isHexDigit(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
            || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "F"))
    }

    private static func isValidNonIPv6Host(_ host: String) -> Bool {
        guard !host.isEmpty else { return false }
        let forbiddenCharacters = CharacterSet(charactersIn: ":/\\?#[]@").union(.controlCharacters).union(.newlines)
        if host.rangeOfCharacter(from: forbiddenCharacters) != nil {
            return false
        }
        if host.hasPrefix(".") || host.hasSuffix(".") || host.contains("..") {
            return false
        }
        let looksLikeNumericDottedAddress = host.contains(".")
            && host.allSatisfy { ($0 >= "0" && $0 <= "9") || $0 == "." }
        if looksLikeNumericDottedAddress {
            return isIPv4Address(host)
        }
        return true
    }
}

// MARK: - Shared Root Configuration Store

public protocol RemoteRootConfigurable: Codable, Equatable, Sendable {
    var rootPath: String { get set }
    var name: String { get set }
    var address: String { get set }
    var port: Int { get set }
    mutating func normalizeForStorage(canonicalRootPath: String)
    mutating func applyFolderPathPrefixRewrite(
        from canonicalOldPath: String,
        to canonicalNewPath: String,
        newLeafName: String
    ) -> Bool
}

public extension RemoteRootConfigurable {
    var rootURL: URL {
        URL.fromMediaPath(rootPath)
    }

    mutating func normalizeForStorage(canonicalRootPath: String) {
        rootPath = canonicalRootPath
        address = RemoteAddressParser.decodedDisplayAddress(address)
    }

    mutating func applyFolderPathPrefixRewrite(
        from canonicalOldPath: String,
        to canonicalNewPath: String,
        newLeafName: String
    ) -> Bool {
        if rootPath == canonicalOldPath {
            rootPath = canonicalNewPath
            address = RemoteAddressParser.decodedDisplayAddress(canonicalNewPath)
            name = newLeafName
            return true
        }
        if rootPath.hasPrefix(canonicalOldPath + "/") {
            let suffix = String(rootPath.dropFirst(canonicalOldPath.count))
            let rewrittenRoot = canonicalNewPath + suffix
            rootPath = rewrittenRoot
            address = RemoteAddressParser.decodedDisplayAddress(rewrittenRoot)
            return true
        }
        return false
    }
}

protocol RemoteRootConfigurationStoreProtocol: Sendable {
    func remove(url: URL)
    func rewriteFolderPathPrefix(from oldPath: String, to newPath: String)
    func configuredDisplayName(for url: URL) -> String?
    func configuredAddress(for url: URL) -> String?
}

public final class RemoteRootConfigStore<Config: RemoteRootConfigurable>: RemoteRootConfigurationStoreProtocol, @unchecked Sendable {
    private let defaultsKey: String
    private let defaultPort: Int
    private let isSchemePath: @Sendable (String) -> Bool
    private let allowHostPortFallback: Bool
    private let lock = NSLock()
    private let userDefaults: UserDefaults
    private var configsByRootPath: [String: Config]

    public init(
        defaultsKey: String,
        defaultPort: Int,
        isSchemePath: @escaping @Sendable (String) -> Bool,
        allowHostPortFallback: Bool = true,
        userDefaults: UserDefaults? = nil
    ) {
        self.defaultsKey = defaultsKey
        self.defaultPort = defaultPort
        self.isSchemePath = isSchemePath
        self.allowHostPortFallback = allowHostPortFallback
        let resolvedDefaults = userDefaults ?? ApplicationInfo.defaultSharedUserDefaults()
        self.userDefaults = resolvedDefaults
        self.configsByRootPath = Self.decodeConfigs(from: resolvedDefaults.data(forKey: defaultsKey))
    }

    public func save(_ config: Config) {
        upsert(config)
    }

    public func upsert(_ config: Config) {
        let canonicalKey = URL.fromMediaPath(config.rootPath).mediaPath
        var normalized = config
        normalized.normalizeForStorage(canonicalRootPath: canonicalKey)
        lock.lock()
        configsByRootPath[canonicalKey] = normalized
        let snapshot = Array(configsByRootPath.values)
        lock.unlock()
        persist(snapshot)
    }

    public func remove(url: URL) {
        remove(forRootPath: url.mediaPath)
    }

    public func remove(forRootPath rootPath: String) {
        let canonicalKey = URL.fromMediaPath(rootPath).mediaPath
        lock.lock()
        configsByRootPath.removeValue(forKey: canonicalKey)
        let snapshot = Array(configsByRootPath.values)
        lock.unlock()
        persist(snapshot)
    }

    public func config(for url: URL) -> Config? {
        config(forRootPath: url.mediaPath)
    }

    public func config(forRootPath rootPath: String) -> Config? {
        let canonicalKey = URL.fromMediaPath(rootPath).mediaPath
        lock.lock()
        defer { lock.unlock() }
        return configsByRootPath[canonicalKey]
    }

    public func matchingConfig(forMediaPath mediaPath: String) -> Config? {
        guard isSchemePath(mediaPath) else { return nil }
        let targetURL = URL.fromMediaPath(mediaPath)
        let canonical = targetURL.mediaPath
        lock.lock()
        let allConfigs = Array(configsByRootPath.values)
        lock.unlock()

        if let prefixMatch = allConfigs
            .filter({ config in
                canonical == config.rootPath || canonical.hasPrefix(config.rootPath + "/")
            })
            .max(by: { $0.rootPath.count < $1.rootPath.count }) {
            return prefixMatch
        }

        guard allowHostPortFallback,
              let targetHost = RemoteAddressParser.decodedHost(for: targetURL)?.lowercased() else {
            return nil
        }
        let targetPort = targetURL.port ?? defaultPort
        return allConfigs.first { config in
            let configURL = URL.fromMediaPath(config.rootPath)
            return RemoteAddressParser.decodedHost(for: configURL)?.lowercased() == targetHost && config.port == targetPort
        }
    }

    public func allConfigs() -> [Config] {
        lock.lock()
        defer { lock.unlock() }
        return Array(configsByRootPath.values)
    }

    public func rewriteFolderPathPrefix(from oldPath: String, to newPath: String) {
        guard isSchemePath(oldPath), isSchemePath(newPath) else { return }
        let canonicalOld = URL.fromMediaPath(oldPath).mediaPath
        let canonicalNew = URL.fromMediaPath(newPath).mediaPath
        let newLeafName = LibraryRenamer.lastPathComponent(of: canonicalNew)

        lock.lock()
        var updatedConfigs: [String: Config] = [:]
        var changed = false
        for (_, var config) in configsByRootPath {
            if config.applyFolderPathPrefixRewrite(
                from: canonicalOld,
                to: canonicalNew,
                newLeafName: newLeafName
            ) {
                updatedConfigs[config.rootPath] = config
                changed = true
            } else {
                updatedConfigs[config.rootPath] = config
            }
        }
        if changed {
            configsByRootPath = updatedConfigs
        }
        let snapshot = Array(configsByRootPath.values)
        lock.unlock()
        if changed {
            persist(snapshot)
        }
    }

    func configuredDisplayName(for url: URL) -> String? {
        guard let config = config(for: url) else { return nil }
        guard !config.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return config.name
    }

    func configuredAddress(for url: URL) -> String? {
        config(for: url)?.address
    }

    private func persist(_ configs: [Config]) {
        guard let data = try? JSONEncoder().encode(configs) else { return }
        userDefaults.set(data, forKey: defaultsKey)
    }

    private static func decodeConfigs(from data: Data?) -> [String: Config] {
        guard let data,
              let decoded = try? JSONDecoder().decode([Config].self, from: data) else {
            return [:]
        }
        var result: [String: Config] = [:]
        for var config in decoded {
            let key = URL.fromMediaPath(config.rootPath).mediaPath
            config.normalizeForStorage(canonicalRootPath: key)
            result[key] = config
        }
        return result
    }
}

// MARK: - Shared Client File Size Cache & Stat Existence Helpers

final class RemoteFileSizeCache: @unchecked Sendable {
    private let lock = NSLock()
    private var sizesByMediaPath: [String: UInt64] = [:]

    func size(forMediaPath mediaPath: String) -> UInt64? {
        lock.lock()
        defer { lock.unlock() }
        return sizesByMediaPath[mediaPath]
    }

    func store(_ size: UInt64, forMediaPath mediaPath: String) {
        lock.lock()
        sizesByMediaPath[mediaPath] = size
        lock.unlock()
    }

    func moveEntry(from oldMediaPath: String, to newMediaPath: String) {
        lock.lock()
        if let size = sizesByMediaPath.removeValue(forKey: oldMediaPath) {
            sizesByMediaPath[newMediaPath] = size
        }
        lock.unlock()
    }
}

enum RemoteStatProbe {
    enum Target {
        case directory
        case file
        case any
    }

    static func exists(
        _ target: Target,
        isValidEndpoint: Bool,
        isMissingError: (Error) -> Bool,
        stat: () throws -> (isDirectory: Bool, fileSize: Int64, modifiedAt: Date)
    ) throws -> Bool {
        guard isValidEndpoint else {
            return false
        }
        do {
            let st = try stat()
            switch target {
            case .directory:
                return st.isDirectory
            case .file:
                return !st.isDirectory
            case .any:
                return true
            }
        } catch {
            if isMissingError(error) {
                return false
            }
            throw error
        }
    }
}

// MARK: - Shared Directory Scanning & Browser Item Building

public struct RemoteDirectoryEntry: Equatable, Sendable {
    public let name: String
    public let isDirectory: Bool
    public let fileSize: Int64
    public let modifiedAt: Date

    public init(name: String, isDirectory: Bool, fileSize: Int64, modifiedAt: Date) {
        self.name = name
        self.isDirectory = isDirectory
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
    }
}

public enum RemoteDirectoryListingHelper {
    public static func sortBrowserItems(
        folders: [WebDAVBrowserItem],
        files: [WebDAVBrowserItem]
    ) -> [WebDAVBrowserItem] {
        let sortedFolders = folders.sorted {
            MediaSorting.compareFolders(
                lhsPath: $0.id,
                lhsTitle: $0.name,
                rhsPath: $1.id,
                rhsTitle: $1.name
            ) == .orderedAscending
        }
        let sortedFiles = files.sorted {
            MediaSorting.compareVideoFiles(
                lhsName: $0.name,
                lhsPath: $0.id,
                rhsName: $1.name,
                rhsPath: $1.id
            ) == .orderedAscending
        }
        return sortedFolders + sortedFiles
    }

    static func buildRootFolderBrowserItems(
        names: [String],
        directoryURL: URL,
        normalizeName: (String) -> String = { $0.precomposedStringWithCanonicalMapping },
        shouldSkip: (String) -> Bool = { $0.isEmpty || $0.hasPrefix(".") },
        appendChild: (URL, String) -> URL
    ) throws -> [WebDAVBrowserItem] {
        var foldersByPath: [String: WebDAVBrowserItem] = [:]
        for rawName in names {
            try Task.checkCancellation()
            let name = normalizeName(rawName)
            if shouldSkip(name) {
                continue
            }
            let childURL = appendChild(directoryURL, name)
            let item = WebDAVBrowserItem(url: childURL, name: name, kind: .folder)
            foldersByPath[item.id] = item
        }
        return sortBrowserItems(folders: Array(foldersByPath.values), files: [])
    }

    static func parentDirectoryItems(
        of childPath: String,
        fetchEntries: (String) throws -> [RemoteDirectoryEntry]?
    ) throws -> [String: Bool]? {
        let parentPath = LibraryRenamer.parentPath(of: childPath)
        guard parentPath != childPath,
              let entries = try fetchEntries(parentPath) else {
            return nil
        }
        var items: [String: Bool] = [:]
        items.reserveCapacity(entries.count)
        for entry in entries {
            let name = entry.name.precomposedStringWithCanonicalMapping
            guard !name.isEmpty else { continue }
            items[name] = entry.isDirectory
        }
        return items
    }

    public static func buildBrowserItems(
        entries: [RemoteDirectoryEntry],
        directoryURL: URL,
        appendChild: (URL, String) -> URL,
        cacheFileSize: (UInt64, String) -> Void
    ) throws -> [WebDAVBrowserItem] {
        var foldersByPath: [String: WebDAVBrowserItem] = [:]
        var filesByPath: [String: WebDAVBrowserItem] = [:]

        for entry in entries {
            try Task.checkCancellation()
            let name = entry.name.precomposedStringWithCanonicalMapping
            if name.isEmpty || name.hasPrefix(".") {
                continue
            }
            let childURL = appendChild(directoryURL, name)
            if entry.isDirectory {
                let item = WebDAVBrowserItem(url: childURL, name: name, kind: .folder)
                foldersByPath[item.id] = item
            } else {
                let ext = (name as NSString).pathExtension.lowercased()
                if VideoMatcher.defaultVideoExtensions.contains(ext) {
                    let item = WebDAVBrowserItem(url: childURL, name: name, kind: .video)
                    filesByPath[item.id] = item
                    if entry.fileSize > 0 {
                        cacheFileSize(UInt64(entry.fileSize), childURL.mediaPath)
                    }
                } else if SubtitleFileScanner.supportedSubtitleExtensions.contains(ext) {
                    let item = WebDAVBrowserItem(url: childURL, name: name, kind: .subtitle)
                    filesByPath[item.id] = item
                    if entry.fileSize > 0 {
                        cacheFileSize(UInt64(entry.fileSize), childURL.mediaPath)
                    }
                }
            }
        }

        return sortBrowserItems(
            folders: Array(foldersByPath.values),
            files: Array(filesByPath.values)
        )
    }

    public static func scanDirectoryRecursive(
        directoryURL: URL,
        relativePath: String,
        isRoot: Bool = true,
        appendChild: (URL, String) -> URL,
        listEntries: (String) throws -> [RemoteDirectoryEntry],
        shouldSkipError: (Error, Bool) -> Bool = { _, _ in false },
        cacheFileSize: (UInt64, String) -> Void,
        visitedDirectories: inout Set<String>,
        results: inout [WebDAVRemoteFile],
        onFolderScanned: ((Int) -> Void)? = nil
    ) throws {
        var scannedFolderCount = 0
        func walk(directoryURL: URL, relativePath: String, isRoot: Bool) throws {
            try IndexReadWatchdog.checkCurrentAborted()
            guard visitedDirectories.insert(directoryURL.mediaPath).inserted else { return }
            let entries: [RemoteDirectoryEntry]
            do {
                entries = try IndexReadWatchdog.withActiveIO { try listEntries(relativePath) }
                IndexReadWatchdog.reportCurrentIOProgress()
                try IndexReadWatchdog.checkCurrentAborted()
            } catch is CancellationError { throw CancellationError() }
              catch let error as IndexIOError { throw error }
              catch {
                if let abortError = IndexReadWatchdog.current?.currentAbortError() { throw abortError }
                if shouldSkipError(error, isRoot) { return }
                throw error
            }
            scannedFolderCount += 1
            onFolderScanned?(scannedFolderCount)
            for entry in entries {
                try IndexReadWatchdog.checkCurrentAborted()
                let name = entry.name.precomposedStringWithCanonicalMapping
                guard !name.isEmpty, !name.hasPrefix(".") else { continue }
                let childURL = appendChild(directoryURL, name)
                let childRelPath = relativePath.isEmpty ? name : "\(relativePath)/\(name)"
                if entry.isDirectory {
                    try walk(directoryURL: childURL, relativePath: childRelPath, isRoot: false)
                } else {
                    if entry.fileSize > 0 { cacheFileSize(UInt64(entry.fileSize), childURL.mediaPath) }
                    results.append(WebDAVRemoteFile(url: childURL, fileSize: entry.fileSize, modifiedAt: entry.modifiedAt))
                }
            }
        }
        try walk(directoryURL: directoryURL, relativePath: relativePath, isRoot: isRoot)
    }
}

// MARK: - Shared C Client Bridge Helpers

protocol RemoteBridgeMappableError: Error {
    static var authenticationFailed: Self { get }
    static var subpathPermissionDenied: Self { get }
    static var directoryNotFound: Self { get }
    static var notADirectory: Self { get }
    static var targetAlreadyExists: Self { get }
    static var invalidFileName: Self { get }
    static func networkError(_ message: String) -> Self
    static var defaultConnectionErrorMessage: String { get }
}

extension RemoteBridgeMappableError {
    static var subpathPermissionDenied: Self { authenticationFailed }
}

enum RemoteCBridge {
    private final class StreamBox {
        let writeChunk: (UnsafeRawPointer, Int) -> Bool
        init(_ writeChunk: @escaping (UnsafeRawPointer, Int) -> Bool) {
            self.writeChunk = writeChunk
        }
    }

    static func mapError<E: RemoteBridgeMappableError>(
        _ code: csmb_error_code_t,
        errPtr: UnsafeMutablePointer<CChar>?,
        as _: E.Type
    ) -> E {
        let message: String
        if let errPtr {
            let raw = String(cString: errPtr)
            message = raw.isEmpty ? E.defaultConnectionErrorMessage : raw
        } else {
            message = E.defaultConnectionErrorMessage
        }
        switch code {
        case CSMB_ERR_AUTH:
            return .authenticationFailed
        case CSMB_ERR_PERMISSION_DENIED:
            return .subpathPermissionDenied
        case CSMB_ERR_NOT_FOUND:
            return .directoryNotFound
        case CSMB_ERR_NOT_DIR:
            return .notADirectory
        case CSMB_ERR_EXISTS:
            return .targetAlreadyExists
        case CSMB_ERR_INVALID_NAME:
            return .invalidFileName
        default:
            return .networkError(message)
        }
    }

    static func perform<E: RemoteBridgeMappableError>(
        errorType _: E.Type,
        _ body: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> csmb_error_code_t
    ) throws {
        var errPtr: UnsafeMutablePointer<CChar>?
        let code = body(&errPtr)
        defer {
            if let errPtr {
                csmb_free_buffer(errPtr)
            }
        }
        if code != CSMB_OK {
            throw mapError(code, errPtr: errPtr, as: E.self)
        }
    }

    static func listNames<E: RemoteBridgeMappableError>(
        errorType _: E.Type,
        _ body: (
            UnsafeMutablePointer<csmb_share_list_t>,
            UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
        ) -> csmb_error_code_t
    ) throws -> [String] {
        var shareList = csmb_share_list_t(names: nil, count: 0)
        defer { csmb_free_share_list(&shareList) }
        try perform(errorType: E.self) { errOut in
            body(&shareList, errOut)
        }
        guard let rawNames = shareList.names else {
            return []
        }
        var names: [String] = []
        names.reserveCapacity(shareList.count)
        for idx in 0..<shareList.count {
            if let namePtr = rawNames[idx] {
                names.append(String(cString: namePtr).precomposedStringWithCanonicalMapping)
            }
        }
        return names
    }

    static func listDirectory<E: RemoteBridgeMappableError>(
        errorType _: E.Type,
        decodeName: (UnsafePointer<CChar>) -> String = {
            String(cString: $0).precomposedStringWithCanonicalMapping
        },
        _ body: (
            UnsafeMutablePointer<csmb_dir_list_t>,
            UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
        ) -> csmb_error_code_t
    ) throws -> [RemoteDirectoryEntry] {
        var dirList = csmb_dir_list_t(entries: nil, count: 0)
        defer { csmb_free_dir_list(&dirList) }
        try perform(errorType: E.self) { errOut in
            body(&dirList, errOut)
        }
        guard let entries = dirList.entries else {
            return []
        }
        var results: [RemoteDirectoryEntry] = []
        results.reserveCapacity(dirList.count)
        for idx in 0..<dirList.count {
            let raw = entries[idx]
            guard let namePtr = raw.name else { continue }
            results.append(
                RemoteDirectoryEntry(
                    name: decodeName(namePtr),
                    isDirectory: raw.is_directory != 0,
                    fileSize: Int64(bitPattern: raw.size_bytes),
                    modifiedAt: Date(timeIntervalSince1970: TimeInterval(raw.modified_at_epoch))
                )
            )
        }
        return results
    }

    static func stat<E: RemoteBridgeMappableError>(
        errorType _: E.Type,
        _ body: (
            UnsafeMutablePointer<Int32>,
            UnsafeMutablePointer<UInt64>,
            UnsafeMutablePointer<Int64>,
            UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
        ) -> csmb_error_code_t
    ) throws -> (isDirectory: Bool, fileSize: Int64, modifiedAt: Date) {
        var isDir: Int32 = 0
        var sizeBytes: UInt64 = 0
        var modifiedEpoch: Int64 = 0
        try perform(errorType: E.self) { errOut in
            body(&isDir, &sizeBytes, &modifiedEpoch, errOut)
        }
        return (
            isDirectory: isDir != 0,
            fileSize: Int64(bitPattern: sizeBytes),
            modifiedAt: Date(timeIntervalSince1970: TimeInterval(modifiedEpoch))
        )
    }

    static func readRange<E: RemoteBridgeMappableError>(
        errorType _: E.Type,
        _ body: (
            UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>,
            UnsafeMutablePointer<Int>,
            UnsafeMutablePointer<UInt64>,
            UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
        ) -> csmb_error_code_t
    ) throws -> (data: Data, totalSize: UInt64) {
        var bufPtr: UnsafeMutablePointer<UInt8>?
        var bytesRead: Int = 0
        var totalSize: UInt64 = 0
        defer {
            if let bufPtr {
                csmb_free_buffer(bufPtr)
            }
        }
        try perform(errorType: E.self) { errOut in
            body(&bufPtr, &bytesRead, &totalSize, errOut)
        }
        let data: Data
        if let bufPtr, bytesRead > 0 {
            data = Data(bytes: bufPtr, count: bytesRead)
        } else {
            data = Data()
        }
        return (data, totalSize)
    }

    static func streamRange<E: RemoteBridgeMappableError>(
        errorType _: E.Type,
        maxLength: UInt64,
        writeChunk: (UnsafeRawPointer, Int) -> Bool,
        _ body: (
            csmb_stream_write_fn,
            UnsafeMutableRawPointer,
            UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
        ) -> csmb_error_code_t
    ) throws {
        guard maxLength > 0 else { return }
        try withoutActuallyEscaping(writeChunk) { escapingWrite in
            let box = StreamBox(escapingWrite)
            let userData = Unmanaged.passUnretained(box).toOpaque()
            let callback: csmb_stream_write_fn = { dataPtr, length, rawUser in
                guard let dataPtr, let rawUser else { return 0 }
                let streamBox = Unmanaged<StreamBox>.fromOpaque(rawUser).takeUnretainedValue()
                return streamBox.writeChunk(UnsafeRawPointer(dataPtr), length) ? 1 : 0
            }
            try withExtendedLifetime(box) {
                try perform(errorType: E.self) { errOut in
                    body(callback, userData, errOut)
                }
            }
        }
    }

    static func downloadData(
        useReadRange: Bool,
        readRange: () throws -> Data,
        stream: ((UnsafeRawPointer, Int) -> Bool) throws -> Void
    ) throws -> Data {
        if useReadRange {
            let data = try IndexReadWatchdog.withActiveIO { try readRange() }
            IndexReadWatchdog.reportCurrentIOProgress()
            return data
        }
        var collected = Data()
        try IndexReadWatchdog.withActiveIO {
            try stream { ptr, count in
                guard !IndexReadWatchdog.isCurrentAborted, !Task.isCancelled else { return false }
                if count > 0 {
                    collected.append(ptr.assumingMemoryBound(to: UInt8.self), count: count)
                    IndexReadWatchdog.reportCurrentIOProgress()
                }
                return true
            }
        }
        try IndexReadWatchdog.checkCurrentAborted()
        return collected
    }
}

// MARK: - Shared Local HTTP Byte-Range Stream Proxy

final class RemoteMediaStreamServer: @unchecked Sendable {
    static let shared = RemoteMediaStreamServer()

    struct ResolvedByteRange {
        let start: UInt64
        let end: UInt64
        let length: UInt64
        let isPartial: Bool
    }

    struct StreamRegistration {
        let mediaPath: String
        let statFileSize: @Sendable () throws -> UInt64
        let streamRange: @Sendable (_ fd: Int32, _ rangeHeader: String?) -> Void
    }

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var boundPort: UInt16 = 0
    private var registrationsByToken: [String: StreamRegistration] = [:]
    private let acceptQueue = DispatchQueue(label: "com.cueseeker.remote.stream.accept", qos: .userInitiated)
    private let connectionQueue = DispatchQueue(
        label: "com.cueseeker.remote.stream.connection",
        qos: .userInitiated,
        attributes: .concurrent
    )

    func registerAndResolveHTTPURL(
        for remoteURL: URL,
        routePrefix: String,
        registration: StreamRegistration
    ) -> String? {
        let canonical = remoteURL.mediaPath
        let digest = SHA256.hash(data: Data(canonical.utf8))
        let token = digest.prefix(16).map { String(format: "%02x", $0) }.joined()

        lock.lock()
        if listenFD < 0 {
            startListenerLocked()
        }
        let port = boundPort
        if port > 0 {
            registrationsByToken["\(routePrefix):\(token)"] = registration
        }
        lock.unlock()

        guard port > 0 else { return nil }
        let leaf = remoteURL.lastPathComponent.isEmpty ? "stream.bin" : remoteURL.lastPathComponent
        let encodedLeaf = leaf.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "stream.bin"
        return "http://127.0.0.1:\(port)/\(routePrefix)/\(token)/\(encodedLeaf)"
    }

    func resolveLoopbackPlayableInput(
        for url: URL,
        routePrefix: String,
        matchesScheme: Bool,
        statFileSize: @escaping @Sendable () throws -> UInt64,
        streamRange: @escaping @Sendable (_ offset: UInt64, _ maxLength: UInt64, _ writeChunk: (UnsafeRawPointer, Int) -> Bool) throws -> Void
    ) -> WebDAVPlayableInput {
        guard matchesScheme else {
            return WebDAVPlayableInput(url: url.path, httpHeaders: nil)
        }
        let mediaPath = url.mediaPath
        if let streamURL = registerAndResolveHTTPURL(
            for: url,
            routePrefix: routePrefix,
            registration: .init(
                mediaPath: mediaPath,
                statFileSize: statFileSize,
                streamRange: { fd, rangeHeader in
                    Self.streamContinuousRange(
                        fd: fd,
                        rangeHeader: rangeHeader,
                        statFileSize: statFileSize,
                        streamBody: streamRange
                    )
                }
            )
        ) {
            return WebDAVPlayableInput(url: streamURL, httpHeaders: nil)
        }
        return WebDAVPlayableInput(url: url.mediaPath, httpHeaders: nil)
    }

    static func streamContinuousRange(
        fd: Int32,
        rangeHeader: String?,
        statFileSize: () throws -> UInt64,
        streamBody: (_ offset: UInt64, _ maxLength: UInt64, _ writeChunk: (UnsafeRawPointer, Int) -> Bool) throws -> Void
    ) {
        let totalSize: UInt64
        do {
            totalSize = try statFileSize()
        } catch {
            if RemoteMediaRouter.isBlockingSingleFileError(error) {
                writeAll(to: fd, string: "HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n")
            } else {
                writeAll(to: fd, string: "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n")
            }
            return
        }
        guard let range = resolveByteRange(rangeHeader: rangeHeader, totalSize: totalSize) else {
            writeRangeNotSatisfiable(to: fd, totalSize: totalSize)
            return
        }
        guard writeRangeSuccessHeader(to: fd, range: range, totalSize: totalSize), range.length > 0 else {
            return
        }
        _ = try? streamBody(range.start, range.length) { baseAddress, count in
            guard count > 0 else { return true }
            return writeAll(to: fd, baseAddress: baseAddress, count: count)
        }
    }

    static func resolveByteRange(rangeHeader: String?, totalSize: UInt64) -> ResolvedByteRange? {
        guard let rangeHeader, rangeHeader.lowercased().hasPrefix("bytes=") else {
            let end = totalSize > 0 ? totalSize - 1 : 0
            return ResolvedByteRange(start: 0, end: end, length: totalSize, isPartial: false)
        }
        guard totalSize > 0 else { return nil }
        let spec = rangeHeader.dropFirst("bytes=".count).split(separator: ",").first ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let startStr = String(parts[0]).trimmingCharacters(in: .whitespaces)
        let endStr = String(parts[1]).trimmingCharacters(in: .whitespaces)

        if startStr.isEmpty {
            guard let suffixLen = UInt64(endStr), suffixLen > 0 else { return nil }
            let start = suffixLen >= totalSize ? 0 : (totalSize - suffixLen)
            let end = totalSize - 1
            return ResolvedByteRange(start: start, end: end, length: end - start + 1, isPartial: true)
        }

        guard let start = UInt64(startStr), start < totalSize else { return nil }
        let end: UInt64
        if endStr.isEmpty {
            end = totalSize - 1
        } else if let parsedEnd = UInt64(endStr) {
            end = min(parsedEnd, totalSize - 1)
        } else {
            return nil
        }
        guard start <= end else { return nil }
        return ResolvedByteRange(start: start, end: end, length: end - start + 1, isPartial: true)
    }

    @discardableResult
    static func writeRangeSuccessHeader(to fd: Int32, range: ResolvedByteRange, totalSize: UInt64) -> Bool {
        let headerLines: [String]
        if range.isPartial {
            headerLines = [
                "HTTP/1.1 206 Partial Content",
                "Content-Type: application/octet-stream",
                "Accept-Ranges: bytes",
                "Content-Range: bytes \(range.start)-\(range.end)/\(totalSize)",
                "Content-Length: \(range.length)",
                "Connection: close",
                "\r\n"
            ]
        } else {
            headerLines = [
                "HTTP/1.1 200 OK",
                "Content-Type: application/octet-stream",
                "Accept-Ranges: bytes",
                "Content-Length: \(range.length)",
                "Connection: close",
                "\r\n"
            ]
        }
        return writeAll(to: fd, string: headerLines.joined(separator: "\r\n"))
    }

    static func writeRangeNotSatisfiable(to fd: Int32, totalSize: UInt64) {
        let notSatisfiable = [
            "HTTP/1.1 416 Range Not Satisfiable",
            "Content-Range: bytes */\(totalSize)",
            "Connection: close",
            "\r\n"
        ].joined(separator: "\r\n")
        writeAll(to: fd, string: notSatisfiable)
    }

    @discardableResult
    static func writeAll(to fd: Int32, string: String) -> Bool {
        guard let data = string.data(using: .utf8) else { return false }
        return data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return true }
            return writeAll(to: fd, baseAddress: base, count: rawBuf.count)
        }
    }

    static func writeAll(to fd: Int32, baseAddress: UnsafeRawPointer, count: Int) -> Bool {
        var totalWritten = 0
        while totalWritten < count {
            let n = Darwin.write(fd, baseAddress.advanced(by: totalWritten), count - totalWritten)
            if n < 0 {
                if errno == EINTR {
                    continue
                }
                return false
            }
            if n == 0 {
                return false
            }
            totalWritten += n
        }
        return true
    }

    private func startListenerLocked() {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindRC = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRC == 0, Darwin.listen(fd, 128) == 0 else {
            Darwin.close(fd)
            return
        }

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRC = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &addrLen)
            }
        }
        guard nameRC == 0 else {
            Darwin.close(fd)
            return
        }

        listenFD = fd
        boundPort = UInt16(bigEndian: boundAddr.sin_port)

        acceptQueue.async { [weak self] in
            self?.acceptLoop(serverFD: fd)
        }
    }

    private func acceptLoop(serverFD: Int32) {
        while true {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(serverFD, $0, &clientLen)
                }
            }
            if clientFD < 0 {
                if errno == EINTR {
                    continue
                }
                break
            }
            connectionQueue.async { [weak self] in
                self?.handleClient(fd: clientFD)
            }
        }
    }

    private func handleClient(fd: Int32) {
        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        defer { Darwin.close(fd) }

        guard let requestHeader = Self.readHTTPHeader(from: fd) else {
            return
        }
        let lines = requestHeader.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        guard method == "GET" || method == "HEAD" else {
            Self.writeAll(to: fd, string: "HTTP/1.1 405 Method Not Allowed\r\nConnection: close\r\n\r\n")
            return
        }

        let pathSegments = path.split(separator: "/", omittingEmptySubsequences: true)
        guard pathSegments.count >= 2 else {
            Self.writeAll(to: fd, string: "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n")
            return
        }
        let routePrefix = String(pathSegments[0])
        let token = String(pathSegments[1])

        lock.lock()
        let registration = registrationsByToken["\(routePrefix):\(token)"]
        lock.unlock()

        guard let registration else {
            Self.writeAll(to: fd, string: "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n")
            return
        }

        var rangeHeader: String?
        for line in lines.dropFirst() {
            if line.lowercased().hasPrefix("range:") {
                rangeHeader = String(line.dropFirst("range:".count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }

        if method == "HEAD" {
            let totalSize: UInt64
            do {
                totalSize = try registration.statFileSize()
            } catch {
                if RemoteMediaRouter.isBlockingSingleFileError(error) {
                    Self.writeAll(to: fd, string: "HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n")
                } else {
                    Self.writeAll(to: fd, string: "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n")
                }
                return
            }
            let headers = [
                "HTTP/1.1 200 OK",
                "Content-Type: application/octet-stream",
                "Accept-Ranges: bytes",
                "Content-Length: \(totalSize)",
                "Connection: close",
                "\r\n"
            ].joined(separator: "\r\n")
            Self.writeAll(to: fd, string: headers)
            return
        }

        registration.streamRange(fd, rangeHeader)
    }

    private static func readHTTPHeader(from fd: Int32) -> String? {
        var accumulated = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        let delimiter = Data([13, 10, 13, 10])
        while accumulated.count < 16384 {
            let n = Darwin.read(fd, &buf, buf.count)
            if n <= 0 {
                break
            }
            accumulated.append(buf, count: n)
            if accumulated.range(of: delimiter) != nil {
                break
            }
        }
        guard !accumulated.isEmpty else { return nil }
        return String(data: accumulated, encoding: .utf8)
    }
}

// MARK: - Shared Folder Path Prefix & Variant Matching

public enum MediaFolderPathMatching {
    public static func normalizedFolderPath(_ path: String) -> String {
        var path = path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    public static func pathPrefix(forFolderPath folderPath: String) -> String {
        folderPath.hasSuffix("/") ? folderPath : folderPath + "/"
    }

    public static func folderPath(forSubtitlePath subtitlePath: String) -> String {
        URL.fromMediaPath(subtitlePath)
            .deletingLastPathComponent()
            .mediaPath
    }

    public static func relativeMediaPath(for file: URL, under root: URL) -> String? {
        guard file.remoteMediaProtocol == root.remoteMediaProtocol else {
            return nil
        }
        let rootPath = normalizedFolderPath(root.mediaPath)
        let filePath = file.mediaPath
        let prefix = rootPath == "/" ? rootPath : rootPath + "/"
        guard filePath.hasPrefix(prefix) else {
            return nil
        }
        let relativePath = String(filePath.dropFirst(prefix.count))
        return relativePath.isEmpty ? nil : relativePath
    }

    public static func folderPathPrefixes(forPath rawPath: String) -> [String] {
        folderPathVariants(forPath: rawPath).map(pathPrefix(forFolderPath:))
    }

    public static func folderPathPrefixes(for folder: URL) -> [String] {
        folderPathPrefixes(forPath: folder.mediaPath)
    }

    public static func folderPathPrefixes(for folders: [URL]) -> [String] {
        Array(Set(folders.flatMap(folderPathPrefixes(for:)))).sorted()
    }

    public static func folderPathVariants(forPath rawPath: String) -> [String] {
        let path = normalizedFolderPath(rawPath)
        var paths = Set([path])

        if !path.isRemoteMediaPath {
            if path.hasPrefix("/var/") {
                paths.insert("/private" + path)
            } else if path.hasPrefix("/private/var/") {
                paths.insert(String(path.dropFirst("/private".count)))
            }
        }

        return paths.sorted()
    }

    public static func folderPathVariants(for folder: URL) -> [String] {
        folderPathVariants(forPath: folder.mediaPath)
    }

    public static func pathPrefixUpperBound(for prefix: String) -> String {
        prefix + "\u{10FFFF}"
    }

    public static func pathMatchesPrefixes(_ path: String, prefixes: [String]) -> Bool {
        let normalizedPath = normalizedFolderPath(path)
        for prefix in prefixes {
            let normalizedPrefix = normalizedFolderPath(prefix)
            if normalizedPath == normalizedPrefix {
                return true
            }
            if path.hasPrefix(prefix) {
                return true
            }
            if path.hasPrefix("/var/"), prefix.hasPrefix("/private/var/") {
                if ("/private" + path).hasPrefix(prefix) {
                    return true
                }
            } else if path.hasPrefix("/private/var/"), prefix.hasPrefix("/var/") {
                if String(path.dropFirst("/private".count)).hasPrefix(prefix) {
                    return true
                }
            }
        }
        return false
    }

    public static func path(_ path: String, isUnder folder: URL) -> Bool {
        pathMatchesPrefixes(path, prefixes: folderPathPrefixes(for: folder))
    }
}

// MARK: - Unified Protocol Routing

protocol RemoteProtocolClient: Sendable {
    func scanDirectoryTree(rootURL: URL, onFolderScanned: ((Int) -> Void)?) throws -> [WebDAVRemoteFile]
    func downloadData(from url: URL) throws -> Data
    func resolvePlayableInput(for url: URL) -> WebDAVPlayableInput
    func directoryExists(at directoryPath: String, peerPathInSameDirectory peerPath: String?) throws -> Bool
    func fileExists(at filePath: String, peerPathInSameDirectory peerPath: String?) throws -> Bool
    func resourceExists(at targetPath: String, peerPathInSameDirectory peerPath: String?) throws -> Bool
    func listDirectoryItemsInParent(of childPath: String) throws -> [String: Bool]?
    func moveItem(fromPath: String, toPath: String, isDirectory: Bool) throws
}

public struct RemoteMediaRouter: Sendable {
    public static let shared = RemoteMediaRouter()

    public let webdavClient: WebDAVClient
    public let smbClient: SMBClient
    public let ftpClient: FTPClient
    public let nfsClient: NFSClient
    public let webdavConfigurationStore: WebDAVConfigurationStore
    public let smbConfigurationStore: SMBConfigurationStore
    public let ftpConfigurationStore: FTPConfigurationStore
    public let nfsConfigurationStore: NFSConfigurationStore
    public let subtitleCache: WebDAVSubtitleCache

    public init(
        webdavClient: WebDAVClient = .shared,
        smbClient: SMBClient = .shared,
        ftpClient: FTPClient = .shared,
        nfsClient: NFSClient = .shared,
        webdavConfigurationStore: WebDAVConfigurationStore = .shared,
        smbConfigurationStore: SMBConfigurationStore = .shared,
        ftpConfigurationStore: FTPConfigurationStore = .shared,
        nfsConfigurationStore: NFSConfigurationStore = .shared,
        subtitleCache: WebDAVSubtitleCache = .shared
    ) {
        self.webdavClient = webdavClient
        self.smbClient = smbClient
        self.ftpClient = ftpClient
        self.nfsClient = nfsClient
        self.webdavConfigurationStore = webdavConfigurationStore
        self.smbConfigurationStore = smbConfigurationStore
        self.ftpConfigurationStore = ftpConfigurationStore
        self.nfsConfigurationStore = nfsConfigurationStore
        self.subtitleCache = subtitleCache
    }

    private func client(for protocolKind: RemoteMediaProtocol) -> any RemoteProtocolClient {
        switch protocolKind {
        case .webdav:
            return webdavClient
        case .smb:
            return smbClient
        case .ftp:
            return ftpClient
        case .nfs:
            return nfsClient
        }
    }

    private func configurationStore(for protocolKind: RemoteMediaProtocol) -> any RemoteRootConfigurationStoreProtocol {
        switch protocolKind {
        case .webdav:
            return webdavConfigurationStore
        case .smb:
            return smbConfigurationStore
        case .ftp:
            return ftpConfigurationStore
        case .nfs:
            return nfsConfigurationStore
        }
    }

    public func resolvePlayableInput(for url: URL) -> WebDAVPlayableInput {
        guard let protocolKind = url.remoteMediaProtocol else {
            return WebDAVPlayableInput(url: url.path, httpHeaders: nil)
        }
        return client(for: protocolKind).resolvePlayableInput(for: url)
    }

    public static func isBlockingSingleFileError(_ error: Error) -> Bool {
        switch error {
        case WebDAVError.directoryNotFound,
             WebDAVError.notADirectory,
             WebDAVError.httpError(statusCode: 403):
            return false
        case SMBError.directoryNotFound,
             SMBError.notADirectory,
             SMBError.authenticationFailed:
            return false
        case FTPError.directoryNotFound,
             FTPError.notADirectory:
            return false
        case NFSError.directoryNotFound,
             NFSError.notADirectory,
             NFSError.authenticationFailed,
             NFSError.permissionDenied:
            return false
        case is WebDAVError, is SMBError, is FTPError, is NFSError:
            return true
        default:
            return false
        }
    }

    public static func isImmediateSingleFileAbortError(_ error: Error) -> Bool {
        switch error {
        case is CancellationError, is IndexIOError,
             WebDAVError.authenticationFailed, FTPError.authenticationFailed, NFSError.authenticationFailed:
            return true
        default:
            return false
        }
    }

    public func verifyRootDirectoryReachable(at rootURL: URL) throws {
        try IndexReadWatchdog.checkCurrentAborted()
        guard let protocolKind = rootURL.remoteMediaProtocol else { return }
        let exists: Bool
        do {
            exists = try IndexReadWatchdog.withActiveIO { try directoryExists(at: rootURL.mediaPath) }
            IndexReadWatchdog.reportCurrentIOProgress()
        } catch {
            if let abortError = IndexReadWatchdog.current?.currentAbortError() { throw abortError }
            if IndexReadWatchdog.current?.isNetworkOfflineNow() == true { throw IndexIOError.networkOffline }
            if case WebDAVError.httpError(statusCode: 403) = error { throw WebDAVError.authenticationFailed }
            throw error
        }
        try IndexReadWatchdog.checkCurrentAborted()
        guard exists else {
            switch protocolKind {
            case .webdav: throw WebDAVError.directoryNotFound
            case .smb: throw SMBError.directoryNotFound
            case .ftp: throw FTPError.directoryNotFound
            case .nfs: throw NFSError.directoryNotFound
            }
        }
    }

    static func isSkippableDirectoryScanError(_ error: Error, isRoot: Bool) -> Bool {
        switch error {
        case WebDAVError.directoryNotFound,
             WebDAVError.notADirectory,
             SMBError.directoryNotFound,
             SMBError.notADirectory,
             FTPError.directoryNotFound,
             FTPError.notADirectory,
             NFSError.directoryNotFound,
             NFSError.notADirectory,
             WebDAVError.httpError(statusCode: 403),
             SMBError.authenticationFailed,
             NFSError.authenticationFailed,
             NFSError.permissionDenied:
            return !isRoot
        default:
            return false
        }
    }

    public func scanDirectoryTree(
        rootURL: URL,
        onFolderScanned: ((Int) -> Void)? = nil
    ) throws -> [WebDAVRemoteFile] {
        guard let protocolKind = rootURL.remoteMediaProtocol else {
            throw URLError(.unsupportedURL)
        }
        return try client(for: protocolKind).scanDirectoryTree(
            rootURL: rootURL,
            onFolderScanned: onFolderScanned
        )
    }

    public func downloadData(from url: URL) throws -> Data {
        guard let protocolKind = url.remoteMediaProtocol else {
            return try SubtitleFileScanner.readLocalFileDataChunked(from: url)
        }
        return try client(for: protocolKind).downloadData(from: url)
    }

    public func downloadAndCacheSubtitleData(from url: URL) throws -> Data {
        guard url.isRemoteMediaURL else {
            return try SubtitleFileScanner.readLocalFileDataChunked(from: url)
        }
        let data = try downloadData(from: url)
        IndexReadWatchdog.withLocalCompute {
            _ = try? subtitleCache.storeSubtitleData(data, for: url)
        }
        return data
    }

    public func directoryExists(
        at directoryPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        guard let protocolKind = directoryPath.remoteMediaProtocol else {
            return false
        }
        return try client(for: protocolKind).directoryExists(
            at: directoryPath,
            peerPathInSameDirectory: peerPath
        )
    }

    public func fileExists(
        at filePath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        guard let protocolKind = filePath.remoteMediaProtocol else {
            return false
        }
        return try client(for: protocolKind).fileExists(
            at: filePath,
            peerPathInSameDirectory: peerPath
        )
    }

    public func resourceExists(
        at targetPath: String,
        peerPathInSameDirectory peerPath: String? = nil
    ) throws -> Bool {
        guard let protocolKind = targetPath.remoteMediaProtocol else {
            return false
        }
        return try client(for: protocolKind).resourceExists(
            at: targetPath,
            peerPathInSameDirectory: peerPath
        )
    }

    public func listDirectoryItemsInParent(of childPath: String) throws -> [String: Bool]? {
        guard let protocolKind = childPath.remoteMediaProtocol else {
            return nil
        }
        return try client(for: protocolKind).listDirectoryItemsInParent(of: childPath)
    }

    public func moveItem(
        fromPath: String,
        toPath: String,
        isDirectory: Bool
    ) throws {
        guard let protocolKind = fromPath.remoteMediaProtocol else {
            throw URLError(.unsupportedURL)
        }
        try client(for: protocolKind).moveItem(
            fromPath: fromPath,
            toPath: toPath,
            isDirectory: isDirectory
        )
    }

    public func removeConfiguration(for folderURL: URL) {
        guard let protocolKind = folderURL.remoteMediaProtocol else { return }
        configurationStore(for: protocolKind).remove(url: folderURL)
    }

    public func rewriteFolderPathPrefix(from oldPath: String, to newPath: String) {
        guard let protocolKind = oldPath.remoteMediaProtocol else { return }
        configurationStore(for: protocolKind).rewriteFolderPathPrefix(from: oldPath, to: newPath)
    }

    public func displayName(for folderURL: URL) -> String {
        guard let protocolKind = folderURL.remoteMediaProtocol else {
            return folderURL.lastPathComponent
        }
        return configurationStore(for: protocolKind).configuredDisplayName(for: folderURL)
            ?? RemoteAddressParser.defaultDisplayName(for: folderURL)
    }

    public func configuredAddress(for folderURL: URL) -> String? {
        guard let protocolKind = folderURL.remoteMediaProtocol else { return nil }
        return configurationStore(for: protocolKind).configuredAddress(for: folderURL)
    }
}
