import AppKit
import CueSeekerCore
import Foundation

@MainActor
extension AppCoordinator {
    // MARK: - Workbench Accessibility Targets (L-01 ~ L-05)

    func currentWorkbenchAccessibilityTargets() -> [WorkbenchAccessibilityTarget] {
        var targets: [WorkbenchAccessibilityTarget] = []

        // 1. Topbar (L-01.2)
        if !workbenchLayout.isVideoSizeTransitionInProgress {
            targets.append(.topbarSidebarToggle)
            targets.append(.topbarBackButton)
            targets.append(.topbarForwardButton)
        }
        if workbenchLayout.currentRoute == .recent {
            for section in WorkbenchRecentSection.allCases {
                targets.append(.topbarRecentSegment(section))
            }
        }
        targets.append(.topbarTaskButton)
        targets.append(.topbarSettingsButton)

        // 2. Sidebar (L-01.1, only when expanded)
        if workbenchLayout.isSidebarVisible && !workbenchLayout.isVideoSizeTransitionInProgress {
            targets.append(.sidebarItem(.search))
            targets.append(.sidebarItem(.recentWatching))
            targets.append(.sidebarItem(.testLibrary))
            targets.append(.sidebarItem(.file))
            targets.append(.sidebarItem(.excerpt))
        }

        // 3. Page Content (L-01.3)
        switch workbenchLayout.currentRoute {
        case .recent:
            appendRecentAccessibilityTargets(to: &targets)
        case .library:
            appendLibraryOverviewAccessibilityTargets(to: &targets)
        case .libraryFolder(let folderPath):
            appendLibraryFolderDetailAccessibilityTargets(folderPath: folderPath, to: &targets)
        case .file:
            appendFileRootAccessibilityTargets(to: &targets)
        case .fileFolder(let rootPath):
            appendFileSubfolderAccessibilityTargets(rootPath: rootPath, to: &targets)
        case .fileFiles(let rootPath, let folderPath):
            appendFileFilesAccessibilityTargets(rootPath: rootPath, folderPath: folderPath, to: &targets)
        case .excerpt:
            appendExcerptOverviewAccessibilityTargets(to: &targets)
        case .excerptList(let listID):
            appendExcerptDetailAccessibilityTargets(listID: listID, to: &targets)
        case .search:
            appendSearchAccessibilityTargets(to: &targets)
        }

        return targets
    }

    var showsNoFolderSearchOnboarding: Bool {
        indexing.selectedFolders.isEmpty && workbenchLayout.route.heldNoFolderSurface != .search
    }

    var showsNoFolderLibraryOnboarding: Bool {
        guard library.completeLibraryFolderSummaries.isEmpty else {
            return false
        }
        if case .failed = library.completeLibraryStatus {
            return false
        }
        return indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .libraryRoot
    }

    var showsNoFolderExcerptOnboarding: Bool {
        excerpt.hasLoadedListOverview
            && excerpt.listOverview.lists.isEmpty
            && indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .excerptOverview
    }

    var showsNoFolderRecentVideosOnboarding: Bool {
        guard library.testRecentWatchingItems.isEmpty else {
            return false
        }
        if case .failed = library.testRecentWatchingStatus {
            return false
        }
        return indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .recent(.videos)
    }

    var showsNoFolderRecentExcerptsOnboarding: Bool {
        excerpt.hasLoadedListOverview
            && excerpt.recentListSummaries.isEmpty
            && indexing.selectedFolders.isEmpty
            && workbenchLayout.route.heldNoFolderSurface != .recent(.excerpts)
    }

    var showsFileZeroFolderStatusIndicator: Bool {
        switch currentFileStatusInfo {
        case .inProgress, .failed:
            return true
        case .idle, .completed:
            return false
        }
    }

    private func appendRecentAccessibilityTargets(to targets: inout [WorkbenchAccessibilityTarget]) {
        switch workbenchLayout.route.selectedRecentSection {
        case .videos:
            if showsNoFolderRecentVideosOnboarding {
                targets.append(.noFolderGoToFileButton)
                return
            }
            if case .loading = library.testRecentWatchingStatus, library.testRecentWatchingItems.isEmpty {
                return
            }
            if case .failed = library.testRecentWatchingStatus {
                return
            }
            let sections = RecentTimeSection.group(
                library.testRecentWatchingItems,
                timestamp: \.updatedAt
            )
            for entry in sections {
                for item in entry.items {
                    targets.append(.mediaCard(item.id))
                    targets.append(.mediaCardActionButton(item.id))
                }
            }
        case .excerpts:
            if showsNoFolderRecentExcerptsOnboarding {
                targets.append(.noFolderGoToFileButton)
                return
            }
            if !excerpt.hasLoadedListOverview && excerpt.recentListSummaries.isEmpty {
                return
            }
            let sections = RecentTimeSection.group(
                excerpt.recentListSummaries,
                timestamp: \.list.recentPlayedAt
            )
            for group in sections {
                for summary in group.items {
                    let cardID = String(summary.id)
                    targets.append(.mediaCard(cardID))
                    targets.append(.mediaCardActionButton(cardID))
                }
            }
        }
    }

    private func appendLibraryOverviewAccessibilityTargets(to targets: inout [WorkbenchAccessibilityTarget]) {
        if showsNoFolderLibraryOnboarding {
            targets.append(.noFolderGoToFileButton)
            return
        }
        if case .loading = library.completeLibraryStatus, library.completeLibraryFolderSummaries.isEmpty {
            return
        }
        if case .failed = library.completeLibraryStatus {
            return
        }
        guard !library.completeLibraryFolderSummaries.isEmpty else {
            return
        }
        targets.append(.toolbarSearchField)
        if !library.overviewSearchDraft.isEmpty {
            targets.append(.toolbarSearchClearButton)
        }
        targets.append(.toolbarSortButton)

        for folder in library.displayedCompleteLibraryFolderSummaries {
            targets.append(.mediaCard(folder.id))
            if folder.episodeCount > 0 {
                targets.append(.mediaCardActionButton(folder.id))
            }
        }
    }

