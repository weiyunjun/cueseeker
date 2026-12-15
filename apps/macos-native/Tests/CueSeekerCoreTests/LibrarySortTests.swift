import Foundation
import Testing
@testable import CueSeekerCore

@Test
func librarySortOrderDefaultSortsByFolderTitleCaseInsensitive() {
    let folders = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/zeta",
            folderTitle: "zeta",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-05T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/Alpha",
            folderTitle: "Alpha",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/beta",
            folderTitle: "beta",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-03T10:00:00Z"
        )
    ]

    let sorted = folders.sorted(by: .default)
    #expect(sorted.map(\.folderTitle) == ["Alpha", "beta", "zeta"])
}

@Test
func librarySortOrderLatestAddedIsStrictReverseOfOldestAdded() {
    let folders = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/old",
            folderTitle: "Old Show",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/same_b",
            folderTitle: "Bravo",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-05T12:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/same_a",
            folderTitle: "Alpha",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-05T12:00:00Z"
        )
    ]

    let oldest = folders.sorted(by: .oldestAdded)
    let latest = folders.sorted(by: .latestAdded)
    #expect(oldest.map(\.folderTitle) == ["Old Show", "Alpha", "Bravo"])
    #expect(latest.map(\.folderTitle) == ["Bravo", "Alpha", "Old Show"])
    #expect(latest == Array(oldest.reversed()))
}

@Test
func librarySortOrderOldestAddedSortsByIndexedAtAscWithTitleTieBreaker() {
    let folders = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/latest",
            folderTitle: "New Show",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-05T12:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/same_b",
            folderTitle: "Bravo",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Media/same_a",
            folderTitle: "Alpha",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00Z"
        )
    ]

    let sorted = folders.sorted(by: .oldestAdded)
    // Alpha and Bravo share the oldest timestamp, tie-breaker orders Alpha then Bravo, followed by New Show.
    #expect(sorted.map(\.folderTitle) == ["Alpha", "Bravo", "New Show"])
}

@Test
func pairedSubtitleSortStripsLastExtensionBeforeNaturalCompare() {
    let names = [
        "ep01.scjp copy 10.srt",
        "ep01.scjp copy 2.srt",
        "ep01.scjp copy.srt",
        "ep01.scjp.srt",
        "ep01.scjp.ssa",
        "ep01.scjp.ass",
        "ep01.vtt",
        "ep01.srt",
        "ep01.ssa",
        "ep01.ass",
        "ep01.en.vtt",
        "ep01.EN.srt",
        "ep01.en.ass"
    ]
    let subtitles = VideoSubtitles(
        videoPath: "/Media/Show/ep01.mkv",
        subtitles: names.enumerated().map { id, name in
            VideoSubtitle(
                subtitleFileID: Int64(id),
                subtitlePath: "/Media/Show/\(name)",
                format: SubtitleFormat(fileExtension: URL(fileURLWithPath: name).pathExtension) ?? .srt
            )
        },
        defaultSubtitleFileID: nil
    )

    #expect(
        subtitles.subtitles.map { URL(fileURLWithPath: $0.subtitlePath).lastPathComponent } == [
            "ep01.ass",
            "ep01.ssa",
            "ep01.srt",
            "ep01.vtt",
            "ep01.en.ass",
            "ep01.EN.srt",
            "ep01.en.vtt",
            "ep01.scjp.ass",
            "ep01.scjp.ssa",
            "ep01.scjp.srt",
            "ep01.scjp copy.srt",
            "ep01.scjp copy 2.srt",
            "ep01.scjp copy 10.srt"
        ]
    )
}

