import AppKit
import CueSeekerCore
import SwiftUI

/// The File page: a three-level card flow visualizing indexed roots, folders,
/// and video/subtitle file groups.
struct WorkbenchFileView: View {
    // Observed so the copy below is re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var appState: AppCoordinator
    @EnvironmentObject private var indexing: IndexingStore
    @EnvironmentObject private var routeState: WorkbenchRouteState
    @EnvironmentObject private var library: LibraryStore
    fileprivate static let addFolderMenuID = "__add_folder_menu__"

    /// Observed because any library task disables the folder controls and the
    /// rename menus.
    @ObservedObject var tasks: TaskQueueStore
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @State private var isChoosingFolder = false
    @State private var activeMenu: WorkbenchCardMenuPresentation?
    @State private var addFolderAnchor = MenuAnchorHandle()
    @State private var layoutCache = FileListLayoutCache()
    @StateObject private var fileScrollBridge = WorkbenchScrollViewBridge()

    var body: some View {
        fileViewportHost {
            switch routeState.currentRoute {
            case .fileFolder(let rootPath):
                fileHeaderSurface {
                    subfolderContent(
                        rootPath: rootPath,
                        partition: FileFolderGroupingResolver.level2Partition(
                            folders: library.fileSubfolders(for: rootPath),
                            objects: library.fileObjects(for: rootPath),
                            rootPath: rootPath
                        )
                    )
                }
            case .fileFiles(let rootPath, let folderPath):
                fileHeaderSurface {
                    filesContent(
                        rootPath: rootPath,
                        folderPath: folderPath,
                        episodeGroups: FileFolderGroupingResolver.displayableEpisodeGroups(
                            from: library.fileObjects(for: folderPath)
                        )
                    )
                }
            default:
                rootPageSurface
            }
        }
        .background(WorkbenchRedesignColors.bgSurface)
        .onAppear {
            if !indexing.isDatabaseOperationActive {
                indexing.clearTransientNotice()
            }
        }
        .onChange(of: routeState.currentRoute) { _ in
            activeMenu = nil
            if !indexing.isDatabaseOperationActive {
                indexing.clearTransientNotice()
            }
        }
        .onDisappear {
            activeMenu = nil
            indexing.clearTransientNotice()
        }
    }

