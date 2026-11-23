import Combine
@testable import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct SubscriptionBoundaryIsolationTests {
    private func withIsolatedUserDefaults(
        _ body: (UserDefaults) throws -> Void
    ) throws {
        let suiteName = "SubscriptionBoundaryIsolationTests-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        defer {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        }
        try body(userDefaults)
    }

    @Test
    func playbackStoreMenusAndErrorsDoNotInvalidateRouteVisibilityStore() throws {
        try withIsolatedUserDefaults { userDefaults in
            let playback = PlaybackStore(userDefaults: userDefaults)
            let visibility = playback.routeVisibility
            var playbackInvalidations = 0
            var visibilityInvalidations = 0
            let playbackCancellable = playback.objectWillChange.sink {
                playbackInvalidations += 1
            }
            let visibilityCancellable = visibility.objectWillChange.sink {
                visibilityInvalidations += 1
            }
            defer {
                playbackCancellable.cancel()
                visibilityCancellable.cancel()
            }

            // Unrelated chrome/menu/error/status changes invalidate PlaybackStore but stay isolated from routeVisibility.
            playback.openSpeedMenu()
            playback.closeSpeedMenu()
            playback.showError("Temporary error", on: .notInLibrary)
            playback.clearError(on: .notInLibrary)
            playback.playbackStatus = .playing
            #expect(playbackInvalidations > 0)
            #expect(visibilityInvalidations == 0)
            #expect(!visibility.isPlaybackPageVisible)

            // Snapshot updates toggle hasPlaybackSelection once and ignore duplicate snapshots.
            let librarySnapshot = PlaybackChromeSnapshot(
                displayTitle: "Episode 1",
                canGoPrevious: false,
                canGoNext: true,
                hasPlaybackSelection: true,
                isCueQueuePlayback: false,
                isVideoPlaylist: true
            )
            playback.setChromeSnapshot(librarySnapshot)
            #expect(visibilityInvalidations == 1)
            #expect(visibility.hasPlaybackSelection)
            #expect(!visibility.isPlaybackPageVisible)
            #expect(playback.chromeSnapshot.isVideoPlaylist)

            playback.setChromeSnapshot(librarySnapshot)
            #expect(visibilityInvalidations == 1)

            // Expanding playback surface flips isPlaybackPageVisible once.
            playback.isPlaybackSurfaceExpanded = true
            #expect(visibilityInvalidations == 2)
            #expect(visibility.isPlaybackPageVisible)

            // Command panel visibility flips only on open and dismiss, not internal page transitions.
            playback.presentCommandPanel(
                PlaybackCommandPanelPresentation(
                    page: .root,
                    query: "",
                    selectedOrdinal: 0,
                    resumesPlaybackOnDismiss: false
                )
            )
            #expect(visibility.isCommandPanelPresented)
            #expect(visibilityInvalidations == 3)

            playback.presentCommandPanel(
                PlaybackCommandPanelPresentation(
                    page: .recentVideos,
                    query: "",
                    selectedOrdinal: 0,
                    resumesPlaybackOnDismiss: false
                )
            )
            #expect(visibilityInvalidations == 3)

            playback.dismissCommandPanel()
            #expect(!visibility.isCommandPanelPresented)
            #expect(visibilityInvalidations == 4)

            // Subtitle focus overlay visibility flips only on open and release.
            let session = playback.beginSubtitleFocusSession(
                openSnapshot: PlaybackSubtitleFocusOpenSnapshot(
                    source: SubtitleFocusSourceIdentity(
                        videoPath: "/Media/A.mkv",
                        subtitlePath: "/Media/A.srt",
                        subtitleFormat: .srt
                    ),
                    timestampMilliseconds: 1_000,
                    wasPlaying: false
                )
            )
            #expect(session != nil)
            #expect(visibility.isSubtitleFocusOverlayPresented)
            #expect(visibilityInvalidations == 5)

            if let session {
                playback.releaseSubtitleFocusSession(session)
            }
            #expect(!visibility.isSubtitleFocusOverlayPresented)
            #expect(visibilityInvalidations == 6)
        }
    }

    @Test
    func libraryAndExcerptSearchAndListMutationsDoNotInvalidateDialogCenters() throws {
        try withIsolatedUserDefaults { userDefaults in
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("SubscriptionIsolation-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let library = LibraryStore(
                userDefaults: userDefaults,
                libraryCoverDirectory: tempDir
            )
            let excerpt = ExcerptStore(
                userDefaults: userDefaults,
                databaseURL: tempDir.appendingPathComponent("CueSeeker.sqlite"),
                coverStorage: ExcerptListCoverStorage(coverDirectory: tempDir)
            )

            var coverDialogInvalidations = 0
            var renameDialogInvalidations = 0
            var listEditorDialogInvalidations = 0
            var libraryStoreInvalidations = 0
            var excerptStoreInvalidations = 0

            let c1 = library.coverEditingDialog.objectWillChange.sink { coverDialogInvalidations += 1 }
            let c2 = library.renameDialog.objectWillChange.sink { renameDialogInvalidations += 1 }
            let c3 = excerpt.listEditorDialog.objectWillChange.sink { listEditorDialogInvalidations += 1 }
            let c4 = library.objectWillChange.sink { libraryStoreInvalidations += 1 }
            let c5 = excerpt.objectWillChange.sink { excerptStoreInvalidations += 1 }
            defer {
                c1.cancel()
                c2.cancel()
                c3.cancel()
                c4.cancel()
                c5.cancel()
            }

            // Library/Excerpt search drafts, sort orders, and overview updates never invalidate dialog centers.
            library.overviewSearchDraft = "Show"
            library.sortOrder = .latestAdded
            library.completeLibraryFolderSummaries = [
                CompleteLibraryFolderSummaryPresentation(
                    folderPath: "/Media/Show",
                    folderTitle: "Show",
                    coverPath: nil,
                    coverRevision: nil,
                    episodeCount: 2
                ),
            ]
            excerpt.overviewSearchDraft = "Favorites"
            excerpt.overviewSortOrder = .latestCreated
            excerpt.tableSearchDraft = "hello"
            excerpt.tableDataRevision += 1

            #expect(coverDialogInvalidations == 0)
            #expect(renameDialogInvalidations == 0)
            #expect(listEditorDialogInvalidations == 0)

            let baselineLibraryInvalidations = libraryStoreInvalidations
            let baselineExcerptInvalidations = excerptStoreInvalidations

            // Dialog session opens/closes notify only the lightweight dialog centers.
            library.coverEditingSession = LibraryCoverEditingSession(
                target: .video(path: "/Media/Show/Ep1.mkv"),
                currentCoverPath: nil,
                currentCoverRevision: nil
            )
            library.renameSession = LibraryRenameSession(
                rootFolder: URL(fileURLWithPath: "/Media/Show")
            )
            excerpt.listEditorSession = ExcerptListEditorSession(mode: .newList)

            #expect(coverDialogInvalidations == 1)
            #expect(renameDialogInvalidations == 1)
            #expect(listEditorDialogInvalidations == 1)
            #expect(libraryStoreInvalidations == baselineLibraryInvalidations)
            #expect(excerptStoreInvalidations == baselineExcerptInvalidations)
        }
    }

    @Test
    func workbenchRouteStateHeldRouteClearsOnNavigationAndRewritesOnRename() throws {
        try withIsolatedUserDefaults { userDefaults in
            let layout = WorkbenchLayoutState(userDefaults: userDefaults)
            let originalRoute = WorkbenchRoute.libraryFolder(folderPath: "/Media/Show")
            layout.navigate(to: originalRoute)
            layout.route.heldWorkbenchRoute = originalRoute

            #expect(!layout.route.isRouteUnknown(
                originalRoute,
                selectedFolders: [],
                completeLibraryStatus: .completed,
                completeLibraryFolderSummaries: []
            ))

            layout.rewriteFolderPaths([
                LibraryRenameStep(oldPath: "/Media/Show", newPath: "/Media/ShowRenamed"),
            ])
            let renamedRoute = WorkbenchRoute.libraryFolder(folderPath: "/Media/ShowRenamed")
            #expect(layout.currentRoute == renamedRoute)
            #expect(layout.route.heldWorkbenchRoute == renamedRoute)

            layout.navigate(to: .library)
            #expect(layout.route.heldWorkbenchRoute == nil)
            #expect(layout.route.isRouteUnknown(
                renamedRoute,
                selectedFolders: [],
                completeLibraryStatus: .completed,
                completeLibraryFolderSummaries: []
            ))
        }
    }
}
