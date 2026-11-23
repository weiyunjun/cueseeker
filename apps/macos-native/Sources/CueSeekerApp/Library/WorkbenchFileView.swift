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
                fileScrollSurface(
                    id: rootPath,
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
                fileScrollSurface(
                    id: "\(rootPath)/\(folderPath)",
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

            GeometryReader { scrollGeometry in
                let emptyMinHeight = max(
                    0,
                    scrollGeometry.size.height
                        - topFocusClearance
                        - WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding
                )
                WorkbenchScrollView([.vertical], lazyTextItems: lazyTextItems) {
                    content(emptyMinHeight)
                        .padding(.top, topFocusClearance)
                        .workbenchPageInlinePadding()
                        .padding(.bottom, WorkbenchControlMetrics.redesignWorkbenchPageBottomPadding)
                        .frame(width: scrollGeometry.size.width, alignment: .topLeading)
                }
                .id(id)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func toggleMenu(for cardID: String, anchor: MenuAnchorHandle, items: [FileCardMenuItem]) {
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

    private func openContextMenu(for cardID: String, at windowPoint: CGPoint, items: [FileCardMenuItem]) {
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
        let folders = FileFolderGroupingResolver.rootFolders(for: indexing.selectedFolders)
        if folders.isEmpty {
            fileZeroFolderEmptyStateView
        } else {
            fileScrollSurface(id: "root") { emptyMinHeight in
                rootContent(emptyMinHeight: emptyMinHeight)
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

                if appState.showsFileZeroFolderStatusIndicator {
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

    private func rootContent(emptyMinHeight: CGFloat) -> some View {
        folderRegion(emptyMinHeight: emptyMinHeight)
            .onAppear {
                if !indexing.isDatabaseOperationActive {
                    indexing.clearTransientNotice()
                }
            }
            .onDisappear {
                indexing.clearTransientNotice()
            }
    }

    /// Only one library task exists at a time, so every control that would
    /// start one waits while one does.
    private var isFolderOperationBlocked: Bool {
        tasks.hasLibraryTask || indexing.databaseMaintenanceStatus.isCompacting
    }

    private var addFolderMenuItems: [FileCardMenuItem] {
        [
            FileCardMenuItem(
                title: L("file.add_folder.local"),
                icon: .folder,
                isEnabled: !isFolderOperationBlocked && !isChoosingFolder,
                isDestructive: false,
                action: {
                    chooseFolder()
                }
            ),
            FileCardMenuItem(
                title: L("file.add_folder.webdav"),
                icon: .folderWebdav,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    appState.openRemoteFolderDialog(for: .webdav)
                }
            ),
            FileCardMenuItem(
                title: L("file.add_folder.smb"),
                icon: .folderSmb,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    appState.openRemoteFolderDialog(for: .smb)
                }
            ),
            FileCardMenuItem(
                title: L("file.add_folder.ftp"),
                icon: .folderFtp,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    appState.openRemoteFolderDialog(for: .ftp)
                }
            ),
            FileCardMenuItem(
                title: L("file.add_folder.nfs"),
                icon: .folderNfs,
                isEnabled: !isFolderOperationBlocked,
                isDestructive: false,
                action: {
                    appState.openRemoteFolderDialog(for: .nfs)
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
            accessibilityNodeID: AccessibilityNodeID.workbenchFileAddFolder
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
                accessibilityNodeID: AccessibilityNodeID.workbenchFileIndexAll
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
    private func folderRegion(emptyMinHeight: CGFloat) -> some View {
        let folders = FileFolderGroupingResolver.rootFolders(for: indexing.selectedFolders)

        if !folders.isEmpty {
            let folderSlots = folders.flatMap { folder -> [String] in
                let rootPath = folder.mediaPath
                return [
                    AccessibilityNodeID.workbenchFileCard(rootPath),
                    AccessibilityNodeID.workbenchFileCardMore(rootPath),
                ]
            }
            FileAccessibilityRangeWrapper(id: "workbench.file.roots", slots: folderSlots) {
                LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                    ForEach(folders, id: \.self) { folder in
                        let rootPath = folder.mediaPath
                        let title = IndexingStore.displayName(for: folder)
                        let subtitle = FileFolderGroupingResolver.rootSubtitle(for: folder)
                        let items = [
                            FileCardMenuItem(
                                title: L("file_detail.get_info"),
                                icon: .info,
                                isEnabled: true,
                                isDestructive: false,
                                action: {
                                    library.requestRootFolderDetail(for: folder)
                                }
                            ),
                            FileCardMenuItem(
                                title: L("file.menu.rename_folder"),
                                icon: .pencilSimple,
                                isEnabled: !isFolderOperationBlocked,
                                isDestructive: false,
                                action: {
                                    appState.requestRootFolderRename(folder)
                                }
                            ),
                            FileCardMenuItem(
                                title: L("file.menu.index_folder"),
                                icon: .arrowClockwise,
                                isEnabled: !isFolderOperationBlocked,
                                isDestructive: false,
                                action: {
                                    appState.indexFolder(folder)
                                }
                            ),
                            FileCardMenuItem(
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
            }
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
            if appState.isWorkbenchRouteUnknown(.fileFolder(rootPath: rootPath)) {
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
                        let subfolderSlots = partition.subfolders.flatMap { folder in
                            [
                                AccessibilityNodeID.workbenchFileCard(folder.folderPath),
                                AccessibilityNodeID.workbenchFileCardMore(folder.folderPath),
                            ]
                        }
                        FileAccessibilityRangeWrapper(
                            id: "workbench.file.subfolders",
                            group: 0,
                            slots: subfolderSlots
                        ) {
                            LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                                ForEach(partition.subfolders) { folder in
                                    let title = URL.fromMediaPath(folder.folderPath).lastPathComponent
                                    let items = [
                                        FileCardMenuItem(
                                            title: L("file_detail.get_info"),
                                            icon: .info,
                                            isEnabled: true,
                                            isDestructive: false,
                                            action: {
                                                library.requestSubfolderDetail(for: folder.folderPath)
                                            }
                                        ),
                                        FileCardMenuItem(
                                            title: L("file.menu.rename_folder"),
                                            icon: .pencilSimple,
                                            isEnabled: !isFolderOperationBlocked,
                                            isDestructive: false,
                                            action: {
                                                appState.requestFolderRename(folder)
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
                        }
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
            if appState.isWorkbenchRouteUnknown(.fileFiles(rootPath: rootPath, folderPath: folderPath)) {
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
            var ids: [String] = []
            if !object.videoPath.isEmpty {
                ids.append(AccessibilityNodeID.workbenchFileRowMore(object.videoPath))
            }
            ids.append(contentsOf: object.subtitles.map { AccessibilityNodeID.workbenchFileRowMore($0.path) })
            return ids
        }
        return FileAccessibilityRangeWrapper(
            id: "workbench.file.episodes",
            group: 1,
            slots: episodeSlots
        ) {
            LazyVStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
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
                            let videoItems = [
                                FileCardMenuItem(
                                    title: L("file_detail.get_info"),
                                    icon: .info,
                                    isEnabled: true,
                                    isDestructive: false,
                                    action: {
                                        library.requestVideoDetail(for: object.videoPath)
                                    }
                                ),
                                FileCardMenuItem(
                                    title: L("rename.files"),
                                    icon: .pencilSimple,
                                    isEnabled: !isFolderOperationBlocked,
                                    isDestructive: false,
                                    action: {
                                        appState.requestFileGroupRename(object)
                                    }
                                )
                            ]

                            WorkbenchFileCard(
                                cardID: object.videoPath,
                                icon: .video,
                                title: object.videoName,
                                subtitle: FileCardSubtitleFormatter.videoSubtitle(for: object),
                                showsChevron: false,
                                showsCardChrome: false,
                                titleLineIndex: 1,
                                subtitleLineIndex: 2,
                                onTap: nil,
                                menuItems: videoItems,
                                isCardMenuOpen: activeMenu?.ownerID == object.videoPath,
                                isButtonMenuOpen: activeMenu?.ownerID == object.videoPath && activeMenu?.isButtonAnchored == true,
                                onOpenButtonMenu: { anchor in
                                    toggleMenu(for: object.videoPath, anchor: anchor, items: videoItems)
                                },
                                onOpenContextMenu: { windowPoint in
                                    openContextMenu(for: object.videoPath, at: windowPoint, items: videoItems)
                                }
                            )
                            .id(object.videoPath)
                        }

                        ForEach(Array(object.subtitles.enumerated()), id: \.element.id) { index, subtitle in
                            let baseLineIndex = (object.videoPath.isEmpty ? 1 : 3) + index * 2
                            if !object.videoPath.isEmpty || index > 0 {
                                Rectangle()
                                    .fill(WorkbenchRedesignColors.borderDivider)
                                    .frame(height: WorkbenchControlMetrics.redesignControlBorderWidth)
                            }

                            let subtitleItems = [
                                FileCardMenuItem(
                                    title: L("file_detail.get_info"),
                                    icon: .info,
                                    isEnabled: true,
                                    isDestructive: false,
                                    action: {
                                        library.requestSubtitleDetail(for: subtitle.path)
                                    }
                                ),
                                FileCardMenuItem(
                                    title: L("rename.files"),
                                    icon: .pencilSimple,
                                    isEnabled: !isFolderOperationBlocked,
                                    isDestructive: false,
                                    action: {
                                        appState.requestFileGroupRename(object)
                                    }
                                )
                            ]

                            WorkbenchFileCard(
                                cardID: subtitle.path,
                                icon: .subtitles,
                                title: subtitle.name,
                                subtitle: FileCardSubtitleFormatter.subtitleSubtitle(for: subtitle),
                                showsChevron: false,
                                showsCardChrome: false,
                                titleLineIndex: baseLineIndex,
                                subtitleLineIndex: baseLineIndex + 1,
                                onTap: nil,
                                menuItems: subtitleItems,
                                isCardMenuOpen: activeMenu?.ownerID == subtitle.path,
                                isButtonMenuOpen: activeMenu?.ownerID == subtitle.path && activeMenu?.isButtonAnchored == true,
                                onOpenButtonMenu: { anchor in
                                    toggleMenu(for: subtitle.path, anchor: anchor, items: subtitleItems)
                                },
                                onOpenContextMenu: { windowPoint in
                                    openContextMenu(for: subtitle.path, at: windowPoint, items: subtitleItems)
                                }
                            )
                            .id(subtitle.path)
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
        }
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
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            ForEach(Array(breadcrumbNodes.enumerated()), id: \.element.id) { index, node in
                if index > 0 {
                    AppIconImage(
                        .caretRight,
                        size: WorkbenchControlMetrics.redesignBreadcrumbSeparatorSize
                    )
                    .foregroundStyle(WorkbenchRedesignColors.textMuted)
                }

                if let destination = node.destination {
                    BreadcrumbLink(
                        title: node.title,
                        accessibilityNodeID: AccessibilityNodeID.workbenchFileBreadcrumb(node.id)
                    ) {
                        appState.navigateWorkbench(to: destination, trigger: "file_breadcrumb")
                    }
                } else {
                    Text(node.title)
                        .font(.system(
                            size: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: WorkbenchControlMetrics.redesignFontWeightControl
                        ))
                        .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .lineLimit(1)
        .cueSeekerInteractiveControl()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var currentStatusInfo: FileStatusInfo {
        appState.currentFileStatusInfo
    }

    private var statusTapAction: (() -> Void)? {
        guard appState.canOpenFileStatusTaskDetail else {
            return nil
        }
        return {
            _ = appState.openCurrentFileStatusTaskDetail()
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
            accessibilityNodeID: AccessibilityNodeID.workbenchFileStatusIndicator,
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

private struct FileAccessibilityRangeWrapper<Content: View>: View {
    let id: String
    var group: Int? = nil
    let slots: [String]
    @ViewBuilder let content: () -> Content
    @Environment(\.workbenchScrollProxy) private var scrollProxy

    var body: some View {
        content()
            .workbenchAccessibilityFocusRange(
                id: id,
                group: group,
                slots: slots,
                reveal: { nodeID, forward in
                    if let path = AccessibilityNodeID.workbenchFileItemPath(from: nodeID) {
                        scrollProxy?.scrollTo(path, anchor: forward ? .bottom : .top)
                    }
                }
            )
    }
}

struct BreadcrumbLink: View {
    let title: String
    var isFocused: Bool = false
    var accessibilityNodeID: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(
                    size: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: WorkbenchControlMetrics.redesignFontWeightControl
                ))
                .foregroundStyle(WorkbenchRedesignColors.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .workbenchControlAccessibility(
                    nodeID: accessibilityNodeID,
                    legacyIsFocused: isFocused,
                    cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
                    onActivate: {
                        action()
                        return true
                    }
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(StaticButtonStyle())
        .focusable(false)
    }
}

typealias FileCardMenuItem = WorkbenchCardMenuItem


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
    let menuItems: [FileCardMenuItem]
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    @Environment(\.interfaceLayers) private var interfaceLayers
    @State private var moreMenuAnchor = MenuAnchorHandle()
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var isPressingMoreButton = false
    @State private var isActionFocused = false

    private var rowCornerRadius: CGFloat {
        showsCardChrome ? WorkbenchControlMetrics.redesignCornerRadius : 0
    }

    private var cardBackgroundColor: Color {
        if onTap != nil && isPressed {
            return WorkbenchRedesignColors.fileFolderCardBgPressed
        }
        if isHovered || isCardMenuOpen {
            return WorkbenchRedesignColors.rowHover
        }
        return showsCardChrome ? WorkbenchRedesignColors.tableBg : Color.clear
    }

    var body: some View {
        let isRowTextSelectable = (onTap == nil)

        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchCardIcon(icon: icon)
                .allowsHitTesting(false)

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
            .allowsHitTesting(isRowTextSelectable)

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing2) {
                let moreNodeID: String? = cardID.isEmpty
                    ? nil
                    : (onTap == nil
                        ? AccessibilityNodeID.workbenchFileRowMore(cardID)
                        : AccessibilityNodeID.workbenchFileCardMore(cardID))
                WorkbenchIconButton(
                    icon: .dotsThree,
                    isOpen: isButtonMenuOpen,
                    hoverBackground: (isCardMenuOpen && !isButtonMenuOpen)
                        ? Color.clear
                        : WorkbenchRedesignColors.rowSelected,
                    pressedBackground: WorkbenchRedesignColors.rowActionBgPressed,
                    accessibilityNodeID: moreNodeID,
                    onAccessibilityFocusChange: { isActionFocused = $0 },
                    onPressChange: { if $0 { isPressingMoreButton = true } },
                    action: {
                        onOpenButtonMenu(moreMenuAnchor)
                    }
                )
                .background(MenuAnchorProbe(handle: moreMenuAnchor))
                .frame(
                    width: WorkbenchControlMetrics.redesignIconButtonSize,
                    height: WorkbenchControlMetrics.redesignIconButtonSize
                )
                .opacity(isHovered || isCardMenuOpen || isActionFocused ? 1 : 0)
                .allowsHitTesting(isHovered || isCardMenuOpen || isActionFocused || isPressingMoreButton)

                if showsChevron {
                    AppIconImage(
                        .caretRight,
                        size: WorkbenchControlMetrics.redesignCardChevronSize
                    )
                    .foregroundStyle(WorkbenchRedesignColors.textMuted)
                    .frame(
                        width: WorkbenchControlMetrics.redesignCardChevronSize,
                        height: WorkbenchControlMetrics.redesignIconButtonSize
                    )
                    .allowsHitTesting(false)
                }
            }
            .padding(.top, WorkbenchControlMetrics.redesignCardTrailingIconButtonTopOffset)
        }
        .padding(WorkbenchControlMetrics.redesignSpacing4)
        .frame(
            maxWidth: .infinity,
            minHeight: WorkbenchControlMetrics.redesignCardBaselineHeight,
            alignment: .topLeading
        )
        .background {
            let shape = RoundedRectangle(
                cornerRadius: rowCornerRadius,
                style: .continuous
            )
            ZStack {
                shape.fill(cardBackgroundColor)

                if let onTap {
                    Button(action: onTap) {
                        Color.clear
                            .contentShape(shape)
                    }
                    .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
                    .focusable(false)
                }

                WorkbenchCardRightClickMonitor(
                    isEnabled: true,
                    interfaceLayers: interfaceLayers,
                    layer: .workbenchPage
                ) { windowPoint in
                    onOpenContextMenu(windowPoint)
                }
            }
        }
        .overlay(
            RoundedRectangle(
                cornerRadius: rowCornerRadius,
                style: .continuous
            )
            .strokeBorder(
                WorkbenchRedesignColors.borderControl,
                lineWidth: showsCardChrome ? WorkbenchControlMetrics.redesignControlBorderWidth : 0
            )
            .allowsHitTesting(false)
        )
        .workbenchControlAccessibility(
            nodeID: (onTap != nil && !cardID.isEmpty) ? AccessibilityNodeID.workbenchFileCard(cardID) : nil,
            cornerRadius: rowCornerRadius,
            onActivate: {
                guard let onTap else { return false }
                onTap()
                return true
            }
        )
        .workbenchAccessibilityRevealContainer()
        .contentShape(RoundedRectangle(
            cornerRadius: rowCornerRadius,
            style: .continuous
        ))
        .onPointerHover { isHovered = $0 }
        .background {
            if isPressingMoreButton {
                Color.clear.onReceive(NotificationCenter.default.publisher(for: .cueSeekerMousePressEnded)) { _ in
                    isPressingMoreButton = false
                }
            }
        }
        .onDisappear { isPressingMoreButton = false }
    }
}

enum FileFolderGroupingResolver {
    static func rootFolders(for selectedFolders: [URL]) -> [URL] {
        selectedFolders
    }

    static func folderIcon(for folder: URL) -> AppIcon {
        folderIcon(forProtocol: folder.remoteMediaProtocol)
    }

    static func folderIcon(forFolderPath folderPath: String) -> AppIcon {
        folderIcon(forProtocol: folderPath.remoteMediaProtocol)
    }

    private static func folderIcon(forProtocol protocolKind: RemoteMediaProtocol?) -> AppIcon {
        switch protocolKind {
        case .webdav:
            return .folderWebdav
        case .smb:
            return .folderSmb
        case .ftp:
            return .folderFtp
        case .nfs:
            return .folderNfs
        case nil:
            return .folder
        }
    }

    static func rootSubtitle(for folder: URL) -> String {
        if folder.isRemoteMediaURL {
            let rawAddress = RemoteMediaRouter.shared.configuredAddress(for: folder) ?? folder.mediaPath
            return RemoteAddressParser.decodedDisplayAddress(rawAddress)
        }
        return folder.path
    }

    static func subfolderSubtitle(for folderPath: String) -> String {
        if folderPath.isRemoteMediaPath {
            return RemoteAddressParser.decodedDisplayAddress(folderPath)
        }
        return folderPath
    }

    static func level2Partition(
        folders: [IndexedContentFolder],
        objects: [IndexedContentObject],
        rootPath: String
    ) -> (subfolders: [IndexedContentFolder], directEpisodeGroups: [IndexedContentObject]) {
        let standardizedRoot = URL.fromMediaPath(rootPath).mediaPath
        let subfolders = folders.filter { folder in
            !folder.relativePath.isEmpty
                && URL.fromMediaPath(folder.folderPath).mediaPath != standardizedRoot
        }
        let directEpisodeGroups = displayableEpisodeGroups(from: objects)
        return (subfolders: subfolders, directEpisodeGroups: directEpisodeGroups)
    }

    static func displayableEpisodeGroups(
        from objects: [IndexedContentObject]
    ) -> [IndexedContentObject] {
        objects.filter { !$0.videoPath.isEmpty || !$0.subtitles.isEmpty }
    }
}

struct FileBreadcrumbNode: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let destination: WorkbenchRoute?
}

enum FileBreadcrumbResolver {
    static func nodes(
        for route: WorkbenchRoute,
        rootTitle: String
    ) -> [FileBreadcrumbNode] {
        switch route {
        case .fileFolder(let rootPath):
            let rootURL = URL.fromMediaPath(rootPath)
            let allNode = FileBreadcrumbNode(
                id: "all",
                title: rootTitle,
                destination: .file
            )
            let rootName = IndexingStore.displayName(for: rootURL)
            let rootNode = FileBreadcrumbNode(
                id: "root",
                title: rootName,
                destination: nil
            )
            return [allNode, rootNode]

        case .fileFiles(let rootPath, let folderPath):
            let rootURL = URL.fromMediaPath(rootPath)
            let allNode = FileBreadcrumbNode(
                id: "all",
                title: rootTitle,
                destination: .file
            )
            let rootName = IndexingStore.displayName(for: rootURL)
            let rootNode = FileBreadcrumbNode(
                id: "root",
                title: rootName,
                destination: .fileFolder(rootPath: rootPath)
            )
            let folderName = URL.fromMediaPath(folderPath).lastPathComponent
            let folderNode = FileBreadcrumbNode(
                id: "folder",
                title: folderName,
                destination: nil
            )
            return [allNode, rootNode, folderNode]

        default:
            return []
        }
    }
}

enum FileStatusInfo: Equatable {
    case completed(String)
    case inProgress(String)
    case failed(String)
    case idle(String)
}

enum FileStatusResolver {
    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func resolve(
        indexingStatus: IndexingStatus,
        folderRemovalStatus: LibraryFolderRemovalStatus,
        operationNotice: DatabaseOperationNotice?,
        lastUpdatedDate: Date?
    ) -> FileStatusInfo {
        if case .removing(let folder) = folderRemovalStatus {
            return .inProgress(L("file.status.removing", IndexingStore.displayName(for: folder)))
        }

        switch indexingStatus {
        case .indexing(let folder):
            return .inProgress(L("file.status.indexing", IndexingStore.displayName(for: folder)))
        case .indexingAll:
            return .inProgress(L("file.status.indexing_all"))
        default:
            break
        }

        if let notice = operationNotice {
            switch notice {
            case .indexed(let folderName):
                return .completed(L("file.status.indexed", folderName))
            case .indexedAll:
                return .completed(L("file.status.indexed_all"))
            case .removed(let folderName):
                return .completed(L("file.status.removed", folderName))
            case .indexFailed(let folderName):
                return .failed(L("file.status.failed", folderName))
            case .removalFailed(let folderName):
                return .failed(L("file.status.removal_failed", folderName))
            }
        }

        if let date = lastUpdatedDate {
            return .idle(L("file.status.last_updated", dateFormatter.string(from: date)))
        } else {
            return .idle(L("file.status.last_updated_never"))
        }
    }
}

/// Formats line 2 subtitles for `File` page video and subtitle cards without
/// altering underlying static text layout or line-breaking behavior.
enum FileCardSubtitleFormatter {
    static let fieldSeparator = "  "

    static func videoSubtitle(
        for object: IndexedContentObject,
        locale: Locale = AppLocalization.locale
    ) -> String {
        let sizeText = object.fileSize.map { FileSizeFormatter.format(bytes: $0) }
        return [
            MediaDetailFormatter.shortResolutionText(
                width: object.videoWidth,
                height: object.videoHeight
            ),
            MediaDetailFormatter.shortHDRStandardText(
                object.hdrMetadata,
                locale: locale
            ),
            MediaDetailFormatter.shortVideoCodecText(object.videoCodec),
            MediaDetailFormatter.shortDurationText(object.duration),
            sizeText
        ]
        .compactMap { $0 }
        .joined(separator: fieldSeparator)
    }

    static func subtitleSubtitle(for subtitle: IndexedContentSubtitle) -> String {
        let rawText = subtitle.rawCueCount.map {
            cueCountText(
                $0,
                oneKey: "file.card.raw_cue_count.one",
                otherKey: "file.card.raw_cue_count.other"
            )
        }
        let validText = subtitle.validCueCount.map {
            cueCountText(
                $0,
                oneKey: "file.card.valid_cue_count.one",
                otherKey: "file.card.valid_cue_count.other"
            )
        }
        let sizeText = subtitle.fileSize.map { FileSizeFormatter.format(bytes: $0) }
        return [rawText, validText, sizeText]
            .compactMap { $0 }
            .joined(separator: fieldSeparator)
    }

    private static func cueCountText(
        _ count: Int,
        oneKey: String,
        otherKey: String
    ) -> String {
        let clamped = max(0, count)
        if clamped == 1 {
            return L(oneKey)
        }
        return L(otherKey, clamped)
    }
}

