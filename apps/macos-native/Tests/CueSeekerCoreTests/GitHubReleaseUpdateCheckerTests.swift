import CryptoKit
import Foundation
import Testing
import CueSeekerCore

private let sampleValidSHA256 = String(repeating: "a", count: 64)

private func makeManifestData(
    version: String = "0.2.0",
    url: String = "https://github.com/weiyunjun/cueseeker/releases/download/v0.2.0/CueSeeker.dmg",
    size: Int64 = 21_000_000,
    sha256: String = sampleValidSHA256,
    en: String = "English release notes.",
    zhHans: String = "简体中文更新日志。",
    zhHant: String = "繁體中文更新日誌。"
) -> Data {
    let jsonObject: [String: Any] = [
        "version": version,
        "url": url,
        "size": size,
        "sha256": sha256,
        "notes": [
            "en": en,
            "zh-Hans": zhHans,
            "zh-Hant": zhHant,
        ],
    ]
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

    #expect(base == lowerPrefixed)
    #expect(base == twoSegment)
    #expect(upperPrefixed > base)
    #expect(doubleDigitMinor > upperPrefixed)
    #expect(twoSegmentHigher > twoSegment)
    #expect(upperPrefixed.displayString == "0.2.0")
    #expect(upperPrefixed.normalizedTagString == "v0.2.0")
    #expect(GitHubReleaseUpdateChecker.SemanticVersion(string: "0.3.0")?.displayString == "0.3.0")
    #expect(GitHubReleaseUpdateChecker.SemanticVersion(string: "0.3.0")?.normalizedTagString == "v0.3.0")
}

@Test
func semanticVersionRejectsMalformedStrings() {
    let invalidInputs = ["", "   ", "v", "V", "1..0", "1.2.", ".1.2", "1.2.a", "v1.0.0-beta.1"]
    for input in invalidInputs {
        #expect(GitHubReleaseUpdateChecker.SemanticVersion(string: input) == nil)
    }
}

@Test
func manifestEvaluationHandles404VersionComparisonAndFieldValidation() throws {
    #expect(
        GitHubReleaseUpdateChecker.evaluateResponse(
            statusCode: 404,
            data: Data(),
            currentVersion: "0.1.0"
        ) == .upToDate
    )

    #expect(
        GitHubReleaseUpdateChecker.evaluateResponse(
            statusCode: 200,
            data: makeManifestData(version: "0.1.0"),
            currentVersion: "0.1.0"
        ) == .upToDate
    )

    #expect(
        GitHubReleaseUpdateChecker.evaluateResponse(
            statusCode: 200,
            data: makeManifestData(version: "0.0.9"),
            currentVersion: "0.1.0"
        ) == .upToDate
    )

    let available = GitHubReleaseUpdateChecker.evaluateResponse(
        statusCode: 200,
        data: makeManifestData(version: "V0.2.0"),
        currentVersion: "0.1.0"
    )
    guard case .updateAvailable(let manifest) = available else {
        Issue.record("Expected updateAvailable, got \(available)")
        return
    }
    #expect(manifest.version.displayString == "0.2.0")
    #expect(manifest.version.normalizedTagString == "v0.2.0")
    #expect(manifest.byteSize == 21_000_000)
    #expect(manifest.sha256 == sampleValidSHA256)
    #expect(manifest.downloadURL.absoluteString == "https://github.com/weiyunjun/cueseeker/releases/download/v0.2.0/CueSeeker.dmg")

    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 500, data: makeManifestData(), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: Data("{bad".utf8), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(size: 0), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(sha256: String(repeating: "A", count: 64)), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(sha256: "abc123"), currentVersion: "0.1.0") == .failed)
    #expect(GitHubReleaseUpdateChecker.evaluateResponse(statusCode: 200, data: makeManifestData(en: "   "), currentVersion: "0.1.0") == .failed)
}

