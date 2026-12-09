import AppKit
@testable import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Test
func ankiTextHTMLPreservesAllLineEndingsEmptyLinesAndWhitespace() {
    let text = "  A&B  \r\n\r\n<B>\nC\rD\""

    #expect(
        AnkiPackageExporter.textHTML(for: text)
            == "  A&amp;B  <br><br>&lt;B&gt;<br>C<br>D&quot;"
    )
    #expect(AnkiPackageExporter.textHTML(for: "\n") == "<br>")
    #expect(AnkiPackageExporter.textHTML(for: "") == "")
}

@Test
func ankiEntryMappingUsesExactPrimaryCueContent() {
    let searchContent = " search first \r\n\r\nsearch third "
    let result = SubtitleSearchResult(
        entryID: 10,
        cueGroupID: 20,
        cueEventIndex: 30,
        cueDisplayOrder: 1,
        subtitlePath: "/Media/Search.ass",
        subtitleFormat: .ass,
        videoPath: "/Media/Search.mkv",
        videoName: "Search",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        content: searchContent,
        cueLines: ["not the exact content"]
    )
    let excerptContent = " excerpt first \n\nexcerpt third "
    let excerpt = Excerpt(
        id: 40,
        subtitlePath: "/Media/Excerpt.srt",
        subtitleFormat: .srt,
        videoPath: "/Media/Excerpt.mkv",
        videoName: "Excerpt",
        startMilliseconds: 3_000,
        endMilliseconds: 4_000,
        cueEventIndex: 50,
        cueDisplayOrder: 0,
        content: excerptContent,
        isValid: true,
        createdAt: "2026-07-12T00:00:00Z"
    )

    let searchRow = SubtitleTableRow(
        id: 10,
        primaryCueID: 10,
        subtitlePath: "/Media/Search.ass",
        displayTitle: "Search Title",
        timeRange: "00:01 - 00:02",
        primaryCueText: searchContent,
        cueGroupTexts: ["search before", searchContent, "search after"],
        primaryGroupIndex: 1
    )
    let excerptRow = SubtitleTableRow(
        id: 40,
        primaryCueID: nil,
        subtitlePath: "/Media/Excerpt.srt",
        displayTitle: "Excerpt Title",
        timeRange: "00:03 - 00:04",
        primaryCueText: excerptContent,
        cueGroupTexts: [excerptContent],
        primaryGroupIndex: 0
    )

    let searchItem = AnkiPackageExporter.ankiExportItem(
        for: result,
        row: searchRow,
        deckDisplayTitle: "Search Deck"
    )
    let excerptItem = AnkiPackageExporter.ankiExportItem(
        for: excerpt,
        row: excerptRow,
        deckDisplayTitle: "Excerpt Deck"
    )

    #expect(searchItem.text == searchContent)
    #expect(excerptItem.text == excerptContent)
    #expect(searchItem.deckDisplayTitle == "Search Deck")
    #expect(excerptItem.deckDisplayTitle == "Excerpt Deck")
    // The card shows what the table row shows.
    #expect(searchItem.displayTitle == "Search Title")
    #expect(searchItem.timeRange == "00:01 - 00:02")
    #expect(searchItem.cueGroupOtherTexts == ["search before", "search after"])
    #expect(searchItem.cueID == 10)
    #expect(searchItem.subtitlePath == "/Media/Search.ass")
    #expect(excerptItem.displayTitle == "Excerpt Title")
    #expect(excerptItem.cueGroupOtherTexts.isEmpty)
    #expect(excerptItem.cueID == nil)
    #expect(excerptItem.videoPath == "/Media/Excerpt.mkv")
}

private func ankiCardItem(
    videoPath: String = "/Videos/Frieren S01E01.mkv",
    displayTitle: String = "Frieren S01E01",
    timeRange: String = "01:23 - 01:25",
    cueGroupOtherTexts: [String] = ["Line two", "Line <three>"],
    cueID: Int64? = 42
) -> AnkiExportItem {
    AnkiExportItem(
        deckDisplayTitle: "Frieren",
        videoPath: videoPath,
        startMilliseconds: 83_000,
        endMilliseconds: 85_000,
        text: "Cue",
        displayTitle: displayTitle,
        timeRange: timeRange,
        cueGroupOtherTexts: cueGroupOtherTexts,
        cueID: cueID,
        subtitlePath: "/Videos/Frieren S01E01.ja.srt"
    )
}

