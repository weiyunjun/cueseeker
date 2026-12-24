import CNativePlayback
@testable import CueSeekerPlayback
import Foundation
import Testing

@Test
@MainActor
func nativePlaybackUsesCommonTimelineWhenVideoTrackStartsAfterAudio() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping media timeline regression test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("late-video-start.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=duration=2.5:size=160x90:rate=24",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:duration=5",
            "-filter_complex",
            "[0:v]setpts=PTS+2/TB[v]",
            "-map",
            "[v]",
            "-map",
            "1:a",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-g",
            "12",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-y",
            mediaURL.path
        ]
    )

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    player.decodeMode = SFXNativePlaybackDecodeMode(rawValue: 1)!
    defer {
        player.stop()
    }

    try player.openPath(mediaURL.path, startMilliseconds: 3_000)
    try player.setPaused(false)

    let producedFrame = await waitUntil(timeoutSeconds: 4) {
        player.nativePresentedVideoFrameCount > 0
            && player.nativeLastSubmittedVideoFrameMilliseconds >= 0
    }

    #expect(producedFrame)
    #expect(player.nativeLastSubmittedVideoFrameMilliseconds >= 3_000)
    #expect(player.nativeLastSubmittedVideoFrameMilliseconds < 4_500)
}

@Test
@MainActor
func nativePlaybackNotifiesNaturalCompletionAfterAudioDrain() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping native completion regression test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("natural-completion.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=duration=1:size=160x90:rate=24",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:duration=1",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-shortest",
            "-y",
            mediaURL.path
        ]
    )

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    let delegate = NativePlaybackCompletionDelegate()
    player.delegate = delegate
    player.decodeMode = SFXNativePlaybackDecodeMode(rawValue: 1)!
    defer {
        player.stop()
    }

    try player.openPath(mediaURL.path, startMilliseconds: 0)
    try player.setPaused(false)

    let completed = await waitUntil(timeoutSeconds: 5) {
        delegate.completionCount == 1
    }

    #expect(completed)
    #expect(delegate.audioOutputWasDrained)
    #expect(delegate.wasPlayingBeforeCompletion)
    #expect(!player.isPlaying)
    #expect(player.duration > 0)
    #expect(player.currentTime >= player.duration)
    #expect(delegate.lastUpdatedTime >= player.duration)
    #expect(!delegate.hasFailures)

    player.stop()

    let playbackPlayer = PlaybackPlayer()
    playbackPlayer.setVolume(0)
    playbackPlayer.decodeMode = .software
    let playbackDelegate = PlaybackNaturalCompletionDelegate()
    playbackPlayer.delegate = playbackDelegate
    defer {
        try? playbackPlayer.stop()
    }
    _ = try playbackPlayer.open(
        PlaybackRequest(
            videoURL: mediaURL,
            startMilliseconds: 0
        )
    )
    try playbackPlayer.setPaused(false)

    let wrapperCompleted = await waitUntil(timeoutSeconds: 5) {
        playbackDelegate.completionCount == 1
    }

    #expect(wrapperCompleted)
    #expect(playbackPlayer.currentVideoURL == nil)
    #expect(playbackDelegate.pausedStatesAtFinish == [false])
    #expect(!playbackDelegate.hasFailures)

    _ = try playbackPlayer.seek(toMilliseconds: 0, pauseAfterFirstFrame: false)
    #expect(playbackPlayer.currentVideoURL == mediaURL.standardizedMediaURL)

    let wrapperReplayedToCompletion = await waitUntil(timeoutSeconds: 5) {
        playbackDelegate.completionCount == 2
    }
    #expect(wrapperReplayedToCompletion)
    #expect(playbackDelegate.pausedStatesAtFinish == [false, false])
    #expect(!playbackDelegate.hasFailures)
}

@Test
@MainActor
func nativeAutoStopKeepsSessionAliveAndResumesFromBoundary() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping native auto-stop regression test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("auto-stop-resume.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=duration=4:size=160x90:rate=24",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:duration=4",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-g",
            "12",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-shortest",
            "-y",
            mediaURL.path
        ]
    )

    let boundaryMilliseconds = 1_500
    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    let delegate = NativeAutoStopDelegate()
    player.delegate = delegate
    player.decodeMode = SFXNativePlaybackDecodeMode(rawValue: 1)!
    defer {
        player.stop()
    }

    try player.openPath(
        mediaURL.path,
        startMilliseconds: 0,
        autoStopAtMilliseconds: boundaryMilliseconds
    )
    try player.setPaused(false)

    let reachedBoundary = await waitUntil(timeoutSeconds: 5) {
        delegate.reachedBoundaryMilliseconds == boundaryMilliseconds
    }
    #expect(reachedBoundary)
    #expect(!player.isPlaying)
    #expect(delegate.naturalCompletionCount == 0)
    #expect(player.nativeLastSubmittedVideoFrameMilliseconds < boundaryMilliseconds)
    let openCountAtBoundary = player.nativeSessionOpenCount
    let seekCountAtBoundary = player.nativeInSessionSeekCount

    try player.seek(toMilliseconds: boundaryMilliseconds)
    try player.setPaused(false)

    let resumedPastBoundary = await waitUntil(timeoutSeconds: 5) {
        player.nativeLastSubmittedVideoFrameMilliseconds >= boundaryMilliseconds
    }
    #expect(resumedPastBoundary)
    #expect(player.nativeSessionOpenCount == openCountAtBoundary)
    #expect(player.nativeInSessionSeekCount == seekCountAtBoundary + 1)
}

@Test
@MainActor
func playbackPlayerKeepsAutoPauseBoundaryAcrossUserSeeks() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping Auto Pause seek regression test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("auto-pause-seek.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=duration=4:size=160x90:rate=24",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:duration=4",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-g",
            "12",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-shortest",
            "-y",
            mediaURL.path
        ]
    )

    let staleBoundaryMilliseconds = 1_000
    let boundaryMilliseconds = 1_500
    let player = PlaybackPlayer()
    player.setVolume(0)
    let delegate = PlaybackPlayerAutoPauseDelegate()
    player.delegate = delegate
    defer {
        try? player.stop()
    }

    _ = try player.open(PlaybackRequest(
        videoURL: mediaURL,
        startMilliseconds: 0,
        autoStopAtMilliseconds: staleBoundaryMilliseconds
    ))
    player.setAutoPauseBoundary(PlaybackAutoStopBoundary(
        startMilliseconds: 500,
        endMilliseconds: boundaryMilliseconds
    ))
    _ = try player.seek(toMilliseconds: 500)
    try player.setPaused(false)

    let reachedFirstPass = await waitUntil(timeoutSeconds: 5) {
        delegate.boundaryEventCount == 1
    }
    #expect(reachedFirstPass)
    #expect(delegate.lastBoundaryMilliseconds == boundaryMilliseconds)

    _ = try player.seek(toMilliseconds: 2_500, pauseAfterFirstFrame: true)
    try player.setPaused(false)
    try? await Task.sleep(nanoseconds: 250_000_000)
    #expect(delegate.boundaryEventCount == 1)

    _ = try player.seek(toMilliseconds: 500, pauseAfterFirstFrame: true)
    try? await Task.sleep(nanoseconds: 250_000_000)
    #expect(delegate.boundaryEventCount == 1)
    try player.setPaused(false)

    let reachedSecondPass = await waitUntil(timeoutSeconds: 5) {
        delegate.boundaryEventCount == 2
    }
    #expect(reachedSecondPass)

    let rejectedBoundary = PlaybackAutoStopBoundary(
        startMilliseconds: 500,
        endMilliseconds: 2_500
    )
    player.setAutoPauseBoundary(rejectedBoundary)
    _ = try player.seek(to: rejectedBoundary)
    player.setAutoPauseBoundary(nil)
    try player.setPaused(false)

    let continuedPastRejectedBoundary = await waitUntil(timeoutSeconds: 5) {
        delegate.lastPlaybackMilliseconds >= 3_000
    }
    #expect(continuedPastRejectedBoundary)
    #expect(delegate.boundaryEventCount == 2)
    #expect(!delegate.isPaused)
}

