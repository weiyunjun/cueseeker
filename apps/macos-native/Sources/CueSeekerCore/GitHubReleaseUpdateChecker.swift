import CryptoKit
import Foundation

/// Evaluates static `latest.json` update manifests and verifies downloaded update packages.
public enum GitHubReleaseUpdateChecker {
    public static let defaultManifestURL = URL(
        string: "https://github.com/weiyunjun/cueseeker/releases/latest/download/latest.json"
    )!
    public static let manifestURLEnvironmentKey = "CUESEEKER_UPDATE_MANIFEST_URL"

    public struct ReleaseNotes: Equatable, Sendable {
        public let en, zhHans, zhHant: String
        public init(en: String, zhHans: String, zhHant: String) {
            self.en = en; self.zhHans = zhHans; self.zhHant = zhHant
        }

        public func localizedText(for languageCode: String) -> String {
            let candidate = languageCode == "zh-Hans" ? zhHans : (languageCode == "zh-Hant" ? zhHant : en)
            return candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? en : candidate
        }
    }

    public struct ReleaseUpdateManifest: Equatable, Sendable {
        public let version: SemanticVersion
        public let downloadURL: URL
        public let byteSize: Int64
        public let sha256: String
        public let notes: ReleaseNotes
        public init(version: SemanticVersion, downloadURL: URL, byteSize: Int64, sha256: String, notes: ReleaseNotes) {
            self.version = version; self.downloadURL = downloadURL; self.byteSize = byteSize
            self.sha256 = sha256; self.notes = notes
        }
    }

    public struct CodeSignatureIdentity: Equatable, Sendable {
        public let bundleIdentifier, teamIdentifier: String
        public init(bundleIdentifier: String, teamIdentifier: String) {
            self.bundleIdentifier = bundleIdentifier; self.teamIdentifier = teamIdentifier
        }
    }

    public enum CheckResult: Equatable, Sendable {
        case upToDate
        case updateAvailable(ReleaseUpdateManifest)
        case failed
    }

    public struct SemanticVersion: Comparable, Equatable, Sendable {
        public let segments: [Int]

        /// Parses a numeric dot-separated version string with an optional leading `v` or `V`.
        public init?(string: String) {
            var trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") { trimmed.removeFirst() }
            let rawSegments = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            guard !trimmed.isEmpty, !rawSegments.isEmpty else { return nil }
            var parsed: [Int] = []
            parsed.reserveCapacity(rawSegments.count)
            for segment in rawSegments {
                guard !segment.isEmpty, segment.allSatisfy({ $0 >= "0" && $0 <= "9" }),
                      let value = Int(segment) else { return nil }
                parsed.append(value)
            }
            self.segments = parsed
        }

        /// Canonical `X.Y.Z` string without a leading `v` prefix.
        public var displayString: String { segments.map(String.init).joined(separator: ".") }

        /// Canonical `vX.Y.Z` string formatted from parsed numeric segments.
        public var normalizedTagString: String { "v" + displayString }

        public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
            for index in 0..<max(lhs.segments.count, rhs.segments.count) {
                let left = index < lhs.segments.count ? lhs.segments[index] : 0
                let right = index < rhs.segments.count ? rhs.segments[index] : 0
                if left != right { return left < right }
            }
            return false
        }

