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
                let rootPath = folder.mediaPath
                let title = IndexingStore.displayName(for: folder)
                let subtitle = FileFolderGroupingResolver.rootSubtitle(for: folder)
                return .rootFolder(
                    folder: folder,
                    rootPath: rootPath,
                    title: title,
                    subtitle: subtitle
                )
            }
            let lazyItems = entries.map(\.lazyTextItem)
            fileHeaderSurface {
                FileWindowedListView(
                    listID: "root",
                    rangeID: "workbench.file.roots",
                    items: entries,
                    sectionBreakBeforeIndex: nil,
                    lazyTextItems: lazyItems.isEmpty ? nil : lazyItems,
                    bridge: fileScrollBridge,
                    activeMenuOwnerID: activeMenu?.ownerID,
                    pendingScrollTarget: library.pendingFileScrollTarget,
                    isScrollTargetReady: true,
                    matchesPendingTarget: { $0.matchesRootList() },
                    onConsumeScrollTarget: { library.consumePendingFileScrollTarget(requestID: $0) }
                ) { item, layout, _ in
                    renderWindowedItem(item, layout: layout, focusedNodeID: nil)
                }
            }
        }
    }

    private var fileZeroFolderEmptyStateView: some View {
        let statusSlotHeight = WorkbenchControlMetrics.redesignSpacing3 + WorkbenchControlMetrics.redesignHeight

        return VStack(spacing: 0) {
            Color.clear
                .frame(height: statusSlotHeight)
                .allowsHitTesting(false)

            VStack(spacing: WorkbenchControlMetrics.redesignEmptyStateIconToTextGap) {
                AppEmptyStateIconView(icon: .folderHint)
                    .allowsHitTesting(false)

                WorkbenchSelectableText(
                    L("file.empty.message"),
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: .regular,
                    color: WorkbenchRedesignColors.textMuted,
                    lineLimit: nil,
                    alignment: .center
                )
                .fixedSize(horizontal: false, vertical: true)

                addFolderButton
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("file-empty-main-body")

            ZStack(alignment: .top) {
                Color.clear
                    .frame(height: statusSlotHeight)
                    .allowsHitTesting(false)

                if indexing.showsFileZeroFolderStatusIndicator {
                    statusIndicator
                        .padding(.top, WorkbenchControlMetrics.redesignSpacing3)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("file-empty-status-slot")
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
                    .subfolder(
                        folder: folder,
                        rootPath: rootPath,
                        title: URL.fromMediaPath(folder.folderPath).lastPathComponent,
                        subtitle: FileFolderGroupingResolver.subfolderSubtitle(for: folder.folderPath)
                    )
                }
                let episodeItems: [FileWindowedItem] = partition.directEpisodeGroups.map { object in
                    .episodeGroup(object: object, folderPath: rootPath)
                }
                let combinedItems = subfolderItems + episodeItems
                let sectionBreak: Int? = (!subfolderItems.isEmpty && !episodeItems.isEmpty)
                    ? subfolderItems.count
                    : nil
                let lazyItems = combinedItems.map(\.lazyTextItem)
                FileWindowedListView(
                    listID: rootPath,
                    rangeID: "workbench.file.level2",
                    items: combinedItems,
                    sectionBreakBeforeIndex: sectionBreak,
                    lazyTextItems: lazyItems.isEmpty ? nil : lazyItems,
                    bridge: fileScrollBridge,
                    activeMenuOwnerID: activeMenu?.ownerID,
                    pendingScrollTarget: library.pendingFileScrollTarget,
                    isScrollTargetReady: subfolderStatus.isResolved && directObjectStatus.isResolved,
                    matchesPendingTarget: { $0.matchesFileFolder(rootPath: rootPath) },
                    onConsumeScrollTarget: { library.consumePendingFileScrollTarget(requestID: $0) }
                ) { item, layout, focusedNodeID in
                    renderWindowedItem(item, layout: layout, focusedNodeID: focusedNodeID)
                }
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
                let episodeItems: [FileWindowedItem] = episodeGroups.map { object in
                    .episodeGroup(object: object, folderPath: folderPath)
                }
                let lazyItems = episodeItems.map(\.lazyTextItem)
                FileWindowedListView(
                    listID: "\(rootPath)/\(folderPath)",
                    rangeID: "workbench.file.episodes",
                    items: episodeItems,
                    sectionBreakBeforeIndex: nil,
                    lazyTextItems: lazyItems.isEmpty ? nil : lazyItems,
                    bridge: fileScrollBridge,
                    activeMenuOwnerID: activeMenu?.ownerID,
                    pendingScrollTarget: library.pendingFileScrollTarget,
                    isScrollTargetReady: status.isResolved,
                    matchesPendingTarget: { $0.matchesFileFiles(folderPath: folderPath) },
                    onConsumeScrollTarget: { library.consumePendingFileScrollTarget(requestID: $0) }
                ) { item, layout, focusedNodeID in
                    renderWindowedItem(item, layout: layout, focusedNodeID: focusedNodeID)
                }
            }
        }
        .task(id: "\(folderPath)|\(library.fileTreeRevision)") {
            library.hydrateFileObjectsAsync(folderPath: folderPath)
        }
    }

    // MARK: - Windowed Item Rendering

    @ViewBuilder
    private func renderWindowedItem(
        _ item: FileWindowedItem,
        layout: WorkbenchFileItemLayout,
        focusedNodeID: String?
    ) -> some View {
        switch item {
        case .rootFolder(let folder, let rootPath, let title, let subtitle):
            WorkbenchFileCard(
                cardID: rootPath,
                icon: FileFolderGroupingResolver.folderIcon(for: folder),
                title: title,
                subtitle: subtitle,
                showsChevron: true,
                titleLineIndex: 0,
                subtitleLineIndex: 1,
                onTap: {
                    library.hydrateFileSubfoldersAsync(rootPath: rootPath)
                    appState.navigateWorkbench(
                        to: .fileFolder(rootPath: rootPath),
                        trigger: "file_card_open"
                    )
                },
                isCardMenuOpen: activeMenu?.ownerID == rootPath,
                isButtonMenuOpen: activeMenu?.ownerID == rootPath && activeMenu?.isButtonAnchored == true,
                onOpenButtonMenu: { anchor in
                    toggleMenu(for: rootPath, anchor: anchor, items: rootFolderMenuItems(for: folder))
                },
                onOpenContextMenu: { windowPoint in
                    openContextMenu(for: rootPath, at: windowPoint, items: rootFolderMenuItems(for: folder))
                }
            )
            .frame(height: layout.totalHeight, alignment: .topLeading)
            .workbenchLazyItemID(rootPath)
            .id(rootPath)

        case .subfolder(let folder, let rootPath, let title, let subtitle):
            WorkbenchFileCard(
                cardID: folder.folderPath,
                icon: FileFolderGroupingResolver.folderIcon(forFolderPath: folder.folderPath),
                title: title,
                subtitle: subtitle,
                showsChevron: true,
                titleLineIndex: 0,
                subtitleLineIndex: 1,
                onTap: {
                    library.hydrateFileObjectsAsync(folderPath: folder.folderPath)
                    appState.navigateWorkbench(
                        to: .fileFiles(rootPath: rootPath, folderPath: folder.folderPath),
                        trigger: "file_card_open"
                    )
                },
                isCardMenuOpen: activeMenu?.ownerID == folder.folderPath,
                isButtonMenuOpen: activeMenu?.ownerID == folder.folderPath && activeMenu?.isButtonAnchored == true,
                onOpenButtonMenu: { anchor in
                    toggleMenu(for: folder.folderPath, anchor: anchor, items: subfolderMenuItems(for: folder))
                },
                onOpenContextMenu: { windowPoint in
                    openContextMenu(for: folder.folderPath, at: windowPoint, items: subfolderMenuItems(for: folder))
                }
            )
            .frame(height: layout.totalHeight, alignment: .topLeading)
            .workbenchLazyItemID(folder.folderPath)
            .id(folder.folderPath)

        case .episodeGroup(let object, let folderPath):
            let groupLayout: WorkbenchFileEpisodeGroupLayout = {
                if case .episodeGroup(let resolved) = layout { return resolved }
                return WorkbenchFileEpisodeGroupLayout(
                    headerHeight: WorkbenchControlMetrics.redesignHeight,
                    rowHeights: Array(
                        repeating: WorkbenchControlMetrics.redesignCardBaselineHeight,
                        count: (object.videoPath.isEmpty ? 0 : 1) + object.subtitles.count
                    )
                )
            }()
            FileEpisodeGroupCard(
                object: object,
                layout: groupLayout,
                focusedNodeID: focusedNodeID
            ) { subtitle, titleLineIndex, rowHeight in
                fileGroupRowCard(
                    for: object,
                    folderPath: folderPath,
                    subtitle: subtitle,
                    titleLineIndex: titleLineIndex,
                    rowHeight: rowHeight
                )
            }
            .workbenchLazyItemID(object.id)
            .id(WorkbenchFileView.episodeGroupScrollID(for: object))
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

    static func episodeGroupRevealMap(
        for objects: [IndexedContentObject]
    ) -> (slots: [String], groupScrollIDByNodeID: [String: String]) {
        var slots: [String] = []
        var groupScrollIDByNodeID: [String: String] = [:]
        for object in objects {
            let groupScrollID = episodeGroupScrollID(for: object)
            if !object.videoPath.isEmpty {
                let rowNode = AccessibilityNodeID.workbenchFileRow(object.videoPath)
                let moreNode = AccessibilityNodeID.workbenchFileRowMore(object.videoPath)
                slots.append(rowNode)
                slots.append(moreNode)
                groupScrollIDByNodeID[rowNode] = groupScrollID
                groupScrollIDByNodeID[moreNode] = groupScrollID
            }
            for subtitle in object.subtitles {
                let rowNode = AccessibilityNodeID.workbenchFileRow(subtitle.path)
                let moreNode = AccessibilityNodeID.workbenchFileRowMore(subtitle.path)
                slots.append(rowNode)
                slots.append(moreNode)
                groupScrollIDByNodeID[rowNode] = groupScrollID
                groupScrollIDByNodeID[moreNode] = groupScrollID
            }
        }
        return (slots, groupScrollIDByNodeID)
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

    var totalHeight: CGFloat {
        headerHeight + rowHeights.reduce(0, +)
    }

    func rowMinY(at rowIndex: Int) -> CGFloat {
        guard rowIndex > 0 else { return headerHeight }
        return headerHeight + rowHeights.prefix(rowIndex).reduce(0, +)
    }
}

enum WorkbenchFileItemLayout: Equatable {
    case folder(CGFloat)
    case episodeGroup(WorkbenchFileEpisodeGroupLayout)

    var totalHeight: CGFloat {
        switch self {
        case .folder(let height):
            return height
        case .episodeGroup(let group):
            return group.totalHeight
        }
    }
}

enum WorkbenchFileLayoutMetrics {
    static let cardHorizontalPadding: CGFloat =
        WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding
        + WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding

    private static let titleFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeBody,
        weight: .medium
    )
    private static let subtitleFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeCaption,
        weight: .regular
    )

    static func rowCardContentWidth(cardWidth: CGFloat, showsChevron: Bool) -> CGFloat {
        let trailingWidth = WorkbenchControlMetrics.redesignIconButtonSize
            + (showsChevron
                ? WorkbenchControlMetrics.redesignSpacing2 + WorkbenchControlMetrics.redesignCardChevronSize
                : 0)
        // Left/right padding (16 * 2) + leading icon (36) + 3 HStack gaps (16 * 3) + trailing chrome.
        let fixedOverhead = WorkbenchControlMetrics.redesignSpacing4 * 5
            + WorkbenchControlMetrics.redesignHeight
            + trailingWidth
        return max(0, cardWidth - fixedOverhead)
    }

    static func rowCardHeight(
        title: String,
        subtitle: String,
        cardWidth: CGFloat,
        showsChevron: Bool
    ) -> CGFloat {
        let textWidth = rowCardContentWidth(cardWidth: cardWidth, showsChevron: showsChevron)
        let titleHeight = WorkbenchSelectableTextNSView.measuredMultilineHeight(
            for: title,
            font: titleFont,
            width: textWidth
        )
        let subtitleHeight = WorkbenchSelectableTextNSView.measuredMultilineHeight(
            for: subtitle,
            font: subtitleFont,
            width: textWidth
        )
        return max(
            WorkbenchControlMetrics.redesignCardBaselineHeight,
            WorkbenchControlMetrics.redesignSpacing4 * 2
                + titleHeight
                + WorkbenchControlMetrics.redesignSpacing1
                + subtitleHeight
        )
    }

    static func episodeGroupLayout(
        for object: IndexedContentObject,
        cardWidth: CGFloat
    ) -> WorkbenchFileEpisodeGroupLayout {
        let headerTextWidth = max(0, cardWidth - WorkbenchControlMetrics.redesignSpacing4 * 2)
        let headerTextHeight = WorkbenchSelectableTextNSView.measuredMultilineHeight(
            for: object.displayTitle,
            font: titleFont,
            width: headerTextWidth
        )
        let headerHeight = max(
            WorkbenchControlMetrics.redesignHeight,
            WorkbenchControlMetrics.redesignSpacing2 * 2 + headerTextHeight
        )
        var rowHeights: [CGFloat] = []
        rowHeights.reserveCapacity((object.videoPath.isEmpty ? 0 : 1) + object.subtitles.count)
        if !object.videoPath.isEmpty {
            rowHeights.append(
                rowCardHeight(
                    title: object.videoName,
                    subtitle: FileCardSubtitleFormatter.videoSubtitle(for: object),
                    cardWidth: cardWidth,
                    showsChevron: false
                )
            )
        }
        for subtitle in object.subtitles {
            rowHeights.append(
                rowCardHeight(
                    title: subtitle.name,
                    subtitle: FileCardSubtitleFormatter.subtitleSubtitle(for: subtitle),
                    cardWidth: cardWidth,
                    showsChevron: false
                )
            )
        }
        return WorkbenchFileEpisodeGroupLayout(
            headerHeight: headerHeight,
            rowHeights: rowHeights
        )
    }
}

/// Single closed shape with crisp 0px top corners and continuous bottom corners
/// matching `RoundedRectangle(cornerRadius: bottomRadius, style: .continuous)`.
struct WorkbenchBottomRoundedRectShape: InsettableShape {
    let bottomRadius: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> WorkbenchBottomRoundedRectShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        guard rect.width > 0, rect.height > 0 else { return Path() }
        let radius = min(max(0, bottomRadius - insetAmount), min(rect.width, rect.height) * 0.5)
        guard radius > 0.001 else { return Path(rect) }

        let sampleHeight = max(rect.height, radius * 5)
        let sampleRect = CGRect(
            x: rect.minX,
            y: rect.maxY - sampleHeight,
            width: rect.width,
            height: sampleHeight
        )
        let referencePath = RoundedRectangle(cornerRadius: radius, style: .continuous)
            .path(in: sampleRect)

        enum Segment {
            case line(to: CGPoint)
            case quad(to: CGPoint, control: CGPoint)
            case curve(to: CGPoint, control1: CGPoint, control2: CGPoint)

            var end: CGPoint {
                switch self {
                case .line(let p), .quad(let p, _), .curve(let p, _, _):
                    return p
                }
            }
        }

        var segments: [(start: CGPoint, segment: Segment)] = []
        var subpathStart: CGPoint?
        var currentPoint: CGPoint?
        referencePath.forEach { element in
            switch element {
            case .move(let p):
                subpathStart = p
                currentPoint = p
            case .line(let p):
                if let start = currentPoint {
                    segments.append((start, .line(to: p)))
                }
                currentPoint = p
            case .quadCurve(let p, let c):
                if let start = currentPoint {
                    segments.append((start, .quad(to: p, control: c)))
                }
                currentPoint = p
            case .curve(let p, let c1, let c2):
                if let start = currentPoint {
                    segments.append((start, .curve(to: p, control1: c1, control2: c2)))
                }
                currentPoint = p
            case .closeSubpath:
                if let start = currentPoint, let origin = subpathStart,
                   hypot(start.x - origin.x, start.y - origin.y) > 0.001
                {
                    segments.append((start, .line(to: origin)))
                }
                currentPoint = subpathStart
            }
        }

        let midY = sampleRect.midY
        guard let topIdx = segments.firstIndex(where: { $0.start.y < midY && $0.segment.end.y < midY }) else {
            return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        }
        let rotated = Array(segments[topIdx...]) + Array(segments[..<topIdx])
        let bottomSegments = rotated.filter { $0.start.y >= midY - 0.01 && $0.segment.end.y >= midY - 0.01 }
        guard let first = bottomSegments.first, let last = bottomSegments.last else {
            return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        }

        var out = Path()
        out.move(to: CGPoint(x: first.start.x, y: rect.minY))
        out.addLine(to: first.start)
        for (_, segment) in bottomSegments {
            switch segment {
            case .line(let p):
                out.addLine(to: p)
            case .quad(let p, let c):
                out.addQuadCurve(to: p, control: c)
            case .curve(let p, let c1, let c2):
                out.addCurve(to: p, control1: c1, control2: c2)
            }
        }
        out.addLine(to: CGPoint(x: last.segment.end.x, y: rect.minY))
        out.closeSubpath()
        return out
    }
}

