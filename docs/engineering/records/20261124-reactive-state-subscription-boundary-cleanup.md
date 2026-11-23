# Reactive State Subscription Boundary Cleanup and Scoped Invalidation Isolation (Step 6.1)

- **Covering Requirement**: `docs/human/requirements/20261124-Engineering-Reactive State Subscription Boundary Cleanup And Scoped Invalidation Isolation.md`
- **Referenced Engineering Documents**: `docs/engineering/02_git_workflow.md`, `docs/engineering/04_architecture_rules.md`, `docs/engineering/06_testing_rules.md`
- **Referenced Reference Sources**: `@base-ui/react/floating-ui-react/components/FloatingRootStore.mjs`
- **Referenced Design Documents**: `docs/human/design/ui/UI Index.md`, `docs/human/design/ui/UI Design Rules.md`, `docs/human/design/ui/UI Interaction Rules.md`, `docs/human/design/ui/UI Layouts - Workbench.md`, `docs/human/design/ui/UI Layouts - Playback.md`
- **Branch / Baseline**: `main` (Step 5.3 baseline `65d49e8`; standalone requirement commit `a8eab67`)

## Outcome Summary

Completed Step `6.1` reactive subscription cleanup under Branch Path B (retaining the `macOS 13.0` minimum deployment target without `@Observable` or `Observation`): eliminated implicit cross-store SwiftUI view reads via `AppCoordinator` computed properties, narrowed root container/topbar and `PlaybackCommandPanel` subscriptions to scoped visibility centers and active child views, updated `docs/engineering/04_architecture_rules.md` Section 7, and added headless pure-logic isolation unit tests.

### 1. Eliminated Implicit Cross-Store SwiftUI View Reads via `AppCoordinator`

- **Unified Playback Visibility State (`Playback/PlaybackStore.swift`, `App/AppDelegate.swift`, `Workbench/ContentView.swift`, `Workbench/WorkbenchWorkspaceView.swift`, `Library/WorkbenchRecentView.swift`)**:
  - Extended `PlaybackRouteVisibilityStore` with `isPlaybackPageVisible`, `isCommandPanelPresented`, and `isSubtitleFocusOverlayPresented`, synchronized inside `PlaybackStore` `didSet` handlers only when boolean state flips.
  - Injected `appState.playback.routeVisibility` into the main window environment in `AppDelegate.createMainWindow`, replaced `appState.hasPlaybackSelection` in `ContentRootView` and `appState.isPlaybackPageVisible` in `WorkbenchWorkspaceView` with `playbackRouteVisibility.isPlaybackPageVisible`, and fixed missing playback visibility observation in `WorkbenchRecentView.onChange(of: playbackRouteVisibility.isPlaybackPageVisible)`.
- **Relocated Route Hold, Unknown Route, Onboarding, and File Status Resolution (`App/WorkbenchLayoutState.swift`, `Indexing/IndexingStore.swift`, `Library/LibraryStore.swift`, `Library/LibraryStore+Execution.swift`, `Excerpt/ExcerptStore.swift`)**:
  - Moved `heldWorkbenchRoute` into `WorkbenchRouteState` (automatically cleared on navigating away in `show(_:)` and rewritten in `WorkbenchLayoutState.rewriteFolderPaths(_:)`), removed `library.heldWorkbenchRouteProvider` closure bridging in favor of a weak `routeState` reference, and consolidated `isRouteUnknown(...)` on `WorkbenchRouteState` for `WorkbenchFileView`, `WorkbenchLibraryView`, `WorkbenchExcerptListSurfaceView`, `WorkbenchWorkspaceView`, and `AppCoordinator`.
  - Moved `currentFileStatusInfo`, `canOpenFileStatusTaskDetail`, and `showsFileZeroFolderStatusIndicator` into `IndexingStore`; moved no-folder onboarding and folder-summary playback queries into `LibraryStore` and `ExcerptStore`; removed the replaced view-facing computed properties (`hasLibraryFolderGroups`, `heldWorkbenchRoute`, `isWorkbenchRouteUnknown`, `showsNoFolder*`, `showsFileZeroFolderStatusIndicator`, `currentFileStatusInfo`, `canOpenFileStatusTaskDetail`, `recentLibraryWatchingItem`, `isLibraryFolderSummaryPlaybackEnabled`) from `AppCoordinator` extensions; updated `WorkbenchSearchView` to read `indexing.selectedFolders` directly and `PlaybackCueFooter` to observe `PlaybackShortcutStore`.