    private func fileViewportHost<Content: View>(
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ZStack(alignment: .topLeading) {
            content()
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .workbenchScrollbarOverlay(fileScrollBridge)
            .workbenchPopover(
                item: $activeMenu,
                owner: .workbenchPage,
                menuGate: appState.interfaceLayers.menuGate,
                configuration: { menu in
                    let isAddFolderMenu = menu.ownerID == Self.addFolderMenuID
                    return WorkbenchPopoverConfiguration(
                        anchor: menu.anchor,
                        kind: .cardMenu,
                        gap: WorkbenchControlMetrics.redesignSpacing1,
                        edgeInset: WorkbenchControlMetrics.redesignSpacing2,
                        boundary: isAddFolderMenu ? .dropdown() : .viewport,
                        selectablePositions: WorkbenchCardMenuItem.selectablePositions(in: menu.items),
                        telemetry: (
                            menuID: isAddFolderMenu
                                ? "file_add_folder_menu"
                                : (menu.isButtonAnchored ? "file_card_button_menu" : "file_card_context_menu"),
                            trigger: menu.isButtonAnchored ? "button_anchor" : "right_click"
                        ),
                        onActivate: { position in
                            guard menu.items.indices.contains(position), menu.items[position].isSelectable else {
                                return
                            }
                            menu.items[position].action()
                        }
                    )
                },
                content: { menu, layout, highlight, dismiss in
                    WorkbenchCardMenuPopover(
                        items: menu.items,
                        highlight: highlight,
                        maximumHeight: layout.maximumHeight,
                        onDismiss: dismiss
                    )
                }
            )
    }

    private func fileHeaderSurface<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                statusAndActionRow
                    .padding(.bottom, WorkbenchControlMetrics.redesignSpacing5)

                if !breadcrumbNodes.isEmpty {
                    breadcrumbRow
                        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing5)
                } else if !indexing.selectedFolders.isEmpty {
                    rootFoldersHeaderRow
                        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing5)
                }
            }
            .workbenchPageInlinePadding()
            .padding(.top, WorkbenchControlMetrics.redesignWorkbenchPageTopPadding)

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func fileEmptyState<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .workbenchPageInlinePadding()
            .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
    }

    private func toggleMenu(for cardID: String, anchor: MenuAnchorHandle, items: [WorkbenchCardMenuItem]) {
        if activeMenu?.ownerID == cardID, activeMenu?.isButtonAnchored == true {
            activeMenu = nil
            return
        }
        workbenchAccessibility?.clearMainFocus(keepTextInputFocus: true)
        activeMenu = WorkbenchCardMenuPresentation(
            ownerID: cardID,
            anchor: .handle(anchor),
            items: items
        )
    }

    private func openContextMenu(for cardID: String, at windowPoint: CGPoint, items: [WorkbenchCardMenuItem]) {
        workbenchAccessibility?.clearMainFocus(keepTextInputFocus: true)
        activeMenu = WorkbenchCardMenuPresentation(
            ownerID: cardID,
            anchor: .windowPoint(windowPoint),
            items: items
        )
    }

    // MARK: - Level 1: Roots

    @ViewBuilder
    private var rootPageSurface: some View {
        let folders = indexing.selectedFolders
        if folders.isEmpty {
            fileZeroFolderEmptyStateView
        } else {
            let entries: [FileWindowedItem] = folders.map { folder in
                .folder(
                    source: .root(folder),
                    path: folder.mediaPath,
                    icon: FileFolderGroupingResolver.folderIcon(for: folder),
                    title: IndexingStore.displayName(for: folder),
                    subtitle: FileFolderGroupingResolver.rootSubtitle(for: folder)
                )
            }
            fileHeaderSurface {
                windowedFileList(
                    listID: "root",
                    rangeID: "workbench.file.roots",
                    items: entries,
                    sectionBreakBeforeIndex: nil,
                    isScrollTargetReady: true,
                    matchesPendingTarget: { $0.matchesRootList() }
                )
            }
        }
    }

    private var fileZeroFolderEmptyStateView: some View {
        let onboardingRules = [
            L("file.empty.rule.1"),
            L("file.empty.rule.2"),
            L("file.empty.rule.3"),
            L("file.empty.rule.4"),
        ].joined(separator: "\n")
        let bodySize = WorkbenchControlMetrics.redesignFontSizeBody
        let rulesStyle = WorkbenchSelectableTextNSView.RichStyle(
            paragraphSpacing: WorkbenchControlMetrics.redesignSpacing4,
            hangingListPrefixFont: .monospacedDigitSystemFont(ofSize: bodySize, weight: .medium),
            highlights: [
                .init(
                    substring: L("file.empty.rule.1.emphasis"),
                    font: .systemFont(ofSize: bodySize, weight: .semibold),
                    color: WorkbenchRedesignColors.NS.textPrimary
                )
            ]
        )

        return VStack(spacing: WorkbenchControlMetrics.redesignSpacing8) {
            AppEmptyStateIconView(icon: .folderHint)
                .allowsHitTesting(false)

            WorkbenchSelectableText(
                onboardingRules,
                fontSize: bodySize,
                weight: WorkbenchControlMetrics.redesignFontWeightControl,
                color: WorkbenchRedesignColors.textSecondary,
                lineLimit: nil,
                lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
                richStyle: rulesStyle,
                alignment: .leading
            )
            .fixedSize(horizontal: false, vertical: true)

            addFolderButton
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("file-empty-main-body")
        .overlay(alignment: .bottom) {
            if indexing.showsFileZeroFolderStatusIndicator {
                statusIndicator
                    .alignmentGuide(.bottom) { dimensions in
                        dimensions[.top] - WorkbenchControlMetrics.redesignSpacing3
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("file-empty-status-slot")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .workbenchFullPageEmptyPadding()
    }

    /// Only one library task exists at a time, so every control that would
    /// start one waits while one does.
    private var isFolderOperationBlocked: Bool {
        tasks.hasLibraryTask
    }

    private var addFolderMenuItems: [WorkbenchCardMenuItem] {
        [
            WorkbenchCardMenuItem(
                title: L("file.add_folder.local"),
                icon: .folder,
                isEnabled: !isFolderOperationBlocked && !isChoosingFolder,
                isDestructive: false,
                action: {
                    chooseFolder()
                }
            ),
            WorkbenchCardMenuItem(
                title: L("file.add_folder.webdav"),
                icon: .folderWebdav,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    library.dialogs.openRemoteFolderDialog(for: .webdav)
                }
            ),
            WorkbenchCardMenuItem(
                title: L("file.add_folder.smb"),
                icon: .folderSmb,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    library.dialogs.openRemoteFolderDialog(for: .smb)
                }
            ),
            WorkbenchCardMenuItem(
                title: L("file.add_folder.ftp"),
                icon: .folderFtp,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    library.dialogs.openRemoteFolderDialog(for: .ftp)
                }
            ),
            WorkbenchCardMenuItem(
                title: L("file.add_folder.nfs"),
                icon: .folderNfs,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    library.dialogs.openRemoteFolderDialog(for: .nfs)
                }
            )
        ]
    }

    private var addFolderButton: some View {
        let isAddFolderDisabled = isFolderOperationBlocked || isChoosingFolder

        return WorkbenchButton(
            title: L("settings.library.add_folder"),
            icon: .folderPlus,
            isOpen: activeMenu?.ownerID == Self.addFolderMenuID,
            accessibilityNodeID: "workbench.file.addFolder"
        ) {
            toggleMenu(
                for: Self.addFolderMenuID,
                anchor: addFolderAnchor,
                items: addFolderMenuItems
            )
        }
        .disabled(isAddFolderDisabled)
        .workbenchTooltip(
            scenarioID: "disabled.file.add_folder",
            isActive: isAddFolderDisabled,
            label: L("tooltip.disabled.file.task_or_compaction_running")
        )
        .background(MenuAnchorProbe(handle: addFolderAnchor))
    }

    private var actionRow: some View {
        let isIndexNowDisabled = indexing.selectedFolders.isEmpty || isFolderOperationBlocked

        return HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            addFolderButton

            WorkbenchButton(
                title: L("settings.library.index_now"),
                icon: .arrowClockwise,
                accessibilityNodeID: "workbench.file.indexAll"
            ) {
                appState.indexAllFolders()
            }
            .disabled(isIndexNowDisabled)
            .workbenchTooltip(
                scenarioID: "disabled.file.index_now",
                isActive: isIndexNowDisabled,
                label: isFolderOperationBlocked
                    ? L("tooltip.disabled.file.task_or_compaction_running")
                    : L("tooltip.disabled.file.index_now.no_folder")
            )
        }
    }

    // MARK: - Level 2: Subfolders & Direct Content

    @ViewBuilder
    private func subfolderContent(
        rootPath: String,
        partition: (subfolders: [IndexedContentFolder], directEpisodeGroups: [IndexedContentObject])
    ) -> some View {
        let subfolderStatus = library.fileSubfolderStatus(for: rootPath)
        let directObjectStatus = library.fileObjectStatus(for: rootPath)
        let isLoading: Bool = {
            if case .loading = subfolderStatus { return true }
            if case .loading = directObjectStatus { return true }
            return false
        }()

        Group {
            if !routeState.isHeld(.fileFolder(rootPath: rootPath)),
               indexing.isRootFolderMissing(rootPath) {
                fileEmptyState {
                    WorkbenchEmptyHint(
                        icon: .folderQuestion,
                        message: L("library.folder.not_found")
                    )
                }
            } else if partition.subfolders.isEmpty && partition.directEpisodeGroups.isEmpty {
                fileEmptyState {
                    if isLoading {
                        WorkbenchSpinner()
                    } else {
                        WorkbenchEmptyHint(
                            icon: .folder,
                            message: L("file.empty_folder_items")
                        )
                    }
                }
            } else {
                let subfolderItems: [FileWindowedItem] = partition.subfolders.map { folder in
                    .folder(
                        source: .subfolder(folder, rootPath: rootPath),
                        path: folder.folderPath,
                        icon: FileFolderGroupingResolver.folderIcon(forFolderPath: folder.folderPath),
                        title: URL.fromMediaPath(folder.folderPath).lastPathComponent,
                        subtitle: FileFolderGroupingResolver.subfolderSubtitle(for: folder.folderPath)
                    )
                }
                let episodeItems: [FileWindowedItem] = partition.directEpisodeGroups.map { object in
                    .episodeGroup(object: object, folderPath: rootPath)
                }
                let sectionBreak: Int? = (!subfolderItems.isEmpty && !episodeItems.isEmpty)
                    ? subfolderItems.count
                    : nil
                windowedFileList(
                    listID: rootPath,
                    rangeID: "workbench.file.level2",
                    items: subfolderItems + episodeItems,
                    sectionBreakBeforeIndex: sectionBreak,
                    isScrollTargetReady: subfolderStatus.isResolved && directObjectStatus.isResolved,
                    matchesPendingTarget: { $0.matchesFileFolder(rootPath: rootPath) }
                )
            }
        }
        .task(id: "\(rootPath)|\(library.fileTreeRevision)") {
            library.hydrateFileSubfoldersAsync(rootPath: rootPath)
        }
    }

    // MARK: - Level 3: Files

    @ViewBuilder
    private func filesContent(
        rootPath: String,
        folderPath: String,
        episodeGroups: [IndexedContentObject]
    ) -> some View {
        let status = library.fileObjectStatus(for: folderPath)

        Group {
            if !routeState.isHeld(.fileFiles(rootPath: rootPath, folderPath: folderPath)),
               indexing.isRootFolderMissing(rootPath) {
                fileEmptyState {
                    WorkbenchEmptyHint(
                        icon: .folderQuestion,
                        message: L("library.folder.not_found")
                    )
                }
            } else if episodeGroups.isEmpty {
                fileEmptyState {
                    if case .loading = status {
                        WorkbenchSpinner()
                    } else {
                        WorkbenchEmptyHint(
                            icon: .folderQuestion,
                            message: L("file.empty_folder_items")
                        )
                    }
                }
            } else {
                windowedFileList(
                    listID: "\(rootPath)/\(folderPath)",
                    rangeID: "workbench.file.episodes",
                    items: episodeGroups.map { .episodeGroup(object: $0, folderPath: folderPath) },
                    sectionBreakBeforeIndex: nil,
                    isScrollTargetReady: status.isResolved,
                    matchesPendingTarget: { $0.matchesFileFiles(folderPath: folderPath) }
                )
            }
        }
        .task(id: "\(folderPath)|\(library.fileTreeRevision)") {
            library.hydrateFileObjectsAsync(folderPath: folderPath)
        }
    }

    // MARK: - Windowed List & Item Rendering

    private func windowedFileList(
        listID: String,
        rangeID: String,
        items: [FileWindowedItem],
        sectionBreakBeforeIndex: Int?,
        isScrollTargetReady: Bool,
        matchesPendingTarget: @escaping (FileScrollTarget) -> Bool
    ) -> some View {
        let lazyItems = items.map(\.lazyTextItem)
        let pinned: Set<Int> = activeMenu.flatMap { menu in items.firstIndex { $0.ownsMenu(ownerID: menu.ownerID) } }.map { [$0] } ?? []
        let pendingScroll: (requestID: UUID, itemIndex: Int?, onConsume: () -> Void)? = {
            guard let target = library.pendingFileScrollTarget, isScrollTargetReady, matchesPendingTarget(target) else { return nil }
            let requestID = target.requestID
            return (requestID, items.firstIndex { $0.matchesScrollTarget(target) }, { library.consumePendingFileScrollTarget(requestID: requestID) })
        }()
        return WorkbenchWindowedVerticalListView(
            listID: listID, rangeID: rangeID, overscan: 420, defaultViewportHeight: 600,
            bottomPadding: WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding,
            leadingPadding: WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding,
            trailingPadding: WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding,
            lazyTextItems: lazyItems.isEmpty ? nil : lazyItems, bridge: fileScrollBridge,
            resolve: { size in
                let cardWidth = max(0, size.width - WorkbenchFileLayoutMetrics.cardHorizontalPadding)
                let resolved = layoutCache.resolve(cardWidth: cardWidth, items: items, sectionBreakBeforeIndex: sectionBreakBeforeIndex)
                return WorkbenchWindowedVerticalListModel(plan: resolved.plan, slots: resolved.slots, revealTarget: { resolved.revealTargets[$0] }, pinnedIndices: pinned, pendingScroll: pendingScroll, payload: resolved.itemLayouts)
            }
        ) { index, layouts, focusedNodeID in
            renderWindowedItem(items[index], layout: layouts[index], focusedNodeID: focusedNodeID)
        }
    }

    @ViewBuilder
    private func renderWindowedItem(
        _ item: FileWindowedItem,
        layout: WorkbenchFileItemLayout,
        focusedNodeID: String?
    ) -> some View {
        switch item {
        case .folder(let source, let path, let icon, let title, let subtitle):
            let menuItems: () -> [WorkbenchCardMenuItem] = {
                switch source {
                case .root(let url): rootFolderMenuItems(for: url)
                case .subfolder(let folder, _): subfolderMenuItems(for: folder)
                }
            }
            WorkbenchFileCard(
                cardID: path, icon: icon, title: title, subtitle: subtitle, showsChevron: true,
                onTap: {
                    switch source {
                    case .root:
                        library.hydrateFileSubfoldersAsync(rootPath: path)
                        appState.navigateWorkbench(to: .fileFolder(rootPath: path), trigger: "file_card_open")
                    case .subfolder(_, let rootPath):
                        library.hydrateFileObjectsAsync(folderPath: path)
                        appState.navigateWorkbench(to: .fileFiles(rootPath: rootPath, folderPath: path), trigger: "file_card_open")
                    }
                },
                isCardMenuOpen: activeMenu?.ownerID == path,
                isButtonMenuOpen: activeMenu?.ownerID == path && activeMenu?.isButtonAnchored == true,
                onOpenButtonMenu: { toggleMenu(for: path, anchor: $0, items: menuItems()) },
                onOpenContextMenu: { openContextMenu(for: path, at: $0, items: menuItems()) }
            )
            .frame(height: layout.totalHeight, alignment: .topLeading)
            .workbenchLazyItemID(path)
            .id(path)

        case .episodeGroup(let object, let folderPath):
            if case .episodeGroup(let groupLayout) = layout {
                FileEpisodeGroupCard(object: object, layout: groupLayout, focusedNodeID: focusedNodeID) { subtitle, titleLineIndex, rowHeight in
                    fileGroupRowCard(for: object, folderPath: folderPath, subtitle: subtitle, titleLineIndex: titleLineIndex, rowHeight: rowHeight)
                }
                .workbenchLazyItemID(object.id)
                .id(WorkbenchFileView.episodeGroupScrollID(for: object))
            }
        }
    }

    private func fileGroupRowCard(
        for object: IndexedContentObject,
        folderPath: String,
        subtitle: IndexedContentSubtitle? = nil,
        titleLineIndex: Int,
        rowHeight: CGFloat
    ) -> some View {
        let cardID = subtitle?.path ?? object.videoPath
        return WorkbenchFileCard(
            cardID: cardID,
            icon: subtitle == nil ? .video : .subtitles,
            title: subtitle?.name ?? object.videoName,
            subtitle: subtitle.map(FileCardSubtitleFormatter.subtitleSubtitle(for:))
                ?? FileCardSubtitleFormatter.videoSubtitle(for: object),
            showsChevron: false,
            showsCardChrome: false,
            showsFocusRingOverlay: false,
            titleLineIndex: titleLineIndex,
            subtitleLineIndex: titleLineIndex + 1,
            onTap: {
                appState.openFileObjectPlayback(
                    object,
                    inFolderPath: folderPath,
                    subtitle: subtitle
                )
            },
            isCardMenuOpen: activeMenu?.ownerID == cardID,
            isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
            onOpenButtonMenu: { anchor in
                toggleMenu(
                    for: cardID,
                    anchor: anchor,
                    items: episodeRowMenuItems(for: object, folderPath: folderPath, subtitle: subtitle)
                )
            },
            onOpenContextMenu: { windowPoint in
                openContextMenu(
                    for: cardID,
                    at: windowPoint,
                    items: episodeRowMenuItems(for: object, folderPath: folderPath, subtitle: subtitle)
                )
            }
        )
        .frame(height: rowHeight, alignment: .topLeading)
        .id(cardID)
    }

    // MARK: - Removal & Selection

    private func requestRemoval(of folder: URL) {
        appState.confirmation.session = WorkbenchConfirmationSession(
            title: L("settings.library.remove_folder_title"),
            message: L(
                "settings.library.remove_folder_message",
                IndexingStore.displayName(for: folder)
            ),
            destructiveTitle: L("common.remove"),
            cancelTitle: L("common.cancel"),
            onDestructive: {
                appState.removeFolder(folder)
                appState.confirmation.session = nil
            },
            onCancel: {
                appState.confirmation.session = nil
            }
        )
    }

    private func chooseFolder() {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard !isChoosingFolder else {
            return
        }

        isChoosingFolder = true
        let panel = NSOpenPanel()
        panel.title = L("settings.library.choose_folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        let panelPresentedAt = DebugInteractionLatencyProbe.now()

        let completion: (NSApplication.ModalResponse) -> Void = { response in
            isChoosingFolder = false
            DebugInteractionLatencyProbe.recordSystemFilePanel(
                panelType: "NSOpenPanel",
                trigger: "file_choose_local_folder",
                mode: "sheet_or_modal",
                startedAt: startedAt,
                panelPresentedAt: panelPresentedAt,
                didSelect: response == .OK
            )
            guard response == .OK, let folder = panel.url else {
                return
            }

            appState.addFolder(folder)
        }

        SystemSheetPresentation.presentFilePanel(panel, completionHandler: completion)
    }

    // MARK: - Breadcrumb & Status

    private var breadcrumbNodes: [FileBreadcrumbNode] {
        FileBreadcrumbResolver.nodes(
            for: routeState.currentRoute,
            rootTitle: L("file.all_folders")
        )
    }

    private var rootFoldersHeaderRow: some View {
        WorkbenchSelectableText(
            L("file.all_folders"),
            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
            weight: WorkbenchControlMetrics.redesignFontWeightControl,
            color: WorkbenchRedesignColors.textPrimary
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var breadcrumbRow: some View {
        WorkbenchBreadcrumbBar(
            items: breadcrumbNodes.map { node in
                WorkbenchBreadcrumbItem(
                    id: node.id,
                    title: node.title,
                    accessibilityNodeID: node.destination == nil ? nil : "workbench.file.breadcrumb.\(node.id)",
                    onSelect: node.destination.map { destination in
                        { appState.navigateWorkbench(to: destination, trigger: "file_breadcrumb") }
                    }
                )
            }
        )
    }

    private var currentStatusInfo: FileStatusInfo {
        indexing.currentFileStatusInfo
    }

    private var statusTapAction: (() -> Void)? {
        guard indexing.canOpenFileStatusTaskDetail else {
            return nil
        }
        return {
            _ = indexing.openCurrentFileStatusTaskDetail()
        }
    }

    private var statusIndicator: some View {
        let info = currentStatusInfo
        let text: String
        var icon: AppIcon?
        var iconCustomView: AnyView?
        let textColor: Color
        let iconColor: Color

        switch info {
        case .completed(let value):
            text = value
            icon = .checkCircle
            textColor = WorkbenchRedesignColors.successText
            iconColor = WorkbenchRedesignColors.successText
        case .inProgress(let value):
            text = value
            iconCustomView = AnyView(WorkbenchSpinner())
            textColor = WorkbenchRedesignColors.textSecondary
            iconColor = WorkbenchRedesignColors.textSecondary
        case .failed(let value):
            text = value
            icon = .warning
            textColor = WorkbenchRedesignColors.dangerText
            iconColor = WorkbenchRedesignColors.dangerText
        case .idle(let value):
            text = value
            textColor = WorkbenchRedesignColors.textSecondary
            iconColor = WorkbenchRedesignColors.textSecondary
        }

        return WorkbenchStatusIndicator(
            text: text,
            icon: icon,
            textColor: textColor,
            iconColor: iconColor,
            iconCustomView: iconCustomView,
            accessibilityNodeID: "workbench.file.statusIndicator",
            onTapText: statusTapAction
        )
    }

    private var statusAndActionRow: some View {
        HStack(alignment: .center, spacing: 0) {
            actionRow
                .layoutPriority(1)

            Spacer(minLength: WorkbenchControlMetrics.redesignSpacing4)

            statusIndicator
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: WorkbenchControlMetrics.redesignHeight)
    }

    static func episodeGroupScrollID(for object: IndexedContentObject) -> String {
        "file-episode-group:\(object.id)"
    }

    private func revealInFinderMenuItem(for path: String) -> [WorkbenchCardMenuItem] {
        guard !path.isRemoteMediaPath else { return [] }
        return [
            WorkbenchCardMenuItem(title: L("library.open_folder"), icon: .finder) {
                library.revealFile(atPath: path)
            }
        ]
    }

    private func rootFolderMenuItems(for folder: URL) -> [WorkbenchCardMenuItem] {
        let rootPath = folder.mediaPath
        let normalizedRoot = MediaFolderPathMatching.normalizedFolderPath(rootPath)
        let includesViewInLibrary: Bool
        if library.completeLibraryStatus == .completed && !library.libraryNeedsReloadAfterIndexedMutation {
            includesViewInLibrary = library.completeLibraryFolderSummaries.contains {
                MediaFolderPathMatching.normalizedFolderPath(URL.fromMediaPath($0.folderPath).mediaPath) == normalizedRoot
            }
        } else {
            includesViewInLibrary = (try? library.libraryDatabase?.completeLibraryFolderDetail(
                folderPath: rootPath
            )).map { !$0.videos.isEmpty } ?? false
        }
        var items = revealInFinderMenuItem(for: rootPath)
        if includesViewInLibrary {
            items.append(
                WorkbenchCardMenuItem(title: L("library.view_in_library"), icon: .squaresFour) {
                    appState.openFileFolderInLibrary(folderPath: rootPath)
                }
            )
        }
        items.append(contentsOf: [
            WorkbenchCardMenuItem(title: L("file_detail.get_info"), icon: .info) {
                library.requestRootFolderDetail(for: folder)
            },
            .divider(),
            WorkbenchCardMenuItem(
                title: L("file.menu.index_folder"),
                icon: .arrowClockwise,
                isEnabled: !isFolderOperationBlocked
            ) {
                appState.indexFolder(folder)
            },
            WorkbenchCardMenuItem(
                title: L("file.menu.rename_folder"),
                icon: .pencilSimple,
                isEnabled: !isFolderOperationBlocked
            ) {
                library.dialogs.requestRootFolderRename(folder)
            },
            .divider(),
            WorkbenchCardMenuItem(
                title: L("file.menu.remove_folder"),
                icon: .folderMinus,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: true
            ) {
                requestRemoval(of: folder)
            }
        ])
        return items
    }

    private func subfolderMenuItems(for folder: IndexedContentFolder) -> [WorkbenchCardMenuItem] {
        revealInFinderMenuItem(for: folder.folderPath) + [
            WorkbenchCardMenuItem(title: L("library.view_in_library"), icon: .squaresFour) {
                appState.openFileFolderInLibrary(folderPath: folder.folderPath)
            },
            WorkbenchCardMenuItem(title: L("file_detail.get_info"), icon: .info) {
                library.requestSubfolderDetail(for: folder.folderPath)
            },
            .divider(),
            WorkbenchCardMenuItem(
                title: L("file.menu.rename_folder"),
                icon: .pencilSimple,
                isEnabled: !isFolderOperationBlocked
            ) {
                library.dialogs.requestFolderRename(folder)
            }
        ]
    }

    private func episodeRowMenuItems(
        for object: IndexedContentObject,
        folderPath: String,
        subtitle: IndexedContentSubtitle?
    ) -> [WorkbenchCardMenuItem] {
        let cardID = subtitle?.path ?? object.videoPath
        library.libraryPlaybackHistoryWriter.flush()
        let hasPlaybackHistory = !object.videoPath.isEmpty && (
            (try? library.libraryDatabase?.libraryPlaybackHistory(
                forVideoFile: URL.fromMediaPath(object.videoPath)
            ))?.updatedAt.isEmpty == false
        )
        return [
            WorkbenchCardMenuItem(
                title: hasPlaybackHistory ? L("library.resume") : L("library.play"),
                icon: .play,
                iconWeight: .fill
            ) {
                appState.openFileObjectPlayback(object, inFolderPath: folderPath, subtitle: subtitle)
            }
        ] + revealInFinderMenuItem(for: cardID) + [
            WorkbenchCardMenuItem(title: L("library.view_in_library"), icon: .squaresFour) {
                if let subtitle {
                    appState.openFileSubtitleInLibrary(subtitlePath: subtitle.path, videoPath: object.videoPath)
                } else {
                    appState.openFileVideoInLibrary(videoPath: object.videoPath)
                }
            },
            WorkbenchCardMenuItem(title: L("file_detail.get_info"), icon: .info) {
                if let subtitle {
                    library.requestSubtitleDetail(for: subtitle.path)
                } else {
                    library.requestVideoDetail(for: object.videoPath)
                }
            },
            .divider(),
            WorkbenchCardMenuItem(
                title: L("rename.files"),
                icon: .pencilSimple,
                isEnabled: !isFolderOperationBlocked
            ) {
                library.dialogs.requestFileGroupRename(object)
            }
        ]
    }
}

struct WorkbenchFileEpisodeGroupLayout: Equatable {
    let headerHeight: CGFloat
    let rowHeights: [CGFloat]
    var totalHeight: CGFloat { headerHeight + rowHeights.reduce(0, +) }
    func rowMinY(at rowIndex: Int) -> CGFloat { headerHeight + rowHeights.prefix(max(0, rowIndex)).reduce(0, +) }
}

enum WorkbenchFileItemLayout: Equatable {
    case folder(CGFloat)
    case episodeGroup(WorkbenchFileEpisodeGroupLayout)
    var totalHeight: CGFloat { switch self { case .folder(let h): h; case .episodeGroup(let g): g.totalHeight } }
}

enum WorkbenchFileLayoutMetrics {
    static let cardHorizontalPadding = WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding
        + WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding
    private static let titleFont = NSFont.systemFont(ofSize: WorkbenchControlMetrics.redesignFontSizeBody, weight: .medium)
    private static let subtitleFont = NSFont.systemFont(ofSize: WorkbenchControlMetrics.redesignFontSizeCaption, weight: .regular)

    static func rowCardHeight(title: String, subtitle: String, cardWidth: CGFloat, showsChevron: Bool) -> CGFloat {
        let trailing = WorkbenchControlMetrics.redesignIconButtonSize
            + (showsChevron ? WorkbenchControlMetrics.redesignSpacing2 + WorkbenchControlMetrics.redesignCardChevronSize : 0)
        // Left/right padding (16 * 2) + leading icon (36) + 3 HStack gaps (16 * 3) + trailing chrome.
        let textWidth = max(0, cardWidth - (WorkbenchControlMetrics.redesignSpacing4 * 5 + WorkbenchControlMetrics.redesignHeight + trailing))
        let titleH = WorkbenchSelectableTextNSView.measuredMultilineHeight(for: title, font: titleFont, width: textWidth)
        let subH = WorkbenchSelectableTextNSView.measuredMultilineHeight(for: subtitle, font: subtitleFont, width: textWidth)
        return max(WorkbenchControlMetrics.redesignCardBaselineHeight, WorkbenchControlMetrics.redesignSpacing4 * 2 + titleH + WorkbenchControlMetrics.redesignSpacing1 + subH)
    }

    static func episodeGroupLayout(for object: IndexedContentObject, cardWidth: CGFloat) -> WorkbenchFileEpisodeGroupLayout {
        let headerTextH = WorkbenchSelectableTextNSView.measuredMultilineHeight(
            for: object.displayTitle, font: titleFont, width: max(0, cardWidth - WorkbenchControlMetrics.redesignSpacing4 * 2)
        )
        let headerH = max(WorkbenchControlMetrics.redesignHeight, WorkbenchControlMetrics.redesignSpacing2 * 2 + headerTextH)
        var rowHeights: [CGFloat] = []
        if !object.videoPath.isEmpty {
            rowHeights.append(rowCardHeight(title: object.videoName, subtitle: FileCardSubtitleFormatter.videoSubtitle(for: object), cardWidth: cardWidth, showsChevron: false))
        }
        for sub in object.subtitles {
            rowHeights.append(rowCardHeight(title: sub.name, subtitle: FileCardSubtitleFormatter.subtitleSubtitle(for: sub), cardWidth: cardWidth, showsChevron: false))
        }
        return WorkbenchFileEpisodeGroupLayout(headerHeight: headerH, rowHeights: rowHeights)
    }
}

struct WorkbenchBottomRoundedRectShape: InsettableShape {
    let bottomRadius: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> WorkbenchBottomRoundedRectShape {
        var copy = self; copy.insetAmount += amount; return copy
    }

    func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        guard rect.width > 0, rect.height > 0 else { return Path() }
        let radius = min(max(0, bottomRadius - insetAmount), min(rect.width, rect.height) * 0.5)
        guard radius > 0.001 else { return Path(rect) }
        if #available(macOS 14.0, *) {
            return UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: radius, bottomTrailingRadius: radius, topTrailingRadius: 0, style: .continuous).path(in: rect)
        }
        let sample = CGRect(x: rect.minX, y: rect.minY - radius * 2, width: rect.width, height: rect.height + radius * 2)
        let rounded = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: sample).cgPath
        return Path(rounded.intersection(CGPath(rect: rect, transform: nil)))
    }
}