@Test
func ankiDetailLinesFollowTheCheckedItemsInOrder() {
    let options = AnkiExportOptions(
        frontItems: [.screenshot, .audio],
        backItems: [.cueText, .cueGroupText, .displayTitle, .timeRange, .deepLink]
    )

    let fields = AnkiPackageExporter.detailFields(for: ankiCardItem(), options: options)

    #expect(fields.cueGroup == "Line two<br>Line &lt;three&gt;")
    #expect(fields.displayTitle == "Frieren S01E01")
    #expect(fields.timeRange == "01:23 - 01:25")
    #expect(fields.deepLink.contains("cueseeker://cue?id=42"))
    #expect(fields.deepLink.contains("<svg"))
}

@Test
func ankiDetailLinesLeaveOutUncheckedAndEmptyItems() {
    let defaults = AnkiPackageExporter.detailFields(
        for: ankiCardItem(),
        options: AnkiExportOptions()
    )
    #expect(defaults.cueGroup.isEmpty)
    #expect(defaults.displayTitle.isEmpty)
    #expect(defaults.timeRange.isEmpty)
    #expect(defaults.deepLink.isEmpty)

    let everything = AnkiExportOptions(
        frontItems: AnkiCardItem.allCases,
        backItems: []
    )
    let sparse = AnkiPackageExporter.detailFields(
        for: ankiCardItem(displayTitle: "", cueGroupOtherTexts: [], cueID: nil),
        options: everything
    )
    #expect(sparse.cueGroup.isEmpty)
    #expect(sparse.displayTitle.isEmpty)
    #expect(sparse.timeRange == "01:23 - 01:25")
    #expect(sparse.deepLink.isEmpty)
}

@Test
func ankiCardTemplatesPutItemsOnTheChosenSidesInOrder() {
    let options = AnkiExportOptions(
        frontItems: [.displayTitle, .audio],
        backItems: [.cueText, .screenshot]
    )
    let templates = AnkiPackageExporter.cardTemplates(options: options)
    #expect(templates.question.contains("{{DisplayTitle}}"))
    #expect(templates.question.contains("{{Audio}}"))
    #expect(!templates.question.contains("{{Text}}"))
    #expect(!templates.question.contains("{{Image}}"))
    #expect(templates.answer.hasPrefix("{{FrontSide}}"))
    #expect(templates.answer.contains("{{Text}}"))
    #expect(templates.answer.contains("{{Image}}"))

    let titleRange = templates.question.range(of: "{{DisplayTitle}}")!.lowerBound
    let audioRange = templates.question.range(of: "{{Audio}}")!.lowerBound
    #expect(titleRange < audioRange)
}

@Test
func ankiNoteTypesOfDifferentLayoutsHaveDistinctIDs() {
    let options1 = AnkiExportOptions(frontItems: [.audio], backItems: [.cueText])
    let options2 = AnkiExportOptions(frontItems: [.cueText], backItems: [.audio])

    let type1 = AnkiPackageExporter.noteType(for: options1)
    let type2 = AnkiPackageExporter.noteType(for: options2)

    #expect(type1.id != type2.id)
}

@MainActor
@Test
func ankiExportChoicesAreRememberedAcrossLaunches() throws {
    let suiteName = "CueSeekerAnkiExportSettingsTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
    defer { userDefaults.removePersistentDomainAndPlist(forName: suiteName) }

    let firstLaunch = SettingsStore(userDefaults: userDefaults)
    #expect(firstLaunch.ankiExportOptions == AnkiExportOptions(frontItems: [.audio], backItems: [.cueText]))
    #expect(firstLaunch.ankiExportFolderPath == nil)

    firstLaunch.ankiExportOptions = AnkiExportOptions(
        frontItems: [.cueText, .displayTitle],
        backItems: [.audio, .deepLink]
    )
    firstLaunch.ankiExportFolderPath = "/Users/reader/Anki"

    let secondLaunch = SettingsStore(userDefaults: userDefaults)
    #expect(secondLaunch.ankiExportOptions == AnkiExportOptions(
        frontItems: [.cueText, .displayTitle],
        backItems: [.audio, .deepLink]
    ))
    #expect(secondLaunch.ankiExportFolderPath == "/Users/reader/Anki")
}