        public static func == (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
            for index in 0..<max(lhs.segments.count, rhs.segments.count) {
                let left = index < lhs.segments.count ? lhs.segments[index] : 0
                let right = index < rhs.segments.count ? rhs.segments[index] : 0
                if left != right { return false }
            }
            return true
        }
    }

    private struct ManifestPayload: Decodable {
        struct NotesPayload: Decodable {
            let en, zhHans, zhHant: String
            private enum CodingKeys: String, CodingKey { case en, zhHans = "zh-Hans", zhHant = "zh-Hant" }
        }
        let version, url, sha256: String
        let size: Int64
        let notes: NotesPayload
    }

    public static func isLoopbackHost(_ host: String?) -> Bool {
        let lowercased = host?.lowercased()
        return lowercased == "127.0.0.1" || lowercased == "localhost"
    }

    public static func isValidRemoteURL(_ url: URL, allowsLoopbackHTTP: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else { return false }
        return scheme == "https" || (allowsLoopbackHTTP && scheme == "http" && isLoopbackHost(host))
    }

    public static func resolvedManifestEndpoint(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> (url: URL, allowsLoopbackHTTP: Bool)? {
        guard let raw = environment[manifestURLEnvironmentKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return (defaultManifestURL, false) }
        guard let url = URL(string: raw), isValidRemoteURL(url, allowsLoopbackHTTP: true) else { return nil }
        return (url, isLoopbackHost(url.host))
    }

    public static func isValidLowercaseSHA256(_ value: String) -> Bool {
        value.count == 64 && value.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    /// Formats a byte count using base-1000 decimal megabytes with 1 fraction digit (e.g. `21.0 MB`).
    public static func formatDecimalMegabytes(_ byteCount: Int64) -> String {
        String(format: "%.1f MB", locale: Locale(identifier: "en_US_POSIX"), Double(max(Int64(0), byteCount)) / 1_000_000.0)
    }

    public static func sha256Hex(ofFileAt fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func verifyDownloadedPackage(
        at fileURL: URL, expectedByteSize: Int64, expectedSHA256: String, fileManager: FileManager = .default
    ) -> Bool {
        guard expectedByteSize > 0, isValidLowercaseSHA256(expectedSHA256),
              let size = (try? fileManager.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.int64Value,
              size == expectedByteSize,
              let actual = try? sha256Hex(ofFileAt: fileURL) else { return false }
        return actual == expectedSHA256
    }

    /// Parses `codesign -dv` stderr output, requiring non-empty `Identifier` and non-`not set` `TeamIdentifier`.
    public static func parseCodeSignatureIdentity(from output: String) -> CodeSignatureIdentity? {
        var identifier: String?, teamIdentifier: String?
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("Identifier=") {
                let v = String(line.dropFirst(11)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !v.isEmpty { identifier = v }
            } else if line.hasPrefix("TeamIdentifier=") {
                let v = String(line.dropFirst(15)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !v.isEmpty, v.caseInsensitiveCompare("not set") != .orderedSame { teamIdentifier = v }
            }
        }
        guard let identifier, let teamIdentifier else { return nil }
        return CodeSignatureIdentity(bundleIdentifier: identifier, teamIdentifier: teamIdentifier)
    }

    /// Checks whether the running bundle can be replaced in place before downloading.
    public static func canReplaceBundleInPlace(
        bundleURL: URL, fileManager: FileManager = .default, isVolumeReadOnly: ((URL) -> Bool?)? = nil
    ) -> Bool {
        let url = bundleURL.standardizedFileURL
        guard url.pathExtension.lowercased() == "app",
              !url.path.contains("/AppTranslocation/"),
              !url.resolvingSymlinksInPath().path.contains("/AppTranslocation/") else { return false }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return false }
        let parentURL = url.deletingLastPathComponent()
        let readOnly: (URL) -> Bool? = isVolumeReadOnly ?? { try? $0.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly }
        guard readOnly(url) != true, readOnly(parentURL) != true else { return false }
        return fileManager.isWritableFile(atPath: url.path) && fileManager.isWritableFile(atPath: parentURL.path)
    }

    public static func updatesCacheDirectoryURL(
        for configuration: AppBuildConfiguration = .current, fileManager: FileManager = .default
    ) -> URL {
        let base = ApplicationInfo.isRunningInUnitTestProcess
            ? ApplicationInfo.unitTestCachesDirectoryURL
            : ApplicationInfo.cachesDirectoryURL(for: configuration, fileManager: fileManager)
        return base.appendingPathComponent("updates", isDirectory: true)
    }

    public static func clearUpdatesCacheDirectory(
        for configuration: AppBuildConfiguration = .current, fileManager: FileManager = .default
    ) {
        let dir = updatesCacheDirectoryURL(for: configuration, fileManager: fileManager)
        for entry in (try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
            try? fileManager.removeItem(at: entry)
        }
    }

    public static func evaluateResponse(
        statusCode: Int, data: Data, currentVersion: String, allowsLoopbackHTTP: Bool = false
    ) -> CheckResult {
        if statusCode == 404 { return .upToDate }
        guard statusCode == 200,
              let payload = try? JSONDecoder().decode(ManifestPayload.self, from: data),
              let remoteVersion = SemanticVersion(string: payload.version),
              let localVersion = SemanticVersion(string: currentVersion),
              payload.size > 0, isValidLowercaseSHA256(payload.sha256),
              !payload.notes.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let downloadURL = URL(string: payload.url.trimmingCharacters(in: .whitespacesAndNewlines)),
              isValidRemoteURL(downloadURL, allowsLoopbackHTTP: allowsLoopbackHTTP)
        else { return .failed }
        guard remoteVersion > localVersion else { return .upToDate }
        return .updateAvailable(ReleaseUpdateManifest(
            version: remoteVersion, downloadURL: downloadURL, byteSize: payload.size, sha256: payload.sha256,
            notes: ReleaseNotes(en: payload.notes.en, zhHans: payload.notes.zhHans, zhHant: payload.notes.zhHant)
        ))
    }

    public static func checkLatestRelease(
        currentVersion: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        session: URLSession = .shared,
        requestTimeout: TimeInterval = 15
    ) async -> CheckResult {
        guard let endpoint = resolvedManifestEndpoint(environment: environment) else { return .failed }
        var request = URLRequest(url: endpoint.url, timeoutInterval: requestTimeout)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("CueSeeker/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failed }
            return evaluateResponse(
                statusCode: http.statusCode, data: data, currentVersion: currentVersion,
                allowsLoopbackHTTP: endpoint.allowsLoopbackHTTP
            )
        } catch {
            return .failed
        }
    }
}