@Test
@MainActor
func playbackPlayerSupportsLiveMidCueAutoPauseArmAndDisarmAcrossAudioReadAhead() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping live mid-cue Auto Pause regression test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("live-auto-pause.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=duration=5:size=160x90:rate=24",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:duration=5",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-g",
            "12",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-shortest",
            "-y",
            mediaURL.path
        ]
    )

    let player = PlaybackPlayer()
    player.setVolume(0)
    let delegate = PlaybackPlayerAutoPauseDelegate()
    player.delegate = delegate
    defer {
        try? player.stop()
    }

    // 1. Open with Auto Pause OFF, wait until audio read-ahead (1.5s) has already scheduled
    //    past 1_400ms while playback clock is around 800-1_100ms, then arm Auto Pause live.
    _ = try player.open(PlaybackRequest(
        videoURL: mediaURL,
        startMilliseconds: 0,
        autoStopAtMilliseconds: nil
    ))
    try player.setPaused(false)

    let reachedMidCueBeforeLateArm = await waitUntil(timeoutSeconds: 5) {
        delegate.lastPlaybackMilliseconds >= 700
    }
    #expect(reachedMidCueBeforeLateArm)

    let lateArmBoundary = PlaybackAutoStopBoundary(
        startMilliseconds: 0,
        endMilliseconds: 1_400
    )
    let armedLate = player.setAutoPauseBoundary(lateArmBoundary, armActiveSession: true)
    #expect(armedLate)

    let pausedAtLateArmBoundary = await waitUntil(timeoutSeconds: 5) {
        delegate.boundaryEventCount == 1
    }
    #expect(pausedAtLateArmBoundary)
    #expect(delegate.lastBoundaryMilliseconds == 1_400)
    #expect(delegate.isPaused)

    // 2. Resuming after Auto Pause disabled while paused at boundary still resumes smoothly.
    player.setAutoPauseBoundary(nil)
    try player.setPaused(false)
    let resumedPastFirstBoundary = await waitUntil(timeoutSeconds: 5) {
        delegate.lastPlaybackMilliseconds >= 1_800
    }
    #expect(resumedPastFirstBoundary)

    // 3. Arming a boundary that playback has already passed returns false and does not pause.
    let pastBoundary = PlaybackAutoStopBoundary(
        startMilliseconds: 0,
        endMilliseconds: 1_400
    )
    #expect(!player.setAutoPauseBoundary(pastBoundary, armActiveSession: true))
    try? await Task.sleep(nanoseconds: 200_000_000)
    #expect(delegate.boundaryEventCount == 1)
    #expect(!delegate.isPaused)

    // 4. Seek with Auto Pause ON at 3_000ms, let audio read-ahead schedule up to 3_000ms,
    //    then disable Auto Pause live at ~2_200ms and confirm smooth playback past 3_400ms.
    let cancelBoundary = PlaybackAutoStopBoundary(
        startMilliseconds: 1_800,
        endMilliseconds: 3_000
    )
    player.setAutoPauseBoundary(cancelBoundary)
    _ = try player.seek(to: cancelBoundary)
    try player.setPaused(false)

    let approachedCancelBoundary = await waitUntil(timeoutSeconds: 5) {
        delegate.lastPlaybackMilliseconds >= 2_200
    }
    #expect(approachedCancelBoundary)

    player.setAutoPauseBoundary(nil)
    let continuedPastCancelledBoundary = await waitUntil(timeoutSeconds: 5) {
        delegate.lastPlaybackMilliseconds >= 3_400
    }
    #expect(continuedPastCancelledBoundary)
    #expect(delegate.boundaryEventCount == 1)
    #expect(!delegate.isPaused)
}

private final class NativeAutoStopDelegate: NSObject, SFXNativePlaybackPlayerDelegate {
    private let lock = NSLock()
    private var boundaryMilliseconds: Int?
    private var naturalCompletions = 0

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didUpdateTime time: Double,
        duration: Double,
        playing: Bool
    ) {}

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didFailWithMessage message: String
    ) {}

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didReachAutoStopBoundaryAtMilliseconds endMilliseconds: Int
    ) {
        lock.lock()
        boundaryMilliseconds = endMilliseconds
        lock.unlock()
    }

    func nativePlaybackPlayerDidFinishPlayback(
        _ player: SFXNativePlaybackPlayer
    ) {
        lock.lock()
        naturalCompletions += 1
        lock.unlock()
    }

    var reachedBoundaryMilliseconds: Int? {
        lock.lock()
        defer { lock.unlock() }
        return boundaryMilliseconds
    }

    var naturalCompletionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return naturalCompletions
    }
}

private final class NativePlaybackCompletionDelegate: NSObject, SFXNativePlaybackPlayerDelegate {
    private let lock = NSLock()
    private var completions = 0
    private var audioWasDrained = false
    private var latestTime: Double = 0
    private var latestPlaying = false
    private var playingAtCompletion = false
    private var failures: [String] = []

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didUpdateTime time: Double,
        duration: Double,
        playing: Bool
    ) {
        lock.lock()
        latestTime = time
        latestPlaying = playing
        lock.unlock()
    }

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didFailWithMessage message: String
    ) {
        lock.lock()
        failures.append(message)
        lock.unlock()
    }

    func nativePlaybackPlayerDidFinishPlayback(
        _ player: SFXNativePlaybackPlayer
    ) {
        lock.lock()
        completions += 1
        audioWasDrained = player.nativeAudioOutputDrained
        playingAtCompletion = latestPlaying
        lock.unlock()
    }

    var completionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return completions
    }

    var audioOutputWasDrained: Bool {
        lock.lock()
        defer { lock.unlock() }
        return audioWasDrained
    }

    var wasPlayingBeforeCompletion: Bool {
        lock.lock()
        defer { lock.unlock() }
        return playingAtCompletion
    }

    var lastUpdatedTime: Double {
        lock.lock()
        defer { lock.unlock() }
        return latestTime
    }

    var hasFailures: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !failures.isEmpty
    }
}

private final class PlaybackPlayerAutoPauseDelegate: PlaybackPlayerDelegate {
    private let lock = NSLock()
    private var boundaryEvents = 0
    private var lastBoundary: Int?
    private var playbackMilliseconds = 0
    private var paused = true

    func player(_ player: PlaybackPlayer, didUpdateTimePosition seconds: Double) {
        lock.lock()
        playbackMilliseconds = max(0, Int((seconds * 1_000).rounded(.down)))
        lock.unlock()
    }

    func player(_ player: PlaybackPlayer, didUpdatePaused isPaused: Bool) {
        lock.lock()
        paused = isPaused
        lock.unlock()
    }

    func player(_ player: PlaybackPlayer, didFailWithMessage message: String) {}

    func player(
        _ player: PlaybackPlayer,
        didReachAutoStopBoundaryAtMilliseconds endMilliseconds: Int
    ) {
        lock.lock()
        boundaryEvents += 1
        lastBoundary = endMilliseconds
        lock.unlock()
    }

    var boundaryEventCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return boundaryEvents
    }

    var lastBoundaryMilliseconds: Int? {
        lock.lock()
        defer { lock.unlock() }
        return lastBoundary
    }

    var lastPlaybackMilliseconds: Int {
        lock.lock()
        defer { lock.unlock() }
        return playbackMilliseconds
    }

    var isPaused: Bool {
        lock.lock()
        defer { lock.unlock() }
        return paused
    }
}

private final class PlaybackNaturalCompletionDelegate: PlaybackPlayerDelegate {
    private let lock = NSLock()
    private var completions = 0
    private var paused = true
    private var pausedAtFinish: [Bool] = []
    private var failures: [String] = []

    func player(_ player: PlaybackPlayer, didUpdatePaused isPaused: Bool) {
        lock.lock()
        paused = isPaused
        lock.unlock()
    }

    func player(_ player: PlaybackPlayer, didFailWithMessage message: String) {
        lock.lock()
        failures.append(message)
        lock.unlock()
    }

    func playerDidFinishPlayback(_ player: PlaybackPlayer) {
        lock.lock()
        completions += 1
        pausedAtFinish.append(paused)
        lock.unlock()
    }

    var completionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return completions
    }

    var pausedStatesAtFinish: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return pausedAtFinish
    }

    var hasFailures: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !failures.isEmpty
    }
}

private func executableURL(named name: String) -> URL? {
    let searchPaths = [
        "/opt/homebrew/bin/\(name)",
        "/usr/local/bin/\(name)",
        "/usr/bin/\(name)"
    ] + ProcessInfo.processInfo.environment["PATH", default: ""]
        .split(separator: ":")
        .map { "\($0)/\(name)" }

    return searchPaths
        .map(URL.init(fileURLWithPath:))
        .first { FileManager.default.isExecutableFile(atPath: $0.path) }
}

private func runProcess(_ executableURL: URL, arguments: [String]) throws {
    let process = Process()
    process.executableURL = executableURL
    process.arguments = arguments
    let errorPipe = Pipe()
    process.standardError = errorPipe

    try process.run()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let message = String(data: errorData, encoding: .utf8) ?? "unknown error"
        throw NSError(
            domain: "CueSeekerPlaybackTests.Process",
            code: Int(process.terminationStatus),
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

private func temporaryMediaTimelineTestDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerMediaTimelineTests-\(UUID().uuidString)", isDirectory: true)
}

@MainActor
private func waitUntil(timeoutSeconds: TimeInterval, condition: @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    while Date() < deadline {
        if condition() {
            return true
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
    }
    return condition()
}

@Test
@MainActor
func nativePlaybackOpensAndSwitchesAudioTracksCountedAmongAudioStreams() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping audio track test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("audio-tracks.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=6:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=6",
            "-f", "lavfi", "-i", "sine=frequency=880:duration=6",
            "-map", "0:v", "-map", "1:a", "-map", "2:a",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-ac:a:1", "2",
            "-metadata:s:a:0", "language=jpn",
            "-metadata:s:a:1", "language=eng",
            "-metadata:s:a:1", "title=Commentary",
            "-shortest", "-y", mediaURL.path
        ]
    )

    let metadata = try SFXMediaMetadataInspector.metadata(atMediaPath: mediaURL.path)
    #expect(metadata.audioTracks.map(\.language) == ["jpn", "eng"])
    #expect(metadata.audioTracks.map(\.title) == [nil, "Commentary"])
    #expect(metadata.audioTracks.map(\.codec) == ["aac", "aac"])
    #expect(metadata.audioTracks.map { $0.channels?.intValue } == [1, 2])

    // Hardware decode: a software session reopens itself once after its first
    // frame, which would drop the pause this test checks.
    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    player.decodeMode = SFXNativePlaybackDecodeMode(rawValue: 0)!
    defer {
        player.stop()
    }

    player.audioTrackIndex = 1
    try player.openPath(mediaURL.path, startMilliseconds: 0)
    let firstAudioTrackResolved = await waitUntil(timeoutSeconds: 4) {
        player.currentAudioTrackIndex == 1
    }
    #expect(firstAudioTrackResolved)
    #expect(player.currentAudioTrackIndex == 1)

    // A track the file does not have plays the first one.
    player.audioTrackIndex = 5
    try player.openPath(mediaURL.path, startMilliseconds: 0)
    let fallbackAudioTrackResolved = await waitUntil(timeoutSeconds: 4) {
        player.currentAudioTrackIndex == 0
    }
    #expect(fallbackAudioTrackResolved)
    #expect(player.currentAudioTrackIndex == 0)

    // Switching keeps the position and the pause.
    try player.seek(toMilliseconds: 2_000, pauseAfterFirstFrame: true)
    let pausedAtTarget = await waitUntil(timeoutSeconds: 5) {
        player.nativePresentedVideoFrameCount > 0
            && !player.isPlaying
            && abs(player.currentTime - 2) < 0.5
    }
    #expect(pausedAtTarget)

    try player.selectAudioTrackIndex(1)
    #expect(player.audioTrackIndex == 1)
    let switchedAudioTrackResolved = await waitUntil(timeoutSeconds: 4) {
        player.currentAudioTrackIndex == 1
    }
    #expect(switchedAudioTrackResolved)
    #expect(player.currentAudioTrackIndex == 1)
    try await Task.sleep(nanoseconds: 500_000_000)
    #expect(!player.isPlaying)
    #expect(abs(player.currentTime - 2) < 0.5)
}

