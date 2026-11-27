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

    var body: some View {
        fileViewportHost {
            switch routeState.currentRoute {
            case .fileFolder(let rootPath):
                let partition = FileFolderGroupingResolver.level2Partition(
                    folders: library.fileSubfolders(for: rootPath),
                    objects: library.fileObjects(for: rootPath),
                    rootPath: rootPath
                )
                let isEmptyState = (!routeState.isHeld(.fileFolder(rootPath: rootPath))
                    && indexing.isRootFolderMissing(rootPath))
                    || (partition.subfolders.isEmpty && partition.directEpisodeGroups.isEmpty)
                fileScrollSurface(
                    id: rootPath,
                    isEmptyState: isEmptyState,
                    lazyTextItems: Self.episodeGroupLazyTextItems(for: partition.directEpisodeGroups)
                ) { emptyMinHeight in
                    subfolderContent(
                        rootPath: rootPath,
                        partition: partition,
                        emptyMinHeight: emptyMinHeight
                    )
                }
            case .fileFiles(let rootPath, let folderPath):
                let episodeGroups = FileFolderGroupingResolver.displayableEpisodeGroups(
                    from: library.fileObjects(for: folderPath)
                )
                let isEmptyState = (!routeState.isHeld(.fileFiles(rootPath: rootPath, folderPath: folderPath))
                    && indexing.isRootFolderMissing(rootPath))
                    || episodeGroups.isEmpty
                fileScrollSurface(
                    id: "\(rootPath)/\(folderPath)",
                    isEmptyState: isEmptyState,
                    lazyTextItems: Self.episodeGroupLazyTextItems(for: episodeGroups)
                ) { emptyMinHeight in
                    filesContent(
                        rootPath: rootPath,
                        folderPath: folderPath,
                        episodeGroups: episodeGroups,
                        emptyMinHeight: emptyMinHeight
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
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
                        selectablePositions: menu.items.indices.filter { menu.items[$0].isEnabled },
                        allPositions: Array(menu.items.indices),
                        telemetry: (
                            menuID: isAddFolderMenu
                                ? "file_add_folder_menu"
                                : (menu.isButtonAnchored ? "file_card_button_menu" : "file_card_context_menu"),
                            trigger: menu.isButtonAnchored ? "button_anchor" : "right_click"
                        ),
                        onActivate: { position in
                            guard menu.items.indices.contains(position), menu.items[position].isEnabled else {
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

    private func fileScrollSurface<Content: View>(
        id: AnyHashable,
        isEmptyState: Bool = false,
        lazyTextItems: [WorkbenchLazyTextItem]? = nil,
        @ViewBuilder content: @escaping (CGFloat) -> Content
    ) -> some View {
        let topFocusClearance = WorkbenchControlMetrics.redesignSpacing1
        let hasSecondaryHeaderRow = !breadcrumbNodes.isEmpty || !indexing.selectedFolders.isEmpty

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                statusAndActionRow
                    .padding(
                        .bottom,
                        hasSecondaryHeaderRow
                            ? WorkbenchControlMetrics.redesignSpacing4
                            : (WorkbenchControlMetrics.redesignSpacing4 - topFocusClearance)
                    )

                if !breadcrumbNodes.isEmpty {
                    breadcrumbRow
                        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing3 - topFocusClearance)
                } else if !indexing.selectedFolders.isEmpty {
                    rootFoldersHeaderRow
                        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing3 - topFocusClearance)
                }
            }
            .workbenchPageInlinePadding()
            .padding(.top, WorkbenchControlMetrics.redesignWorkbenchPageTopPadding)

            WorkbenchOptionalViewportReader(isActive: isEmptyState) { viewportSize in
                let emptyMinHeight = isEmptyState
                    ? max(
                        0,
                        viewportSize.height
                            - topFocusClearance
                            - WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                    )
                    : 0
                WorkbenchScrollView([.vertical], lazyTextItems: lazyTextItems) {
                    content(emptyMinHeight)
                        .padding(.top, topFocusClearance)
                        .workbenchPageInlinePadding()
                        .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .id(id)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            fileScrollSurface(id: "root") { _ in
                folderRegion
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
        .workbenchPageInlinePadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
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
            LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                ForEach(folders, id: \.self) { folder in
                    let rootPath = folder.mediaPath
                    let title = IndexingStore.displayName(for: folder)
                    let subtitle = FileFolderGroupingResolver.rootSubtitle(for: folder)
                    let items = [
                        WorkbenchCardMenuItem(
                            title: L("file_detail.get_info"),
                            icon: .info,
                            isEnabled: true,
                            isDestructive: false,
                            action: {
                                library.requestRootFolderDetail(for: folder)
                            }
                        ),
                        WorkbenchCardMenuItem(
                            title: L("file.menu.rename_folder"),
                            icon: .pencilSimple,
                            isEnabled: !isFolderOperationBlocked,
                            isDestructive: false,
                            action: {
                                library.dialogs.requestRootFolderRename(folder)
                            }
                        ),
                        WorkbenchCardMenuItem(
                            title: L("file.menu.index_folder"),
                            icon: .arrowClockwise,
                            isEnabled: !isFolderOperationBlocked,
                            isDestructive: false,
                            action: {
                                appState.indexFolder(folder)
                            }
                        ),
                        WorkbenchCardMenuItem(
                            title: L("file.menu.remove_folder"),
                            icon: .folderMinus,
                            isEnabled: !isFolderOperationBlocked,
                            isDestructive: true,
                            action: {
                                requestRemoval(of: folder)
                            }
                        )
                    ]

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
                        menuItems: items,
                        isCardMenuOpen: activeMenu?.ownerID == rootPath,
                        isButtonMenuOpen: activeMenu?.ownerID == rootPath && activeMenu?.isButtonAnchored == true,
                        onOpenButtonMenu: { anchor in
                            toggleMenu(for: rootPath, anchor: anchor, items: items)
                        },
                        onOpenContextMenu: { windowPoint in
                            openContextMenu(for: rootPath, at: windowPoint, items: items)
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
        partition: (subfolders: [IndexedContentFolder], directEpisodeGroups: [IndexedContentObject]),
        emptyMinHeight: CGFloat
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
                WorkbenchEmptyHint(
                    icon: .folderQuestion,
                    message: L("library.folder.not_found")
                )
                .frame(minHeight: emptyMinHeight)
            } else if partition.subfolders.isEmpty && partition.directEpisodeGroups.isEmpty {
                if isLoading {
                    WorkbenchSpinner()
                        .frame(maxWidth: .infinity, minHeight: emptyMinHeight, alignment: .center)
                } else {
                    WorkbenchEmptyHint(
                        icon: .folder,
                        message: L("file.empty_folder_items")
                    )
                    .frame(minHeight: emptyMinHeight)
                }
            } else {
                VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
                    if !partition.subfolders.isEmpty {
                        let subfolderSlots = partition.subfolders.flatMap {
                            [AccessibilityNodeID.workbenchFileCard($0.folderPath), AccessibilityNodeID.workbenchFileCardMore($0.folderPath)]
                        }
                        LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                            ForEach(partition.subfolders) { folder in
                                let title = URL.fromMediaPath(folder.folderPath).lastPathComponent
                                let items = [
                                    WorkbenchCardMenuItem(
                                        title: L("file_detail.get_info"),
                                        icon: .info,
                                        isEnabled: true,
                                        isDestructive: false,
                                        action: {
                                            library.requestSubfolderDetail(for: folder.folderPath)
                                        }
                                    ),
                                    WorkbenchCardMenuItem(
                                        title: L("file.menu.rename_folder"),
                                        icon: .pencilSimple,
                                        isEnabled: !isFolderOperationBlocked,
                                        isDestructive: false,
                                        action: {
                                            library.dialogs.requestFolderRename(folder)
                                        }
                                    )
                                ]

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
                                    menuItems: items,
                                    isCardMenuOpen: activeMenu?.ownerID == folder.folderPath,
                                    isButtonMenuOpen: activeMenu?.ownerID == folder.folderPath && activeMenu?.isButtonAnchored == true,
                                    onOpenButtonMenu: { anchor in
                                        toggleMenu(for: folder.folderPath, anchor: anchor, items: items)
                                    },
                                    onOpenContextMenu: { windowPoint in
                                        openContextMenu(for: folder.folderPath, at: windowPoint, items: items)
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
        episodeGroups: [IndexedContentObject],
        emptyMinHeight: CGFloat
    ) -> some View {
        let status = library.fileObjectStatus(for: folderPath)

        Group {
            if !routeState.isHeld(.fileFiles(rootPath: rootPath, folderPath: folderPath)),
               indexing.isRootFolderMissing(rootPath) {
                WorkbenchEmptyHint(
                    icon: .folderQuestion,
                    message: L("library.folder.not_found")
                )
                .frame(minHeight: emptyMinHeight)
            } else if episodeGroups.isEmpty {
                if case .loading = status {
                    WorkbenchSpinner()
                        .frame(maxWidth: .infinity, minHeight: emptyMinHeight, alignment: .center)
                } else {
                    WorkbenchEmptyHint(
                        icon: .folderQuestion,
                        message: L("file.empty_folder_items")
                    )
                    .frame(minHeight: emptyMinHeight)
                }
            } else {
                episodeGroupsList(
                    objects: episodeGroups,
                    folderPath: folderPath
                )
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
        let episodeSlots = objects.flatMap { object -> [String] in
            var ids = object.videoPath.isEmpty ? [] : [AccessibilityNodeID.workbenchFileRowMore(object.videoPath)]
            ids.append(contentsOf: object.subtitles.map { AccessibilityNodeID.workbenchFileRowMore($0.path) })
            return ids
        }
        return LazyVStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            ForEach(objects) { object in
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

                    if !object.videoPath.isEmpty {
                        fileGroupRowCard(
                            cardID: object.videoPath,
                            icon: .video,
                            title: object.videoName,
                            subtitle: FileCardSubtitleFormatter.videoSubtitle(for: object),
                            titleLineIndex: 1,
                            for: object,
                            detailAction: {
                                library.requestVideoDetail(for: object.videoPath)
                            }
                        )
                    }

                    ForEach(Array(object.subtitles.enumerated()), id: \.element.id) { index, subtitle in
                        let baseLineIndex = (object.videoPath.isEmpty ? 1 : 3) + index * 2
                        if !object.videoPath.isEmpty || index > 0 {
                            Rectangle()
                                .fill(WorkbenchRedesignColors.borderDivider)
                                .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                        }

                        fileGroupRowCard(
                            cardID: subtitle.path,
                            icon: .subtitles,
                            title: subtitle.name,
                            subtitle: FileCardSubtitleFormatter.subtitleSubtitle(for: subtitle),
                            titleLineIndex: baseLineIndex,
                            for: object,
                            detailAction: {
                                library.requestSubtitleDetail(for: subtitle.path)
                            }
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .workbenchAccessibilityFocusRange(
            id: "workbench.file.episodes",
            group: 1,
            source: .slots(episodeSlots),
            revealItemID: AccessibilityNodeID.workbenchFileItemPath(from:)
        )
    }

    private func fileGroupRowCard(
        cardID: String,
        icon: AppIcon,
        title: String,
        subtitle: String,
        titleLineIndex: Int,
        for object: IndexedContentObject,
        detailAction: @escaping () -> Void
    ) -> some View {
        let menuItems = [
            WorkbenchCardMenuItem(
                title: L("file_detail.get_info"),
                icon: .info,
                action: detailAction
            ),
            WorkbenchCardMenuItem(
                title: L("rename.files"),
                icon: .pencilSimple,
                isEnabled: !isFolderOperationBlocked,
                action: {
                    library.dialogs.requestFileGroupRename(object)
                }
            )
        ]

        return WorkbenchFileCard(
            cardID: cardID,
            icon: icon,
            title: title,
            subtitle: subtitle,
            showsChevron: false,
            showsCardChrome: false,
            titleLineIndex: titleLineIndex,
            subtitleLineIndex: titleLineIndex + 1,
            onTap: nil,
            menuItems: menuItems,
            isCardMenuOpen: activeMenu?.ownerID == cardID,
            isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
            onOpenButtonMenu: { anchor in
                toggleMenu(for: cardID, anchor: anchor, items: menuItems)
            },
            onOpenContextMenu: { windowPoint in
                openContextMenu(for: cardID, at: windowPoint, items: menuItems)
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
    let menuItems: [WorkbenchCardMenuItem]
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