@Test
func sameDirectoryVideoAndRemoteBrowserSortStripLastExtension() {
    let names = [
        "ep10.mkv",
        "ep01 copy 10.mp4",
        "ep01 copy 2.mp4",
        "ep01 copy.mp4",
        "ep02.mkv",
        "ep01.mkv"
    ]
    let sortedVideos = names.sorted { lhs, rhs in
        MediaSorting.compareVideoFiles(
            lhsName: lhs,
            lhsPath: "/Media/Show/\(lhs)",
            rhsName: rhs,
            rhsPath: "/Media/Show/\(rhs)"
        ) == .orderedAscending
    }
    #expect(sortedVideos == [
        "ep01.mkv",
        "ep01 copy.mp4",
        "ep01 copy 2.mp4",
        "ep01 copy 10.mp4",
        "ep02.mkv",
        "ep10.mkv"
    ])

    let folders = [
        WebDAVBrowserItem(url: URL.fromMediaPath("webdav://nas.local/Season%2010"), name: "Season 10", kind: .folder),
        WebDAVBrowserItem(url: URL.fromMediaPath("webdav://nas.local/Season%202"), name: "Season 2", kind: .folder)
    ]
    let files = [
        WebDAVBrowserItem(url: URL.fromMediaPath("webdav://nas.local/ep01%20copy.mp4"), name: "ep01 copy.mp4", kind: .video),
        WebDAVBrowserItem(url: URL.fromMediaPath("webdav://nas.local/ep01.mkv"), name: "ep01.mkv", kind: .video),
        WebDAVBrowserItem(url: URL.fromMediaPath("webdav://nas.local/ep01.scjp%20copy.srt"), name: "ep01.scjp copy.srt", kind: .subtitle),
        WebDAVBrowserItem(url: URL.fromMediaPath("webdav://nas.local/ep01.scjp.ass"), name: "ep01.scjp.ass", kind: .subtitle)
    ]
    let sortedItems = RemoteDirectoryListingHelper.sortBrowserItems(folders: folders, files: files)
    #expect(sortedItems.map(\.name) == [
        "Season 2",
        "Season 10",
        "ep01.mkv",
        "ep01 copy.mp4",
        "ep01.scjp.ass",
        "ep01.scjp copy.srt"
    ])
}

@Test
func sameNameFoldersFollowFourStepBoundaryOrder() {
    let mediaRoot = URL(fileURLWithPath: "/Media/影视")
    let shallow = "/Media/影视/Ave Mujica"
    let deep = "/Media/影视/Bang Dream!/Ave Mujica"
    let remoteRoot = URL.fromMediaPath("webdav://nas.local/Anime")
    let remoteSame = "webdav://nas.local/Anime/Ave Mujica"

    // 1. Parent added before child: both inherit parent row (index 0), shallower wins; remote row (index 2) comes after.
    let parentBeforeChild = [mediaRoot, URL(fileURLWithPath: deep), remoteRoot]
    let parentFirstOrder = [remoteSame, deep, shallow].sorted {
        MediaSorting.compareFolderPaths($0, $1, selectedRoots: parentBeforeChild) == .orderedAscending
    }
    #expect(parentFirstOrder == [shallow, deep, remoteSame])

    // 2. Child added before parent: earlier child row (index 0) beats sibling brought in by parent row (index 1).
    let childBeforeParent = [URL(fileURLWithPath: deep), mediaRoot]
    let childFirstOrder = [shallow, deep].sorted {
        MediaSorting.compareFolderPaths($0, $1, selectedRoots: childBeforeParent) == .orderedAscending
    }
    #expect(childFirstOrder == [deep, shallow])

    // 3. Same root & same depth: compare direct parent first, then walk upward if direct parents tie.
    let aZ = "/Media/影视/A系列/Z合集/Season 1"
    let bA = "/Media/影视/B系列/A合集/Season 1"
    let aSame = "/Media/影视/A系列/合集/Season 1"
    let bSame = "/Media/影视/B系列/合集/Season 1"
    let rootItself = "/Media/影视/Season 1"
    let rootSelfAdded = URL(fileURLWithPath: rootItself)
    let nestedUnderSelf = "/Media/影视/Season 1/Season 1"

    let sameDepthOrder = [aZ, bA].sorted {
        MediaSorting.compareFolderPaths($0, $1, selectedRoots: [mediaRoot]) == .orderedAscending
    }
    #expect(sameDepthOrder == [bA, aZ])

    let ancestorEscalationOrder = [bSame, aSame].sorted {
        MediaSorting.compareFolderPaths($0, $1, selectedRoots: [mediaRoot]) == .orderedAscending
    }
    #expect(ancestorEscalationOrder == [aSame, bSame])

    let selfVsSubfolder = [nestedUnderSelf, rootItself].sorted {
        MediaSorting.compareFolderPaths($0, $1, selectedRoots: [rootSelfAdded]) == .orderedAscending
    }
    #expect(selfVsSubfolder == [rootItself, nestedUnderSelf])
}