@Test
@MainActor
func nativePlaybackOpensAndSeeksMatroskaWithAttachmentsChaptersAndTags() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping Matroska SeekHead/Cues regression test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let dummyFontURL = directory.appendingPathComponent("DummyFont.ttf")
    try Data(repeating: 0x42, count: 64 * 1024).write(to: dummyFontURL)

    let ffmetadataURL = directory.appendingPathComponent("chapters.txt")
    let ffmetadata = """
    ;FFMETADATA1
    title=Matroska SeekHead Test
    [CHAPTER]
    TIMEBASE=1/1000
    START=0
    END=3000
    title=Part A
    [CHAPTER]
    TIMEBASE=1/1000
    START=3000
    END=6000
    title=Part B
    """
    try ffmetadata.write(to: ffmetadataURL, atomically: true, encoding: .utf8)

    let mediaURL = directory.appendingPathComponent("seekhead-attachments-tags.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=6:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=6",
            "-i", ffmetadataURL.path,
            "-map_metadata", "2",
            "-map_chapters", "2",
            "-map", "0:v", "-map", "1:a",
            "-attach", dummyFontURL.path,
            "-metadata:s:t:0", "mimetype=application/x-truetype-font",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-shortest", "-y", mediaURL.path
        ]
    )

    let metadata = try SFXMediaMetadataInspector.metadata(atMediaPath: mediaURL.path)
    #expect(abs((metadata.durationSeconds?.doubleValue ?? 0) - 6.0) < 0.5)
    #expect(metadata.videoWidth?.intValue == 160)
    #expect(metadata.videoHeight?.intValue == 90)
    #expect(metadata.audioTracks.count == 1)

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    player.decodeMode = SFXNativePlaybackDecodeMode(rawValue: 0)!
    defer {
        player.stop()
    }

    try player.openPath(mediaURL.path, startMilliseconds: 2_500)
    try player.setPaused(false)

    let initialFramePresented = await waitUntil(timeoutSeconds: 4) {
        player.nativePresentedVideoFrameCount > 0
            && player.nativeLastSubmittedVideoFrameMilliseconds >= 2_400
    }
    #expect(initialFramePresented)

    try player.seek(toMilliseconds: 4_200, pauseAfterFirstFrame: true)
    let soughtFramePresented = await waitUntil(timeoutSeconds: 4) {
        !player.isPlaying
            && abs(player.currentTime - 4.2) < 0.5
    }
    #expect(soughtFramePresented)
}

@Test
func nativePlaybackHardwareDecodeFormatCheckMatrix() {
    for supportedHEVCFormat in [
        "yuv420p", "yuvj420p", "yuv420p10le",
        "yuv422p", "yuv422p10le",
        "yuv444p", "yuv444p10le"
    ] {
        #expect(
            PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "hevc",
                pixelFormat: supportedHEVCFormat
            ),
            "Expected HEVC \(supportedHEVCFormat) to be hardware decode supported"
        )
    }

    for unsupportedHEVCFormat in [
        "yuv420p12le", "yuv422p12le", "yuv444p12le",
        "gbrp", "gbrp10le", "gbrp12le",
        "gray", "gray10le"
    ] {
        #expect(
            !PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "hevc",
                pixelFormat: unsupportedHEVCFormat
            ),
            "Expected HEVC \(unsupportedHEVCFormat) to fall back to software decode"
        )
    }

    for supportedVP9Format in ["yuv420p", "yuv420p10le"] {
        #expect(
            PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "vp9",
                pixelFormat: supportedVP9Format
            ),
            "Expected VP9 \(supportedVP9Format) to be hardware decode supported"
        )
    }

    for unsupportedVP9Format in [
        "yuv420p12le",
        "yuv422p", "yuv422p10le", "yuv422p12le",
        "yuv444p", "yuv444p10le", "yuv444p12le",
        "gbrp"
    ] {
        #expect(
            !PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "vp9",
                pixelFormat: unsupportedVP9Format
            ),
            "Expected VP9 \(unsupportedVP9Format) to fall back to software decode"
        )
    }

    let deviceSupportsAV1 = PlaybackHardwareCapabilities.isHardwareDecodeSupported(forCodec: "av1")
    for supportedAV1Format in ["yuv420p", "yuv420p10le"] {
        #expect(
            PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "av1",
                pixelFormat: supportedAV1Format
            ) == deviceSupportsAV1
        )
    }
    for unsupportedAV1Format in [
        "yuv420p12le",
        "yuv422p", "yuv422p10le", "yuv422p12le",
        "yuv444p", "yuv444p10le", "yuv444p12le",
        "gbrp", "gray", "gray10le"
    ] {
        #expect(
            !PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "av1",
                pixelFormat: unsupportedAV1Format
            ),
            "Expected AV1 \(unsupportedAV1Format) to fall back to software decode even on M3/M4+"
        )
    }

    for supportedH264Format in ["yuv420p", "yuvj420p"] {
        #expect(
            PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "h264",
                pixelFormat: supportedH264Format
            )
        )
    }
    for unsupportedH264Format in [
        "yuv420p10le", "yuv420p12le",
        "yuv422p", "yuv422p10le",
        "yuv444p", "yuv444p10le",
        "gbrp"
    ] {
        #expect(
            !PlaybackHardwareCapabilities.isHardwareDecodeSupported(
                forCodec: "h264",
                pixelFormat: unsupportedH264Format
            ),
            "Expected H.264 \(unsupportedH264Format) to fall back to software decode"
        )
    }
}

@Test
@MainActor
func nativePlaybackFallsBackToSoftwareAndPresentsFramesForHEVC12BitAndVP9HighChroma() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping 12-bit/high-chroma hardware fallback test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let cases: [(name: String, videoArgs: [String])] = [
        (
            name: "hevc-12bit.mkv",
            videoArgs: ["-c:v", "libx265", "-x265-params", "log-level=none:keyint=12", "-pix_fmt", "yuv420p12le"]
        ),
        (
            name: "vp9-12bit.mkv",
            videoArgs: ["-c:v", "libvpx-vp9", "-g", "12", "-pix_fmt", "yuv420p12le"]
        ),
        (
            name: "vp9-444.mkv",
            videoArgs: ["-c:v", "libvpx-vp9", "-g", "12", "-pix_fmt", "yuv444p"]
        ),
        (
            name: "h264-10bit.mkv",
            videoArgs: ["-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p10le"]
        )
    ]

    for testCase in cases {
        let mediaURL = directory.appendingPathComponent(testCase.name)
        var arguments = [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=3:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=3"
        ]
        arguments.append(contentsOf: testCase.videoArgs)
        arguments.append(contentsOf: ["-c:a", "aac", "-shortest", "-y", mediaURL.path])
        try runProcess(ffmpegURL, arguments: arguments)

        let player = SFXNativePlaybackPlayer()
        player.volume = 0
        player.decodeMode = SFXNativePlaybackDecodeMode(rawValue: 0)! // Hardware
        defer {
            player.stop()
        }

        try player.openPath(mediaURL.path, startMilliseconds: 0)
        try player.setPaused(false)

        let initialPresented = await waitUntil(timeoutSeconds: 4) {
            player.nativePresentedVideoFrameCount > 0
                && player.nativeLastSubmittedVideoFrameMilliseconds >= 0
        }
        #expect(initialPresented, "Expected \(testCase.name) to present video frames after software fallback")
        #expect(!player.usingHardwareDecode, "Expected \(testCase.name) to fall back to software decode")

        try player.seek(toMilliseconds: 1_500, pauseAfterFirstFrame: true)
        let soughtPresented = await waitUntil(timeoutSeconds: 4) {
            !player.isPlaying
                && abs(player.currentTime - 1.5) < 0.5
        }
        #expect(soughtPresented, "Expected \(testCase.name) to seek and scrub normally after software fallback")
    }
}