private struct VerticalBandExclusionShape: Shape {
    let excludedMinY: CGFloat, excludedMaxY: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        if excludedMaxY > excludedMinY {
            path.addRect(CGRect(x: rect.minX, y: excludedMinY, width: rect.width, height: excludedMaxY - excludedMinY))
        }
        return path
    }
}

enum FileWindowedItem: Equatable {
    enum FolderSource: Equatable { case root(URL); case subfolder(IndexedContentFolder, rootPath: String) }
    case folder(source: FolderSource, path: String, icon: AppIcon, title: String, subtitle: String)
    case episodeGroup(object: IndexedContentObject, folderPath: String)

    var lazyTextItem: WorkbenchLazyTextItem {
        switch self {
        case .folder(_, let path, _, let title, let subtitle):
            return WorkbenchLazyTextItem(id: path, lines: [title, subtitle])
        case .episodeGroup(let object, _):
            var lines = [object.displayTitle]
            if !object.videoPath.isEmpty { lines += [object.videoName, FileCardSubtitleFormatter.videoSubtitle(for: object)] }
            for sub in object.subtitles { lines += [sub.name, FileCardSubtitleFormatter.subtitleSubtitle(for: sub)] }
            return WorkbenchLazyTextItem(id: object.id, lines: lines)
        }
    }

