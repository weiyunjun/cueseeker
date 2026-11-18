# Consolidate C Remote Client Utilities and Swift Native Backend Bridges

- **Requirement:** `docs/human/requirements/20261118-Engineering-Database Domain Wrapper And Remote Protocol Boilerplate Consolidation.md` (Step 5 only)
- **Referenced Engineering Documents:**
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/04_architecture_rules.md`
  - `docs/engineering/06_testing_rules.md`
- **Base Commit:** `3240fd3` (`main`)

## Scope

Execute only Step 5 of the consolidation requirement across `apps/macos-native/Sources/CSMBClient/` and `apps/macos-native/Sources/CueSeekerCore/`:
- Extract shared private C helpers inside `CSMBClient` (`CSMBInternal.h` / `CSMBInternal.c`, hidden visibility, no public `CSMBClient.h` additions) to unify error message allocation/safe write, string/directory list dynamic growth and cleanup, and range-read offset bounds/chunk clamping across `CSMBClient.c`, `CNFSClient.c`, and `CFTPClient.c`.
- Keep protocol-specific state machines completely intact: `libsmb2` session pool/reconnect/anonymous null-password fallback memory, `libnfs` export cache/mount handle pool/NFSv3-to-NFSv4 fallback, and `libcurl` handle pool/`MLSD`-to-`LIST` fallback.
- Extract shared Swift C-bridge helpers in `CueSeekerCore` (`RemoteFolderCommon.swift`) to eliminate repeated `csmb_dir_list_t` / `csmb_share_list_t` traversal, C memory deallocation, `StreamBox` trampolines, and `csmb_error_code_t` / error string mapping across `NativeCSMBBackend`, `NativeNFSBackend`, and `NativeFTPBackend`.
- Leave `docs/human/` untouched.

## Summary of Changes

1. **Private `CSMBClient` C Utility Layer (`CSMBInternal.h`, `CSMBInternal.c`)**:
   - Created module-private `apps/macos-native/Sources/CSMBClient/CSMBInternal.h` and `CSMBInternal.c` using `__attribute__((visibility("hidden")))` (confirmed `private external` via `nm`, keeping public `include/CSMBClient.h` unchanged).
   - Consolidated common helpers:
     - `csmb_internal_strdup`, `csmb_internal_init_error`, `csmb_internal_clear_error`, and `csmb_internal_set_error`
     - `csmb_internal_trim_leading_slashes`
     - `csmb_internal_free_string_array`, `csmb_internal_copy_string_array`, `csmb_internal_string_list_append`
     - `csmb_internal_dir_list_append` (including empty/`.`/`..` filtering and OOM-safe `realloc`) and `csmb_internal_free_dir_list`
     - `csmb_internal_clamped_read_length`, `csmb_internal_clamp_chunk_size`, and `csmb_internal_min_u64_size`

2. **Adoption Across C Protocol Clients**:
   - `apps/macos-native/Sources/CSMBClient/CSMBClient.c`: delegated `csmb_set_error`, `csmb_free_share_list`, `csmb_free_dir_list`, share enumeration array append/copy/free, directory entry append, and `csmb_session_read_file_range` / `csmb_file_open` range/chunk clamping to `CSMBInternal`, while initializing `out_error_message` safely at all public entry points.
   - `apps/macos-native/Sources/CSMBClient/CNFSClient.c`: delegated `cnfs_set_error`, string array copy/free/append (`cnfs_get_exports_cached`, `cnfs_list_exports`), virtual/real directory entry list append (`cnfs_list_directory`), and `cnfs_read_file_range` / `cnfs_stream_file_range` range/chunk clamping to `CSMBInternal`.
   - `apps/macos-native/Sources/CSMBClient/CFTPClient.c`: delegated `cftp_set_error`, `csmb_internal_strdup`, `csmb_internal_trim_leading_slashes`, MLSD/LIST directory entry append (`csmb_internal_dir_list_append`), and `cftp_read_file_range` / `cftp_stream_write_cb` bounds clamping to `CSMBInternal`.

3. **Swift Native Backend C-Bridge Consolidation (`CueSeekerCore`)**:
   - `apps/macos-native/Sources/CueSeekerCore/RemoteFolderCommon.swift`: added internal `RemoteBridgeMappableError` and `RemoteCBridge` (`mapError`, `perform`, `listNames`, `listDirectory`, `stat`, `readRange`, `streamRange` with `withExtendedLifetime`).
   - `apps/macos-native/Sources/CueSeekerCore/SMBSupport.swift`, `NFSSupport.swift`, `FTPSupport.swift`: conformed `SMBError`, `NFSError`, and `FTPError` to `RemoteBridgeMappableError` and rewired `NativeCSMBBackend`, `NativeNFSBackend`, and `NativeFTPBackend` to use `RemoteCBridge`, removing duplicated `mapError`, `StreamBox`, buffer/error pointer cleanup, and `csmb_dir_list_t` / `csmb_share_list_t` loop boilerplate while preserving `NativeFTPBackend.decodeEntryName` and `NativeNFSBackend.cleanRelativePath`.

## Verification

- **Build Check**:
  - Commands: `swift build --package-path apps/macos-native && swift build --package-path apps/macos-native --product SearchBench`
  - Result: Both `CueSeeker` and `SearchBench` compiled cleanly with zero C warnings and exit code `0`.
- **Hidden Symbol Check**:
  - Command: `nm -m apps/macos-native/.build/arm64-apple-macosx/debug/CSMBClient.build/CSMBInternal.c.o`
  - Result: All `csmb_internal_*` symbols are `private external`.
- **Targeted Remote Protocol Tests**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --filter "SMB|NFS|FTP|WebDAV|Remote"`
  - Result: `34` of `34` Swift Testing tests passed in `1.041s` (matching baseline `34/34`).
- **Full Headless Test Suite (Skipping Windowed `DebugE2EControllerTests`)**:
  - Command: `swift test --package-path apps/macos-native --no-parallel --skip DebugE2EControllerTests`
  - Result: `24` of `24` XCTest cases passed (`0` failures); `1054` Swift Testing tests ran (`1045` passed in `51.236s`, `10` issues across the exact `9` pre-existing failing baseline tests from `3240fd3`: `LibraryFolderAdditionTests` `3` tests / `4` issues, `LibraryFolderRemovalTests.renameUpdatesFileSearchLibraryRecentAndExcerptInPlaceWithoutRerunningSearch` `1` issue, `PlaybackPlaylistSourceTests` `3` tests / `3` issues, `PlaybackReturnContextTests.searchingDuringPlaybackDoesNotMoveTheWorkbench` `1` issue, and `CueFacetCountCacheTests.watchStateChangesUpdateOnlyWatchFacetCounts` `1` issue). Zero regressions.
- **Engineering Documentation Language Check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/records/20261118-consolidate-c-remote-clients-and-native-bridges.md`.

## Outcome

Step 5 is complete across `9` source/header files plus `1` engineering record (`555 insertions(+), 781 deletions(-)` across the `7` modified existing source files): `CSMBClient` C utility boilerplate and `CueSeekerCore` native backend C-bridge conversion/error-mapping boilerplate are consolidated without altering any protocol-specific state machines or public C/Swift APIs, all builds succeed, and headless tests show zero regressions against `3240fd3`.