@Test
@MainActor
func nativePlaybackExtractsKeyframeTimestampsAndScaledTimelineThumbnails() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping keyframe thumbnail test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("keyframe-thumbnail-4x3.mp4")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=duration=3.5:size=320x240:rate=24",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-g",
            "24",
            "-keyint_min",
            "24",
            "-sc_threshold",
            "0",
            "-pix_fmt",
            "yuv420p",
            "-y",
            mediaURL.path
        ]
    )

    let player = PlaybackPlayer()
    player.setVolume(0)
    defer {
        try? player.stop()
    }

    let request = try PlaybackRequest(
        videoURL: mediaURL,
        startMilliseconds: 0
    )
    _ = try player.open(request)

    let keyframesReady = await waitUntil(timeoutSeconds: 4) {
        player.keyframeTimestampMilliseconds(forTargetMilliseconds: 350) != nil
    }
    #expect(keyframesReady)

    let firstKeyframe = player.keyframeTimestampMilliseconds(forTargetMilliseconds: 350)
    let sameIntervalKeyframe = player.keyframeTimestampMilliseconds(forTargetMilliseconds: 850)
    let secondKeyframe = player.keyframeTimestampMilliseconds(forTargetMilliseconds: 1_450)
    let thirdKeyframe = player.keyframeTimestampMilliseconds(forTargetMilliseconds: 2_350)

    #expect(firstKeyframe == 0)
    #expect(sameIntervalKeyframe == firstKeyframe)
    #expect(secondKeyframe == 1_000)
    #expect(thirdKeyframe == 2_000)

    var firstDecodedImage: CGImage?
    var firstDecodedVideoSize: CGSize?
    player.requestTimelineThumbnail(
        atMilliseconds: 350,
        targetPixelWidth: 320
    ) { image, _, videoSize in
        firstDecodedImage = image
        firstDecodedVideoSize = videoSize
    }

    let gotFirstThumbnail = await waitUntil(timeoutSeconds: 4) {
        firstDecodedImage != nil
    }
    #expect(gotFirstThumbnail)
    #expect(firstDecodedImage?.width == 320)
    #expect(firstDecodedImage?.height == 240)
    #expect(firstDecodedVideoSize == CGSize(width: 320, height: 240))

    var secondDecodedImage: CGImage?
    var secondKeyframeMilliseconds = -1
    player.requestTimelineThumbnail(
        atMilliseconds: 2_350,
        targetPixelWidth: 160
    ) { image, keyframeMilliseconds, _ in
        secondDecodedImage = image
        secondKeyframeMilliseconds = keyframeMilliseconds
    }

    let gotSecondThumbnail = await waitUntil(timeoutSeconds: 4) {
        secondDecodedImage != nil
    }
    #expect(gotSecondThumbnail)
    #expect(secondDecodedImage?.width == 160)
    #expect(secondDecodedImage?.height == 120)
    #expect(abs(secondKeyframeMilliseconds - 2_000) <= 50)
}

@Test
@MainActor
func nativePlaybackAndImageSamplersApplyAnamorphicDisplayAspectRatioWhileMetadataPreservesStorageResolution() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping anamorphic aspect ratio test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let stretchURL = directory.appendingPathComponent("anamorphic-stretch-144x108-sar4x3.ts")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=2:size=144x108:rate=24,setsar=4/3",
            "-c:v", "mpeg2video",
            "-g", "12",
            "-pix_fmt", "yuv420p",
            "-y", stretchURL.path
        ]
    )

    let squeezeURL = directory.appendingPathComponent("anamorphic-squeeze-180x120-sar8x9.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=2:size=180x120:rate=24,setsar=8/9",
            "-c:v", "libx265",
            "-x265-params", "log-level=none:keyint=12",
            "-pix_fmt", "yuv420p",
            "-y", squeezeURL.path
        ]
    )

    // 1. Metadata inspection preserves storage resolution for File Detail
    let stretchMetadata = try SFXMediaMetadataInspector.metadata(atMediaPath: stretchURL.path)
    #expect(stretchMetadata.videoWidth?.intValue == 144)
    #expect(stretchMetadata.videoHeight?.intValue == 108)

    let squeezeMetadata = try SFXMediaMetadataInspector.metadata(atMediaPath: squeezeURL.path)
    #expect(squeezeMetadata.videoWidth?.intValue == 180)
    #expect(squeezeMetadata.videoHeight?.intValue == 120)

    // 2. Cover sampling scales to display aspect ratio
    let stretchCovers = try SFXMediaMetadataInspector.sampleCoverFrames(
        atMediaPath: stretchURL.path,
        httpHeaders: nil,
        timestampsMilliseconds: [500],
        scoringWidth: 64,
        scoringHeight: 36
    )
    #expect(stretchCovers.first?.cgImage.width == 192)
    #expect(stretchCovers.first?.cgImage.height == 108)

    let squeezeCovers = try SFXMediaMetadataInspector.sampleCoverFrames(
        atMediaPath: squeezeURL.path,
        httpHeaders: nil,
        timestampsMilliseconds: [500],
        scoringWidth: 64,
        scoringHeight: 48
    )
    #expect(squeezeCovers.first?.cgImage.width == 160)
    #expect(squeezeCovers.first?.cgImage.height == 120)

    // 3. Playback session (Software & Hardware), Current Frame Screenshot, and Scrub Thumbnail
    let player = PlaybackPlayer()
    player.setVolume(0)
    defer {
        try? player.stop()
    }

    _ = try player.open(PlaybackRequest(videoURL: stretchURL, startMilliseconds: 0))
    let stretchPresented = await waitUntil(timeoutSeconds: 4) {
        player.videoAspectRatio() != nil && player.captureScreenshotPresentation() != nil
    }
    #expect(stretchPresented)
    #expect(abs((player.videoAspectRatio() ?? 0) - (16.0 / 9.0)) < 0.01)

    let stretchPresentation = try #require(player.captureScreenshotPresentation())
    let stretchScreenshot = try PlaybackCurrentFrameScreenshotRenderer.render(stretchPresentation)
    #expect(stretchScreenshot.width == 192)
    #expect(stretchScreenshot.height == 108)

    var stretchThumb: CGImage?
    var stretchThumbVideoSize: CGSize?
    player.requestTimelineThumbnail(atMilliseconds: 500, targetPixelWidth: 160) { image, _, videoSize in
        stretchThumb = image
        stretchThumbVideoSize = videoSize
    }
    let gotStretchThumb = await waitUntil(timeoutSeconds: 4) { stretchThumb != nil }
    #expect(gotStretchThumb)
    #expect(stretchThumb?.width == 160)
    #expect(stretchThumb?.height == 90)
    #expect(stretchThumbVideoSize == CGSize(width: 192, height: 108))

    let squeezePlayer = PlaybackPlayer()
    squeezePlayer.setVolume(0)
    defer {
        try? squeezePlayer.stop()
    }
    _ = try squeezePlayer.open(PlaybackRequest(videoURL: squeezeURL, startMilliseconds: 0))
    let squeezePresented = await waitUntil(timeoutSeconds: 4) {
        squeezePlayer.videoAspectRatio() != nil && squeezePlayer.captureScreenshotPresentation() != nil
    }
    #expect(squeezePresented)
    #expect(abs((squeezePlayer.videoAspectRatio() ?? 0) - (4.0 / 3.0)) < 0.01)

    let squeezePresentation = try #require(squeezePlayer.captureScreenshotPresentation())
    let squeezeScreenshot = try PlaybackCurrentFrameScreenshotRenderer.render(squeezePresentation)
    #expect(squeezeScreenshot.width == 160)
    #expect(squeezeScreenshot.height == 120)

    var squeezeThumb: CGImage?
    var squeezeThumbVideoSize: CGSize?
    squeezePlayer.requestTimelineThumbnail(atMilliseconds: 500, targetPixelWidth: 160) { image, _, videoSize in
        squeezeThumb = image
        squeezeThumbVideoSize = videoSize
    }
    let gotSqueezeThumb = await waitUntil(timeoutSeconds: 4) { squeezeThumb != nil }
    #expect(gotSqueezeThumb)
    #expect(squeezeThumb?.width == 160)
    #expect(squeezeThumb?.height == 120)
    #expect(squeezeThumbVideoSize == CGSize(width: 160, height: 120))
}