private struct VerticalBandExclusionShape: Shape {
    let excludedMinY: CGFloat
    let excludedMaxY: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        path.addRect(CGRect(
            x: rect.minX,
            y: excludedMinY,
            width: rect.width,
            height: max(0, excludedMaxY - excludedMinY)
        ))
        return path
    }
}

private enum FileWindowedItem: Equatable {
    case rootFolder(folder: URL, rootPath: String, title: String, subtitle: String)
    case subfolder(folder: IndexedContentFolder, rootPath: String, title: String, subtitle: String)
    case episodeGroup(object: IndexedContentObject, folderPath: String)

    var lazyTextItem: WorkbenchLazyTextItem {
        switch self {
        case .rootFolder(_, let rootPath, let title, let subtitle):
            return WorkbenchLazyTextItem(id: rootPath, lines: [title, subtitle])
        case .subfolder(let folder, _, let title, let subtitle):
            return WorkbenchLazyTextItem(id: folder.folderPath, lines: [title, subtitle])
        case .episodeGroup(let object, _):
            var lines = [object.displayTitle]
            if !object.videoPath.isEmpty {
                lines.append(object.videoName)
                lines.append(FileCardSubtitleFormatter.videoSubtitle(for: object))
            }
            for subtitle in object.subtitles {
                lines.append(subtitle.name)
                lines.append(FileCardSubtitleFormatter.subtitleSubtitle(for: subtitle))
            }
            return WorkbenchLazyTextItem(id: object.id, lines: lines)
        }
    }