    private func appendLibraryFolderDetailAccessibilityTargets(
        folderPath: String,
        to targets: inout [WorkbenchAccessibilityTarget]
    ) {
        guard !isWorkbenchRouteUnknown(.libraryFolder(folderPath: folderPath)),
              let selectedFolder = library.completeLibraryFolderSummaries.first(where: { $0.folderPath == folderPath })
        else {
            return
        }
        let status = library.completeLibraryFolderDetailStatusesByPath[selectedFolder.folderPath] ?? .idle
        let detail = library.completeLibraryFolderDetailsByPath[selectedFolder.folderPath]
        if case .loading = status, detail?.folderPath != selectedFolder.folderPath {
            return
        }
        if case .failed = status {
            return
        }
        guard let detail, detail.folderPath == selectedFolder.folderPath else {
            return
        }

        targets.append(.coverSummaryPrimaryButton)
        targets.append(.coverSummaryEditCoverButton)
        targets.append(.coverSummaryMoreButton)

        for video in detail.videos {
            targets.append(.mediaCard(video.id))
            targets.append(.mediaCardActionButton(video.id))
        }
    }

    private var isFileFolderOperationBlocked: Bool {
        tasks.hasLibraryTask || indexing.databaseMaintenanceStatus.isCompacting
    }

    private func appendFileTopBarAndBreadcrumbTargets(to targets: inout [WorkbenchAccessibilityTarget]) {
        targets.append(.fileAddFolderButton)
        targets.append(.fileIndexNowButton)
        targets.append(.fileStatusIndicatorText)

        let nodes = FileBreadcrumbResolver.nodes(
            for: workbenchLayout.currentRoute,
            rootTitle: L("file.all_folders")
        )
        for node in nodes where node.destination != nil {
            targets.append(.fileBreadcrumb(node.id))
        }
    }

    private func appendFileRootAccessibilityTargets(to targets: inout [WorkbenchAccessibilityTarget]) {
        let folders = FileFolderGroupingResolver.rootFolders(for: indexing.selectedFolders)
        if folders.isEmpty {
            targets.append(.fileAddFolderButton)
            if showsFileZeroFolderStatusIndicator {
                targets.append(.fileStatusIndicatorText)
            }
            return
        }

        appendFileTopBarAndBreadcrumbTargets(to: &targets)
        for folder in folders {
            let rootPath = folder.mediaPath
            targets.append(.fileCard(rootPath))
            targets.append(.fileCardActionButton(rootPath))
        }
    }

    private func appendFileSubfolderAccessibilityTargets(
        rootPath: String,
        to targets: inout [WorkbenchAccessibilityTarget]
    ) {
        appendFileTopBarAndBreadcrumbTargets(to: &targets)
        guard !isWorkbenchRouteUnknown(.fileFolder(rootPath: rootPath)) else {
            return
        }
        let partition = FileFolderGroupingResolver.level2Partition(
            folders: library.fileSubfolders(for: rootPath),
            objects: library.fileObjects(for: rootPath),
            rootPath: rootPath
        )
        for folder in partition.subfolders {
            targets.append(.fileCard(folder.folderPath))
            targets.append(.fileCardActionButton(folder.folderPath))
        }
        for object in partition.directEpisodeGroups {
            if !object.videoPath.isEmpty {
                targets.append(.fileRowActionButton(object.videoPath))
            }
            for subtitle in object.subtitles {
                targets.append(.fileRowActionButton(subtitle.path))
            }
        }
    }

    private func appendFileFilesAccessibilityTargets(
        rootPath: String,
        folderPath: String,
        to targets: inout [WorkbenchAccessibilityTarget]
    ) {
        appendFileTopBarAndBreadcrumbTargets(to: &targets)
        guard !isWorkbenchRouteUnknown(.fileFiles(rootPath: rootPath, folderPath: folderPath)) else {
            return
        }
        let episodeGroups = FileFolderGroupingResolver.displayableEpisodeGroups(
            from: library.fileObjects(for: folderPath)
        )
        for object in episodeGroups {
            if !object.videoPath.isEmpty {
                targets.append(.fileRowActionButton(object.videoPath))
            }
            for subtitle in object.subtitles {
                targets.append(.fileRowActionButton(subtitle.path))
            }
        }
    }

    private func appendExcerptOverviewAccessibilityTargets(to targets: inout [WorkbenchAccessibilityTarget]) {
        guard excerpt.hasLoadedListOverview else {
            return
        }
        if showsNoFolderExcerptOnboarding {
            targets.append(.noFolderGoToFileButton)
            return
        }
        if excerpt.listOverview.lists.isEmpty {
            targets.append(.excerptNewListButton)
            return
        }
        targets.append(.toolbarSearchField)
        if !excerpt.overviewSearchDraft.isEmpty {
            targets.append(.toolbarSearchClearButton)
        }
        targets.append(.toolbarSortButton)
        targets.append(.excerptNewListButton)

        for summary in excerpt.displayedListSummaries {
            let cardID = String(summary.id)
            targets.append(.mediaCard(cardID))
            targets.append(.mediaCardActionButton(cardID))
        }
    }