@Test
@MainActor
func nativePlaybackCoversThumbnailsScreenshotsAndMetadataApplyRotationAndFlipMetadata() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping rotation/flip orientation test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    // Generate a 160x96 landscape source with distinct colored quadrants:
    // Top-left: Red, Top-right: Green, Bottom-left: Blue, Bottom-right: Yellow.
    // Encode with 90° clockwise display rotation (in FFmpeg CLI, -display_rotation:v:0 270
    // rotates the frame 90° clockwise on display, turning 160x96 into a 96x160 portrait video
    // with Blue at top-left and Red at top-right).
    let rotated90URL = directory.appendingPathComponent("rotated-90cw-160x96.mp4")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi",
            "-i", "color=c=red:s=80x48:d=1.5:r=12[tl];color=c=green:s=80x48:d=1.5:r=12[tr];color=c=blue:s=80x48:d=1.5:r=12[bl];color=c=yellow:s=80x48:d=1.5:r=12[br];[tl][tr]hstack[top];[bl][br]hstack[bottom];[top][bottom]vstack",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-y", rotated90URL.path
        ]
    )
    let rotated90TaggedURL = directory.appendingPathComponent("rotated-90cw-tagged.mp4")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-display_rotation:v:0", "270",
            "-i", rotated90URL.path,
            "-c", "copy",
            "-y", rotated90TaggedURL.path
        ]
    )

    // Also create a 180° rotated video (dimensions do not swap: 160x96 stays 160x96)
    let rotated180TaggedURL = directory.appendingPathComponent("rotated-180-tagged.mp4")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-display_rotation:v:0", "180",
            "-i", rotated90URL.path,
            "-c", "copy",
            "-y", rotated180TaggedURL.path
        ]
    )

    // 1. Metadata swaps dimensions for 90°/270°, preserves dimensions for 180°
    let metadata90 = try SFXMediaMetadataInspector.metadata(atMediaPath: rotated90TaggedURL.path)
    #expect(metadata90.videoWidth?.intValue == 96)
    #expect(metadata90.videoHeight?.intValue == 160)

    let metadata180 = try SFXMediaMetadataInspector.metadata(atMediaPath: rotated180TaggedURL.path)
    #expect(metadata180.videoWidth?.intValue == 160)
    #expect(metadata180.videoHeight?.intValue == 96)

    // 2. In-process cover sampling outputs upright 96x160 image
    let coverCandidates = try SFXMediaMetadataInspector.sampleCoverFrames(
        atMediaPath: rotated90TaggedURL.path,
        httpHeaders: nil,
        timestampsMilliseconds: [300],
        scoringWidth: 64,
        scoringHeight: 36
    )
    let coverImage = try #require(coverCandidates.first?.cgImage)
    #expect(coverImage.width == 96)
    #expect(coverImage.height == 160)
    #expect(dominantColorAt(image: coverImage, x: 16, y: 20) == .blue)
    #expect(dominantColorAt(image: coverImage, x: 80, y: 20) == .red)

    // 3. Hardware & Software playback, view transform, current frame screenshot, and scrub thumbnail
    for mode in [PlaybackDecodeMode.hardware, PlaybackDecodeMode.software] {
        let player = PlaybackPlayer()
        player.setVolume(0)
        player.decodeMode = mode
        player.renderView.frame = NSRect(x: 0, y: 0, width: 192, height: 320)
        player.renderView.layoutSubtreeIfNeeded()
        defer {
            try? player.stop()
        }

        _ = try player.open(PlaybackRequest(videoURL: rotated90TaggedURL, startMilliseconds: 0))
        let presented = await waitUntil(timeoutSeconds: 4) {
            player.videoAspectRatio() != nil && player.captureScreenshotPresentation() != nil
        }
        #expect(presented)
        #expect(abs((player.videoAspectRatio() ?? 0) - (96.0 / 160.0)) < 0.02)

        player.renderView.layoutSubtreeIfNeeded()
        let nativeView = try #require(player.renderView.subviews.first)
        let displayLayer = try #require(nativeView.layer?.sublayers?.first)
        let displayLayerBounds = displayLayer.bounds
        let displayLayerFrame = displayLayer.frame
        // After a 90° transform inside a 192x320 portrait view, the layer's bounds are swapped (320x192) while its frame in superlayer matches 192x320
        #expect(abs(displayLayerFrame.width - 192.0) < 1.5)
        #expect(abs(displayLayerFrame.height - 320.0) < 1.5)
        #expect(abs(displayLayerBounds.width - 320.0) < 1.5)
        #expect(abs(displayLayerBounds.height - 192.0) < 1.5)

        let presentation = try #require(player.captureScreenshotPresentation())
        let screenshot = try PlaybackCurrentFrameScreenshotRenderer.render(presentation)
        #expect(screenshot.width == 96)
        #expect(screenshot.height == 160)
        #expect(dominantColorAt(image: screenshot, x: 16, y: 20) == .blue)
        #expect(dominantColorAt(image: screenshot, x: 80, y: 20) == .red)

        var scrubThumb: CGImage?
        var scrubVideoSize: CGSize?
        player.requestTimelineThumbnail(atMilliseconds: 300, targetPixelWidth: 96) { image, _, videoSize in
            scrubThumb = image
            scrubVideoSize = videoSize
        }
        let gotScrubThumb = await waitUntil(timeoutSeconds: 4) { scrubThumb != nil }
        #expect(gotScrubThumb)
        let unwrappedThumb = try #require(scrubThumb)
        #expect(unwrappedThumb.width == 96)
        #expect(unwrappedThumb.height == 160)
        #expect(scrubVideoSize == CGSize(width: 96, height: 160))
        #expect(dominantColorAt(image: unwrappedThumb, x: 16, y: 20) == .blue)
        #expect(dominantColorAt(image: unwrappedThumb, x: 80, y: 20) == .red)
    }
}

@Test
@MainActor
func nativeRapidConsecutiveInSessionSeeksCoalesceToFinalTargetWithoutBlocking() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping rapid in-session seek coalescing test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("rapid-coalesced-seek.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "color=c=black:s=64x64:r=25:d=8",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:duration=8",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-g",
            "10",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-shortest",
            "-y",
            mediaURL.path
        ]
    )

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    let delegate = NativePlaybackCompletionDelegate()
    player.delegate = delegate
    defer {
        player.stop()
    }

    try player.openPath(mediaURL.path, startMilliseconds: 0)
    try player.setPaused(false)

    let started = await waitUntil(timeoutSeconds: 5) {
        player.nativePresentedVideoFrameCount > 0
    }
    #expect(started)

    let openCountBefore = player.nativeSessionOpenCount
    let seekTargets = [800, 1_600, 2_400, 3_200, 4_000, 4_800, 5_600]
    let burstStart = CACurrentMediaTime()
    for target in seekTargets {
        try player.seek(toMilliseconds: target)
    }
    let burstElapsedMilliseconds = (CACurrentMediaTime() - burstStart) * 1_000.0

    #expect(burstElapsedMilliseconds < 100.0)
    #expect(abs(player.currentTime - 5.6) < 0.05)

    let reachedFinalTarget = await waitUntil(timeoutSeconds: 5) {
        player.currentTime >= 5.5 && player.nativePresentedVideoFrameCount > 1
    }
    #expect(reachedFinalTarget)
    #expect(player.nativeSessionOpenCount == openCountBefore)
    #expect(!delegate.hasFailures)
}

private enum QuadrantColor {
    case red
    case green
    case blue
    case yellow
    case other
}

private func dominantColorAt(image: CGImage, x: Int, y: Int) -> QuadrantColor {
    let bytesPerRow = image.width * 4
    var bytes = [UInt8](repeating: 0, count: bytesPerRow * image.height)
    guard let context = CGContext(
        data: &bytes,
        width: image.width,
        height: image.height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.byteOrder32Big.rawValue
        ).rawValue
    ) else {
        return .other
    }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let offset = y * bytesPerRow + x * 4
    let r = Int(bytes[offset])
    let g = Int(bytes[offset + 1])
    let b = Int(bytes[offset + 2])
    if r > 150 && g > 150 && b < 100 {
        return .yellow
    }
    if r > 150 && g < 100 && b < 100 {
        return .red
    }
    if g > 130 && r < 100 && b < 100 {
        return .green
    }
    if b > 150 && r < 100 && g < 100 {
        return .blue
    }
    return .other
}

@Test
@MainActor
func nativePlaybackAlignsClockWhenFirstVideoKeyframeStartsAfterAudioAndWhenMediaStartsLate() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping initial clock alignment test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    // Case 1: Audio starts at 0.0s while first video keyframe is at ~1.2s
    let lateKeyframeURL = directory.appendingPathComponent("audio-before-first-video-keyframe.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=2.5:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=3.7",
            "-filter_complex", "[0:v]setpts=PTS+1.2/TB[v]",
            "-map", "[v]", "-map", "1:a",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-y", lateKeyframeURL.path
        ]
    )

    do {
        let player = SFXNativePlaybackPlayer()
        player.volume = 0
        let delegate = NativePlaybackCompletionDelegate()
        player.delegate = delegate
        defer { player.stop() }

        try player.openPath(lateKeyframeURL.path, startMilliseconds: 0)
        try player.setPaused(false)

        let alignedAndAdvanced = await waitUntil(timeoutSeconds: 3.5) {
            player.nativePresentedVideoFrameCount >= 8
                && player.nativeAudioPlayedBackBufferCount > 0
                && player.nativeLastScheduledAudioStartMilliseconds >= 1_000
        }
        #expect(alignedAndAdvanced)
        #expect(player.nativeLastScheduledAudioStartMilliseconds >= 1_000)
        #expect(!delegate.hasFailures)
    }

    // Case 2: 0-based Matroska container where both video and audio start at 10.0s (duration ~13.0s)
    let delayedPositiveContentURL = directory.appendingPathComponent("positive-content-at-10s.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=3.0:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=3.0",
            "-filter_complex", "[0:v]setpts=PTS+10/TB[v];[1:a]asetpts=PTS+10/TB[a]",
            "-map", "[v]", "-map", "[a]",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-y", delayedPositiveContentURL.path
        ]
    )

    do {
        let player = SFXNativePlaybackPlayer()
        player.volume = 0
        let delegate = NativePlaybackCompletionDelegate()
        player.delegate = delegate
        defer { player.stop() }

        try player.openPath(delayedPositiveContentURL.path, startMilliseconds: 0)
        try player.setPaused(false)

        let startedAt10s = await waitUntil(timeoutSeconds: 3.5) {
            player.nativePresentedVideoFrameCount >= 5
                && player.currentTime >= 10.0
                && player.nativeAudioPlayedBackBufferCount > 0
        }
        #expect(startedAt10s)
        #expect(abs(player.duration - 13.0) < 0.6)

        // Seeking into the 0..10s lead-in gap immediately advances to ~10.0s
        try player.seek(toMilliseconds: 4_000, pauseAfterFirstFrame: false)
        let soughtIntoGap = await waitUntil(timeoutSeconds: 3.5) {
            player.currentTime >= 10.0 && player.nativePresentedVideoFrameCount >= 8
        }
        #expect(soughtIntoGap)

        // Seeking into the final 10..13s tail decodes and plays normally without hanging
        try player.seek(toMilliseconds: 11_500, pauseAfterFirstFrame: false)
        let soughtTail = await waitUntil(timeoutSeconds: 3.5) {
            player.currentTime >= 11.4 && player.nativeLastSubmittedVideoFrameMilliseconds >= 11_300
        }
        #expect(soughtTail)
        #expect(!delegate.hasFailures)
    }
}

