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

    private func fileScrollList<Content: View>(
        id: AnyHashable,
        lazyTextItems: [WorkbenchLazyTextItem]? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let bodyContent = content()
        return WorkbenchScrollView(
            [.vertical],
            accessibilityRevealTopInset: 0,
            accessibilityRevealBottomInset: WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding,
            lazyTextItems: lazyTextItems,
            bridge: fileScrollBridge
        ) {
            bodyContent
                .workbenchPageInlinePadding()
                .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .id(id)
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
            fileHeaderSurface {
                fileScrollList(id: "root") {
                    folderRegion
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
        tasks.hasLibraryTask || indexing.databaseMaintenanceStatus.isCompacting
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

    @ViewBuilder
    private var folderRegion: some View {
        let folders = indexing.selectedFolders

        if !folders.isEmpty {
            let folderSlots = folders.flatMap {
                [AccessibilityNodeID.workbenchFileCard($0.mediaPath), AccessibilityNodeID.workbenchFileCardMore($0.mediaPath)]
            }
            LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
                ForEach(folders, id: \.self) { folder in
                    let rootPath = folder.mediaPath
                    let title = IndexingStore.displayName(for: folder)
                    let subtitle = FileFolderGroupingResolver.rootSubtitle(for: folder)

                    WorkbenchFileCard(
                        cardID: rootPath,
                        icon: FileFolderGroupingResolver.folderIcon(for: folder),
                        title: title,
                        subtitle: subtitle,
                        showsChevron: true,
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
                    .id(rootPath)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .workbenchAccessibilityFocusRange(
                id: "workbench.file.roots",
                source: .slots(folderSlots),
                revealItemID: AccessibilityNodeID.workbenchFileItemPath(from:)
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
                fileScrollList(
                    id: rootPath,
                    lazyTextItems: Self.episodeGroupLazyTextItems(for: partition.directEpisodeGroups)
                ) {
                    let isReady = subfolderStatus.isResolved && directObjectStatus.isResolved
                    VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
                        if !partition.subfolders.isEmpty {
                            let subfolderSlots = partition.subfolders.flatMap {
                                [AccessibilityNodeID.workbenchFileCard($0.folderPath), AccessibilityNodeID.workbenchFileCardMore($0.folderPath)]
                            }
                            LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
                                ForEach(partition.subfolders) { folder in
                                    let title = URL.fromMediaPath(folder.folderPath).lastPathComponent

                                    WorkbenchFileCard(
                                        cardID: folder.folderPath,
                                        icon: FileFolderGroupingResolver.folderIcon(forFolderPath: folder.folderPath),
                                        title: title,
                                        subtitle: FileFolderGroupingResolver.subfolderSubtitle(for: folder.folderPath),
                                        showsChevron: true,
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
                                    .id(folder.folderPath)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .workbenchAccessibilityFocusRange(
                                id: "workbench.file.subfolders",
                                group: 0,
                                source: .slots(subfolderSlots),
                                revealItemID: AccessibilityNodeID.workbenchFileItemPath(from:)
                            )
                        }

                        if !partition.directEpisodeGroups.isEmpty {
                            episodeGroupsList(
                                objects: partition.directEpisodeGroups,
                                folderPath: rootPath
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .task(id: fileScrollTargetTaskID(isReady: isReady, episodeCount: partition.directEpisodeGroups.count)) {
                        await consumePendingFileScrollTarget(
                            folderPath: rootPath,
                            isReady: isReady,
                            hasPrecedingSubfolders: !partition.subfolders.isEmpty,
                            episodeGroups: partition.directEpisodeGroups
                        )
                    }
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
                fileScrollList(
                    id: "\(rootPath)/\(folderPath)",
                    lazyTextItems: Self.episodeGroupLazyTextItems(for: episodeGroups)
                ) {
                    episodeGroupsList(
                        objects: episodeGroups,
                        folderPath: folderPath
                    )
                    .task(id: fileScrollTargetTaskID(isReady: status.isResolved, episodeCount: episodeGroups.count)) {
                        await consumePendingFileScrollTarget(
                            folderPath: folderPath,
                            isReady: status.isResolved,
                            hasPrecedingSubfolders: false,
                            episodeGroups: episodeGroups
                        )
                    }
                }
            }
        }
        .task(id: "\(folderPath)|\(library.fileTreeRevision)") {
            library.hydrateFileObjectsAsync(folderPath: folderPath)
        }
    }

    // MARK: - Episode Groups (Unified Card: Header Bar + Full-Width Dividers + File Rows)

    private func episodeGroupsList(
        objects: [IndexedContentObject],
        folderPath: String
    ) -> some View {
        let revealMap = Self.episodeGroupRevealMap(for: objects)
        return LazyVStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            ForEach(objects) { object in
                let groupScrollID = Self.episodeGroupScrollID(for: object)
                let hasVideo = !object.videoPath.isEmpty
                let firstSubtitle = hasVideo ? nil : object.subtitles.first
                let remainingSubtitles = Array(
                    object.subtitles.enumerated().dropFirst(firstSubtitle == nil ? 0 : 1)
                )
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        WorkbenchSelectableText(
                            object.displayTitle,
                            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: WorkbenchControlMetrics.redesignFontWeightControl,
                            color: WorkbenchRedesignColors.textMuted
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing4)
                        .padding(.vertical, WorkbenchControlMetrics.redesignSpacing2)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: WorkbenchControlMetrics.redesignHeight,
                            alignment: .leading
                        )
                        .background(WorkbenchRedesignColors.fileGroupHeaderBg)

                        Rectangle()
                            .fill(WorkbenchRedesignColors.borderDivider)
                            .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)

                        if hasVideo {
                            fileGroupRowCard(
                                for: object,
                                folderPath: folderPath,
                                titleLineIndex: 1
                            )
                        } else if let firstSubtitle {
                            fileGroupRowCard(
                                for: object,
                                folderPath: folderPath,
                                subtitle: firstSubtitle,
                                titleLineIndex: 1
                            )
                        }
                    }
                    .workbenchAccessibilityRevealContainer()

                    ForEach(remainingSubtitles, id: \.element.id) { index, subtitle in
                        let baseLineIndex = (hasVideo ? 3 : 1) + index * 2
                        Rectangle()
                            .fill(WorkbenchRedesignColors.borderDivider)
                            .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)

                        fileGroupRowCard(
                            for: object,
                            folderPath: folderPath,
                            subtitle: subtitle,
                            titleLineIndex: baseLineIndex
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(WorkbenchRedesignColors.tableBg)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
                        style: .continuous
                    )
                )
                .overlay(
                    RoundedRectangle(
                        cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
                        style: .continuous
                    )
                    .strokeBorder(
                        WorkbenchRedesignColors.borderControl,
                        lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                    )
                )
                .workbenchLazyItemID(object.id)
                .id(groupScrollID)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .workbenchAccessibilityFocusRange(
            id: "workbench.file.episodes",
            group: 1,
            source: .slots(revealMap.slots),
            revealItemID: { revealMap.groupScrollIDByNodeID[$0] }
        )
    }

    private func fileGroupRowCard(
        for object: IndexedContentObject,
        folderPath: String,
        subtitle: IndexedContentSubtitle? = nil,
        titleLineIndex: Int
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
            titleLineIndex: titleLineIndex,
            subtitleLineIndex: titleLineIndex + 1,
            onTap: nil,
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
        .id(cardID)
    }

    private static func episodeGroupLazyTextItems(
        for objects: [IndexedContentObject]
    ) -> [WorkbenchLazyTextItem]? {
        guard !objects.isEmpty else { return nil }
        return objects.map { object in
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
        if !object.videoPath.isEmpty {
            return "file-episode-group:\(URL.fromMediaPath(object.videoPath).mediaPath)"
        }
        return "file-episode-group:id:\(object.id)"
    }

    static func episodeGroupRevealMap(
        for objects: [IndexedContentObject]
    ) -> (slots: [String], groupScrollIDByNodeID: [String: String]) {
        var slots: [String] = []
        var groupScrollIDByNodeID: [String: String] = [:]
        for object in objects {
            let groupScrollID = episodeGroupScrollID(for: object)
            if !object.videoPath.isEmpty {
                let nodeID = AccessibilityNodeID.workbenchFileRowMore(object.videoPath)
                slots.append(nodeID)
                groupScrollIDByNodeID[nodeID] = groupScrollID
            }
            for subtitle in object.subtitles {
                let nodeID = AccessibilityNodeID.workbenchFileRowMore(subtitle.path)
                slots.append(nodeID)
                groupScrollIDByNodeID[nodeID] = groupScrollID
            }
        }
        return (slots, groupScrollIDByNodeID)
    }

    private func fileScrollTargetTaskID(isReady: Bool, episodeCount: Int) -> String {
        "\(library.pendingFileScrollTarget?.requestID.uuidString ?? "none")|\(isReady)|\(episodeCount)"
    }

    private func consumePendingFileScrollTarget(
        folderPath: String,
        isReady: Bool,
        hasPrecedingSubfolders: Bool,
        episodeGroups: [IndexedContentObject]
    ) async {
        guard let target = library.pendingFileScrollTarget,
              target.matches(folderPath: folderPath),
              isReady
        else {
            return
        }
        guard let index = episodeGroups.firstIndex(where: {
            URL.fromMediaPath($0.videoPath).mediaPath == target.videoPath
        }) else {
            library.consumePendingFileScrollTarget(requestID: target.requestID)
            return
        }
        guard index > 0 || hasPrecedingSubfolders else {
            library.consumePendingFileScrollTarget(requestID: target.requestID)
            return
        }
        let groupID = Self.episodeGroupScrollID(for: episodeGroups[index])
        await Task.yield()
        guard !Task.isCancelled, let scrollProxy = fileScrollBridge.scrollProxy else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            scrollProxy.scrollTo(groupID, anchor: .top)
        }
        library.consumePendingFileScrollTarget(requestID: target.requestID)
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
        var items: [WorkbenchCardMenuItem] = [
            WorkbenchCardMenuItem(title: L("library.open_folder"), icon: .folder) {
                library.revealFile(atPath: rootPath)
            }
        ]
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
        [
            WorkbenchCardMenuItem(title: L("library.open_folder"), icon: .folder) {
                library.revealFile(atPath: folder.folderPath)
            },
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
            },
            WorkbenchCardMenuItem(title: L("library.open_folder"), icon: .folder) {
                library.revealFile(atPath: cardID)
            },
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

private struct WorkbenchFileCard: View {
    var cardID: String = ""
    let icon: AppIcon
    let title: String
    let subtitle: String
    let showsChevron: Bool
    var showsCardChrome: Bool = true
    var titleLineIndex: Int = 0
    var subtitleLineIndex: Int = 0
    let onTap: (() -> Void)?
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    var body: some View {
        let isRowTextSelectable = (onTap == nil)
        let cardNodeID: String? = (onTap != nil && !cardID.isEmpty)
            ? AccessibilityNodeID.workbenchFileCard(cardID)
            : nil
        let moreNodeID: String? = cardID.isEmpty
            ? nil
            : (onTap == nil
                ? AccessibilityNodeID.workbenchFileRowMore(cardID)
                : AccessibilityNodeID.workbenchFileCardMore(cardID))

        WorkbenchBaselineRowCard(
            icon: icon,
            showsCardChrome: showsCardChrome,
            showsChevron: showsChevron,
            isCardMenuOpen: isCardMenuOpen,
            isButtonMenuOpen: isButtonMenuOpen,
            cardAccessibilityNodeID: cardNodeID,
            moreAccessibilityNodeID: moreNodeID,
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
                    isSelectable: isRowTextSelectable,
                    lazyLineIndex: titleLineIndex
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                WorkbenchSelectableText(
                    subtitle,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                    weight: .regular,
                    color: WorkbenchRedesignColors.textMuted,
                    isSelectable: isRowTextSelectable,
                    lazyLineIndex: subtitleLineIndex
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