    private func appendSchemaToolbarAndTableTargets(
        searchDraft: String,
        isExcerptTable: Bool,
        to targets: inout [WorkbenchAccessibilityTarget]
    ) {
        if workbenchAccessibility.isTableInSelectionMode {
            targets.append(.toolbarExitSelectButton)
            targets.append(.toolbarSelectionAction(.exportToAnki))
            targets.append(.toolbarSelectionAction(.copyDeepLinks))
            targets.append(.toolbarSelectionAction(.copyTable))
            if isExcerptTable {
                targets.append(.toolbarSelectionAction(.moveTo))
                targets.append(.toolbarSelectionAction(.duplicateTo))
                targets.append(.toolbarSelectionAction(.removeExcerpt))
            } else {
                targets.append(.toolbarSelectionAction(.saveToExcerpt))
            }
        } else {
            targets.append(.toolbarSearchField)
            if !searchDraft.isEmpty {
                targets.append(.toolbarSearchClearButton)
            }
            targets.append(.toolbarFilterButton)
            targets.append(.toolbarSortButton)
        }
        if let tableCoordinator = workbenchAccessibility.activeSubtitleTableCoordinator {
            targets.append(contentsOf: tableCoordinator.accessibilityTargets())
        }
    }

    private func appendExcerptDetailAccessibilityTargets(
        listID: Int64,
        to targets: inout [WorkbenchAccessibilityTarget]
    ) {
        guard !isWorkbenchRouteUnknown(.excerptList(id: listID)) else {
            return
        }
        if excerpt.activeListSummary != nil {
            targets.append(.coverSummaryPrimaryButton)
            targets.append(.coverSummaryMoreButton)
        }
        appendSchemaToolbarAndTableTargets(
            searchDraft: excerpt.tableSearchDraft,
            isExcerptTable: true,
            to: &targets
        )
    }

    private func appendSearchAccessibilityTargets(to targets: inout [WorkbenchAccessibilityTarget]) {
        if showsNoFolderSearchOnboarding {
            targets.append(.noFolderGoToFileButton)
            return
        }
        appendSchemaToolbarAndTableTargets(
            searchDraft: search.searchQuery,
            isExcerptTable: false,
            to: &targets
        )
    }

    // MARK: - Reconcile & Navigation

    func activeDialogAccessibilityID() -> WorkbenchDialogAccessibilityID? {
        if confirmation.session != nil { return .confirmation }
        if let id = tasks.detailTaskID, tasks.taskDetailSnapshot(for: id) != nil { return .taskDetail }
        if tasks.isPanelOpen { return .taskPanel }
        if tasks.ankiExportSession != nil { return .ankiExport }
        if filterDialog.session != nil { return .filter }
        if library.fileDetailSession != nil { return .fileDetail }
        if let remote = library.remoteFolderDialog.activeSession { return remote.accessibilityDialogID }
        if library.renameSession != nil { return .rename }
        if excerpt.listEditorSession != nil { return .excerptListEditor }
        if library.coverEditingSession != nil { return .editCover }
        return nil
    }

    var activeDialogAccessibilityScope: AccessibilityScope? { activeDialogAccessibilityID().map(AccessibilityScope.dialog) }

    var activeSettingsAccessibilityScope: AccessibilityScope? {
        if settings.confirmation.session != nil { return .dialog(.settingsConfirmation) }
        if hasBlockingSettingsOpenMenu || settings.isShortcutRecording { return nil }
        return settings.activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
    }

    var hasBlockingSettingsOpenMenu: Bool {
        settingsInterfaceLayers.hasUncoveredOpenMenu && !settingsInterfaceLayers.menuGate.isOnlyUncoveredMenuColorPicker
    }

    func reconcileActiveAccessibilityFocusIfNeeded() {
        switch workbenchAccessibility.mainFocus {
        case .workbench: reconcileWorkbenchAccessibilityFocus()
        case .scoped: reconcileDialogAccessibilityFocus()
        case .playback: reconcilePlaybackAccessibilityFocus()
        case nil:
            if workbenchAccessibility.isAnyTextInputFocused(in: .mainDialog) { reconcileDialogAccessibilityFocus() }
            if playback.chromeVisibility.isAccessibilityFocused { playback.chromeVisibility.setAccessibilityFocused(false) }
        }
        if workbenchAccessibility.settingsFocus != nil || settings.confirmation.session != nil
            || hasBlockingSettingsOpenMenu || settings.isShortcutRecording
            || workbenchAccessibility.isAnyTextInputFocused(in: .settings) || settings.activeSubtitleColorPopover != nil
        {
            reconcileSettingsAccessibilityFocus()
        }
    }