@Test
@MainActor
func nativePlaybackRecalibratesClockAcrossMidStreamTimestampWrapAroundAndForwardJump() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping mid-stream timestamp discontinuity test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let partAURL = directory.appendingPathComponent("part-a.ts")
    let partBWrapURL = directory.appendingPathComponent("part-b-wrap.ts")
    let partBJumpURL = directory.appendingPathComponent("part-b-jump600.ts")

    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=2.0:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2.0",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-output_ts_offset", "0",
            "-f", "mpegts", "-y", partAURL.path
        ]
    )
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=2.0:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=660:duration=2.0",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-output_ts_offset", "0",
            "-f", "mpegts", "-y", partBWrapURL.path
        ]
    )
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=2.0:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=880:duration=2.0",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-output_ts_offset", "600",
            "-f", "mpegts", "-y", partBJumpURL.path
        ]
    )

    let partAData = try Data(contentsOf: partAURL)
    let partBWrapData = try Data(contentsOf: partBWrapURL)
    let partBJumpData = try Data(contentsOf: partBJumpURL)

    // Case 1: Timestamp wrap-around (2.0s -> 0.0s) after opening/seeking at 0.8s
    let wrapURL = directory.appendingPathComponent("wrap-around.ts")
    var wrapData = Data()
    wrapData.append(partAData)
    wrapData.append(partBWrapData)
    try wrapData.write(to: wrapURL)

    do {
        let player = SFXNativePlaybackPlayer()
        player.volume = 0
        let delegate = NativePlaybackCompletionDelegate()
        player.delegate = delegate
        defer { player.stop() }

        try player.openPath(wrapURL.path, startMilliseconds: 800)
        try player.setPaused(false)

        let reachedBeforeWrap = await waitUntil(timeoutSeconds: 3.0) {
            player.currentTime >= 1.3 && player.nativePresentedVideoFrameCount >= 5
        }
        #expect(reachedBeforeWrap)

        let wrappedAndContinued = await waitUntil(timeoutSeconds: 4.0) {
            player.nativePresentedVideoFrameCount >= 40
        }
        #expect(wrappedAndContinued)
        #expect(!delegate.hasFailures)
    }

    // Case 2: +600s forward timestamp jump (2.0s -> 600.0s)
    let jumpURL = directory.appendingPathComponent("forward-jump-600s.ts")
    var jumpData = Data()
    jumpData.append(partAData)
    jumpData.append(partBJumpData)
    try jumpData.write(to: jumpURL)

    do {
        let player = SFXNativePlaybackPlayer()
        player.volume = 0
        let delegate = NativePlaybackCompletionDelegate()
        player.delegate = delegate
        defer { player.stop() }

        try player.openPath(jumpURL.path, startMilliseconds: 0)
        try player.setPaused(false)

        let jumpedAndContinued = await waitUntil(timeoutSeconds: 4.5) {
            player.currentTime >= 598.0 && player.nativePresentedVideoFrameCount >= 50
        }
        #expect(jumpedAndContinued)
        #expect(!delegate.hasFailures)
    }
}

@Test
@MainActor
func nativePlaybackRetainsHardwareDecodeAcrossOpenAndSeekOnMPEGTSWithLeadingNonKeyframes() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping MPEG-TS hardware decode retention test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let m2tsURL = directory.appendingPathComponent("bluray-offset.m2ts")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=6.0:size=320x180:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=6.0",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "24", "-bf", "2", "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-output_ts_offset", "4200",
            "-f", "mpegts", "-y", m2tsURL.path
        ]
    )

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    player.decodeMode = .hardware
    defer { player.stop() }

    try player.openPath(m2tsURL.path, startMilliseconds: 0)
    try player.setPaused(false)

    let openedInHardware = await waitUntil(timeoutSeconds: 3.0) {
        player.nativePresentedVideoFrameCount > 0 && player.usingHardwareDecode
    }
    #expect(openedInHardware)
    #expect(player.usingHardwareDecode)

    for seekTargetMs in [1_500, 3_500] {
        let framesBeforeSeek = player.nativePresentedVideoFrameCount
        try player.seek(toMilliseconds: seekTargetMs, pauseAfterFirstFrame: false)
        let presentedAfterSeek = await waitUntil(timeoutSeconds: 3.0) {
            player.nativePresentedVideoFrameCount > framesBeforeSeek
        }
        #expect(presentedAfterSeek)
        #expect(player.usingHardwareDecode)
    }
}

@Test
@MainActor
func nativePlaybackResamplesAndPlaysPCM24AudioWithUnspecifiedChannelLayout() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping pcm_s24le playback test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let pcm24URL = directory.appendingPathComponent("pcm24-unspec-layout.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=2.5:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2.5",
            "-filter_complex", "[1:a]pan=2c|c0=c0|c1=c0[a]",
            "-map", "0:v", "-map", "[a]",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-c:a", "pcm_s24le",
            "-y", pcm24URL.path
        ]
    )

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    let delegate = NativePlaybackCompletionDelegate()
    player.delegate = delegate
    defer { player.stop() }

    try player.openPath(pcm24URL.path, startMilliseconds: 0)
    try player.setPaused(false)

    let audioScheduledAndPlayed = await waitUntil(timeoutSeconds: 3.5) {
        player.nativePresentedVideoFrameCount > 0
            && player.nativeAudioPlayedBackBufferCount > 0
            && player.nativeLastScheduledAudioEndMilliseconds > 0
    }
    #expect(audioScheduledAndPlayed)
    #expect(!delegate.hasFailures)
}

@Test
@MainActor
func nativePlaybackDecodesTimelineThumbnailsForRealVideoAndIncompleteKeyframeIndexMPEGTS() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping MPEG-TS & RealVideo scrub thumbnail test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    // 1. MPEG-TS with incomplete header keyframe index table
    let tsURL = directory.appendingPathComponent("unindexed-scrub.ts")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=8.0:size=160x90:rate=24",
            "-c:v", "libx264", "-preset", "ultrafast", "-g", "12", "-pix_fmt", "yuv420p",
            "-output_ts_offset", "100",
            "-f", "mpegts", "-y", tsURL.path
        ]
    )

    do {
        let player = PlaybackPlayer()
        player.setVolume(0)
        defer { try? player.stop() }

        _ = try player.open(PlaybackRequest(videoURL: tsURL, startMilliseconds: 2_500))
        let ready = await waitUntil(timeoutSeconds: 3.0) {
            player.videoAspectRatio() != nil
        }
        #expect(ready)
        #expect(player.keyframeTimestampMilliseconds(forTargetMilliseconds: 500) == nil)
        #expect(player.keyframeTimestampMilliseconds(forTargetMilliseconds: 5_000) == nil)

        var decodedKeyframeMilliseconds: [Int] = []
        for targetMs in [500, 3_500, 6_500] {
            var thumb: CGImage?
            var keyframeMs = -1
            player.requestTimelineThumbnail(atMilliseconds: targetMs, targetPixelWidth: 160) { image, kfMs, _ in
                thumb = image
                keyframeMs = kfMs
            }
            let gotThumb = await waitUntil(timeoutSeconds: 3.0) { thumb != nil }
            #expect(gotThumb)
            decodedKeyframeMilliseconds.append(keyframeMs)
        }
        #expect(Set(decodedKeyframeMilliseconds).count >= 2)
    }

    // 2. RealVideo (.rm) multi-packet keyframe stream
    let rmURL = directory.appendingPathComponent("realvideo-scrub.rm")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=4.0:size=160x120:rate=15",
            "-c:v", "rv20", "-b:v", "400k", "-g", "15", "-pix_fmt", "yuv420p",
            "-y", rmURL.path
        ]
    )

    do {
        let player = PlaybackPlayer()
        player.setVolume(0)
        defer { try? player.stop() }

        _ = try player.open(PlaybackRequest(videoURL: rmURL, startMilliseconds: 0))
        let ready = await waitUntil(timeoutSeconds: 3.0) {
            player.videoAspectRatio() != nil
        }
        #expect(ready)

        for targetMs in [500, 2_500] {
            var thumb: CGImage?
            player.requestTimelineThumbnail(atMilliseconds: targetMs, targetPixelWidth: 160) { image, _, _ in
                thumb = image
            }
            let gotThumb = await waitUntil(timeoutSeconds: 3.0) { thumb != nil }
            #expect(gotThumb)
            #expect(thumb?.width == 160)
            #expect(thumb?.height == 120)
        }
    }
}

@Test
@MainActor
func unitTestProcessMutesHardwareAudioMixerWithoutOverridingLogicalVolume() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping hardware mixer mute test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let videoURL = directory.appendingPathComponent("audible-sine-failsafe.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=navy:s=320x180:r=24:d=1.2",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=1.2",
            "-c:v", "libx264", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "128k",
            "-shortest", "-y", videoURL.path
        ]
    )

    // 1. Native player without manual `volume = 0`:
    //    - preserves logical `volume == 1.0`
    //    - still decodes/schedules/plays back audio buffers & callbacks
    //    - keeps terminal `AVAudioEngine.mainMixerNode.outputVolume == 0`
    do {
        let nativePlayer = SFXNativePlaybackPlayer()
        defer { nativePlayer.stop() }
        nativePlayer.decodeMode = .software

        #expect(nativePlayer.volume == 1.0)
        #expect(nativePlayer.nativeAudioMainMixerOutputVolume == -1.0)

        try nativePlayer.openPath(videoURL.path, startMilliseconds: 0)

        let playedAudioAndVideo = await waitUntil(timeoutSeconds: 5.0) {
            nativePlayer.nativePresentedVideoFrameCount >= 1
                && nativePlayer.nativeAudioPlayedBackBufferCount >= 1
                && nativePlayer.nativeAudioMainMixerOutputVolume >= 0
        }
        #expect(playedAudioAndVideo)
        #expect(nativePlayer.nativeAudioMainMixerOutputVolume == 0.0)
        #expect(nativePlayer.volume == 1.0)

        nativePlayer.volume = 0.6
        try await Task.sleep(for: .milliseconds(80))
        #expect(nativePlayer.volume == 0.6)
        #expect(nativePlayer.nativeAudioMainMixerOutputVolume == 0.0)

        nativePlayer.stop()
        #expect(nativePlayer.nativeAudioMainMixerOutputVolume == -1.0)
    }

    // 2. High-level PlaybackPlayer without manual `setVolume(0)`:
    //    - preserves default logical `volume() == 100` across open and updates
    do {
        let player = PlaybackPlayer()
        defer { try? player.stop() }
        player.decodeMode = .software

        #expect(player.volume() == 100)
        _ = try player.open(PlaybackRequest(videoURL: videoURL, startMilliseconds: 0))

        let opened = await waitUntil(timeoutSeconds: 5.0) {
            player.videoAspectRatio() != nil
        }
        #expect(opened)
        #expect(player.volume() == 100)

        player.setVolume(75)
        try await Task.sleep(for: .milliseconds(80))
        #expect(player.volume() == 75)
    }
}