@MainActor
@Test
func ankiExportSessionNamesThePackageAndChecksTheNameLocationAndSides() throws {
    let tempExports = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerAnkiSessionTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempExports, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempExports) }

    var reportedOptions: [AnkiExportOptions] = []
    let session = AnkiExportSession(
        items: [ankiCardItem()],
        options: AnkiExportOptions(),
        folderURL: tempExports,
        onOptionsChange: { reportedOptions.append($0) }
    )

    #expect(session.fileName.hasPrefix("CueSeeker - "))
    #expect(session.fileName.hasSuffix(".apkg"))
    #expect(session.locationPath == tempExports.path)
    #expect(session.destinationURL.lastPathComponent == session.fileName)

    session.fileName = "Deck"
    #expect(session.destinationURL.path == tempExports.appendingPathComponent("Deck.apkg").path)
    session.fileName = "Deck.APKG"
    #expect(session.destinationURL.path == tempExports.appendingPathComponent("Deck.APKG").path)

    session.fileName = " "
    #expect(!session.validate())
    #expect(session.validationMessage == L("rename.validation.empty"))
    session.fileName = ".Deck"
    #expect(!session.validate())
    #expect(session.validationMessage == L("rename.validation.starts_with_period"))
    session.fileName = "Deck/1"
    #expect(!session.validate())
    #expect(session.validationMessage == L("rename.validation.invalid_characters"))
    session.fileName = "Deck:1"
    #expect(!session.validate())
    #expect(session.validationMessage == L("rename.validation.invalid_characters"))
    for allowedName in ["Deck ", "Deck.", "Deck?*", "CON", "Deck"] {
        session.fileName = allowedName
        #expect(session.validate())
        #expect(session.validationMessage == nil)
    }

    // Location path validation: empty or non-existent folder fails validation
    session.locationPath = "   "
    #expect(!session.validate())
    #expect(session.locationValidationMessage == L("anki_export.validation.location_invalid"))

    session.locationPath = tempExports.appendingPathComponent("NonExistentSubfolder").path
    #expect(!session.validate())
    #expect(session.locationValidationMessage == L("anki_export.validation.location_invalid"))

    session.locationPath = tempExports.path
    #expect(session.validate())
    #expect(session.locationValidationMessage == nil)

    // Layout validation: empty Front or Back
    session.options.frontItems = []
    #expect(!session.validate())
    #expect(session.frontValidationError == L("anki_export.validation.front_empty"))

    session.addItem(.audio, to: .front)
    #expect(session.frontValidationError == nil)
    #expect(session.options.frontItems == [.audio])

    session.options.backItems = []
    #expect(!session.validate())
    #expect(session.backValidationError == L("anki_export.validation.back_empty"))

    session.addItem(.cueText, to: .back)
    #expect(session.backValidationError == nil)
    #expect(session.options.backItems == [.cueText])
    #expect(session.validate())

    // Independent Front and Back item management:
    // Same item can be added to both sides, but cannot be duplicated on the same side.
    session.addItem(.audio, to: .front)
    #expect(session.options.frontItems == [.audio])
    session.addItem(.audio, to: .back)
    #expect(session.options.backItems == [.cueText, .audio])
    #expect(session.remainingItems(for: .front) == [.screenshot, .cueText, .cueGroupText, .displayTitle, .timeRange, .deepLink])
    #expect(session.remainingItems(for: .back) == [.screenshot, .cueGroupText, .displayTitle, .timeRange, .deepLink])

    // Removing from one side does not remove from the other side
    session.removeItem(.audio, from: .back)
    #expect(session.options.frontItems == [.audio])
    #expect(session.options.backItems == [.cueText])

    // 1D in-card reordering
    session.addItem(.screenshot, to: .back)
    session.addItem(.displayTitle, to: .back)
    #expect(session.options.backItems == [.cueText, .screenshot, .displayTitle])
    session.moveItem(.displayTitle, on: .back, to: 0)
    #expect(session.options.backItems == [.displayTitle, .cueText, .screenshot])
    session.moveItem(.displayTitle, on: .back, to: 2)
    #expect(session.options.backItems == [.cueText, .screenshot, .displayTitle])
}