    func ownsMenu(ownerID: String) -> Bool {
        switch self {
        case .rootFolder(_, let rootPath, _, _):
            return ownerID == rootPath
        case .subfolder(let folder, _, _, _):
            return ownerID == folder.folderPath
        case .episodeGroup(let object, _):
            return ownerID == object.videoPath || object.subtitles.contains { $0.path == ownerID }
        }
    }

    func matchesScrollTarget(_ target: FileScrollTarget) -> Bool {
        switch (self, target.kind) {
        case (.rootFolder(_, let rootPath, _, _), .rootFolder(let targetFolder)):
            return MediaFolderPathMatching.normalizedFolderPath(rootPath)
                == MediaFolderPathMatching.normalizedFolderPath(targetFolder)
        case (.subfolder(let folder, _, _, _), .subfolder(_, let targetFolder)):
            return MediaFolderPathMatching.normalizedFolderPath(folder.folderPath)
                == MediaFolderPathMatching.normalizedFolderPath(targetFolder)
        case (.episodeGroup(let object, _), .episode(_, let targetVideo)):
            return URL.fromMediaPath(object.videoPath).mediaPath == targetVideo
        default:
            return false
        }
    }
}

@MainActor
private final class FileListLayoutCache: ObservableObject {
    struct CachedResult {
        let cardWidth: CGFloat
        let items: [FileWindowedItem]
        let sectionBreakBeforeIndex: Int?
        let itemLayouts: [WorkbenchFileItemLayout]
        let plan: WorkbenchVerticalListPlan
        let slots: [String]
        let revealTargets: [String: (itemIndex: Int, minY: CGFloat, maxY: CGFloat)]
    }