private func ffmpegSupportsEncoder(_ ffmpegURL: URL, named encoderName: String) -> Bool {
    let process = Process()
    process.executableURL = ffmpegURL
    process.arguments = ["-hide_banner", "-encoders"]
    let outputPipe = Pipe()
    process.standardOutput = outputPipe
    process.standardError = Pipe()
    do {
        try process.run()
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let output = String(data: outputData, encoding: .utf8) else {
            return false
        }
        return output.contains(encoderName)
    } catch {
        return false
    }
}

private final class NativeHEVCRewindProbeDelegate: NSObject, SFXNativePlaybackPlayerDelegate {
    private let lock = NSLock()
    private var boundaryMilliseconds: Int?
    private var presentedFirstFramesByGeneration: [UInt: [Int]] = [:]
    private var timeUpdatesByGeneration: [UInt: [Double]] = [:]
    private var failures: [String] = []

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didUpdateTime time: Double,
        duration: Double,
        playing: Bool
    ) {}

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didUpdateTime time: Double,
        duration: Double,
        playing: Bool,
        presentationGeneration: UInt
    ) {
        lock.lock()
        timeUpdatesByGeneration[presentationGeneration, default: []].append(time)
        lock.unlock()
    }

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didPresentVideoFrameAtMilliseconds milliseconds: Int,
        presentationGeneration: UInt
    ) {
        lock.lock()
        presentedFirstFramesByGeneration[presentationGeneration, default: []].append(milliseconds)
        lock.unlock()
    }

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didFailWithMessage message: String
    ) {
        lock.lock()
        failures.append(message)
        lock.unlock()
    }

    func nativePlaybackPlayer(
        _ player: SFXNativePlaybackPlayer,
        didReachAutoStopBoundaryAtMilliseconds endMilliseconds: Int
    ) {
        lock.lock()
        boundaryMilliseconds = endMilliseconds
        lock.unlock()
    }

    var reachedBoundaryMilliseconds: Int? {
        lock.lock()
        defer { lock.unlock() }
        return boundaryMilliseconds
    }

    func presentedFirstFrames(for generation: UInt) -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        return presentedFirstFramesByGeneration[generation] ?? []
    }

    func timeUpdates(for generation: UInt) -> [Double] {
        lock.lock()
        defer { lock.unlock() }
        return timeUpdatesByGeneration[generation] ?? []
    }

    var hasFailures: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !failures.isEmpty
    }
}

@Test
@MainActor
func nativePlaybackHEVCAutoPauseResumeAndInSessionSeekDoNotRewindOrEmitStaleFrames() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping HEVC flush regression test because ffmpeg is unavailable.")
        return
    }
    guard ffmpegSupportsEncoder(ffmpegURL, named: "libx265") else {
        print("Skipping HEVC flush regression test because ffmpeg lacks libx265.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("hevc-bframes-gop-boundary.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=8:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=8",
            "-c:v", "libx265",
            "-preset", "ultrafast",
            "-x265-params", "log-level=none:keyint=96:min-keyint=96:scenecut=0:bframes=4:b-adapt=0:open-gop=0",
            "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-shortest", "-y", mediaURL.path
        ]
    )

    let expectsHardwareDecode = SFXNativePlaybackPlayer.isHardwareDecodeSupported(forCodecName: "hevc")
    let boundaryMilliseconds = 3_880

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    player.decodeMode = .hardware
    let delegate = NativeHEVCRewindProbeDelegate()
    player.delegate = delegate
    defer {
        player.stop()
    }

    // 1. Open before a GOP boundary (IDR at 0s and 4s) with Auto Pause right beside 4.0s.
    try player.openPath(
        mediaURL.path,
        startMilliseconds: 2_800,
        autoStopAtMilliseconds: boundaryMilliseconds
    )
    try player.setPaused(false)

    let reachedAutoPauseBoundary = await waitUntil(timeoutSeconds: 5) {
        delegate.reachedBoundaryMilliseconds == boundaryMilliseconds
    }
    #expect(reachedAutoPauseBoundary)
    #expect(!player.isPlaying)
    if expectsHardwareDecode {
        #expect(player.usingHardwareDecode)
    }
    let openCountAtBoundary = player.nativeSessionOpenCount

    func collectSubmittedFrames(
        generation: UInt,
        targetSubmittedMs: Int,
        targetClockSeconds: Double
    ) async -> (reached: Bool, samples: [Int]) {
        var samples: [Int] = []
        let deadline = Date().addingTimeInterval(4.0)
        while Date() < deadline {
            if !delegate.presentedFirstFrames(for: generation).isEmpty {
                let submittedMs = player.nativeLastSubmittedVideoFrameMilliseconds
                if submittedMs >= 0 {
                    samples.append(submittedMs)
                }
                if submittedMs >= targetSubmittedMs && player.currentTime >= targetClockSeconds {
                    return (true, samples)
                }
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return (false, samples)
    }

    // 2. Resume in-session from the boundary (backward seek falls onto the 0.0s keyframe).
    //    Residual frames in HEVC output_fifo must be drained so video never rewinds toward 0.0s.
    try player.seek(toMilliseconds: boundaryMilliseconds, pauseAfterFirstFrame: false)
    let resumeGeneration = player.nativePresentationGeneration
    try player.setPaused(false)

    let (reachedPostResumeTarget, resumedFrameSamples) = await collectSubmittedFrames(
        generation: resumeGeneration,
        targetSubmittedMs: 4_600,
        targetClockSeconds: 4.5
    )

    let resumeFirstFrames = delegate.presentedFirstFrames(for: resumeGeneration)
    let resumeTimeUpdates = delegate.timeUpdates(for: resumeGeneration)
    #expect(reachedPostResumeTarget)
    #expect(player.nativeSessionOpenCount == openCountAtBoundary)
    if expectsHardwareDecode {
        #expect(player.usingHardwareDecode)
    }
    #expect(!resumeFirstFrames.isEmpty)
    if let firstResumeMs = resumeFirstFrames.first {
        #expect(firstResumeMs >= boundaryMilliseconds - 250 && firstResumeMs <= boundaryMilliseconds + 400)
    }
    #expect(!resumedFrameSamples.isEmpty)
    #expect(resumedFrameSamples.allSatisfy { $0 >= boundaryMilliseconds - 250 })
    #expect(resumeTimeUpdates.allSatisfy { $0 >= 3.5 })

    // 3. Backward in-session seek into mid-GOP (1_800ms, >1s after the 0.0s keyframe).
    //    First frame must match ~1_800ms (not stale >= 4_500ms frame) and never rewind to 0.0s.
    let backwardTargetMs = 1_800
    try player.seek(toMilliseconds: backwardTargetMs, pauseAfterFirstFrame: false)
    let backwardGeneration = player.nativePresentationGeneration

    let (reachedPostBackwardTarget, backwardFrameSamples) = await collectSubmittedFrames(
        generation: backwardGeneration,
        targetSubmittedMs: 2_500,
        targetClockSeconds: 2.4
    )

    let backwardFirstFrames = delegate.presentedFirstFrames(for: backwardGeneration)
    let backwardTimeUpdates = delegate.timeUpdates(for: backwardGeneration)
    #expect(reachedPostBackwardTarget)
    #expect(player.nativeSessionOpenCount == openCountAtBoundary)
    #expect(!backwardFirstFrames.isEmpty)
    if let firstBackwardMs = backwardFirstFrames.first {
        #expect(firstBackwardMs >= backwardTargetMs - 250 && firstBackwardMs <= backwardTargetMs + 500)
    }
    #expect(!backwardFrameSamples.isEmpty)
    #expect(backwardFrameSamples.allSatisfy { $0 >= backwardTargetMs - 250 && $0 <= 3_500 })
    #expect(backwardTimeUpdates.allSatisfy { $0 >= 1.5 && $0 <= 3.5 })
    #expect(!delegate.hasFailures)

    // 4. Reused-context timeline scrub preview across GOPs must not emit stale prior frames.
    let expectedThumbRanges: [(targetMs: Int, range: ClosedRange<Int>)] = [
        (4_500, 3_500...4_600),
        (500, 0...1_000),
        (4_500, 3_500...4_600)
    ]
    for sample in expectedThumbRanges {
        let (image, keyframeMs, _, _) = await player.requestTimelineThumbnail(
            atMilliseconds: sample.targetMs,
            targetPixelWidth: 160
        )
        #expect(image != nil)
        #expect(sample.range.contains(keyframeMs))
    }
}

@Test
@MainActor
func nativePlaybackAlignsFirstGOPSeekAudioAndVideoForNegativePreRollOpusMatroska() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping Opus negative pre-roll seek alignment test because ffmpeg is unavailable.")
        return
    }
    guard ffmpegSupportsEncoder(ffmpegURL, named: "libopus") else {
        print("Skipping Opus negative pre-roll seek alignment test because ffmpeg lacks libopus.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    // Long single first GOP (-g 240 at 24fps = 10s > 6s duration) + Opus in MKV:
    // container start_time == 0 while the first Opus audio packet has negative pre-roll PTS (~-0.007s).
    let mediaURL = directory.appendingPathComponent("opus-negative-preroll-single-gop.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=6:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=6",
            "-c:v", "libx264", "-preset", "ultrafast",
            "-g", "240", "-keyint_min", "240", "-sc_threshold", "0",
            "-pix_fmt", "yuv420p",
            "-c:a", "libopus", "-b:a", "64k",
            "-shortest", "-y", mediaURL.path
        ]
    )

    // Verify fixture actually reproduces start_time == 0 with negative first audio packet PTS.
    if let ffprobeURL = executableURL(named: "ffprobe") {
        let probe = Process()
        probe.executableURL = ffprobeURL
        probe.arguments = [
            "-v", "error",
            "-select_streams", "a:0",
            "-read_intervals", "%+#3",
            "-show_entries", "format=start_time:packet=pts_time",
            "-of", "default=noprint_wrappers=1",
            mediaURL.path
        ]
        let outPipe = Pipe()
        probe.standardOutput = outPipe
        probe.standardError = Pipe()
        try probe.run()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        probe.waitUntilExit()
        let probeText = String(data: outData, encoding: .utf8) ?? ""
        let firstAudioPTS = probeText
            .split(separator: "\n")
            .first(where: { $0.hasPrefix("pts_time=") })
            .flatMap { Double($0.dropFirst("pts_time=".count)) }
        #expect((firstAudioPTS ?? 0.0) < 0.0)
    }

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    player.decodeMode = .software
    let delegate = NativeHEVCRewindProbeDelegate()
    player.delegate = delegate
    defer {
        player.stop()
    }

    try player.openPath(mediaURL.path, startMilliseconds: 0)
    try player.setPaused(false)
    let openGeneration = player.nativePresentationGeneration
    let opened = await waitUntil(timeoutSeconds: 4.0) {
        !delegate.presentedFirstFrames(for: openGeneration).isEmpty
    }
    #expect(opened)
    let openCountAfterStart = player.nativeSessionOpenCount

    // 1. Sample-accurate first scheduled audio buffer alignment inside first GOP:
    //    short 80ms window (< startup coalesce buffer) ensures exactly one flushed buffer starting at 2_500ms.
    try player.seek(toMilliseconds: 2_500, endMilliseconds: 2_580, pauseAfterFirstFrame: true)
    let trimmedSeekGen = player.nativePresentationGeneration
    let trimmedSeekReady = await waitUntil(timeoutSeconds: 4.0) {
        !delegate.presentedFirstFrames(for: trimmedSeekGen).isEmpty
            && player.nativeLastScheduledAudioStartMilliseconds >= 0
    }
    #expect(trimmedSeekReady)
    #expect(player.nativeSessionOpenCount == openCountAfterStart)
    #expect(player.nativeLastScheduledAudioStartMilliseconds >= 2_495)
    #expect(player.nativeLastScheduledAudioStartMilliseconds <= 2_505)
    #expect(player.nativeLastScheduledAudioEndMilliseconds >= 2_570)
    #expect(player.nativeLastScheduledAudioEndMilliseconds <= 2_590)
    #expect(player.nativeLastSubmittedVideoFrameMilliseconds >= 2_498)
    #expect(player.nativeLastSubmittedVideoFrameMilliseconds <= 2_560)

    // 2. Repeated continuous seeks inside the first GOP at 1.0x and 1.5x must align both audio and video
    //    to the target millisecond without mixing in 0s head audio.
    let seekCases: [(rate: Float, targetMs: Int)] = [
        (1.0, 1_500),
        (1.0, 3_500),
        (1.5, 2_200)
    ]
    for testCase in seekCases {
        player.playbackRate = testCase.rate
        let playedBefore = player.nativeAudioPlayedBackBufferCount
        try player.seek(toMilliseconds: testCase.targetMs, pauseAfterFirstFrame: false)
        let seekGen = player.nativePresentationGeneration
        let alignedAndPlaying = await waitUntil(timeoutSeconds: 4.0) {
            !delegate.presentedFirstFrames(for: seekGen).isEmpty
                && player.nativeAudioPlayedBackBufferCount > playedBefore
                && player.nativeLastScheduledAudioStartMilliseconds >= testCase.targetMs - 5
        }
        #expect(alignedAndPlaying)
        #expect(player.nativeSessionOpenCount == openCountAfterStart)
        #expect(player.nativeLastScheduledAudioStartMilliseconds >= testCase.targetMs - 5)
        #expect(player.nativeLastSubmittedVideoFrameMilliseconds >= testCase.targetMs - 5)
        #expect(player.currentTime >= Double(testCase.targetMs) / 1_000.0 - 0.05)
        #expect(!delegate.hasFailures)
    }
}