@Test
func ankiExportResolvesDefaultAudioTracksInBackground() throws {
    let databaseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerAnkiAudioTrackTests-\(UUID().uuidString).sqlite")
    defer {
        removeTemporaryDatabase(at: databaseURL)
    }

    try DatabaseBootstrap.prepare(at: databaseURL)
    let indexing = try IndexingDatabase(path: databaseURL)
    let videoFile = URL(fileURLWithPath: "/Media/Show/Episode.mkv")
    try indexing.replaceEntries(
        subtitleFile: URL(fileURLWithPath: "/Media/Show/Episode.srt"),
        videoFile: videoFile,
        entries: [SubtitleEntry(
            sequenceNumber: 1,
            startTimecode: "00:00:01,000",
            endTimecode: "00:00:02,000",
            startMilliseconds: 1_000,
            endMilliseconds: 2_000,
            text: "Audio tracks"
        )]
    )
    let library = try LibraryDatabase(path: databaseURL)
    let tracks = [
        VideoAudioTrack(language: "jpn", title: nil, codec: "opus", channels: 2),
        VideoAudioTrack(language: "eng", title: "Commentary", codec: "aac", channels: 6),
    ]
    try library.updateVideoMetadata(
        videoFile: videoFile,
        duration: 120,
        videoWidth: 1920,
        videoHeight: 1080,
        frameRate: 24,
        videoCodec: "h264",
        audioTracks: tracks
    )
    let statement = try library.database.prepare(
        "UPDATE video_files SET default_audio_track_index = ? WHERE path = ?;"
    )
    try statement.bind(1, at: 1)
    try statement.bind(videoFile.mediaPath, at: 2)
    try statement.run()

    let item = ankiCardItem(videoPath: videoFile.path)
    #expect(item.audioTrackIndex == 0)

    let resolved = AnkiPackageExporter.resolveDefaultAudioTracks(in: [item], using: library)
    #expect(resolved.count == 1)
    #expect(resolved[0].audioTrackIndex == 1)
    #expect(resolved[0].isInLibrary)

    // Verify default track fallback (0) & isInLibrary = false for missing video and stale cueID.
    let cueStatement = try library.database.prepare("SELECT id FROM subtitle_cue_lines LIMIT 1;")
    try #require(try cueStatement.step())
    let liveCueID = cueStatement.int64Column(0)
    let cueContentDB = try CueContentDatabase(path: databaseURL)

    let liveItem = ankiCardItem(videoPath: videoFile.path, cueID: liveCueID)
    let staleCueItem = ankiCardItem(videoPath: videoFile.path, cueID: liveCueID + 99_999)
    let missingVideoItem = ankiCardItem(videoPath: "/Media/Missing/Gone.mkv", cueID: liveCueID)

    let mixedResolved = AnkiPackageExporter.resolveDefaultAudioTracks(
        in: [liveItem, staleCueItem, missingVideoItem],
        using: library,
        cueContentDatabase: cueContentDB
    )
    #expect(mixedResolved.count == 3)
    #expect(mixedResolved[0].audioTrackIndex == 1)
    #expect(mixedResolved[0].isInLibrary)
    #expect(mixedResolved[1].audioTrackIndex == 1)
    #expect(!mixedResolved[1].isInLibrary)
    #expect(mixedResolved[2].audioTrackIndex == 0)
    #expect(!mixedResolved[2].isInLibrary)
}