    private var cached: CachedResult?
    var lastStagedRequestID: UUID?
    var pendingInitialOffset: CGFloat?

    func resolve(
        cardWidth: CGFloat,
        items: [FileWindowedItem],
        sectionBreakBeforeIndex: Int?
    ) -> CachedResult {
        let quantizedWidth = (max(0, cardWidth) * 2).rounded() / 2
        if let cached,
           abs(cached.cardWidth - quantizedWidth) <= 0.25,
           cached.sectionBreakBeforeIndex == sectionBreakBeforeIndex,
           cached.items == items
        {
            return cached
        }

        let itemLayouts: [WorkbenchFileItemLayout] = items.map { item in
            switch item {
            case .rootFolder(_, _, let title, let subtitle):
                return .folder(
                    WorkbenchFileLayoutMetrics.rowCardHeight(
                        title: title,
                        subtitle: subtitle,
                        cardWidth: quantizedWidth,
                        showsChevron: true
                    )
                )
            case .subfolder(_, _, let title, let subtitle):
                return .folder(
                    WorkbenchFileLayoutMetrics.rowCardHeight(
                        title: title,
                        subtitle: subtitle,
                        cardWidth: quantizedWidth,
                        showsChevron: true
                    )
                )
            case .episodeGroup(let object, _):
                return .episodeGroup(
                    WorkbenchFileLayoutMetrics.episodeGroupLayout(
                        for: object,
                        cardWidth: quantizedWidth
                    )
                )
            }
        }

        let plan = WorkbenchVerticalListPlan.make(
            itemHeights: itemLayouts.map(\.totalHeight),
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            sectionBreakBeforeIndex: sectionBreakBeforeIndex,
            sectionBreakSpacing: WorkbenchControlMetrics.redesignSpacing6
        )

        var slots: [String] = []
        var revealTargets: [String: (itemIndex: Int, minY: CGFloat, maxY: CGFloat)] = [:]
        for (itemIndex, item) in items.enumerated() {
            let slot = plan.slots[itemIndex]
            switch item {
            case .rootFolder(_, let rootPath, _, _):
                let cardNode = AccessibilityNodeID.workbenchFileCard(rootPath)
                let moreNode = AccessibilityNodeID.workbenchFileCardMore(rootPath)
                slots.append(cardNode)
                slots.append(moreNode)
                revealTargets[cardNode] = (itemIndex, slot.minY, slot.maxY)
                revealTargets[moreNode] = (itemIndex, slot.minY, slot.maxY)
            case .subfolder(let folder, _, _, _):
                let cardNode = AccessibilityNodeID.workbenchFileCard(folder.folderPath)
                let moreNode = AccessibilityNodeID.workbenchFileCardMore(folder.folderPath)
                slots.append(cardNode)
                slots.append(moreNode)
                revealTargets[cardNode] = (itemIndex, slot.minY, slot.maxY)
                revealTargets[moreNode] = (itemIndex, slot.minY, slot.maxY)
            case .episodeGroup(let object, _):
                guard case .episodeGroup(let groupLayout) = itemLayouts[itemIndex] else { continue }
                let rowPaths: [String] =
                    (object.videoPath.isEmpty ? [] : [object.videoPath]) + object.subtitles.map(\.path)
                for (rowIndex, path) in rowPaths.enumerated() {
                    let rowNode = AccessibilityNodeID.workbenchFileRow(path)
                    let moreNode = AccessibilityNodeID.workbenchFileRowMore(path)
                    slots.append(rowNode)
                    slots.append(moreNode)
                    let rowHeight = groupLayout.rowHeights.indices.contains(rowIndex)
                        ? groupLayout.rowHeights[rowIndex]
                        : WorkbenchControlMetrics.redesignCardBaselineHeight
                    let rowTop = slot.minY + groupLayout.rowMinY(at: rowIndex)
                    // First row (card or dots) also reveals the episode Display Title header bar.
                    let revealMinY = (rowIndex == 0) ? slot.minY : rowTop
                    let revealMaxY = rowTop + rowHeight
                    revealTargets[rowNode] = (itemIndex, revealMinY, revealMaxY)
                    revealTargets[moreNode] = (itemIndex, revealMinY, revealMaxY)
                }
            }
        }

        let result = CachedResult(
            cardWidth: quantizedWidth,
            items: items,
            sectionBreakBeforeIndex: sectionBreakBeforeIndex,
            itemLayouts: itemLayouts,
            plan: plan,
            slots: slots,
            revealTargets: revealTargets
        )
        cached = result
        return result
    }
}