@Test
func oldestAndLatestAddedAreStrictReversesAcrossBatchesAndMixedTimestampPrecision() {
    let rootA = URL(fileURLWithPath: "/BatchA")
    let rootB = URL(fileURLWithPath: "/BatchB")
    let folders = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/BatchB/Show B",
            folderTitle: "Show B",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00.250Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/BatchA/Bang Dream!",
            folderTitle: "Bang Dream!",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/BatchB/Show A",
            folderTitle: "Show A",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00.250Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/BatchA/Ave Mujica",
            folderTitle: "Ave Mujica",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-01T10:00:00Z"
        )
    ]

    let oldest = folders.sorted(by: .oldestAdded, selectedRoots: [rootA, rootB])
    let latest = folders.sorted(by: .latestAdded, selectedRoots: [rootA, rootB])

    #expect(oldest.map(\.folderTitle) == ["Ave Mujica", "Bang Dream!", "Show A", "Show B"])
    #expect(latest.map(\.folderTitle) == ["Show B", "Show A", "Bang Dream!", "Ave Mujica"])
    #expect(latest == Array(oldest.reversed()))
}

@Test
func cueFacetFolderOptionsMatchSelectedRootsOrderAndRemoteHostRootTitle() {
    let root1 = URL(fileURLWithPath: "/Root1")
    let root2 = URL(fileURLWithPath: "/Root2")
    let remoteRoot = URL.fromMediaPath("webdav://nas.local")
    let distribution = CueFacetDistribution(
        totalCount: 4,
        durationCounts: [:],
        characterCounts: [:],
        languageCounts: [:],
        watchStateCounts: [:],
        folderCounts: [
            "/Root2/Season 1": 1,
            "/Root1/B/Season 1": 1,
            "/Root1/Season 1": 1,
            "webdav://nas.local": 1
        ]
    )

    let options = CueFacetFolderOption.listed(
        emptyDistribution: distribution,
        snapshot: nil,
        selectedRoots: [root1, root2, remoteRoot]
    )
    #expect(options.map(\.title) == ["nas.local", "Season 1", "Season 1", "Season 1"])
    #expect(options.map(\.path) == [
        "webdav://nas.local",
        "/Root1/Season 1",
        "/Root1/B/Season 1",
        "/Root2/Season 1"
    ])
}

@Test
func recentWatchingSortUsesUnifiedNaturalAndBoundaryOrderForNeverPlayedAndTimestampTies() {
    let root1 = URL(fileURLWithPath: "/Root1")
    let root2 = URL(fileURLWithPath: "/Root2")
    let selectedRoots = [root1, root2]

    func makeItem(folderPath: String, title: String, updatedAt: String) -> RecentLibraryWatchingPresentation {
        RecentLibraryWatchingPresentation(
            videoFileID: 1,
            subtitleFileID: 1,
            videoPath: "\(folderPath)/ep01.mkv",
            videoName: "ep01.mkv",
            duration: 100,
            subtitlePath: "\(folderPath)/ep01.srt",
            subtitleFormat: .srt,
            displayTitle: "\(title) - 01",
            fileExtension: "mkv",
            folderPath: folderPath,
            folderTitle: title,
            episodeNumber: 1,
            positionMilliseconds: 0,
            playbackDuration: nil,
            startedAt: nil,
            completedAt: nil,
            updatedAt: updatedAt,
            coverPath: nil,
            coverRevision: nil
        )
    }

    let items = [
        makeItem(folderPath: "/Root1/Season 10", title: "Season 10", updatedAt: ""),
        makeItem(folderPath: "/Root1/Season 2", title: "Season 2", updatedAt: ""),
        makeItem(folderPath: "/Root2/Ave Mujica", title: "Ave Mujica", updatedAt: ""),
        makeItem(folderPath: "/Root1/Ave Mujica", title: "Ave Mujica", updatedAt: ""),
        makeItem(folderPath: "/Root2/PlayedTie", title: "PlayedTie", updatedAt: "2026-10-01T10:00:00Z"),
        makeItem(folderPath: "/Root1/PlayedTie", title: "PlayedTie", updatedAt: "2026-10-01T10:00:00Z"),
        makeItem(folderPath: "/Root1/Latest", title: "Latest", updatedAt: "2026-10-01T10:00:00.500Z")
    ]

    let sorted = items.sorted {
        MediaSorting.compareRecentWatching($0, $1, selectedRoots: selectedRoots)
    }
    #expect(sorted.map(\.folderPath) == [
        "/Root1/Latest",
        "/Root1/PlayedTie",
        "/Root2/PlayedTie",
        "/Root1/Ave Mujica",
        "/Root2/Ave Mujica",
        "/Root1/Season 2",
        "/Root1/Season 10"
    ])
}