@Test
func ankiPackageExporterExportsCardScreenshotsForSquareAndAnamorphicVideosWithBundledFFmpeg() async throws {
    guard let generatorFFmpegPath = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
        .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    else {
        return
    }

    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerAnkiScreenshotExportTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let squareVideoURL = directory.appendingPathComponent("square-160x90.mp4")
    let stretchVideoURL = directory.appendingPathComponent("anamorphic-144x108-sar4x3.mp4")
    let rotatedStretchVideoURL = directory.appendingPathComponent("anamorphic-rotated90-144x108-sar4x3.mp4")

    for (outputURL, filter) in [
        (squareVideoURL, "testsrc2=duration=1:size=160x90:rate=12"),
        (stretchVideoURL, "testsrc2=duration=1:size=144x108:rate=12,setsar=4/3")
    ] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: generatorFFmpegPath)
        process.arguments = [
            "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", filter,
            "-c:v", "mpeg4",
            "-pix_fmt", "yuv420p",
            "-y", outputURL.path
        ]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    let rotateProcess = Process()
    rotateProcess.executableURL = URL(fileURLWithPath: generatorFFmpegPath)
    rotateProcess.arguments = [
        "-hide_banner", "-loglevel", "error",
        "-display_rotation:v:0", "270",
        "-i", stretchVideoURL.path,
        "-c", "copy",
        "-y", rotatedStretchVideoURL.path
    ]
    try rotateProcess.run()
    rotateProcess.waitUntilExit()
    #expect(rotateProcess.terminationStatus == 0)

    let apkgURL = directory.appendingPathComponent("Exported.apkg")
    let makeItem = { (videoPath: String) in
        AnkiExportItem(
            deckDisplayTitle: "Frieren",
            videoPath: videoPath,
            startMilliseconds: 100,
            endMilliseconds: 300,
            text: "Cue",
            displayTitle: "Frieren S01E01",
            timeRange: "00:00 - 00:01",
            cueGroupOtherTexts: [],
            cueID: 1,
            subtitlePath: "/Videos/Frieren S01E01.ja.srt"
        )
    }
    try await AnkiPackageExporter.export(
        items: [
            makeItem(squareVideoURL.path),
            makeItem(stretchVideoURL.path),
            makeItem(rotatedStretchVideoURL.path)
        ],
        options: AnkiExportOptions(frontItems: [.cueText], backItems: [.screenshot]),
        to: apkgURL
    )
    #expect(FileManager.default.fileExists(atPath: apkgURL.path))
    #expect(try Data(contentsOf: apkgURL).isEmpty == false)

    let unpackedDir = directory.appendingPathComponent("unpacked", isDirectory: true)
    try FileManager.default.createDirectory(at: unpackedDir, withIntermediateDirectories: true)
    let unzipProcess = Process()
    unzipProcess.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    unzipProcess.arguments = ["-q", apkgURL.path, "-d", unpackedDir.path]
    try unzipProcess.run()
    unzipProcess.waitUntilExit()
    #expect(unzipProcess.terminationStatus == 0)

    let imageSize = { (index: Int) throws -> (width: Int, height: Int) in
        let fileURL = unpackedDir.appendingPathComponent("\(index)")
        let source = try #require(CGImageSourceCreateWithURL(fileURL as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (image.width, image.height)
    }
    let squareSize = try imageSize(0)
    let stretchSize = try imageSize(1)
    let rotatedStretchSize = try imageSize(2)
    #expect(squareSize.width == 160 && squareSize.height == 90)
    #expect(stretchSize.width == 192 && stretchSize.height == 108)
    #expect(rotatedStretchSize.width == 108 && rotatedStretchSize.height == 192)
}