    func reconcileDialogAccessibilityFocus() {
        guard !interfaceLayers.hasUncoveredOpenMenu, let scope = activeDialogAccessibilityScope else {
            _ = workbenchAccessibility.reconcileScopedFocus(for: nil, in: .mainDialog)
            if activeDialogAccessibilityID() == nil && workbenchAccessibility.isAnyTextInputFocused(in: .mainDialog) {
                workbenchAccessibility.unfocusAllTextInputs(in: .mainDialog)
            }
            return
        }
        _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: .mainDialog)
    }

    func reconcileSettingsAccessibilityFocus() {
        if settings.confirmation.session != nil {
            if settings.activeSubtitleColorPopover != nil { settings.activeSubtitleColorPopover = nil }
            _ = workbenchAccessibility.reconcileScopedFocus(
                for: hasBlockingSettingsOpenMenu ? nil : .dialog(.settingsConfirmation),
                in: .settings
            )
            return
        }
        guard let scope = activeSettingsAccessibilityScope else {
            _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: false)
            if settings.activeSubtitleColorPopover != nil { settings.activeSubtitleColorPopover = nil }
            return
        }
        _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: .settings)
    }

    func reconcileWorkbenchAccessibilityFocus() {
        guard case .workbench = workbenchAccessibility.mainFocus else {
            return
        }
        if isPlaybackPageVisible
            || playbackFullscreenManager.isFullscreen
            || activeDialogAccessibilityID() != nil
            || interfaceLayers.isCovered(.workbenchPage)
            || interfaceLayers.isFrozen(.workbenchPage)
        {
            _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
            return
        }
        let targets = currentWorkbenchAccessibilityTargets()
        workbenchAccessibility.reconcileMainFocus(
            matching: {
                if case .workbench(let target) = $0 { return target }
                return nil
            },
            validTargets: targets,
            keepTextInputFocus: true
        )
    }

    @discardableResult
    func moveWorkbenchAccessibilityFocus(forward: Bool) -> Bool {
        let targets = currentWorkbenchAccessibilityTargets()
        guard let next = WorkbenchAccessibilityCoordinator.nextCyclicTarget(
            in: targets,
            current: workbenchAccessibility.focusedTarget,
            forward: forward
        ) else {
            _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
            return true
        }
        workbenchAccessibility.setMainFocus(.workbench(next))
        return true
    }

    @discardableResult
    func moveWorkbenchCardSelection(_ direction: PlaybackMediaSelectionDirection) -> Bool {
        guard let focused = workbenchAccessibility.focusedTarget,
              let currentCardID = focused.mediaCardID
        else {
            return false
        }

        let orderedIDs: [String]
        let availableIDs: Set<String>
        let sectionItemCounts: [Int]

        switch workbenchLayout.currentRoute {
        case .recent:
            switch workbenchLayout.route.selectedRecentSection {
            case .videos:
                let sections = RecentTimeSection.group(
                    library.testRecentWatchingItems,
                    timestamp: \.updatedAt
                )
                orderedIDs = sections.flatMap { $0.items.map(\.id) }
                availableIDs = Set(orderedIDs)
                sectionItemCounts = sections.map { $0.items.count }
            case .excerpts:
                let sections = RecentTimeSection.group(
                    excerpt.recentListSummaries,
                    timestamp: \.list.recentPlayedAt
                )
                orderedIDs = sections.flatMap { $0.items.map { String($0.id) } }
                availableIDs = Set(orderedIDs)
                sectionItemCounts = sections.map { $0.items.count }
            }
        case .library:
            let folders = library.displayedCompleteLibraryFolderSummaries
            orderedIDs = folders.map(\.id)
            availableIDs = Set(folders.filter { $0.episodeCount > 0 }.map(\.id))
            sectionItemCounts = []
        case .libraryFolder(let folderPath):
            let videos = library.completeLibraryFolderDetailsByPath[folderPath]?.videos ?? []
            orderedIDs = videos.map(\.id)
            availableIDs = Set(orderedIDs)
            sectionItemCounts = []
        case .excerpt:
            let summaries = excerpt.displayedListSummaries
            orderedIDs = summaries.map { String($0.id) }
            availableIDs = Set(orderedIDs)
            sectionItemCounts = []
        default:
            return false
        }

        guard let currentIndex = orderedIDs.firstIndex(of: currentCardID) else {
            return false
        }

        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()

        if let targetIndex = PlaybackMediaSelectionStore.targetIndex(
            from: currentIndex,
            direction: direction,
            orderedItemIDs: orderedIDs,
            availableItemIDs: availableIDs,
            columnCount: max(1, workbenchAccessibility.cardGridColumnCount),
            sectionItemCounts: sectionItemCounts
        ) {
            workbenchAccessibility.setMainFocus(.workbench(.mediaCard(orderedIDs[targetIndex])))
        }
        return true
    }

    @discardableResult
    func activateWorkbenchAccessibilityTarget(_ target: WorkbenchAccessibilityTarget) -> Bool {
        defer {
            reconcileWorkbenchAccessibilityFocus()
            DispatchQueue.main.async { [weak self] in
                self?.reconcileWorkbenchAccessibilityFocus()
            }
        }

        switch target {
        case .topbarSidebarToggle:
            guard !workbenchLayout.isVideoSizeTransitionInProgress else { return false }
            performUserInitiatedAppCommand {
                toggleWorkbenchSidebarVisibilityFromUser()
            }
            return true

        case .topbarBackButton:
            guard workbenchLayout.route.canGoBack,
                  !workbenchLayout.isVideoSizeTransitionInProgress
            else {
                return false
            }
            performUserInitiatedAppCommand {
                goBackInWorkbench()
            }
            return true

        case .topbarForwardButton:
            guard workbenchLayout.route.canGoForward,
                  !workbenchLayout.isVideoSizeTransitionInProgress
            else {
                return false
            }
            performUserInitiatedAppCommand {
                goForwardInWorkbench()
            }
            return true

        case .topbarRecentSegment(let section):
            workbenchLayout.selectRecentSection(section)
            return true

        case .topbarTaskButton:
            performUserInitiatedAppCommand {
                tasks.openPanel()
            }
            return true

        case .topbarSettingsButton:
            performUserInitiatedAppCommand {
                NotificationCenter.default.post(name: .cueSeekerShowSettings, object: nil)
            }
            return true

        case .sidebarItem(let mode):
            guard !workbenchLayout.isVideoSizeTransitionInProgress else { return false }
            performUserInitiatedAppCommand {
                activateWorkbenchPanelMode(mode)
            }
            return true

        case .coverSummaryPrimaryButton:
            switch workbenchLayout.currentRoute {
            case .libraryFolder(let folderPath):
                return openLibraryFolderSummaryPlayback(forFolderPath: folderPath)

            case .excerptList:
                guard let summary = excerpt.activeListSummary,
                      excerpt.activeListHasPlayableContent
                else {
                    return false
                }
                openExcerptListPlayback(summary)
                return true

            default:
                return false
            }

        case .coverSummaryEditCoverButton:
            guard case .libraryFolder(let folderPath) = workbenchLayout.currentRoute else {
                return false
            }
            openLibraryFolderInFile(folderPath: folderPath)
            return true

        case .coverSummaryMoreButton:
            guard let toggle = workbenchAccessibility.onToggleCoverSummaryMoreMenu else {
                return false
            }
            toggle()
            return true

        case .toolbarSearchField:
            workbenchAccessibility.activeSearchTextField?.focusFromAccessibility()
            return true

        case .toolbarSearchClearButton:
            guard let field = workbenchAccessibility.activeSearchTextField else {
                return false
            }
            field.clearTextAndFocus()
            return true

        case .toolbarFilterButton:
            guard let openFilter = workbenchAccessibility.onOpenToolbarFilterDialog else {
                return false
            }
            openFilter()
            return true

        case .toolbarSortButton:
            guard let toggleSort = workbenchAccessibility.onToggleToolbarSortMenu else {
                return false
            }
            toggleSort()
            return true

        case .excerptNewListButton:
            beginCreatingExcerptList()
            return true

        case .toolbarExitSelectButton:
            guard let exitSelect = workbenchAccessibility.onExitTableSelectionMode else {
                return false
            }
            exitSelect()
            return true

        case .toolbarSelectionAction(let actionID):
            guard let performAction = workbenchAccessibility.onPerformSelectionAction else {
                return false
            }
            performAction(actionID)
            return true

        case .tableHeaderCheckbox, .tableRowCheckbox, .tableRowCueText, .tableRowActionButton:
            guard let tableCoordinator = workbenchAccessibility.activeSubtitleTableCoordinator else {
                return false
            }
            return tableCoordinator.activateAccessibilityTarget(target)

        case .mediaCard(let cardID):
            switch workbenchLayout.currentRoute {
            case .recent:
                switch workbenchLayout.route.selectedRecentSection {
                case .videos:
                    guard let item = library.testRecentWatchingItems.first(where: { $0.id == cardID }) else {
                        return false
                    }
                    Task {
                        await openRecentLibraryWatching(item)
                    }
                    return true
                case .excerpts:
                    guard let summary = excerpt.recentListSummaries.first(where: { String($0.id) == cardID }) else {
                        return false
                    }
                    openExcerptListPlayback(summary)
                    return true
                }

            case .library:
                guard let folder = library.displayedCompleteLibraryFolderSummaries.first(where: { $0.id == cardID }),
                      folder.episodeCount > 0
                else {
                    return false
                }
                navigateWorkbench(to: .libraryFolder(folderPath: folder.folderPath))
                return true

            case .libraryFolder(let folderPath):
                guard let detail = library.completeLibraryFolderDetailsByPath[folderPath],
                      let video = detail.videos.first(where: { $0.id == cardID })
                else {
                    return false
                }
                library.prepareLibraryNavigationVideos(detail.videos)
                openLibraryVideo(video.libraryVideo, displayTitle: video.displayTitle)
                return true

            case .excerpt:
                guard let summary = excerpt.displayedListSummaries.first(where: { String($0.id) == cardID }) else {
                    return false
                }
                openExcerptList(id: summary.id)
                return true

            default:
                return false
            }

        case .mediaCardActionButton(let cardID):
            return workbenchAccessibility.activateCardAction(scope: .mediaCard, id: cardID)

        case .noFolderGoToFileButton:
            guard !workbenchLayout.isVideoSizeTransitionInProgress else { return false }
            performUserInitiatedAppCommand {
                goToFileFromNoFolderOnboarding()
            }
            return true

        case .fileAddFolderButton:
            guard !isFileFolderOperationBlocked,
                  let toggle = workbenchAccessibility.onToggleFileAddFolderMenu
            else {
                return false
            }
            toggle()
            return true

        case .fileIndexNowButton:
            guard !indexing.selectedFolders.isEmpty, !isFileFolderOperationBlocked else {
                return false
            }
            indexAllFolders()
            return true

        case .fileStatusIndicatorText:
            return openCurrentFileStatusTaskDetail()

        case .fileBreadcrumb(let nodeID):
            let nodes = FileBreadcrumbResolver.nodes(
                for: workbenchLayout.currentRoute,
                rootTitle: L("file.all_folders")
            )
            guard let destination = nodes.first(where: { $0.id == nodeID })?.destination else {
                return false
            }
            navigateWorkbench(to: destination, trigger: "accessibility_file_breadcrumb")
            return true

        case .fileCard(let path):
            switch workbenchLayout.currentRoute {
            case .file:
                library.loadFileSubfolders(rootPath: path)
                navigateWorkbench(to: .fileFolder(rootPath: path), trigger: "accessibility_file_card")
                return true
            case .fileFolder(let rootPath):
                library.loadFileObjects(folderPath: path)
                navigateWorkbench(to: .fileFiles(rootPath: rootPath, folderPath: path), trigger: "accessibility_file_card")
                return true
            default:
                return false
            }

        case .fileCardActionButton(let id), .fileRowActionButton(let id):
            return workbenchAccessibility.activateCardAction(scope: .fileCard, id: id)
        }
    }

    // MARK: - Keyboard & Controller Routing

    private func resignWorkbenchInputOrSelectionOnSecondaryExit(in targetWindow: NSWindow? = nil) -> Bool {
        if workbenchAccessibility.isTableInSelectionMode,
           let exitSelect = workbenchAccessibility.onExitTableSelectionMode
        {
            exitSelect()
            return true
        }
        if let resolvedWindow = targetWindow ?? interfaceLayers.window,
           resolvedWindow.styleMask.contains(.fullScreen)
        {
            resolvedWindow.toggleFullScreen(nil)
            return true
        }
        return false
    }

    func handleMainWindowCommandKeyEquivalent(
        _ event: NSEvent,
        in window: NSWindow
    ) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              !interfaceLayers.hasOpenDialog,
              activeDialogAccessibilityID() == nil,
              isPlaybackPageVisible || playbackFullscreenManager.isFullscreen,
              !Self.isEditableTextInputFocused(in: window)
        else {
            return false
        }
        guard !PlaybackShortcutKey.isSystemOrWindowKey(
            keyCode: event.keyCode,
            command: flags.contains(.command),
            control: flags.contains(.control),
            option: flags.contains(.option)
        ) else {
            return false
        }
        return handlePlaybackKeyDown(
            keyCode: event.keyCode,
            modifierFlagsRawValue: flags.rawValue,
            isRepeat: event.isARepeat,
            window: window
        )
    }

    // MARK: - Scoped Dialog & Settings Accessibility Routing (Step 4.1)

    @discardableResult
    func closeTopmostDialogFromAccessibility() -> Bool {
        guard let dialogID = activeDialogAccessibilityID() else { return false }
        switch dialogID {
        case .confirmation:
            guard confirmation.session != nil else { return false }
            confirmation.session = nil
        case .settingsConfirmation:
            guard settings.confirmation.session != nil else { return false }
            settings.confirmation.session = nil
        case .taskDetail:
            guard tasks.detailTaskID != nil else { return false }
            tasks.closeTaskDetail()
        case .taskPanel:
            guard tasks.isPanelOpen else { return false }
            tasks.closePanel()
        case .ankiExport: closeAnkiExportDialog()
        case .filter: filterDialog.session = nil
        case .fileDetail: library.closeFileDetailDialog()
        case .nfs, .ftp, .smb, .webdav: closeRemoteFolderDialog()
        case .rename: closeRenameDialog()
        case .excerptListEditor:
            guard excerpt.listEditorSession?.isSaving != true else { return false }
            excerpt.closeExcerptListEditor()
        case .editCover:
            guard library.coverEditingSession?.isSaving != true else { return false }
            library.cancelLibraryCoverEditing()
        }
        return true
    }

    private func dismissSettingsInputStateOnSecondaryExit(in targetWindow: NSWindow? = nil) -> Bool {
        if settings.activeSubtitleColorPopover != nil {
            workbenchAccessibility.unfocusAllTextInputs(in: .settings, inWindow: targetWindow ?? settingsInterfaceLayers.window)
            settings.activeSubtitleColorPopover = nil
            return true
        }
        if let resolvedWindow = targetWindow ?? settingsInterfaceLayers.window,
           resolvedWindow.styleMask.contains(.fullScreen)
        {
            resolvedWindow.toggleFullScreen(nil)
            return true
        }
        return false
    }

    private func handleScopedAccessibilityKeyDown(
        _ event: NSEvent,
        scope: AccessibilityScope,
        in window: NSWindow?,
        hasMarkedText: Bool,
        swallowsUnfocusedReturn: Bool = false,
        includesWindowTextFocusCheck: Bool = false,
        onSecondaryExit: () -> Bool
    ) -> (handled: Bool?, wasActive: Bool, isFocusedTextInput: Bool) {
        if AccessibilityKeyDownTooltipDecision.isBareNonRepeatEscape(event) {
            _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: scope.windowDomain)
        }
        let wasActive = workbenchAccessibility.focusedNodeID(in: scope) != nil
        let isFocusedTextInput = workbenchAccessibility.isFocusedNodeTextInput(in: scope)
            || (includesWindowTextFocusCheck && (
                workbenchAccessibility.isAnyTextInputFocused(in: scope.windowDomain)
                    || Self.isEditableTextInputFocused(in: window)
            ))
        let handled = WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
            keyCode: event.keyCode, modifierFlags: event.modifierFlags, isRepeat: event.isARepeat,
            hasMarkedText: hasMarkedText, isActive: wasActive, isFocusedTextInput: isFocusedTextInput,
            swallowsUnfocusedReturn: swallowsUnfocusedReturn,
            moveFocus: { workbenchAccessibility.moveScopedFocus(forward: $0, in: scope) },
            clearFocusRing: { workbenchAccessibility.clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true) },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: { workbenchAccessibility.activateFocusedNode(in: scope) }
        )
        return (handled: handled, wasActive: wasActive, isFocusedTextInput: isFocusedTextInput)
    }

    @discardableResult
    private func handleScopedAccessibilityControllerButton(
        _ button: ControllerButton,
        isRepeat: Bool,
        scope: AccessibilityScope,
        window: NSWindow?,
        onSecondaryExit: () -> Bool
    ) -> Bool {
        let hasMarkedText = Self.hasMarkedTextInFocusedEditor(in: window)
        if !hasMarkedText {
            _ = workbenchAccessibility.reconcileScopedFocus(for: scope, in: scope.windowDomain)
        }
        return WorkbenchAccessibilityCoordinator.handleAccessibilityControllerButton(
            button, isRepeat: isRepeat, hasMarkedText: hasMarkedText,
            isActive: workbenchAccessibility.focusedNodeID(in: scope) != nil,
            moveFocus: { workbenchAccessibility.moveScopedFocus(forward: $0, in: scope) },
            clearFocusRing: { workbenchAccessibility.clearScopedFocus(in: scope.windowDomain, keepTextInputFocus: true) },
            onSecondaryExit: onSecondaryExit,
            onActivateFocused: { workbenchAccessibility.activateFocusedNode(in: scope) }
        ) ?? false
    }

    func handleSettingsWindowKeyDown(_ event: NSEvent) -> WindowKeyDownOutcome {
        if settings.shortcutRecorder.handleKey(event) { return .consumed() }
        if settingsInterfaceLayers.menuGate.handleKeyDown(keyCode: event.keyCode, modifierFlags: event.modifierFlags, isRepeat: event.isARepeat) {
            return .consumed()
        }
        guard !hasBlockingSettingsOpenMenu else { return .unhandled }
        let targetWindow = event.window ?? settingsInterfaceLayers.window

        if settings.confirmation.session != nil {
            guard !settingsInterfaceLayers.hasUncoveredOpenMenu else { return .unhandled }
            let result = handleScopedAccessibilityKeyDown(
                event, scope: .dialog(.settingsConfirmation), in: targetWindow,
                hasMarkedText: false, swallowsUnfocusedReturn: true,
                onSecondaryExit: { settings.confirmation.session = nil; return true }
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event, handled: result.handled ?? false,
                wasAccessibilityActive: result.wasActive, isAccessibilityActiveNow: workbenchAccessibility.isSettingsDialogActive
            )
        }

        let scope = settings.activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
        let result = handleScopedAccessibilityKeyDown(
            event, scope: scope, in: targetWindow,
            hasMarkedText: Self.hasMarkedTextInFocusedEditor(in: targetWindow),
            includesWindowTextFocusCheck: true,
            onSecondaryExit: { dismissSettingsInputStateOnSecondaryExit(in: targetWindow) }
        )
        if let handled = result.handled {
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event, handled: handled,
                wasAccessibilityActive: result.wasActive, isAccessibilityActiveNow: workbenchAccessibility.isSettingsActive
            )
        }
        if settings.activeSubtitleColorPopover != nil, !result.isFocusedTextInput,
           !event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
        {
            return .consumed()
        }
        return .unhandled
    }

    @discardableResult
    func handleSettingsControllerInput(_ input: ControllerInput) -> Bool {
        guard !hasBlockingSettingsOpenMenu, case .button(let button, let isRepeat) = input else { return false }
        if settings.confirmation.session != nil {
            guard !settingsInterfaceLayers.hasUncoveredOpenMenu else { return false }
            return handleScopedAccessibilityControllerButton(
                button, isRepeat: isRepeat, scope: .dialog(.settingsConfirmation),
                window: settingsInterfaceLayers.window,
                onSecondaryExit: { settings.confirmation.session = nil; return true }
            )
        }
        guard !settings.isShortcutRecording else { return false }
        let scope = settings.activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
        return handleScopedAccessibilityControllerButton(
            button, isRepeat: isRepeat, scope: scope, window: settingsInterfaceLayers.window,
            onSecondaryExit: { dismissSettingsInputStateOnSecondaryExit(in: settingsInterfaceLayers.window) }
        )
    }

    @discardableResult
    func handleDialogControllerInput(_ input: ControllerInput) -> Bool {
        guard !interfaceLayers.hasUncoveredOpenMenu, let scope = activeDialogAccessibilityScope,
              case .button(let button, let isRepeat) = input
        else { return false }
        return handleScopedAccessibilityControllerButton(
            button, isRepeat: isRepeat, scope: scope, window: interfaceLayers.window,
            onSecondaryExit: closeTopmostDialogFromAccessibility
        )
    }

    func handleMainWindowKeyDown(_ event: NSEvent, in window: NSWindow) -> WindowKeyDownOutcome {
        dropCoveredFirstResponderIfNeeded()
        if interfaceLayers.menuGate.handleKeyDown(keyCode: event.keyCode, modifierFlags: event.modifierFlags, isRepeat: event.isARepeat) {
            return .consumed()
        }
        let isBareEsc = AccessibilityKeyDownTooltipDecision.isBareNonRepeatEscape(event)

        if let dialogID = activeDialogAccessibilityID() {
            guard !interfaceLayers.hasUncoveredOpenMenu else { return .unhandled }
            let result = handleScopedAccessibilityKeyDown(
                event, scope: .dialog(dialogID), in: window,
                hasMarkedText: false, swallowsUnfocusedReturn: dialogID == .confirmation,
                onSecondaryExit: closeTopmostDialogFromAccessibility
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event, handled: result.handled ?? false,
                wasAccessibilityActive: result.wasActive, isAccessibilityActiveNow: workbenchAccessibility.isDialogActive
            )
        }
        if interfaceLayers.hasOpenDialog { return .unhandled }

        if isPlaybackPageVisible || playbackFullscreenManager.isFullscreen {
            if isBareEsc, currentPlaybackVideoPath != nil { reconcilePlaybackAccessibilityFocus() }
            let wasActive = workbenchAccessibility.isPlaybackActive
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let handled = handlePlaybackKeyDown(
                keyCode: event.keyCode,
                modifierFlagsRawValue: flags.rawValue,
                isRepeat: event.isARepeat,
                reconcilesAccessibilityFocus: !isBareEsc,
                window: window
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event,
                handled: handled,
                wasAccessibilityActive: wasActive,
                isAccessibilityActiveNow: workbenchAccessibility.isPlaybackActive,
                isSelectAreaFocusedNow: workbenchAccessibility.isPlaybackSelectAreaFocused
            )
        }

        guard !interfaceLayers.isCovered(.workbenchPage), !interfaceLayers.isFrozen(.workbenchPage) else {
            return .unhandled
        }
        if isBareEsc { reconcileWorkbenchAccessibilityFocus() }
        let wasActive = workbenchAccessibility.isActive
        if let handled = WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat,
            hasMarkedText: false,
            isActive: wasActive,
            isFocusedTextInput: workbenchAccessibility.focusedTarget == .toolbarSearchField,
            moveFocus: moveWorkbenchAccessibilityFocus,
            clearFocusRing: { workbenchAccessibility.clearMainFocus(keepTextInputFocus: true) },
            onSecondaryExit: { resignWorkbenchInputOrSelectionOnSecondaryExit(in: window) },
            onActivateFocused: {
                workbenchAccessibility.focusedTarget.map(activateWorkbenchAccessibilityTarget) ?? false
            }
        ) {
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event,
                handled: handled,
                wasAccessibilityActive: wasActive,
                isAccessibilityActiveNow: workbenchAccessibility.isActive,
                isSelectAreaFocusedNow: workbenchAccessibility.isWorkbenchSelectAreaFocused
            )
        }

        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        guard flags.intersection([.command, .control, .option, .shift]).isEmpty else {
            return .unhandled
        }
        if workbenchAccessibility.isTableInSelectionMode,
           !Self.isEditableTextInputFocused(in: window),
           workbenchAccessibility.onPerformSelectionShortcutKeyCode?(event.keyCode, event.isARepeat) == true
        {
            return .consumed()
        }
        switch event.keyCode {
        case 123: return moveWorkbenchCardSelection(.left) ? .consumed() : .unhandled
        case 124: return moveWorkbenchCardSelection(.right) ? .consumed() : .unhandled
        case 125: return moveWorkbenchCardSelection(.down) ? .consumed() : .unhandled
        case 126: return moveWorkbenchCardSelection(.up) ? .consumed() : .unhandled
        default: return .unhandled
        }
    }

    @discardableResult
    func routeControllerInputToMenuGate(
        _ input: ControllerInput,
        menuGate: MenuGate
    ) -> Bool {
        guard menuGate.hasBlockingOpenMenu else {
            return false
        }
        switch input {
        case .direction(let direction, _, let isRepeat):
            let keyCode: UInt16
            switch direction {
            case .up: keyCode = 126
            case .down: keyCode = 125
            case .left: keyCode = 123
            case .right: keyCode = 124
            }
            _ = menuGate.routeControllerKey(keyCode, isRepeat: isRepeat)
            return true

        case .button(let button, let isRepeat):
            switch button {
            case .rightShoulder:
                _ = menuGate.routeControllerKey(MenuGate.tabKeyCode, isRepeat: isRepeat)
            case .leftShoulder:
                _ = menuGate.routeControllerKey(MenuGate.shiftTabKeyCode, isRepeat: isRepeat)
            case .south:
                _ = menuGate.routeControllerKey(36, isRepeat: isRepeat)
            case .east:
                _ = menuGate.routeControllerKey(53, isRepeat: isRepeat)
            default:
                break
            }
            return true
        }
    }

    @discardableResult
    func handleGlobalControllerInput(
        _ input: ControllerInput,
        isMainWindowKey: Bool,
        isSettingsWindowKey: Bool
    ) -> Bool {
        if isSettingsWindowKey {
            if hasBlockingSettingsOpenMenu {
                return routeControllerInputToMenuGate(input, menuGate: settingsInterfaceLayers.menuGate)
            }
            return handleSettingsControllerInput(input)
        }

        guard isMainWindowKey else {
            return false
        }

        if interfaceLayers.hasUncoveredOpenMenu {
            return routeControllerInputToMenuGate(input, menuGate: interfaceLayers.menuGate)
        }

        if activeDialogAccessibilityID() != nil {
            return handleDialogControllerInput(input)
        }

        if interfaceLayers.hasOpenDialog {
            return false
        }

        if isPlaybackPageVisible || playbackFullscreenManager.isFullscreen {
            return handlePlaybackControllerInput(input)
        }

        return handleWorkbenchControllerInput(input)
    }

    @discardableResult
    func handleWorkbenchControllerInput(_ input: ControllerInput) -> Bool {
        if activeDialogAccessibilityID() != nil {
            guard !interfaceLayers.hasUncoveredOpenMenu else {
                return false
            }
            return handleDialogControllerInput(input)
        }

        guard !isPlaybackPageVisible,
              !playbackFullscreenManager.isFullscreen,
              !interfaceLayers.isCovered(.workbenchPage),
              !interfaceLayers.isFrozen(.workbenchPage)
        else {
            return false
        }

        switch input {
        case .button(let button, let isRepeat):
            return WorkbenchAccessibilityCoordinator.handleAccessibilityControllerButton(
                button,
                isRepeat: isRepeat,
                hasMarkedText: Self.hasMarkedTextInFocusedEditor(in: interfaceLayers.window),
                isActive: workbenchAccessibility.isActive,
                moveFocus: moveWorkbenchAccessibilityFocus,
                clearFocusRing: { workbenchAccessibility.clearMainFocus(keepTextInputFocus: true) },
                onSecondaryExit: { resignWorkbenchInputOrSelectionOnSecondaryExit(in: interfaceLayers.window) },
                onActivateFocused: {
                    guard let focused = workbenchAccessibility.focusedTarget else {
                        return false
                    }
                    return activateWorkbenchAccessibilityTarget(focused)
                }
            ) ?? false

        case .direction(let direction, _, _):
            guard !Self.hasMarkedTextInFocusedEditor(in: interfaceLayers.window) else {
                return false
            }
            let selectionDirection: PlaybackMediaSelectionDirection
            switch direction {
            case .up: selectionDirection = .up
            case .down: selectionDirection = .down
            case .left: selectionDirection = .left
            case .right: selectionDirection = .right
            }
            return moveWorkbenchCardSelection(selectionDirection)
        }
    }
}
