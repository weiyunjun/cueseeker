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

@Test
func indexReadWatchdogTimesOutIdleIOButResetsOnProgressPausesInComputeAndDetachesOnCancel() async throws {
    let localFolder = URL(fileURLWithPath: "/tmp/WatchdogTest")

    // 1. Idle active IO times out promptly and detaches without waiting for late blocked syscall.
    let timeoutWatchdog = IndexReadWatchdog(folder: localFolder, idleTimeoutSeconds: 0.15)
    timeoutWatchdog.start()
    defer { timeoutWatchdog.stop() }
    let releaseStuck = DispatchSemaphore(value: 0)
    let timeoutStart = Date()
    do {
        _ = try await timeoutWatchdog.runDetached {
            IndexReadWatchdog.withActiveIO {
                _ = releaseStuck.wait(timeout: .now() + 2.0)
            }
            return 1
        }
        Issue.record("Expected idleReadTimeout")
    } catch let error as IndexIOError {
        #expect(error == .idleReadTimeout(isRemote: false, protocolKind: nil))
        #expect(Date().timeIntervalSince(timeoutStart) < 1.0)
    }
    releaseStuck.signal()

    // 2. Progress ticks reset rolling timer and local compute pauses timeout.
    let rollingWatchdog = IndexReadWatchdog(folder: localFolder, idleTimeoutSeconds: 0.15)
    rollingWatchdog.start()
    defer { rollingWatchdog.stop() }
    let result = try await rollingWatchdog.runDetached {
        IndexReadWatchdog.withActiveIO {
            for _ in 0..<4 {
                Thread.sleep(forTimeInterval: 0.06)
                IndexReadWatchdog.reportCurrentIOProgress()
            }
            IndexReadWatchdog.withLocalCompute {
                Thread.sleep(forTimeInterval: 0.25)
            }
        }
        return 42
    }
    #expect(result == 42)

    // 3. Cancellation immediately detaches blocked syscall (< 0.5s).
    let cancelWatchdog = IndexReadWatchdog(folder: localFolder, idleTimeoutSeconds: 15.0)
    cancelWatchdog.start()
    defer { cancelWatchdog.stop() }
    let releaseCancelled = DispatchSemaphore(value: 0)
    let (startedStream, startedCont) = AsyncStream<Void>.makeStream()
    let task = Task {
        try await cancelWatchdog.runDetached {
            startedCont.yield(); startedCont.finish()
            IndexReadWatchdog.withActiveIO {
                _ = releaseCancelled.wait(timeout: .now() + 5.0)
            }
            return 7
        }
    }
    for await _ in startedStream { break }
    let cancelStart = Date()
    task.cancel()
    do {
        _ = try await task.value
        Issue.record("Expected CancellationError")
    } catch is CancellationError {
        #expect(Date().timeIntervalSince(cancelStart) < 0.5)
    }
    releaseCancelled.signal()
}

@Test
func scannerReportsRealTimeFolderCountsAndChunkedReadMatchesContents() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerScannerCountTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let subA = root.appendingPathComponent("Season 1", isDirectory: true)
    let subB = root.appendingPathComponent("Season 2", isDirectory: true)
    try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)
    let subtitle = subA.appendingPathComponent("EP01.srt")
    let expectedText = String(repeating: "1\n00:00:01,000 --> 00:00:02,000\nChunked read check\n\n", count: 2_500)
    try expectedText.write(to: subtitle, atomically: true, encoding: .utf8)

    var counts: [Int] = []
    let output = try SubtitleFileScanner().scanSubtitleFilesWithVolume(in: root) { count in
        counts.append(count)
    }
    #expect(counts == [1, 2, 3])
    #expect(output.subtitleFiles.count == 1)

    let chunked = try SubtitleFileScanner.readLocalFileDataChunked(from: subtitle)
    #expect(chunked == Data(expectedText.utf8))
}