@Test
func ankiCanExportCardValidatesLibraryMembershipMissingFieldsAndCueGroupTextBoundary() {
    let validWithEmptyCueGroup = ankiCardItem(cueGroupOtherTexts: [])
    #expect(
        AnkiPackageExporter.canExportCard(
            for: validWithEmptyCueGroup,
            options: AnkiExportOptions(
                frontItems: [.audio],
                backItems: [.cueText, .cueGroupText]
            )
        )
    )
    #expect(
        !AnkiPackageExporter.canExportCard(
            for: validWithEmptyCueGroup,
            options: AnkiExportOptions(
                frontItems: [.cueGroupText],
                backItems: [.cueText]
            )
        )
    )
    #expect(
        !AnkiPackageExporter.canExportCard(
            for: validWithEmptyCueGroup,
            options: AnkiExportOptions(
                frontItems: [.audio],
                backItems: [.cueGroupText]
            )
        )
    )
    #expect(
        AnkiPackageExporter.canExportCard(
            for: ankiCardItem(cueGroupOtherTexts: ["Line two"]),
            options: AnkiExportOptions(
                frontItems: [.audio],
                backItems: [.cueGroupText]
            )
        )
    )

    var removedFromLibrary = ankiCardItem()
    removedFromLibrary.isInLibrary = false
    #expect(!AnkiPackageExporter.canExportCard(for: removedFromLibrary, options: AnkiExportOptions()))

    #expect(
        !AnkiPackageExporter.canExportCard(
            for: AnkiExportItem(
                deckDisplayTitle: "Frieren",
                videoPath: "/Videos/Frieren S01E01.mkv",
                startMilliseconds: 1_000,
                endMilliseconds: 2_000,
                text: "   ",
                displayTitle: "Frieren S01E01",
                timeRange: "00:01 - 00:02",
                cueGroupOtherTexts: [],
                cueID: 1,
                subtitlePath: "/Videos/Frieren S01E01.srt"
            ),
            options: AnkiExportOptions(frontItems: [.audio], backItems: [.cueText])
        )
    )
    #expect(
        !AnkiPackageExporter.canExportCard(
            for: ankiCardItem(displayTitle: ""),
            options: AnkiExportOptions(frontItems: [.audio], backItems: [.displayTitle])
        )
    )
    #expect(
        !AnkiPackageExporter.canExportCard(
            for: ankiCardItem(timeRange: ""),
            options: AnkiExportOptions(frontItems: [.audio], backItems: [.timeRange])
        )
    )
    #expect(
        !AnkiPackageExporter.canExportCard(
            for: ankiCardItem(cueID: nil),
            options: AnkiExportOptions(frontItems: [.audio], backItems: [.deepLink])
        )
    )
}

