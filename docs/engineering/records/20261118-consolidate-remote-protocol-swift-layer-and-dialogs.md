# 2026-11-18 Step 3 Consolidation of Remote Protocol Swift Layer and Dialogs

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Database Domain Wrapper And Remote Protocol Boilerplate Consolidation.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-step commit `cc7d35a`)

## Scope

Execute only Step 3 of the consolidation requirement across `apps/macos-native/Sources/` and `apps/macos-native/Tests/`:
- Eliminate isomorphic boilerplate across WebDAV, SMB, FTP, and NFS Swift clients, configuration stores, and address helpers in `CueSeekerCore`.
- Introduce a lightweight path-prefix protocol router (`RemoteMediaProtocol` and `RemoteMediaRouter`) inside `RemoteFolderCommon.swift` to flatten four-way protocol switches in indexing, renaming, library configuration cleanup, and playback stream resolution.
- Consolidate duplicated session state and coordinator forwarding across the four remote folder connection dialogs (`WebDAVFolderDialog`, `SMBFolderDialog`, `FTPFolderDialog`, `NFSFolderDialog`) with zero UI layout, localization key, or `accessibilityIdentifier` changes.
- Leave `CSMBClient` C code (Step 5), database domain wrappers (Step 4), and `docs/human/` untouched.

## Summary of Changes

1. **Unified Core Primitives and `WebDAVConfigurationStore` in `RemoteFolderCommon.swift` and Protocol Clients**:
   - `apps/macos-native/Sources/CueSeekerCore/RemoteFolderCommon.swift`:
     - Added `RemoteMediaProtocol` (`webdav`, `smb`, `ftp`, `nfs`) and `URL.remoteMediaProtocol` plus shared remote path/URL normalization extensions consolidated from `WebDAVSupport.swift`.
     - Added default `RemoteRootConfigurable.rootURL`, `normalizeForStorage(canonicalRootPath:)`, and `applyFolderPathPrefixRewrite(from:to:newLeafName:)` hooks, and added `allowHostPortFallback` and `RemoteRootConfigurationStoreProtocol` conformance to `RemoteRootConfigStore`.
     - Added `RemoteFileSizeCache`, `RemoteStatProbe`, `RemoteDirectoryListingHelper.buildRootFolderBrowserItems` / `parentDirectoryItems`, `RemoteAddressParser.appendingChildComponent`, `RemoteMediaStreamServer.resolveLoopbackPlayableInput`, and internal `RemoteProtocolClient`.
     - Narrowed `RemoteAddressParser.isValidNonIPv6Host` to `private` after verifying zero external callers.
   - `apps/macos-native/Sources/CueSeekerCore/WebDAVSupport.swift`:
     - Conformed `WebDAVRootConfig` to `RemoteRootConfigurable` with computed `port` (not persisted in JSON), preserving `webdavRootConfigs` UserDefaults persistence, `davRootPath` prefix-rewrite overrides, and `WebDAVConfigurationStore.httpHeaders(forMediaPath:)`.
     - Rewired `WebDAVConfigurationStore` to `RemoteRootConfigStore<WebDAVRootConfig>` (`allowHostPortFallback: false`).
     - Removed verified zero-caller methods (`WebDAVSubtitleCache.loadData`, no-op `WebDAVSubtitleCache.removeCachedSubtitles(forRootURL:)`, `WebDAVClient.validateDirectory`, `verifyPropfindCollection`, `listDirectoryItems(at:)`), merged `propfindFirstEntry`, and delegated `WebDAVClient.resolvePlayableInput(for:)` strictly to HTTP(S) WebDAV playback.
   - `apps/macos-native/Sources/CueSeekerCore/SMBSupport.swift`, `FTPSupport.swift`, and `NFSSupport.swift`:
     - Adopted `RemoteRootConfigurationStoreProtocol`, `RemoteProtocolClient`, `RemoteFileSizeCache`, `RemoteStatProbe`, `RemoteDirectoryListingHelper`, `RemoteAddressParser.appendingChildComponent`, and `RemoteMediaStreamServer.shared.resolveLoopbackPlayableInput` while preserving constructor custom-backend injection and `SMBHostResolver.invalidateCachedHost`.

