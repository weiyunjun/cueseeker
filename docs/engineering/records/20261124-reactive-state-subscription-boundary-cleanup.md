# Reactive State Subscription Boundary Cleanup and Scoped Invalidation Isolation (Step 6.1)

- **Covering Requirement**: `docs/human/requirements/20261124-Engineering-Reactive State Subscription Boundary Cleanup And Scoped Invalidation Isolation.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `@base-ui/react/floating-ui-react/components/FloatingRootStore.mjs`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Layouts - Workbench.md`, `docs/human/design/ui/UI Layouts - Playback.md`
- **Branch / Baseline**: `main` (Step 5.3 baseline `65d49e8`; standalone requirement commit `a8eab67`; initial Step 6.1 commit `936ce9b`)

## Outcome Summary

Completed Step `6.1` reactive subscription cleanup under Branch Path B (retaining the `macOS 13.0` minimum deployment target without `@Observable` or `Observation`) and consolidated redundant wrappers per Occam's Razor: eliminated implicit cross-store SwiftUI view reads via `AppCoordinator`, narrowed root hosts and `PlaybackCommandPanel` subscriptions, unified dialog state into `LibraryDialogCenter`, synced `ExcerptStore.libraryFacetDistribution` directly from `SearchStore`, removed cross-store wrapper helpers and duplicate `panelModeProvider`, updated `docs/engineering/04_architecture_rules.md` Section 7, and verified pure-logic isolation unit tests.

### 1. Eliminated Implicit Cross-Store SwiftUI View Reads via `AppCoordinator`

- **Unified Playback Visibility State (`Playback/PlaybackStore.swift`, `App/AppDelegate.swift`, `Workbench/ContentView.swift`, `Workbench/WorkbenchWorkspaceView.swift`, `Library/WorkbenchRecentView.swift`)**:
  - Extended `PlaybackRouteVisibilityStore` with `isPlaybackPageVisible`, `isCommandPanelPresented`, and `isSubtitleFocusOverlayPresented`, updated inside `PlaybackStore` `didSet` hooks only on boolean transitions.
  - Injected `appState.playback.routeVisibility` into the main window environment in `AppDelegate.createMainWindow`, replaced `appState.hasPlaybackSelection` in `ContentRootView` and `appState.isPlaybackPageVisible` in `WorkbenchWorkspaceView` with `playbackRouteVisibility.isPlaybackPageVisible`, and fixed missing playback visibility observation in `WorkbenchRecentView.onChange(of: playbackRouteVisibility.isPlaybackPageVisible)`.
- **Scoped Route Hold, Single-Domain Missing Checks & Direct Store Reads (`App/WorkbenchLayoutState.swift`, `Indexing/IndexingStore.swift`, `Library/LibraryStore.swift`, `Library/LibraryStore+Execution.swift`, `Excerpt/ExcerptStore.swift`)**:
  - Moved `heldWorkbenchRoute` onto `WorkbenchRouteState` (cleared when leaving the held route in `show(_:)` and rewritten in `WorkbenchLayoutState.rewriteFolderPaths(_:)`), replaced `library.heldWorkbenchRouteProvider` and duplicate `library.panelModeProvider` with `weak var routeState: WorkbenchRouteState?`, and exposed minimal `WorkbenchRouteState.isHeld(_:)` paired with single-domain missing checks (`IndexingStore.isRootFolderMissing(_:)`, `ExcerptStore.isExcerptListMissing(_:)`, and `LibraryStore.isLibraryFolderMissing(_:selectedFolders:)`).
  - Moved `currentFileStatusInfo`, `canOpenFileStatusTaskDetail`, and `showsFileZeroFolderStatusIndicator` into `IndexingStore`, moved `recentWatchingItem(forFolderPath:)`, `isFolderSummaryPlaybackEnabled(forFolderPath:)`, `commandPanelRecentVideos`, and `isCommandPanelRecentVideosLoading(heldPage:hasSelectedFolders:)` into `LibraryStore`, moved `commandPanelRecentExcerpts` and `isCommandPanelRecentExcerptsLoading` into `ExcerptStore`, deleted replaced cross-store view computed properties from `AppCoordinator` extensions, expressed page-specific no-folder onboarding booleans directly inline at view call sites, updated `WorkbenchSearchView` to read `indexing.selectedFolders`, and updated `PlaybackCueFooter` to observe `PlaybackShortcutStore`.
- **Direct Playback Chrome Playlist Flag & `ExcerptStore.libraryFacetDistribution` Sync (`Playback/PlaybackStore.swift`, `Playback/Chrome/PlaybackChromeView.swift`, `App/AppCoordinator.swift`, `Shared/WorkbenchSchemaSearch/CueFacetFilterPanel.swift`, `Excerpt/WorkbenchExcerptTableView.swift`)**:
  - Added `isVideoPlaylist` to `PlaybackChromeSnapshot` so `PlaybackChromeControls.appState(...)` stops reading unpublished `appState.isLibraryPlaybackActive`.
  - Maintained `ExcerptStore.libraryFacetDistribution` via single-line `search.$emptySearchFacetDistribution.assign(to: &excerpt.$libraryFacetDistribution)` in `AppCoordinator.setupSettingsObservers()`, letting `WorkbenchExcerptTableContent` and `ExcerptFacetFilterDialog` read `excerptStore.libraryFacetDistribution` directly without prop-drilling `SearchStore` or `@State` + `.onReceive` mirrors (and replaced `appState.cueContent` with `excerptStore.cueContentStore`).

