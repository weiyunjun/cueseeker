import CryptoKit
import Foundation
import Testing
import CueSeekerCore

private let sampleValidSHA256 = String(repeating: "a", count: 64)

private func makeReleaseEntry(
    version: String,
    en: String = "English notes.",
    zhHans: String = "简体中文日志。",
    zhHant: String = "繁體中文日誌。"
) -> [String: Any] {
    ["version": version, "notes": ["en": en, "zh-Hans": zhHans, "zh-Hant": zhHant]]
}

private func makeManifestData(
    version: String = "0.2.0",
    url: String = "https://github.com/weiyunjun/cueseeker/releases/download/v0.2.0/CueSeeker.dmg",
    size: Int64 = 21_000_000,
    sha256: String = sampleValidSHA256,
    releases: [[String: Any]]? = nil
) -> Data {
    let entries = releases ?? [makeReleaseEntry(version: version)]
    let jsonObject: [String: Any] = ["version": version, "url": url, "size": size, "sha256": sha256, "releases": entries]
    return try! JSONSerialization.data(withJSONObject: jsonObject)
}

@Test
func semanticVersionParsesOptionalPrefixComparesNumericallyAndFormatsWithAndWithoutV() throws {
    let base = try #require(GitHubReleaseUpdateChecker.SemanticVersion(string: "0.1.0"))
    let lowerPrefixed = try #require(GitHubReleaseUpdateChecker.SemanticVersion(string: "v0.1.0"))
    let upperPrefixed = try #require(GitHubReleaseUpdateChecker.SemanticVersion(string: " V0.2.0 "))
    let doubleDigitMinor = try #require(GitHubReleaseUpdateChecker.SemanticVersion(string: "0.10.0"))
    let twoSegment = try #require(GitHubReleaseUpdateChecker.SemanticVersion(string: "0.1"))
    let twoSegmentHigher = try #require(GitHubReleaseUpdateChecker.SemanticVersion(string: "0.1.1"))

    #expect(base == lowerPrefixed && base == twoSegment)
    #expect(upperPrefixed > base && doubleDigitMinor > upperPrefixed && twoSegmentHigher > twoSegment)
    #expect(upperPrefixed.displayString == "0.2.0" && upperPrefixed.normalizedTagString == "v0.2.0")
    for invalid in ["", "   ", "v", "V", "1..0", "1.2.", ".1.2", "1.2.a", "v1.0.0-beta.1"] {
        #expect(GitHubReleaseUpdateChecker.SemanticVersion(string: invalid) == nil)
    }
}

@Test
func manifestEvaluationValidatesReleasesAndAggregatesSingleAndMultiVersionNotes() throws {
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 404, data: Data(), currentVersion: "0.1.0") == .upToDate)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(version: "0.1.0"), currentVersion: "0.1.0") == .upToDate)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(version: "0.0.9"), currentVersion: "0.1.0") == .upToDate)

    let multiReleaseData = makeManifestData(
        version: "0.1.2",
        releases: [
            makeReleaseEntry(version: "0.1.2", en: "- Added 0.1.2", zhHans: "- 新增 0.1.2", zhHant: "- 新增繁中 0.1.2"),
            makeReleaseEntry(version: "0.1.0", en: "- Initial 0.1.0", zhHans: "- 初始 0.1.0", zhHant: "- 初始繁中 0.1.0"),
            makeReleaseEntry(version: "v0.1.1", en: "- Added 0.1.1", zhHans: "- 新增 0.1.1", zhHant: "   "),
        ]
    )

    // Adjacent single-version upgrade (0.1.1 -> 0.1.2): no vX.Y.Z subheading
    guard case .updateAvailable(let singleManifest) = GitHubReleaseUpdateChecker.evaluateResponse(
        statusCode: 200, data: multiReleaseData, currentVersion: "0.1.1"
    ) else {
        Issue.record("Expected updateAvailable for adjacent upgrade")
        return
    }
    #expect(singleManifest.version.displayString == "0.1.2" && singleManifest.version.normalizedTagString == "v0.1.2")
    #expect(singleManifest.notes.localizedText(for: "en") == "- Added 0.1.2")
    #expect(singleManifest.notes.localizedText(for: "zh-Hans") == "- 新增 0.1.2")
    #expect(singleManifest.notes.localizedText(for: "zh-Hant") == "- 新增繁中 0.1.2")

    // Multi-version upgrade (0.1.0 -> 0.1.2): filters <= 0.1.0, sorts desc, adds vX.Y.Z headings, per-version en fallback
    guard case .updateAvailable(let multiManifest) = GitHubReleaseUpdateChecker.evaluateResponse(
        statusCode: 200, data: multiReleaseData, currentVersion: "0.1.0"
    ) else {
        Issue.record("Expected updateAvailable for multi-version upgrade")
        return
    }
    #expect(multiManifest.notes.localizedText(for: "en") == "v0.1.2\n- Added 0.1.2\n\nv0.1.1\n- Added 0.1.1")
    #expect(multiManifest.notes.localizedText(for: "zh-Hans") == "v0.1.2\n- 新增 0.1.2\n\nv0.1.1\n- 新增 0.1.1")
    #expect(multiManifest.notes.localizedText(for: "zh-Hant") == "v0.1.2\n- 新增繁中 0.1.2\n\nv0.1.1\n- Added 0.1.1")

    // Invalid payloads: non-200, malformed JSON, empty/mismatched/duplicate releases, blank en, bad size/sha256
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 500, data: multiReleaseData, currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: Data("{bad".utf8), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(size: 0), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(sha256: String(repeating: "A", count: 64)), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(releases: []), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(version: "0.2.0", releases: [makeReleaseEntry(version: "0.1.9")]), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(version: "0.2.0", releases: [makeReleaseEntry(version: "0.2.0"), makeReleaseEntry(version: "v0.2.0")]), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(version: "0.2.0", releases: [makeReleaseEntry(version: "0.2.0", en: "  ")]), currentVersion: "0.1.0") == .failed)
}

