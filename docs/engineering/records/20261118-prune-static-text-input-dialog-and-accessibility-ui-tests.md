# 2026-11-18 Step 2 Pruning of Static Text Selection, Input Control, Dialog Hosting, and Accessibility Simulation Tests

- **Covering Requirement**: `docs/human/requirements/20261118-Engineering-Simulated UI Window And Interaction Test Suite Pruning.md`
- **Referenced Engineering Documents**:
  - `docs/engineering/02_git_workflow.md`
  - `docs/engineering/06_testing_rules.md`
- **Branch / Baseline**: `main` (pre-Step-2 commit `5d78fba`, requirement commit `2d5a8bc`)

## Scope

Execute Step 2 (P1) of the test-suite pruning requirement across the 21 targeted test files under `apps/macos-native/Tests/CueSeekerAppTests/` and synchronize the legacy window-popping `--skip` lists in `docs/engineering/02_git_workflow.md` and `docs/engineering/06_testing_rules.md`. Production source files under `apps/macos-native/Sources/`, unrelated test suites (including `DebugE2EControllerTests.swift`, latency/delay probes, and Step 3-5 files), and `docs/human/` remained untouched.

## Summary of Changes

1. **Whole-File Removals (14 files, `-9,279` lines)**:
   - Static text selection, input controls, control metrics/styles, dialog layers/fit, empty hint, and cover card hosting (10 files):
     - `WorkbenchSelectableTextTests.swift` (`-1,822`)
     - `SettingsAndDialogsStaticTextSelectionTests.swift` (`-1,499`)
     - `WorkbenchInputControlsTests.swift` (`-1,766`)
     - `WorkbenchControlMetricsTests.swift` (`-662`)
     - `WorkbenchCheckboxStyleTests.swift` (`-93`)
     - `WorkbenchDialogLayerTests.swift` (`-216`)
     - `WorkbenchDialogFitTests.swift` (`-59`)
     - `WorkbenchEmptyHintTests.swift` (`-297`)
     - `CoverSummaryCardTests.swift` (`-416`)
     - `LibraryCoverFrameTests.swift` (`-110`)
   - Full-UI keyboard accessibility focus-ring simulation (4 files):
     - `WorkbenchAccessibilityStep1Tests.swift` (`-786`)
     - `WorkbenchAccessibilityStep2Tests.swift` (`-456`)
     - `WorkbenchAccessibilityStep3Tests.swift` (`-364`)
     - `WorkbenchAccessibilityStep4Tests.swift` (`-733`)