    func ownsMenu(ownerID: String) -> Bool {
        switch self {
        case .folder(_, let path, _, _, _): return ownerID == path
        case .episodeGroup(let object, _): return ownerID == object.videoPath || object.subtitles.contains { $0.path == ownerID }
        }
    }

    func matchesScrollTarget(_ target: FileScrollTarget) -> Bool {
        switch (self, target.kind) {
        case (.folder(_, let path, _, _, _), .rootFolder(let targetFolder)),
             (.folder(_, let path, _, _, _), .subfolder(_, let targetFolder)):
            return MediaFolderPathMatching.normalizedFolderPath(path) == MediaFolderPathMatching.normalizedFolderPath(targetFolder)
        case (.episodeGroup(let object, _), .episode(_, let targetVideo)):
            return URL.fromMediaPath(object.videoPath).mediaPath == targetVideo
        default: return false
        }
    }
}

struct FileListResolvedLayout {
    let cardWidth: CGFloat, items: [FileWindowedItem], sectionBreakBeforeIndex: Int?
    let itemLayouts: [WorkbenchFileItemLayout], plan: WorkbenchVerticalListPlan, slots: [String]
    let revealTargets: [String: (itemIndex: Int, minY: CGFloat, maxY: CGFloat)]
}

@MainActor
final class FileListLayoutCache {
    private var cached: FileListResolvedLayout?