@Test
func ankiPackageExporterSkipsFailedCardsContinuesRemainingCardsAndFailsTaskWhenAllCardsFail() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerAnkiEdgeCaseTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: directory)
    }

    let fakeFFmpeg = directory.appendingPathComponent("ffmpeg")
    let script = """
    #!/bin/sh
    for arg in "$@"; do
      case "$arg" in
        *fail_media*) exit 1 ;;
        *empty_image*)
          last=""
          for out in "$@"; do last="$out"; done
          case "$last" in
            *.mp3) printf 'mp3' > "$last"; exit 0 ;;
            *.jpg) : > "$last"; exit 0 ;;
          esac
          ;;
      esac
      out="$arg"
    done
    case "$out" in
      *.mp3) printf 'mp3' > "$out" ;;
      *.jpg) printf 'jpg' > "$out" ;;
    esac
    """
    try script.write(to: fakeFFmpeg, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeFFmpeg.path)

    let options = AnkiExportOptions(
        frontItems: [.audio, .screenshot],
        backItems: [.cueText, .cueGroupText]
    )
    let firstValid = AnkiExportItem(
        deckDisplayTitle: "Frieren",
        videoPath: "/Videos/ok_first.mkv",
        startMilliseconds: 1_000,
        endMilliseconds: 2_000,
        text: "First valid cue",
        displayTitle: "Frieren S01E01",
        timeRange: "00:01 - 00:02",
        cueGroupOtherTexts: [],
        cueID: 1,
        subtitlePath: "/Videos/Frieren S01E01.srt"
    )
    let failedMedia = AnkiExportItem(
        deckDisplayTitle: "Frieren",
        videoPath: "/Videos/fail_media.mkv",
        startMilliseconds: 3_000,
        endMilliseconds: 4_000,
        text: "Failed media cue",
        displayTitle: "Frieren S01E01",
        timeRange: "00:03 - 00:04",
        cueGroupOtherTexts: ["Other line"],
        cueID: 2,
        subtitlePath: "/Videos/Frieren S01E01.srt"
    )
    let failedEmptyImageAfterValidAudio = AnkiExportItem(
        deckDisplayTitle: "Frieren",
        videoPath: "/Videos/empty_image.mkv",
        startMilliseconds: 5_000,
        endMilliseconds: 6_000,
        text: "Failed screenshot cue",
        displayTitle: "Frieren S01E01",
        timeRange: "00:05 - 00:06",
        cueGroupOtherTexts: ["Other line"],
        cueID: 3,
        subtitlePath: "/Videos/Frieren S01E01.srt"
    )
    var removedCue = firstValid
    removedCue.isInLibrary = false
    let secondValid = AnkiExportItem(
        deckDisplayTitle: "Frieren",
        videoPath: "/Videos/ok_second.mkv",
        startMilliseconds: 7_000,
        endMilliseconds: 8_000,
        text: "Second valid cue",
        displayTitle: "Frieren S01E01",
        timeRange: "00:07 - 00:08",
        cueGroupOtherTexts: ["Companion line"],
        cueID: 4,
        subtitlePath: "/Videos/Frieren S01E01.srt"
    )

    let partialApkgURL = directory.appendingPathComponent("Partial.apkg")
    let result = try await AnkiPackageExporter.export(
        items: [firstValid, failedMedia, failedEmptyImageAfterValidAudio, removedCue, secondValid],
        options: options,
        to: partialApkgURL,
        customFFmpegExecutableURL: fakeFFmpeg
    )
    #expect(result == AnkiExportResult(succeededCount: 2, failedCount: 3))
    #expect(FileManager.default.fileExists(atPath: partialApkgURL.path))

    let unpackedDir = directory.appendingPathComponent("unpacked_partial", isDirectory: true)
    try FileManager.default.createDirectory(at: unpackedDir, withIntermediateDirectories: true)
    let unzipProcess = Process()
    unzipProcess.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    unzipProcess.arguments = ["-q", partialApkgURL.path, "-d", unpackedDir.path]
    try unzipProcess.run()
    unzipProcess.waitUntilExit()
    #expect(unzipProcess.terminationStatus == 0)

    let mediaData = try Data(contentsOf: unpackedDir.appendingPathComponent("media"))
    let mediaMap = try #require(
        try JSONSerialization.jsonObject(with: mediaData) as? [String: String]
    )
    // Only the 2 succeeded cards' audio + screenshot files (4 total) are packaged.
    #expect(mediaMap.count == 4)
    #expect(!FileManager.default.fileExists(atPath: unpackedDir.appendingPathComponent("4").path))

    // When all cards fail, no .apkg is generated and allCardsFailed is thrown for multiple cards,
    // while a single failed card throws singleCardFailed.
    let allFailedApkgURL = directory.appendingPathComponent("AllFailed.apkg")
    await #expect(throws: AnkiPackageExportError.allCardsFailed) {
        try await AnkiPackageExporter.export(
            items: [failedMedia, removedCue],
            options: options,
            to: allFailedApkgURL,
            customFFmpegExecutableURL: fakeFFmpeg
        )
    }
    #expect(!FileManager.default.fileExists(atPath: allFailedApkgURL.path))

    let singleFailedApkgURL = directory.appendingPathComponent("SingleFailed.apkg")
    await #expect(throws: AnkiPackageExportError.singleCardFailed) {
        try await AnkiPackageExporter.export(
            items: [failedMedia],
            options: options,
            to: singleFailedApkgURL,
            customFFmpegExecutableURL: fakeFFmpeg
        )
    }
    #expect(!FileManager.default.fileExists(atPath: singleFailedApkgURL.path))
}

@Test
func ankiDefaultFileNameUsesSecondPrecisionTimestampWithoutDotsBeforeExtension() throws {
    let timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3_600))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let exportedAt = try #require(calendar.date(from: DateComponents(
        year: 2026,
        month: 12,
        day: 10,
        hour: 4,
        minute: 18,
        second: 54
    )))

    let fileName = AnkiPackageExporter.defaultFileName(
        exportedAt: exportedAt,
        timeZone: timeZone
    )
    #expect(fileName == "CueSeeker - 2026-12-10 04-18-54.apkg")
    #expect(LibraryRenameNameValidator.validate(fileName, currentName: "") == nil)
}