@Test
@MainActor
func nativePlaybackMaintainsClosedLoopAVAlignmentAcrossNonUnitRateSeeksAndPauseResume() async throws {
    guard let ffmpegURL = executableURL(named: "ffmpeg") else {
        print("Skipping non-1x closed-loop sync test because ffmpeg is unavailable.")
        return
    }

    let directory = temporaryMediaTimelineTestDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let mediaURL = directory.appendingPathComponent("rate-15x-closed-loop-sync.mkv")
    try runProcess(
        ffmpegURL,
        arguments: [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=duration=8:size=160x90:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=8",
            "-c:v", "libx264", "-preset", "ultrafast",
            "-g", "24", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "96k",
            "-shortest", "-y", mediaURL.path
        ]
    )

    let player = SFXNativePlaybackPlayer()
    player.volume = 0
    player.decodeMode = .software
    player.playbackRate = 1.5
    let delegate = NativeHEVCRewindProbeDelegate()
    player.delegate = delegate
    defer {
        player.stop()
    }

    try player.openPath(mediaURL.path, startMilliseconds: 0)
    try player.setPaused(false)
    let openGen = player.nativePresentationGeneration
    let started = await waitUntil(timeoutSeconds: 4.0) {
        !delegate.presentedFirstFrames(for: openGen).isEmpty
            && player.nativeAudioPlayedBackBufferCount > 0
            && player.currentTime >= 0.15
    }
    #expect(started)
    let openCount = player.nativeSessionOpenCount

    // 1. Measure real playback speed at 1.5x to ensure sampleTime/sampleRate is not double-multiplied.
    let rateMeasureStartWall = CACurrentMediaTime()
    let rateMeasureStartMedia = player.currentTime
    try await Task.sleep(nanoseconds: 500_000_000)
    let elapsedWall = CACurrentMediaTime() - rateMeasureStartWall
    let elapsedMedia = player.currentTime - rateMeasureStartMedia
    let observedRate = elapsedMedia / max(0.001, elapsedWall)
    #expect(observedRate > 1.15 && observedRate < 1.85)
    #expect(abs(Double(player.nativeLastSubmittedVideoFrameMilliseconds) / 1_000.0 - player.currentTime) < 0.25)

    // 2. Repeated pause/resume at 1.5x keeps clock frozen while paused and resumes in sync.
    for _ in 0..<3 {
        try player.setPaused(true)
        let pausedTime = player.currentTime
        try await Task.sleep(nanoseconds: 160_000_000)
        let heldPausedTime = player.currentTime
        #expect(abs(heldPausedTime - pausedTime) < 0.05)

        try player.setPaused(false)
        let resumed = await waitUntil(timeoutSeconds: 3.0) {
            player.currentTime >= pausedTime + 0.25
        }
        #expect(resumed)
        #expect(abs(Double(player.nativeLastSubmittedVideoFrameMilliseconds) / 1_000.0 - player.currentTime) < 0.25)
    }

    // 3. Multiple in-session seeks at 1.5x stay aligned without reopening session or drifting.
    for targetMs in [4_200, 1_800, 5_000] {
        let playedBefore = player.nativeAudioPlayedBackBufferCount
        try player.seek(toMilliseconds: targetMs, pauseAfterFirstFrame: false)
        let seekGen = player.nativePresentationGeneration
        let seekStarted = await waitUntil(timeoutSeconds: 4.0) {
            !delegate.presentedFirstFrames(for: seekGen).isEmpty
                && player.nativeAudioPlayedBackBufferCount > playedBefore
        }
        #expect(seekStarted)

        let postSeekWallStart = CACurrentMediaTime()
        let postSeekMediaStart = player.currentTime
        try await Task.sleep(nanoseconds: 400_000_000)
        let postSeekElapsedWall = CACurrentMediaTime() - postSeekWallStart
        let postSeekClock = player.currentTime
        let postSeekRate = (postSeekClock - postSeekMediaStart) / max(0.001, postSeekElapsedWall)
        let postSeekVideoSeconds = Double(player.nativeLastSubmittedVideoFrameMilliseconds) / 1_000.0

        #expect(player.nativeSessionOpenCount == openCount)
        #expect(player.nativeLastScheduledAudioStartMilliseconds >= targetMs - 10)
        #expect(postSeekClock >= Double(targetMs) / 1_000.0 + 0.25)
        #expect(postSeekRate > 1.15 && postSeekRate < 1.85)
        #expect(abs(postSeekVideoSeconds - postSeekClock) < 0.25)
    }

    // 4. Live speed change 1.5x -> 1.0x plus pause/resume keeps closed-loop alignment.
    player.playbackRate = 1.0
    try await Task.sleep(nanoseconds: 250_000_000)
    try player.setPaused(true)
    let pausedAt1x = player.currentTime
    try await Task.sleep(nanoseconds: 120_000_000)
    #expect(abs(player.currentTime - pausedAt1x) < 0.05)
    try player.setPaused(false)
    let resumedAt1x = await waitUntil(timeoutSeconds: 3.0) {
        player.currentTime >= pausedAt1x + 0.20
    }
    #expect(resumedAt1x)
    #expect(abs(Double(player.nativeLastSubmittedVideoFrameMilliseconds) / 1_000.0 - player.currentTime) < 0.25)
    #expect(!delegate.hasFailures)
}