    static func buildLayout(cardWidth: CGFloat, items: [FileWindowedItem], sectionBreakBeforeIndex: Int? = nil) -> FileListResolvedLayout {
        let qWidth = (max(0, cardWidth) * 2).rounded() / 2
        let itemLayouts: [WorkbenchFileItemLayout] = items.map { item in
            switch item {
            case .folder(_, _, _, let title, let subtitle):
                return .folder(WorkbenchFileLayoutMetrics.rowCardHeight(title: title, subtitle: subtitle, cardWidth: qWidth, showsChevron: true))
            case .episodeGroup(let object, _):
                return .episodeGroup(WorkbenchFileLayoutMetrics.episodeGroupLayout(for: object, cardWidth: qWidth))
            }
        }
        let plan = WorkbenchVerticalListPlan.make(
            itemHeights: itemLayouts.map(\.totalHeight), spacing: WorkbenchControlMetrics.redesignSpacing4,
            sectionBreakBeforeIndex: sectionBreakBeforeIndex, sectionBreakSpacing: WorkbenchControlMetrics.redesignSpacing6
        )
        var slots: [String] = []
        var revealTargets: [String: (itemIndex: Int, minY: CGFloat, maxY: CGFloat)] = [:]
        for (itemIndex, item) in items.enumerated() {
            let slot = plan.slots[itemIndex]
            switch item {
            case .folder(_, let path, _, _, _):
                for node in [AccessibilityNodeID.workbenchFileCard(path), AccessibilityNodeID.workbenchFileCardMore(path)] {
                    slots.append(node); revealTargets[node] = (itemIndex, slot.minY, slot.maxY)
                }
            case .episodeGroup(let object, _):
                guard case .episodeGroup(let group) = itemLayouts[itemIndex] else { continue }
                let rowPaths = (object.videoPath.isEmpty ? [] : [object.videoPath]) + object.subtitles.map(\.path)
                for (rowIndex, path) in rowPaths.enumerated() {
                    let rowTop = slot.minY + group.rowMinY(at: rowIndex)
                    let rowH = group.rowHeights.indices.contains(rowIndex) ? group.rowHeights[rowIndex] : WorkbenchControlMetrics.redesignCardBaselineHeight
                    let target = (itemIndex, rowIndex == 0 ? slot.minY : rowTop, rowTop + rowH)
                    for node in [AccessibilityNodeID.workbenchFileRow(path), AccessibilityNodeID.workbenchFileRowMore(path)] {
                        slots.append(node); revealTargets[node] = target
                    }
                }
            }
        }
        return FileListResolvedLayout(cardWidth: qWidth, items: items, sectionBreakBeforeIndex: sectionBreakBeforeIndex, itemLayouts: itemLayouts, plan: plan, slots: slots, revealTargets: revealTargets)
    }