### 2. Narrowed Root Window Hosts & Sunk `PlaybackCommandPanel` Subscriptions

- **Root Chrome & Toast Hosts (`Workbench/ContentView.swift`, `Shared/TopbarAppEntries.swift`, `Playback/PlaybackPage.swift`, `Playback/PlaybackVideoStage.swift`)**:
  - Switched `ContentToastLayerHost` and `CommandPanelEntryButton` from observing full `PlaybackStore` to observing `PlaybackRouteVisibilityStore`, and removed `@ObservedObject` from `appState` on `ContentRootView`, `ContentDialogLayerHost`, `PlaybackPageView`, and `PlaybackVideoStage`.
- **Unified `LibraryDialogCenter` (`Library/LibraryStore.swift`, `App/AppCoordinator+RemoteFolderDialogs.swift`, `App/AppCoordinator+WorkbenchAccessibility.swift`, `App/AppCoordinator.swift`, `Workbench/ContentView.swift`)**:
  - Consolidated `FileDetailDialogCenter`, `LibraryCoverEditingDialogCenter`, `LibraryRenameDialogCenter`, and `RemoteFolderDialogCenter` into one `LibraryDialogCenter` (`library.dialogs`), paired with `ExcerptListEditorDialogCenter` on `ExcerptStore`; removed `@EnvironmentObject libraryStore` and `@EnvironmentObject excerptStore` subscriptions from `ContentDialogLayerHost`, reducing its observed library dialog centers from four to one `@ObservedObject var libraryDialogs: LibraryDialogCenter`; merged `library.dialogs.objectWillChange` and `excerpt.listEditorDialog.objectWillChange` into `AppCoordinator.setupInterfaceLayerObservers()`.
- **Command Panel Child-View Subscription Sinking (`Playback/SubtitleFocus/PlaybackCommandPanel.swift`, `App/AppCoordinator+PlaybackCommandPanel.swift`)**:
  - Removed `@ObservedObject` from `indexingStore`, `searchStore`, `libraryStore`, and `excerptStore` on outer `PlaybackCommandPanel`, sinking domain store observations directly into `PlaybackCommandPanelRoot`, `PlaybackCommandPanelSearchResults`, `PlaybackCommandPanelRecentVideos`, and `PlaybackCommandPanelRecentExcerpts`.

### 3. Architecture Rules & Source Line Delta

- Updated `docs/engineering/04_architecture_rules.md` Section 7 to prohibit exposing cross-store view computed properties on `AppCoordinator` and to forbid root window hosts or container overlays from directly subscribing to coarse business stores.
- Updated `SubscriptionBoundaryIsolationTests`, `WorkbenchLayoutStateTests`, `FileRouteNavigationTests`, `WorkbenchPageScrollbarTests`, `WorkbenchRouteUnknownTests`, `WorkbenchInvalidationTests`, `LibraryFolderRemovalTests`, `ExcerptListEditorTests`, `PlaybackLibraryChangeTests`, and `RecentPlaybackSessionRegressionTests`.
- **Source Diff (`apps/macos-native/Sources/`)**:
  - Simplification pass (`936ce9b..HEAD`): `18 files changed, 125 insertions(+), 331 deletions(-)` (net **`-206`** lines).
  - Cumulative Step `6.1` (`65d49e8..HEAD` / `a8eab67..HEAD`): `29 files changed, 388 insertions(+), 339 deletions(-)` (net **`+49`** lines).
- Changelog evaluation (`docs/engineering/01_documentation_rules.md` Section 7): omitted `docs/changelog.md` entry because Step `6.1` is an internal subscription-boundary refactor with no user-visible behavior change while Milestone 6 remains in progress pending Step `6.2`.

## Verification

- `./scripts/verify_engineering_doc_lang.sh`: passed with exit code `0`.
- `swift build --package-path apps/macos-native`: passed with exit code `0` (`7.23s`).
- Headless pure-logic filtered test run (`swift test --package-path apps/macos-native --filter "SubscriptionBoundaryIsolationTests|WorkbenchLayoutStateTests|PlaybackStoreTests|SettingsStoreSearchTests|FileRouteNavigationTests|WorkbenchRouteUnknownTests|WorkbenchInvalidationTests|ExcerptListEditorTests|PlaybackLibraryChangeTests|RecentPlaybackSessionRegressionTests|NoFolderOnboardingAndFileEmptyStateTests|LibraryCoverEditingWorkflowTests|WorkbenchPageScrollbarTests|WebDAVFolderDialogTests|SMBFolderDialogTests|FTPNFSFolderDialogTests|removingARoot|libraryFolderRemoval|addingOrRemovingEmptyFolder"`): **`106/106` passed** in `1.881s`.
