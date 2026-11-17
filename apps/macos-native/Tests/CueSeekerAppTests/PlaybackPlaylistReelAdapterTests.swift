import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct PlaybackPlaylistReelAdapterTests {
    @Test
    func playbackPlaylistReelAdapterUsesResidentDatasetImmediately() throws {
        let source = playbackPlaylistReelSource(totalCount: 40)
        let window = try #require(source.makeSessionWindowStore())
        let adapter = PlaybackPlaylistReelAdapter(
            windowStore: window,
            showsCueGroup: false
        )

        #expect(adapter.snapshot.datasetID.base is String)
        #expect(adapter.snapshot.datasetID == AnyHashable(source.boundary.datasetID.uuidString))
        #expect(adapter.snapshot.loadedOrdinalRange == (0..<40))
        #expect(adapter.snapshot.isComplete)
        #expect(adapter.itemID(at: 20) == AnyHashable(PlaybackPlaylistItemIdentity.search(1_020)))
        let item = try #require(adapter.item(at: 20))
        #expect(adapter.cueResult(at: 20)?.metadata?.displayTitle == item.displayTitle)
        #expect(adapter.cueResult(at: 20)?.metadata?.timeRange == item.timeRange)
        #expect(adapter.cueResult(at: 20)?.additionalCueTexts == ["context-20"])
    }

    @Test
    func playbackPlaylistReelAdapterCueGroupToggleAdvancesRevisionWithoutChangingDataset() throws {
        let source = playbackPlaylistReelSource(totalCount: 3)
        let window = try #require(source.makeSessionWindowStore())
        let adapter = PlaybackPlaylistReelAdapter(
            windowStore: window,
            showsCueGroup: false
        )

        let beforeCueGroup = adapter.snapshot
        #expect(adapter.setShowsCueGroup(true))
        let withCueGroup = adapter.snapshot

        #expect(withCueGroup.datasetID == beforeCueGroup.datasetID)
        #expect(withCueGroup.generation == beforeCueGroup.generation)
        #expect(withCueGroup.revision == beforeCueGroup.revision + 1)
        #expect(!adapter.setShowsCueGroup(true))
    }

    @Test
    func playbackPlaylistReelAdapterInvalidationPreservesItsSessionWindow() throws {
        let source = playbackPlaylistReelSource(totalCount: 2)
        let originalBoundary = source.boundary
        let window = try #require(source.makeSessionWindowStore())
        let adapter = PlaybackPlaylistReelAdapter(
            windowStore: window,
            showsCueGroup: true
        )

        adapter.invalidate()

        #expect(adapter.snapshot.totalCount == 2)
        #expect(adapter.item(at: 0) == nil)
        #expect(window.item(at: 0)?.identity == .search(1_000))
        #expect(window.selectedOrdinal == 0)
        #expect(source.hasItems)
        #expect(source.boundary == originalBoundary)

        window.invalidate()
        let replacementWindow = try #require(source.makeSessionWindowStore())
        #expect(replacementWindow.snapshot.totalCount == 2)
        replacementWindow.invalidate()
    }

    private func playbackPlaylistReelSource(
        kind: PlaybackPlaylistSourceKind = .search,
        totalCount: Int
    ) -> PlaybackPlaylistSource {
        PlaybackPlaylistSource(kind: kind, totalCount: totalCount) { ordinal in
            guard ordinal >= 0, ordinal < totalCount else {
                return nil
            }
            let id = Int64(1_000 + ordinal)
            let primary = "primary-\(ordinal)"
            return PlaybackPlaylistItem(
                searchResult: SubtitleSearchResult(
                    entryID: id,
                    cueGroupID: id + 100,
                    cueEventIndex: ordinal,
                    cueDisplayOrder: 1,
                    primaryGroupIndex: 1,
                    subtitlePath: "/subtitle/\(id).ass",
                    subtitleFormat: .ass,
                    videoPath: "/video/\(id).mkv",
                    videoName: "\(id).mkv",
                    startMilliseconds: ordinal * 1_000,
                    endMilliseconds: ordinal * 1_000 + 500,
                    content: primary,
                    cueLines: ["context-\(ordinal)", primary],
                    cueGroupLines: ["context-\(ordinal)", primary],
                    searchRank: ordinal
                ),
                ordinal: ordinal
            )
        }
    }
}
