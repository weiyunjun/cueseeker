import Darwin
import Foundation
import Testing
@testable import CueSeekerCore

@Test
func scansSupportedSubtitleFilesRecursivelyAndIgnoresOtherFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerScannerTests-\(UUID().uuidString)")
    let nested = root.appendingPathComponent("Nested")

    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try "one".write(to: root.appendingPathComponent("Movie.srt"), atomically: true, encoding: .utf8)
    try "two".write(to: nested.appendingPathComponent("Episode.SRT"), atomically: true, encoding: .utf8)
    try "three".write(to: nested.appendingPathComponent("Episode.ass"), atomically: true, encoding: .utf8)
    try "four".write(to: nested.appendingPathComponent("Episode.ssa"), atomically: true, encoding: .utf8)
    try "five".write(to: nested.appendingPathComponent("Episode.vtt"), atomically: true, encoding: .utf8)
    try "ignore".write(to: root.appendingPathComponent("Movie.txt"), atomically: true, encoding: .utf8)

    defer {
        try? FileManager.default.removeItem(at: root)
    }

    let scanner = SubtitleFileScanner()
    let results = scanner.scanSubtitleFiles(in: root)

    #expect(results.map(\.lastPathComponent) == ["Movie.srt", "Episode.SRT", "Episode.ass", "Episode.ssa", "Episode.vtt"])
    #expect(scanner.scanSRTFiles(in: root).map(\.lastPathComponent) == ["Movie.srt", "Episode.SRT"])
}

@Test
func safeScanOnOnlineVolumeDistinguishesMissingFileAndUnreadableRoot() throws {
    let temp = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerScannerRootValidation-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    let fileRoot = temp.appendingPathComponent("NotADir.txt")
    try "not a directory".write(to: fileRoot, atomically: true, encoding: .utf8)
    let missingRoot = temp.appendingPathComponent("MissingDir")
    let unreadableRoot = temp.appendingPathComponent("NoReadDir")
    try FileManager.default.createDirectory(at: unreadableRoot, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadableRoot.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: unreadableRoot.path)
        try? FileManager.default.removeItem(at: temp)
    }

    let scanner = SubtitleFileScanner()
    #expect(throws: SubtitleFileScanningError.folderNotFound(fileRoot.path)) {
        _ = try scanner.scanSubtitleFilesSafely(in: fileRoot)
    }
    #expect(throws: SubtitleFileScanningError.folderNotFound(missingRoot.path)) {
        _ = try scanner.scanSubtitleFilesSafely(in: missingRoot)
    }
    #expect(throws: SubtitleFileScanningError.permissionDenied(unreadableRoot.path)) {
        _ = try scanner.scanSubtitleFilesSafely(in: unreadableRoot)
    }
}

@Test
func safeScanSkipsUnreadableSubdirectoryAndContinuesScanningSiblings() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerScannerSubdirSkip-\(UUID().uuidString)")
    let blocked = root.appendingPathComponent("AAA_Blocked")
    let readable = root.appendingPathComponent("ZZZ_Readable")
    try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: readable, withIntermediateDirectories: true)
    try "blocked".write(to: blocked.appendingPathComponent("Hidden.srt"), atomically: true, encoding: .utf8)
    try "ok".write(to: readable.appendingPathComponent("Visible.srt"), atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: blocked.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: blocked.path)
        try? FileManager.default.removeItem(at: root)
    }

    let scanner = SubtitleFileScanner()
    let scanned = try scanner.scanSubtitleFilesSafely(in: root)
    #expect(scanned.map(\.lastPathComponent) == ["Visible.srt"])
}

@Test
func localVolumeIdentityValidationDetectsDisconnectMountShellUUIDMismatchAndLegacyVolumes() throws {
    let externalExpected = LocalVolumeIdentity(
        mountPoint: "/Volumes/MediaDisk",
        fileSystemType: "apfs",
        volumeUUID: "UUID-1111"
    )
    let hostDiskShell = LocalVolumeIdentity(
        mountPoint: "/",
        fileSystemType: "apfs",
        volumeUUID: "UUID-HOST"
    )
    let differentUSBAtSameMount = LocalVolumeIdentity(
        mountPoint: "/Volumes/MediaDisk",
        fileSystemType: "apfs",
        volumeUUID: "UUID-2222"
    )
    let targetFolder = URL(fileURLWithPath: "/Volumes/MediaDisk/Anime")

    // Dropped to host disk empty shell -> volumeDisconnected
    let shellScanner = SubtitleFileScanner(volumeProbe: { _ in hostDiskShell })
    #expect(throws: SubtitleFileScanningError.volumeDisconnected(targetFolder.path)) {
        _ = try shellScanner.validateLocalVolumeOnline(for: targetFolder, expectedVolume: externalExpected)
    }

    // Different local disk UUID mounted on same mountpoint -> volumeDisconnected
    let swappedScanner = SubtitleFileScanner(volumeProbe: { _ in differentUSBAtSameMount })
    #expect(throws: SubtitleFileScanningError.volumeDisconnected(targetFolder.path)) {
        _ = try swappedScanner.validateLocalVolumeOnline(for: targetFolder, expectedVolume: externalExpected)
    }

    // Non-local network mount (smbfs/nfs) has nil volumeUUID and matches across reconnect
    let smbExpected = LocalVolumeIdentity(mountPoint: "/mnt/custom-nas", fileSystemType: "smbfs", volumeUUID: nil)
    let smbReconnected = LocalVolumeIdentity(mountPoint: "/mnt/custom-nas", fileSystemType: "smbfs", volumeUUID: nil)
    #expect(smbExpected.matches(smbReconnected))

    // Custom mount path outside /Volumes is protected by expectedVolume without path-prefix special-casing
    let customMountFolder = URL(fileURLWithPath: "/mnt/custom-nas/Anime")
    let customShellScanner = SubtitleFileScanner(volumeProbe: { _ in hostDiskShell })
    #expect(throws: SubtitleFileScanningError.volumeDisconnected(customMountFolder.path)) {
        _ = try customShellScanner.validateLocalVolumeOnline(for: customMountFolder, expectedVolume: smbExpected)
    }

    // POSIX EIO maps to blocking diskIOError
    let ioError = NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
    #expect(
        SubtitleFileScanner.blockingError(from: ioError, path: "/disk/file")
            == .diskIOError("/disk/file")
    )
    let noPermError = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
    #expect(SubtitleFileScanner.blockingError(from: noPermError, path: "/disk/file") == nil)
}