2. **Pruned Headless Core Suites (7 files, `+126` / `-1,535`, net `-1,409` lines)**:
   - `NoFolderOnboardingAndFileEmptyStateTests.swift` (`343` -> `77` lines, net `-266`): removed `AppKit`/`SwiftUI`, `NSHostingView`/`RunLoop` zero-folder layout jump tests (`lastZeroFolderMainBodyFrameForTesting`), onboarding UI surface/accessibility target assertions, and `heldNoFolderSurface` onboarding freeze simulation; retained only `firstLaunchOpensFilePagePersistsItAndSubsequentLaunchesRestoreLastPrimaryPageUnlessDatabaseIsRecreated` covering `DatabaseBootstrap.prepare(at:).didCreateSchema` and `AppCoordinator` initial route reset when SQLite is freshly created or recreated.
   - `AppIconAssetTests.swift` (`141` -> `27` lines, net `-114`): removed `AppKit`/`CoreGraphics`/`SwiftUI`, `NSImage` rasterization tests, `AppIconStore` `ForTesting` tint-cache probes, design-token line-width checks, and `NSHostingView` card icon checks; retained `@Suite struct AppIconAssetTests` with `everyIconAssetExistsInAppResources()` checking static `.svg` and `-fill.svg` presence in `Bundle.appResources`.
   - `AppLocalizationTests.swift` (`578` -> `152` lines, net `-426`): removed `AppKit`/`SwiftUI`, `NSHostingView`/`RunLoop` live-refresh test, `CueSeekerWindow`/`CueSeekerHostingView` appearance sync test, and two pre-existing stale UI copy snapshot lists that were already failing against current `Localizable.strings` (`file_detail.associated_video` and `settings.about.update.checking` ellipsis); grouped the retained 6 headless localization bundle, three-language key parity, singular placeholder, store isolation, and `hdrScreenshotEnabled` persistence tests under `@Suite struct AppLocalizationTests`, while preserving the top-level `makeTestAppLocalizationStore()` helper verbatim for `PlaybackSubtitleFocusLayoutTests.swift`.
   - `FileDetailDialogTests.swift` (`713` -> `538` lines, net `-173`): removed `AppKit`/`SwiftUI`, metric token checks, `AppIconStore.image` check, `NSHostingView` dialog/popover sizing tests, `FileDetailPairedSwitcherTrigger` color checks, and the dialog layer-freeze/accessibility/`objectWillChange` invalidation test; retained session property, localization, formatting helpers (`MediaDetailFormatter` and `WorkbenchFileDetailDialog`), paired-file switcher session selection, and HDR property item formatting tests (`5` tests).
   - `WebDAVFolderDialogTests.swift` (`1,026` -> `604` lines, net `-422`): removed `AppKit`/`SwiftUI`, neutral/filter-chip card color tests, `WebDAVBrowserCard` split hit-region wrapper, `CueSeekerMainWindow`/`NSHostingView`/`NSTextView` focus/paste/return tests, and `BreadcrumbLink` `NSHostingView` width test; retained headless input validation, waiting/immediate-cancel flow, scheme completion, drill-down/breadcrumb navigation, multi-folder queueing order, and already-added folder selection rules (`5` tests).
   - `SMBFolderDialogTests.swift` (`290` -> `286` lines, net `-4`): verified both tests (`dialogDefaultsPortTo445AutoCompletesSchemeAndShowsInlineValidationWithoutToast` and `hostRootBrowsingListsTopLevelSharesDisablesAddWhenUnselectedAndQueuesSelectedFoldersInOrder`) are purely headless session validation/browsing/queueing logic and removed unused `AppKit`/`SwiftUI` imports and `NSApplication.shared` touch.
   - `FTPNFSFolderDialogTests.swift` (`304` -> `300` lines, net `-4`): verified both tests (`ftpDialogDefaultsPortTo21SupportsAnonymousLoginAndAllowsAddingFTPRootDirectly` and `nfsDialogSupportsColonAndSlashAddressesListsTopLevelExportsAndDisablesAddAtHostRootUntilSelected`) are purely headless session validation/browsing/colon-syntax logic and removed unused `AppKit`/`SwiftUI` imports and `NSApplication.shared` touch.

3. **Engineering Documentation Skip-List Sync (`docs/engineering/02_git_workflow.md`, `docs/engineering/06_testing_rules.md`)**:
   - Removed `WorkbenchInputControlsTests` from the legacy window-popping `--skip` list in both documents, leaving only `DebugE2EControllerTests`.

## Verification

- **Headless full test-target build (after final test edit)**:
  - Command: `swift build --package-path apps/macos-native --build-tests`
  - Result: `Build complete! (5.54s)` with exit code `0`, confirming all remaining test targets including `PlaybackSubtitleFocusLayoutTests.swift` compile cleanly.
- **Sequential targeted headless pure-logic test execution (after final test edit, zero windows)**:
  - Executed `swift test --package-path apps/macos-native --no-parallel --filter <Suite>` individually for all 7 retained suites (`22` of `22` tests passed):
    - `NoFolderOnboardingAndFileEmptyStateTests`: `1` of `1` passed (`0.136s`)
    - `AppIconAssetTests`: `1` of `1` passed (`0.003s`)
    - `AppLocalizationTests`: `6` of `6` passed (`0.021s`)
    - `FileDetailDialogTests`: `5` of `5` passed (`0.008s`)
    - `WebDAVFolderDialogTests`: `5` of `5` passed (`0.148s`)
    - `SMBFolderDialogTests`: `2` of `2` passed (`0.082s`)
    - `FTPNFSFolderDialogTests`: `2` of `2` passed (`0.077s`)
- **Engineering doc language check**:
  - Verified with `bash scripts/verify_engineering_doc_lang.sh docs/engineering/02_git_workflow.md docs/engineering/06_testing_rules.md docs/engineering/records/20261118-prune-static-text-input-dialog-and-accessibility-ui-tests.md`.
- **Scope check**:
  - `git status --short` and `git diff HEAD --stat` confirm `apps/macos-native/Sources/`, `docs/human/`, and all test files outside the 21-file Step 2 list are untouched, with a net reduction of `10,688` lines across the 21 Step 2 test files (`+126` / `-10,814`).

## Outcome

All Step 2 (P1) static text selection, input control, dialog hosting, card/style metric, and keyboard accessibility simulation tests are removed or pruned down to purely headless pure-logic/session assertions, the engineering `--skip` lists leave only `DebugE2EControllerTests`, and both the full test-target build and all 7 retained pure-logic suites pass with zero window popups.