@Test
func manifestURLPolicyEnforcesHTTPSByDefaultAndAllowsLoopbackHTTPOnlyWhenOverridden() throws {
    let defaultEndpoint = try #require(GitHubReleaseUpdateChecker.resolvedManifestEndpoint(environment: [:]))
    #expect(defaultEndpoint.url == GitHubReleaseUpdateChecker.defaultManifestURL && !defaultEndpoint.allowsLoopbackHTTP)
    #expect(try #require(GitHubReleaseUpdateChecker.resolvedManifestEndpoint(environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "http://127.0.0.1:8080/latest.json"])).allowsLoopbackHTTP)
    #expect(try #require(GitHubReleaseUpdateChecker.resolvedManifestEndpoint(environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "http://localhost:8080/latest.json"])).allowsLoopbackHTTP)
    #expect(try !#require(GitHubReleaseUpdateChecker.resolvedManifestEndpoint(environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "https://updates.example.com/latest.json"])).allowsLoopbackHTTP)
    #expect(GitHubReleaseUpdateChecker.resolvedManifestEndpoint(environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "http://example.com/latest.json"]) == nil)

    let loopbackDownload = makeManifestData(url: "http://127.0.0.1:8080/CueSeeker.dmg")
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: loopbackDownload, currentVersion: "0.1.0", allowsLoopbackHTTP: false) == .failed)
    guard case .updateAvailable(let manifest) = GitHubReleaseUpdateChecker.evaluateResponse(
        statusCode: 200, data: loopbackDownload, currentVersion: "0.1.0", allowsLoopbackHTTP: true
    ) else {
        Issue.record("Expected loopback HTTP download URL to be accepted when loopback override is active")
        return
    }
    #expect(manifest.downloadURL.absoluteString == "http://127.0.0.1:8080/CueSeeker.dmg")
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(url: "http://example.com/CueSeeker.dmg"), currentVersion: "0.1.0", allowsLoopbackHTTP: true) == .failed)
}

@Test
func decimalMegabytesFormattingUsesBase1000OneDecimalWithoutGroupingCommas() {
    #expect(GitHubReleaseUpdateChecker.formatDecimalMegabytes(0) == "0.0 MB")
    #expect(GitHubReleaseUpdateChecker.formatDecimalMegabytes(-100) == "0.0 MB")
    #expect(GitHubReleaseUpdateChecker.formatDecimalMegabytes(9_400_000) == "9.4 MB")
    #expect(GitHubReleaseUpdateChecker.formatDecimalMegabytes(21_000_000) == "21.0 MB")
    #expect(GitHubReleaseUpdateChecker.formatDecimalMegabytes(1_234_500_000) == "1234.5 MB")
}

@Test
func sha256VerificationAndCodeSignatureIdentityParsingEnforceStrictProductionRules() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("CueSeekerUpdateSHA256-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let fileURL = tempDir.appendingPathComponent("CueSeeker.dmg")
    let payload = Data("CueSeeker release package payload".utf8)
    try payload.write(to: fileURL)
    let expectedHash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()

    #expect(GitHubReleaseUpdateChecker.verifyDownloadedPackage(at: fileURL, expectedByteSize: Int64(payload.count), expectedSHA256: expectedHash))
    #expect(!GitHubReleaseUpdateChecker.verifyDownloadedPackage(at: fileURL, expectedByteSize: Int64(payload.count + 1), expectedSHA256: expectedHash))
    #expect(!GitHubReleaseUpdateChecker.verifyDownloadedPackage(at: fileURL, expectedByteSize: Int64(payload.count), expectedSHA256: sampleValidSHA256))

    #expect(
        GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: "Identifier=com.cueseeker.app\nTeamIdentifier=ABCDE12345")
            == GitHubReleaseUpdateChecker.CodeSignatureIdentity(bundleIdentifier: "com.cueseeker.app", teamIdentifier: "ABCDE12345")
    )
    #expect(GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: "Identifier=com.cueseeker.app\nTeamIdentifier=not set") == nil)
    #expect(GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: "Identifier=\nTeamIdentifier=ABCDE12345") == nil)
}

@Test
func writableBundlePrecheckUsesRealFilesystemPermissionsAndPathChecks() throws {
    let fm = FileManager.default
    let tempRoot = fm.temporaryDirectory.appendingPathComponent("CueSeekerUpdatePrecheck-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    defer {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempRoot.path)
        try? fm.removeItem(at: tempRoot)
    }

    let renamedAppURL = tempRoot.appendingPathComponent("xyz.app", isDirectory: true)
    try fm.createDirectory(at: renamedAppURL, withIntermediateDirectories: true)
    #expect(GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: renamedAppURL))

    let nonAppDir = tempRoot.appendingPathComponent("CueSeeker", isDirectory: true)
    try fm.createDirectory(at: nonAppDir, withIntermediateDirectories: true)
    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: nonAppDir))

    let translocatedApp = tempRoot.appendingPathComponent("AppTranslocation/1234/d/CueSeeker.app", isDirectory: true)
    try fm.createDirectory(at: translocatedApp, withIntermediateDirectories: true)
    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: translocatedApp))

    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: renamedAppURL.path)
    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: renamedAppURL))
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: renamedAppURL.path)

    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: tempRoot.path)
    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: renamedAppURL))
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempRoot.path)
}