2. **Protocol Routing and Four-Way Branch Flattening**:
   - `apps/macos-native/Sources/CueSeekerCore/RemoteFolderCommon.swift`: added `RemoteMediaRouter` (with custom client/store initializer compatibility for tests and `AppCoordinator`).
   - Flattened four-way remote protocol branches in `SubtitleIndexer.swift`, `LibraryRename.swift`, `IndexingDatabase+LibraryHierarchy.swift`, `LibraryRootGroups.swift`, `LibraryDatabase.swift`, `AppCoordinator.swift`, `AppCoordinator+Indexing.swift`, `AppCoordinator+LibraryRename.swift`, `IndexingStore.swift`, and `WorkbenchFileView.swift`.
   - Replaced direct `WebDAVClient.shared.resolvePlayableInput(for:)` calls across `PlaybackPlayer.swift`, `PlaybackVideoMetadataIndexer.swift`, `LibraryCoverIndexer.swift`, `SubtitleScreenshotExporter.swift`, `AnkiPackageExporter.swift`, and `AppCoordinator+Playback.swift` with `RemoteMediaRouter.shared.resolvePlayableInput(for:)`.

3. **Remote Folder Dialog Session and Coordinator Consolidation**:
   - `apps/macos-native/Sources/CueSeekerApp/Library/RemoteFolderDialogSharedViews.swift` and `LibraryStore.swift`: replaced `RemoteFolderDialogSessionProtocol` with `RemoteFolderDialogSessionBase` / `RemoteFolderDialogSession<Config>` and unified `RemoteFolderDialogCenter` to a single `@Published var activeSession: RemoteFolderDialogSessionBase?`.
   - `apps/macos-native/Sources/CueSeekerApp/Library/{WebDAVFolderDialog,SMBFolderDialog,FTPFolderDialog,NFSFolderDialog}.swift`: kept each dialog's form inputs, localized keys, accessibility identifiers, and visual layout unchanged while inheriting shared browser state from `RemoteFolderDialogSessionBase`.
   - `apps/macos-native/Sources/CueSeekerApp/App/AppCoordinator+RemoteFolderDialogs.swift`, `AppCoordinator+WorkbenchAccessibility.swift`, and `Workbench/ContentView.swift`: collapsed 32 protocol-specific dialog methods into 6 unified methods (`openRemoteFolderDialog(for:)`, `closeRemoteFolderDialog()`, `confirmRemoteFolderDialog(_:)`, `navigateBackInRemoteFolderDialog(_:)`, `openRemoteSubfolder(_:in:)`, `navigateRemoteBreadcrumb(to:in:)`) and consolidated accessibility dispatch.

4. **Test Updates**:
   - Updated `WebDAVSupportTests.swift` (`connectAndBrowseDirectory` replacements plus `webdavConfigurationStorePreservesLegacyJSONSchemaDavRootRewriteAndHTTPHeaders` verifying `webdavRootConfigs` round-trip without `"port"`), `WebDAVFolderDialogTests.swift`, `SMBFolderDialogTests.swift`, `FTPNFSFolderDialogTests.swift`, and `FileRouteNavigationTests.swift` to call the unified APIs.

## Verification

- **Build Check**:
  - Command: `swift build --package-path apps/macos-native && swift build --package-path apps/macos-native --product SearchBench`
  - Result: Both `CueSeeker` (`16.46s`) and `SearchBench` (`0.26s`) built with exit code `0`.
- **Targeted Remote Protocol, Indexing, Rename, Dialog, and Route Tests**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "WebDAV|SMB|FTP|NFS|Remote|LibraryRename|SubtitleIndexer|FileRouteNavigationTests"`
  - Result: `98` of `98` Swift Testing tests passed in `1.503s` (up from `86` pre-edit tests).
- **Full Headless Test Suite (Skipping Windowed `DebugE2EControllerTests`)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests`
  - Result: Executed cleanly after updating `WebDAVSupportTests`: `24` of `24` XCTest cases passed (`0.026s`); `1054` Swift Testing tests ran (`1045` passed in `49.395s`, `10` issues across the exact `9` unmodified pre-existing failing tests already present on `146bc75` / `cc7d35a`: `LibraryFolderAdditionTests` `3` tests / `4` issues, `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` `1` issue, `PlaybackPlaylistSourceTests` `3` tests / `3` issues, `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench` `1` issue, and `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts` `1` issue). Zero regressions vs baseline. (An earlier full sweep hit one transient ordering failure in `TaskQueueStoreTests.deletingARecordRemovesItFromTheHistoryAndTheDatabase`, which passed in isolated `TaskQueueStoreTests` (`34/34` in `0.229s`) and in the final full sweep.)
- **Engineering Documentation Language Check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-consolidate-remote-protocol-swift-layer-and-dialogs.md`.

## Outcome

Step 3 is complete (`35` modified code/test files with `1745` insertions and `2504` deletions prior to adding this record, plus `1` engineering record): core remote protocol helpers and `WebDAVConfigurationStore` reuse are unified under `RemoteFolderCommon.swift`, four-way protocol branches are flattened via `RemoteMediaRouter`, remote dialog sessions and coordinator handlers are consolidated without altering dialog UI behavior, all builds succeed, and headless tests show zero regressions against `cc7d35a`.