@Test
func librarySortOrderFewestAndMostVideosBreakTiesByDefaultOrderAscending() {
    let root1 = URL(fileURLWithPath: "/Root1")
    let root2 = URL(fileURLWithPath: "/Root2")
    let selectedRoots = [root1, root2]
    let folders = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Zeta",
            folderTitle: "Zeta",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 2,
            indexedAt: "2026-10-01T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root2/Ave Mujica",
            folderTitle: "Ave Mujica",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 2,
            indexedAt: "2026-10-02T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Ave Mujica",
            folderTitle: "Ave Mujica",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 2,
            indexedAt: "2026-10-03T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Single",
            folderTitle: "Single",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            indexedAt: "2026-10-04T10:00:00Z"
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Long Series",
            folderTitle: "Long Series",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 12,
            indexedAt: "2026-10-05T10:00:00Z"
        ),
    ]

    let fewest = folders.sorted(by: .fewestVideos, selectedRoots: selectedRoots)
    let most = folders.sorted(by: .mostVideos, selectedRoots: selectedRoots)

    #expect(fewest.map(\.folderPath) == [
        "/Root1/Single",
        "/Root1/Ave Mujica",
        "/Root2/Ave Mujica",
        "/Root1/Zeta",
        "/Root1/Long Series",
    ])
    // Equal-count tie group keeps the exact same ascending Default Order in Most to Fewest too.
    #expect(most.map(\.folderPath) == [
        "/Root1/Long Series",
        "/Root1/Ave Mujica",
        "/Root2/Ave Mujica",
        "/Root1/Zeta",
        "/Root1/Single",
    ])
}

@Test
func naturalCompareLocksInvariantEnglishOrderAcrossDigitsLatinCJKPunctuationAndWidth() {
    let sortNaturally: ([String]) -> [String] = { values in
        values.sorted { MediaSorting.compareNamesNaturally($0, $1) == .orderedAscending }
    }

    // Numeric ordering and case-insensitive Latin ordering.
    #expect(sortNaturally(["Season 10", "Season 2", "Season 1"]) == ["Season 1", "Season 2", "Season 10"])
    #expect(sortNaturally(["zeta", "Alpha", "beta"]) == ["Alpha", "beta", "zeta"])

    // All Latin A-Z names strictly precede all Simplified/Traditional CJK names (never pinyin-interleaved).
    let latinNames = ["Alpha", "beta", "zeta"]
    let cjkNames = ["阿", "波", "一", "万", "萬"]
    let mixedSorted = sortNaturally(cjkNames + latinNames.reversed())
    #expect(Array(mixedSorted.prefix(latinNames.count)) == latinNames)
    for latin in latinNames {
        for cjk in cjkNames {
            #expect(MediaSorting.compareNamesNaturally(latin, cjk) == .orderedAscending)
            #expect(MediaSorting.compareNamesNaturally(cjk, latin) == .orderedDescending)
        }
    }

    // Folder comparison follows the same invariant Latin-before-CJK order.
    let sortedFolders = ["/Media/阿", "/Media/zeta", "/Media/波", "/Media/Alpha", "/Media/万"].sorted {
        MediaSorting.compareFolderPaths($0, $1) == .orderedAscending
    }
    #expect(Array(sortedFolders.prefix(2)) == ["/Media/Alpha", "/Media/zeta"])

    // Extension-stripped filenames with spaces and punctuation keep natural order.
    #expect(
        sortNaturally(["ep01.scjp copy 10", "ep01.scjp copy 2", "ep01.scjp copy", "ep01.scjp"])
            == ["ep01.scjp", "ep01.scjp copy", "ep01.scjp copy 2", "ep01.scjp copy 10"]
    )

    // Full-width and half-width characters align width-insensitively with deterministic forced ordering.
    #expect(MediaSorting.compareNamesNaturally("Ｓｅａｓｏｎ ２", "Season 10") == .orderedAscending)
    #expect(MediaSorting.compareNamesNaturally("Ａｌｐｈａ", "beta") == .orderedAscending)
    let widthTie = MediaSorting.compareNamesNaturally("Alpha", "Ａｌｐｈａ")
    #expect(widthTie != .orderedSame)
    #expect(MediaSorting.compareNamesNaturally("Ａｌｐｈａ", "Alpha") == (widthTie == .orderedAscending ? .orderedDescending : .orderedAscending))
}