    func resolve(cardWidth: CGFloat, items: [FileWindowedItem], sectionBreakBeforeIndex: Int?) -> FileListResolvedLayout {
        let qWidth = (max(0, cardWidth) * 2).rounded() / 2
        if let cached, abs(cached.cardWidth - qWidth) <= 0.25, cached.sectionBreakBeforeIndex == sectionBreakBeforeIndex, cached.items == items {
            return cached
        }
        let built = Self.buildLayout(cardWidth: qWidth, items: items, sectionBreakBeforeIndex: sectionBreakBeforeIndex)
        cached = built
        return built
    }
}

private struct FileEpisodeGroupCard<RowContent: View>: View {
    let object: IndexedContentObject
    let layout: WorkbenchFileEpisodeGroupLayout
    let focusedNodeID: String?
    @ViewBuilder let rowCard: (IndexedContentSubtitle?, Int, CGFloat) -> RowContent

    var body: some View {
        let rows: [IndexedContentSubtitle?] = (object.videoPath.isEmpty ? [] : [nil]) + object.subtitles.map(Optional.some)
        let focusedRowIndex = focusedNodeID.flatMap { node in
            rows.firstIndex { AccessibilityNodeID.workbenchFileRow($0?.path ?? object.videoPath) == node }
        }
        let focusedBand: (minY: CGFloat, height: CGFloat)? = focusedRowIndex.flatMap { idx in
            guard layout.rowHeights.indices.contains(idx) else { return nil }
            return (layout.rowMinY(at: idx), layout.rowHeights[idx])
        }
        let cardShape = RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            WorkbenchSelectableText(
                object.displayTitle, fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: WorkbenchControlMetrics.redesignFontWeightControl, color: WorkbenchRedesignColors.textMuted,
                usesNativeMultilineHeight: true
            )
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing4)
            .padding(.vertical, WorkbenchControlMetrics.redesignSpacing2)
            .frame(maxWidth: .infinity, minHeight: WorkbenchControlMetrics.redesignHeight, alignment: .leading)
            .frame(height: layout.headerHeight, alignment: .leading)
            .background(WorkbenchRedesignColors.fileGroupHeaderBg)