private struct FileWindowedListView<ItemContent: View>: View {
    let listID: String
    let rangeID: String
    let items: [FileWindowedItem]
    let sectionBreakBeforeIndex: Int?
    let lazyTextItems: [WorkbenchLazyTextItem]?
    let bridge: WorkbenchScrollViewBridge
    let activeMenuOwnerID: String?
    let pendingScrollTarget: FileScrollTarget?
    let isScrollTargetReady: Bool
    let matchesPendingTarget: (FileScrollTarget) -> Bool
    let onConsumeScrollTarget: (UUID) -> Void
    @ViewBuilder let itemView: (FileWindowedItem, WorkbenchFileItemLayout, String?) -> ItemContent

    @State private var scrollController = WorkbenchScrollViewController()
    @StateObject private var layoutCache = FileListLayoutCache()
    @State private var viewportOffsetY: CGFloat = 0
    @State private var observedViewportHeight: CGFloat = 600
    @State private var focusedNodeID: String?

    var body: some View {
        let bottomPadding = WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding

        GeometryReader { geo in
            let cardWidth = max(0, geo.size.width - WorkbenchFileLayoutMetrics.cardHorizontalPadding)
            let viewportHeight = max(1, geo.size.height > 0 ? geo.size.height : observedViewportHeight)
            let resolved = layoutCache.resolve(
                cardWidth: cardWidth,
                items: items,
                sectionBreakBeforeIndex: sectionBreakBeforeIndex
            )
            let expectedContentHeight = resolved.plan.totalHeight + bottomPadding
            let matchedTargetIndex: Int? = {
                guard let pendingScrollTarget,
                      isScrollTargetReady,
                      matchesPendingTarget(pendingScrollTarget)
                else {
                    return nil
                }
                return items.firstIndex(where: { $0.matchesScrollTarget(pendingScrollTarget) })
            }()

            let _ = {
                scrollController.onVerticalScrollChange = { offset, height in
                    layoutCache.pendingInitialOffset = nil
                    if abs(offset - viewportOffsetY) > 0.5 {
                        viewportOffsetY = offset
                    }
                    if height > 0, abs(height - observedViewportHeight) > 0.5 {
                        observedViewportHeight = height
                    }
                }
                guard cardWidth > 0,
                      geo.size.height > 0,
                      let pendingScrollTarget,
                      isScrollTargetReady,
                      matchesPendingTarget(pendingScrollTarget),
                      layoutCache.lastStagedRequestID != pendingScrollTarget.requestID
                else {
                    return
                }
                layoutCache.lastStagedRequestID = pendingScrollTarget.requestID
                guard let targetIndex = matchedTargetIndex,
                      resolved.plan.slots.indices.contains(targetIndex)
                else {
                    let requestID = pendingScrollTarget.requestID
                    DispatchQueue.main.async {
                        onConsumeScrollTarget(requestID)
                    }
                    return
                }
                let slot = resolved.plan.slots[targetIndex]
                let maxOffset = max(0, expectedContentHeight - viewportHeight)
                let initialOffset = min(max(0, slot.minY), maxOffset)
                layoutCache.pendingInitialOffset = initialOffset
                let requestID = pendingScrollTarget.requestID
                scrollController.scroll(
                    to: .range(minY: slot.minY, maxY: slot.maxY),
                    alignment: .topAligned(topPadding: 0),
                    expectedMinContentHeight: expectedContentHeight,
                    fromSwiftUIUpdate: true,
                    onApplied: {
                        DispatchQueue.main.async {
                            onConsumeScrollTarget(requestID)
                        }
                    }
                )
            }()

            let effectiveOffsetY = layoutCache.pendingInitialOffset ?? viewportOffsetY
            var pinnedIndices: Set<Int> = []
            let _ = {
                if let activeMenuOwnerID,
                   let idx = items.firstIndex(where: { $0.ownsMenu(ownerID: activeMenuOwnerID) })
                {
                    pinnedIndices.insert(idx)
                }
                if let focusedNodeID, let target = resolved.revealTargets[focusedNodeID] {
                    pinnedIndices.insert(target.itemIndex)
                }
                if let matchedTargetIndex {
                    pinnedIndices.insert(matchedTargetIndex)
                }
            }()

            let visibleRange = max(0, effectiveOffsetY) ... (max(0, effectiveOffsetY) + viewportHeight)
            let mountedIndices = resolved.plan.visibleIndices(
                in: visibleRange,
                overscan: 420,
                pinnedIndices: pinnedIndices
            )

            WorkbenchScrollView(
                [.vertical],
                accessibilityRevealTopInset: 0,
                accessibilityRevealBottomInset: bottomPadding,
                controller: scrollController,
                lazyTextItems: lazyTextItems,
                bridge: bridge
            ) {
                WorkbenchVerticalListLayout(totalHeight: resolved.plan.totalHeight) {
                    ForEach(mountedIndices, id: \.self) { index in
                        itemView(items[index], resolved.itemLayouts[index], focusedNodeID)
                            .layoutValue(
                                key: WorkbenchVerticalListSlotKey.self,
                                value: resolved.plan.slots[index]
                            )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .workbenchAccessibilityFocusRange(
                    id: rangeID,
                    source: .slots(resolved.slots),
                    ownsReveal: true,
                    onFocusChange: { nodeID in
                        focusedNodeID = nodeID
                    },
                    reveal: { nodeID, _ in
                        focusedNodeID = nodeID
                        guard let target = resolved.revealTargets[nodeID] else { return }
                        scrollController.scroll(
                            to: .range(minY: target.minY, maxY: target.maxY),
                            alignment: .minimal(topPadding: 0, bottomPadding: bottomPadding),
                            expectedMinContentHeight: expectedContentHeight
                        )
                    }
                )
                .workbenchPageInlinePadding()
                .padding(.bottom, bottomPadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .id(listID)
        .onDisappear {
            focusedNodeID = nil
        }
    }
}

private struct FileEpisodeGroupCard<RowContent: View>: View {
    let object: IndexedContentObject
    let layout: WorkbenchFileEpisodeGroupLayout
    let focusedNodeID: String?
    @ViewBuilder let rowCard: (IndexedContentSubtitle?, Int, CGFloat) -> RowContent

    private var divider: some View {
        Rectangle()
            .fill(WorkbenchRedesignColors.borderDivider)
            .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
            .allowsHitTesting(false)
    }

    var body: some View {
        let rows: [IndexedContentSubtitle?] =
            (object.videoPath.isEmpty ? [] : [nil]) + object.subtitles.map(Optional.some)
        let focusedRowIndex: Int? = {
            guard let focusedNodeID else { return nil }
            for (index, subtitle) in rows.enumerated() {
                let path = subtitle?.path ?? object.videoPath
                if focusedNodeID == AccessibilityNodeID.workbenchFileRow(path) {
                    return index
                }
            }
            return nil
        }()
        let cardShape = RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
            style: .continuous
        )

        VStack(alignment: .leading, spacing: 0) {
            WorkbenchSelectableText(
                object.displayTitle,
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: WorkbenchControlMetrics.redesignFontWeightControl,
                color: WorkbenchRedesignColors.textMuted,
                usesNativeMultilineHeight: true
            )
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing4)
            .padding(.vertical, WorkbenchControlMetrics.redesignSpacing2)
            .frame(
                maxWidth: .infinity,
                minHeight: WorkbenchControlMetrics.redesignHeight,
                alignment: .leading
            )
            .frame(height: layout.headerHeight, alignment: .leading)
            .background(WorkbenchRedesignColors.fileGroupHeaderBg)

            ForEach(Array(rows.enumerated()), id: \.offset) { index, subtitle in
                let rowHeight = layout.rowHeights.indices.contains(index)
                    ? layout.rowHeights[index]
                    : WorkbenchControlMetrics.redesignCardBaselineHeight
                let hidesTopDivider = (focusedRowIndex == index) || (focusedRowIndex == index - 1)
                rowCard(subtitle, 1 + index * 2, rowHeight)
                    .overlay(alignment: .top) {
                        if !hidesTopDivider {
                            divider
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: layout.totalHeight, alignment: .topLeading)
        .background(WorkbenchRedesignColors.tableBg)
        .clipShape(cardShape)
        .overlay {
            if let focusedRowIndex, layout.rowHeights.indices.contains(focusedRowIndex) {
                let rowMinY = layout.rowMinY(at: focusedRowIndex)
                let rowMaxY = rowMinY + layout.rowHeights[focusedRowIndex]
                cardShape
                    .strokeBorder(
                        WorkbenchRedesignColors.borderControl,
                        lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                    )
                    .clipShape(
                        VerticalBandExclusionShape(
                            excludedMinY: rowMinY,
                            excludedMaxY: rowMaxY
                        ),
                        style: FillStyle(eoFill: true)
                    )
                    .allowsHitTesting(false)
            } else {
                cardShape
                    .strokeBorder(
                        WorkbenchRedesignColors.borderControl,
                        lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                    )
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if let focusedRowIndex, layout.rowHeights.indices.contains(focusedRowIndex) {
                let rowMinY = layout.rowMinY(at: focusedRowIndex)
                let rowHeight = layout.rowHeights[focusedRowIndex]
                let isLastRow = focusedRowIndex == rows.count - 1
                WorkbenchBottomRoundedRectShape(
                    bottomRadius: isLastRow ? WorkbenchControlMetrics.redesignSettingsGroupRadius : 0
                )
                .strokeBorder(
                    WorkbenchRedesignColors.focusRing,
                    lineWidth: WorkbenchControlMetrics.redesignFocusRingWidth
                )
                .frame(height: rowHeight)
                .offset(y: rowMinY)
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