@Test
func manifestURLPolicyEnforcesHTTPSByDefaultAndAllowsLoopbackHTTPOnlyWhenOverridden() throws {
    let defaultEndpoint = try #require(GitHubReleaseUpdateChecker.resolvedManifestEndpoint(environment: [:]))
    #expect(defaultEndpoint.url == GitHubReleaseUpdateChecker.defaultManifestURL)
    #expect(defaultEndpoint.allowsLoopbackHTTP == false)

    let loopbackIP = try #require(
        GitHubReleaseUpdateChecker.resolvedManifestEndpoint(
            environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "http://127.0.0.1:8080/latest.json"]
        )
    )
    #expect(loopbackIP.allowsLoopbackHTTP == true)

    let loopbackHost = try #require(
        GitHubReleaseUpdateChecker.resolvedManifestEndpoint(
            environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "http://localhost:8080/latest.json"]
        )
    )
    #expect(loopbackHost.allowsLoopbackHTTP == true)

    let customHTTPS = try #require(
        GitHubReleaseUpdateChecker.resolvedManifestEndpoint(
            environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "https://updates.example.com/latest.json"]
        )
    )
    #expect(customHTTPS.allowsLoopbackHTTP == false)

    #expect(
        GitHubReleaseUpdateChecker.resolvedManifestEndpoint(
            environment: [GitHubReleaseUpdateChecker.manifestURLEnvironmentKey: "http://example.com/latest.json"]
        ) == nil
    )

    let loopbackDownloadPayload = makeManifestData(url: "http://127.0.0.1:8080/CueSeeker.dmg")
    #expect(
        GitHubReleaseUpdateChecker.evaluateResponse(
            statusCode: 200,
            data: loopbackDownloadPayload,
            currentVersion: "0.1.0",
            allowsLoopbackHTTP: false
        ) == .failed
    )
    guard case .updateAvailable(let loopbackManifest) = GitHubReleaseUpdateChecker.evaluateResponse(
        statusCode: 200,
        data: loopbackDownloadPayload,
        currentVersion: "0.1.0",
        allowsLoopbackHTTP: true
    ) else {
        Issue.record("Expected loopback HTTP download URL to be accepted when loopback override is active")
        return
    }
    #expect(loopbackManifest.downloadURL.absoluteString == "http://127.0.0.1:8080/CueSeeker.dmg")

    let publicHTTPPayload = makeManifestData(url: "http://example.com/CueSeeker.dmg")
    #expect(
        GitHubReleaseUpdateChecker.evaluateResponse(
            statusCode: 200,
            data: publicHTTPPayload,
            currentVersion: "0.1.0",
            allowsLoopbackHTTP: true
        ) == .failed
    )
}

@Test
func releaseNotesSelectActiveLanguageAndFallBackToEnglishWhenBlank() {
    let notes = GitHubReleaseUpdateChecker.ReleaseNotes(
        en: "Line 1\nLine 2",
        zhHans: "第一行\n第二行",
        zhHant: "   \n  "
    )
    #expect(notes.localizedText(for: "en") == "Line 1\nLine 2")
    #expect(notes.localizedText(for: "zh-Hans") == "第一行\n第二行")
    #expect(notes.localizedText(for: "zh-Hant") == "Line 1\nLine 2")
    #expect(notes.localizedText(for: "ja") == "Line 1\nLine 2")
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
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerUpdateSHA256-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let fileURL = tempDir.appendingPathComponent("CueSeeker.dmg")
    let payload = Data("CueSeeker release package payload".utf8)
    try payload.write(to: fileURL)
    let expectedHash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()

    #expect(
        GitHubReleaseUpdateChecker.verifyDownloadedPackage(
            at: fileURL,
            expectedByteSize: Int64(payload.count),
            expectedSHA256: expectedHash
        )
    )
    #expect(
        !GitHubReleaseUpdateChecker.verifyDownloadedPackage(
            at: fileURL,
            expectedByteSize: Int64(payload.count + 1),
            expectedSHA256: expectedHash
        )
    )
    #expect(
        !GitHubReleaseUpdateChecker.verifyDownloadedPackage(
            at: fileURL,
            expectedByteSize: Int64(payload.count),
            expectedSHA256: sampleValidSHA256
        )
    )

    let signedOutput = """
    Executable=/Applications/CueSeeker.app/Contents/MacOS/CueSeeker
    Identifier=com.cueseeker.app
    TeamIdentifier=ABCDE12345
    """
    #expect(
        GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: signedOutput)
            == GitHubReleaseUpdateChecker.CodeSignatureIdentity(
                bundleIdentifier: "com.cueseeker.app",
                teamIdentifier: "ABCDE12345"
            )
    )

    let adHocOutput = """
    Executable=/Applications/CueSeeker.app/Contents/MacOS/CueSeeker
    Identifier=com.cueseeker.app
    TeamIdentifier=not set
    """
    #expect(GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: adHocOutput) == nil)
    #expect(GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: "Identifier=\nTeamIdentifier=ABCDE12345") == nil)
}

@Test
func writableBundlePrecheckAcceptsWritableAppAndRejectsNonAppTranslocationAndReadOnlyLocations() throws {
    let fm = FileManager.default
    let tempRoot = fm.temporaryDirectory
        .appendingPathComponent("CueSeekerUpdatePrecheck-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    defer {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempRoot.path)
        try? fm.removeItem(at: tempRoot)
    }

    let renamedAppURL = tempRoot.appendingPathComponent("xyz.app", isDirectory: true)
    try fm.createDirectory(at: renamedAppURL, withIntermediateDirectories: true)
    #expect(GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: renamedAppURL, isVolumeReadOnly: { _ in false }))

    let nonAppDir = tempRoot.appendingPathComponent("CueSeeker", isDirectory: true)
    try fm.createDirectory(at: nonAppDir, withIntermediateDirectories: true)
    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: nonAppDir, isVolumeReadOnly: { _ in false }))

    let translocatedApp = tempRoot
        .appendingPathComponent("AppTranslocation/1234/d/CueSeeker.app", isDirectory: true)
    try fm.createDirectory(at: translocatedApp, withIntermediateDirectories: true)
    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: translocatedApp, isVolumeReadOnly: { _ in false }))

    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: renamedAppURL, isVolumeReadOnly: { _ in true }))

    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: renamedAppURL.path)
    defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: renamedAppURL.path) }
    #expect(!GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: renamedAppURL, isVolumeReadOnly: { _ in false }))
}