            ForEach(Array(rows.enumerated()), id: \.offset) { index, subtitle in
                let rowHeight = layout.rowHeights.indices.contains(index) ? layout.rowHeights[index] : WorkbenchControlMetrics.redesignCardBaselineHeight
                rowCard(subtitle, 1 + index * 2, rowHeight)
                    .overlay(alignment: .top) {
                        if focusedRowIndex != index && focusedRowIndex != index - 1 {
                            Rectangle().fill(WorkbenchRedesignColors.borderDivider)
                                .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: layout.totalHeight, alignment: .topLeading)
        .background(WorkbenchRedesignColors.tableBg)
        .clipShape(cardShape)
        .overlay {
            cardShape
                .strokeBorder(WorkbenchRedesignColors.borderControl, lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth)
                .clipShape(
                    VerticalBandExclusionShape(excludedMinY: focusedBand?.minY ?? 0, excludedMaxY: focusedBand.map { $0.minY + $0.height } ?? 0),
                    style: FillStyle(eoFill: true)
                )
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            if let focusedRowIndex, let band = focusedBand {
                WorkbenchBottomRoundedRectShape(bottomRadius: focusedRowIndex == rows.count - 1 ? WorkbenchControlMetrics.redesignSettingsGroupRadius : 0)
                    .strokeBorder(WorkbenchRedesignColors.focusRing, lineWidth: WorkbenchControlMetrics.redesignFocusRingWidth)
                    .frame(height: band.height)
                    .offset(y: band.minY)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct WorkbenchFileCard: View {
    var cardID: String = ""
    let icon: AppIcon
    let title: String
    let subtitle: String
    let showsChevron: Bool
    var showsCardChrome: Bool = true
    var showsFocusRingOverlay: Bool = true
    var titleLineIndex: Int = 0
    var subtitleLineIndex: Int = 1
    let onTap: (() -> Void)?
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    var body: some View {
        let cardNodeID: String? = cardID.isEmpty
            ? nil
            : (showsCardChrome
                ? AccessibilityNodeID.workbenchFileCard(cardID)
                : AccessibilityNodeID.workbenchFileRow(cardID))
        let moreNodeID: String? = cardID.isEmpty
            ? nil
            : (showsCardChrome
                ? AccessibilityNodeID.workbenchFileCardMore(cardID)
                : AccessibilityNodeID.workbenchFileRowMore(cardID))

        WorkbenchBaselineRowCard(
            icon: icon,
            showsCardChrome: showsCardChrome,
            showsChevron: showsChevron,
            isCardMenuOpen: isCardMenuOpen,
            isButtonMenuOpen: isButtonMenuOpen,
            cardAccessibilityNodeID: cardNodeID,
            moreAccessibilityNodeID: moreNodeID,
            showsFocusRingOverlay: showsFocusRingOverlay,
            onTap: onTap,
            onOpenButtonMenu: onOpenButtonMenu,
            onOpenContextMenu: onOpenContextMenu
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                WorkbenchSelectableText(
                    title,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: WorkbenchControlMetrics.redesignFontWeightControl,
                    color: WorkbenchRedesignColors.textPrimary,
                    isSelectable: true,
                    lazyLineIndex: titleLineIndex,
                    usesNativeMultilineHeight: true
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                WorkbenchSelectableText(
                    subtitle,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                    weight: .regular,
                    color: WorkbenchRedesignColors.textMuted,
                    isSelectable: true,
                    lazyLineIndex: subtitleLineIndex,
                    usesNativeMultilineHeight: true
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