- **Fixed Playback Chrome Playlist & Excerpt Facet Distribution Subscriptions (`Playback/PlaybackStore.swift`, `Playback/Chrome/PlaybackChromeView.swift`, `Shared/WorkbenchSchemaSearch/CueFacetFilterPanel.swift`, `Excerpt/WorkbenchExcerptTableView.swift`)**:
  - Added `isVideoPlaylist` to `PlaybackChromeSnapshot` (populated in `AppCoordinator.setPlaybackChromeSnapshot`) so `PlaybackChromeControls.appState(...)` stops reading unpublished `appState.isLibraryPlaybackActive`.
  - Replaced `appState.search.emptySearchFacetDistribution` and `appState.cueContent` in `ExcerptFacetFilterDialog` and `WorkbenchExcerptTableContent` with scoped `$emptySearchFacetDistribution` Combine observation on `SearchStore` and `excerptStore.cueContentStore`.

### 2. Narrowed Root Window Hosts & Sunk `PlaybackCommandPanel` Subscriptions

- **Root Chrome & Toast Hosts (`Workbench/ContentView.swift`, `Shared/TopbarAppEntries.swift`, `Playback/PlaybackPage.swift`, `Playback/PlaybackVideoStage.swift`)**:
  - Switched `ContentToastLayerHost` and `CommandPanelEntryButton` from observing full `PlaybackStore` to observing `PlaybackRouteVisibilityStore`, and removed `@ObservedObject` on `appState` in `ContentRootView`, `ContentDialogLayerHost`, `PlaybackPageView`, and `PlaybackVideoStage`.
- **Lightweight Dialog Centers (`Library/LibraryStore.swift`, `Excerpt/ExcerptStore.swift`, `Workbench/ContentView.swift`)**:
  - Moved `coverEditingSession`, `renameSession`, and `listEditorSession` into dedicated `LibraryCoverEditingDialogCenter`, `LibraryRenameDialogCenter`, and `ExcerptListEditorDialogCenter` instances while preserving `LibraryStore`/`ExcerptStore` forwarding properties, and removed `@EnvironmentObject libraryStore` and `@EnvironmentObject excerptStore` subscriptions from `ContentDialogLayerHost`.
- **Command Panel Child-View Subscription Sinking (`Playback/SubtitleFocus/PlaybackCommandPanel.swift`, `App/AppCoordinator+PlaybackCommandPanel.swift`)**:
  - Removed `@ObservedObject` from `indexingStore`, `searchStore`, `libraryStore`, and `excerptStore` on the outer `PlaybackCommandPanel` container, sinking `LibraryStore`/`ExcerptStore`/`IndexingStore` observation down into `PlaybackCommandPanelRecentVideos` and `PlaybackCommandPanelRecentExcerpts` via shared `LibraryStore`/`ExcerptStore` query methods.

### 3. Architecture Rules & Headless Pure-Logic Isolation Verification

- Updated `docs/engineering/04_architecture_rules.md` Section 7 to prohibit exposing cross-store view computed properties on `AppCoordinator` and to forbid root window hosts or container overlays from directly subscribing to coarse business stores.
- Updated `WorkbenchRouteUnknownTests`, `WorkbenchInvalidationTests`, `LibraryFolderRemovalTests`, `ExcerptListEditorTests`, `PlaybackLibraryChangeTests`, and `RecentPlaybackSessionRegressionTests` for relocated `heldWorkbenchRoute`, `isRouteUnknown`, and store query entry points, and added `apps/macos-native/Tests/CueSeekerAppTests/SubscriptionBoundaryIsolationTests.swift`.
- Changelog evaluation (`docs/engineering/01_documentation_rules.md` Section 7): omitted `docs/changelog.md` entry because Step `6.1` is an internal subscription-boundary refactor with no user-visible behavior change while Milestone 6 remains in progress pending Step `6.2`.

## Verification

- `./scripts/verify_engineering_doc_lang.sh`: passed with exit code `0`.
- `./scripts/test_verify_commit_msg.sh`: passed with `23 passed, 0 failed`.
- `swift build --package-path apps/macos-native`: passed with exit code `0`.
- Headless pure-logic filtered test run (`swift test --package-path apps/macos-native --filter "SubscriptionBoundaryIsolationTests|WorkbenchLayoutStateTests|PlaybackStoreTests|SettingsStoreSearchTests|FileRouteNavigationTests|WorkbenchRouteUnknownTests|WorkbenchInvalidationTests|ExcerptListEditorTests|PlaybackLibraryChangeTests|RecentPlaybackSessionRegressionTests|NoFolderOnboardingAndFileEmptyStateTests|LibraryCoverEditingWorkflowTests|removingARoot|libraryFolderRemoval|addingOrRemovingEmptyFolder"`): **`96/96` passed** in `2.013s` (including all 3 tests in `SubscriptionBoundaryIsolationTests`).
- Earlier broader filter including `LibraryFolderRemovalTests` (`100/101` passed in `2.500s`) showed only 1 pre-existing failure at `LibraryFolderRemovalTests.swift:693` (`renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch`, trailing-slash comparison mismatch between `IndexingStore`'s `URL.fromMediaPath` and test `URL(..., isDirectory: true)` fixtures from baseline `b0a17a1`, unrelated to Step `6.1`).