@Test
func naturalCompareMatchesEnUSStandardComparatorAcrossMixedSamples() {
    let enUSLocale = Locale(identifier: "en_US")
    let standardOptions = String.Comparator(.localizedStandard).options
    #expect(standardOptions == [.caseInsensitive, .numeric, .widthInsensitive, .forcedOrdering])
    let enUSComparator = String.Comparator(options: standardOptions, locale: enUSLocale)
    let samples = [
        "1",
        "2",
        "10",
        "Season 2",
        "Season 10",
        "Ｓｅａｓｏｎ ２",
        "Alpha",
        "alpha",
        "Ａｌｐｈａ",
        "beta",
        "zeta",
        "ep01.scjp",
        "ep01.scjp copy",
        "ep01.scjp copy 2",
        "ep01.scjp copy 10",
        "阿",
        "波",
        "一",
        "万",
        "萬",
        "あいう",
        "カタカナ",
    ]

    for lhs in samples {
        for rhs in samples {
            #expect(MediaSorting.compareNamesNaturally(lhs, rhs) == enUSComparator.compare(lhs, rhs))
        }
    }

    let sortedByMediaSorting = samples.sorted { MediaSorting.compareNamesNaturally($0, $1) == .orderedAscending }
    let sortedByEnUS = samples.sorted(using: enUSComparator)
    #expect(sortedByMediaSorting == sortedByEnUS)
}

@Test
func librarySortOrderFewestAndMostSubtitlesBreakTiesByDefaultOrderAscending() {
    let root1 = URL(fileURLWithPath: "/Root1")
    let root2 = URL(fileURLWithPath: "/Root2")
    let selectedRoots = [root1, root2]
    let folders = [
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Zeta",
            folderTitle: "Zeta",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 5,
            subtitleCount: 4
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root2/Ave Mujica",
            folderTitle: "Ave Mujica",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 1,
            subtitleCount: 4
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Ave Mujica",
            folderTitle: "Ave Mujica",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 3,
            subtitleCount: 4
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Single",
            folderTitle: "Single",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 2,
            subtitleCount: 1
        ),
        CompleteLibraryFolderSummaryPresentation(
            folderPath: "/Root1/Multilingual",
            folderTitle: "Multilingual",
            coverPath: nil,
            coverRevision: nil,
            episodeCount: 2,
            subtitleCount: 18
        ),
    ]

    let fewest = folders.sorted(by: .fewestSubtitles, selectedRoots: selectedRoots)
    let most = folders.sorted(by: .mostSubtitles, selectedRoots: selectedRoots)

    #expect(fewest.map(\.folderPath) == [
        "/Root1/Single",
        "/Root1/Ave Mujica",
        "/Root2/Ave Mujica",
        "/Root1/Zeta",
        "/Root1/Multilingual",
    ])
    #expect(most.map(\.folderPath) == [
        "/Root1/Multilingual",
        "/Root1/Ave Mujica",
        "/Root2/Ave Mujica",
        "/Root1/Zeta",
        "/Root1/Single",
    ])
}
