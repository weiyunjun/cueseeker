import AppKit
import SwiftUI
import CueSeekerCore

/// The Task panel.
///
/// Presented by the dialog layer at the window root, beside Edit Cover, the
/// Excerpt List Editor and Confirmation, so the dimming and the input barrier
/// come from the App's one modal presentation rather than from a second one
/// written here.
///
/// Its confirmations go to the app-level holder like every page's: the dialog
/// layer stacks them on the panel.
struct TaskPanel: View {
    @ObservedObject var tasks: TaskQueueStore
    /// Observed because a confirmation open above the panel takes its Escape.
    @ObservedObject var confirmation: ConfirmationCenter
    // Observed so the labels below are re-read when the language changes.
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var appState: AppCoordinator
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    @State private var activeMenu: WorkbenchCardMenuPresentation?

    var body: some View {
        let _ = localization.language
        WorkbenchDialogContainer(
            title: L("task.title"),
            width: WorkbenchControlMetrics.redesignDialogWidthXLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .fixedHeight(
                WorkbenchControlMetrics.redesignTaskPanelHeight,
                wrapsInDefaultScrollView: false
            ),
            closesOnEscape: confirmation.session == nil && tasks.detailTaskID == nil,
            reservesScrollFocusRingClearance: false,
            onClose: {
                activeMenu = nil
                tasks.closePanel()
            },
            content: {
                // The list reaches the dialog's sides and bottom: the scrollbar
                // runs in the inset, and the last card ends one inset above the
                // bottom edge.
                tabContent
                    .workbenchPopover(
                        item: $activeMenu,
                        owner: .dialog,
                        menuGate: appState.interfaceLayers.menuGate,
                        configuration: { menu in
                            WorkbenchPopoverConfiguration(
                                anchor: menu.anchor,
                                kind: .cardMenu,
                                gap: WorkbenchControlMetrics.redesignSpacing1,
                                edgeInset: WorkbenchControlMetrics.redesignSpacing2,
                                boundary: .viewport,
                                selectablePositions: WorkbenchCardMenuItem.selectablePositions(in: menu.items),
                                telemetry: (
                                    menuID: menu.isButtonAnchored ? "task_card_button_menu" : "task_card_context_menu",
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
            },
            headerCenter: {
                WorkbenchTabs(
                    items: TaskQueueTab.allCases.map {
                        .init(
                            value: $0,
                            label: $0.label,
                            badgeCount: tasks.unreadCount(for: $0),
                            accessibilityIdentifier: "task-tab-\($0.rawValue)",
                            accessibilityNodeID: "task.panel.tab.\($0.rawValue)"
                        )
                    },
                    selection: tasks.selectedTab
                ) { tab in
                    let startedAt = ProcessInfo.processInfo.systemUptime
                    activeMenu = nil
                    tasks.selectedTab = tab
                    let itemCount: Int
                    switch tab {
                    case .current:
                        itemCount = tasks.current.count
                    case .completed:
                        itemCount = tasks.completed.count
                    case .incomplete:
                        itemCount = tasks.incomplete.count
                    }
                    DebugInteractionLatencyProbe.recordDialogInternalTransition(
                        dialogID: "task_panel",
                        action: "switch_tab_\(tab.rawValue)",
                        startedAt: startedAt,
                        itemCount: itemCount
                    )
                }
                .environment(\.workbenchAccessibilitySection, 0)
                .environment(\.workbenchAccessibilityGroup, 0)
            }
        )
    }

    private var currentTabSlotIDs: [String] {
        switch tasks.selectedTab {
        case .current:
            return tasks.current.map { AccessibilityNodeID.taskCardAction("current-\($0.id)") }
        case .completed:
            return tasks.completed.map { AccessibilityNodeID.taskCardAction("history-\($0.id)") }
        case .incomplete:
            return tasks.incomplete.map { AccessibilityNodeID.taskCardAction("history-\($0.id)") }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        let isRightClickEnabled = confirmation.session == nil && tasks.detailTaskID == nil
        switch tasks.selectedTab {
        case .current:
            if tasks.current.isEmpty {
                emptyTabView(icon: .taskCheck, message: L("task.empty.current"))
            } else {
                scrollableCardList {
                    ForEach(tasks.current) { entry in
                        let cardID = "current-\(entry.id)"
                        let items = currentMenuItems(for: entry)
                        TaskCurrentCard(
                            cardID: cardID,
                            entry: entry,
                            isCardMenuOpen: activeMenu?.ownerID == cardID,
                            isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
                            isRightClickEnabled: isRightClickEnabled,
                            onOpenButtonMenu: { anchor in
                                toggleMenu(for: cardID, anchor: anchor, items: items)
                            },
                            onOpenContextMenu: { windowPoint in
                                openContextMenu(for: cardID, at: windowPoint, items: items)
                            }
                        )
                        .id(cardID)
                        .workbenchLazyItemID(cardID)
                    }
                }
            }
        case .completed, .incomplete:
            let records = tasks.selectedTab == .completed ? tasks.completed : tasks.incomplete
            let emptyKey = tasks.selectedTab == .completed ? "task.empty.completed" : "task.empty.incomplete"
            if records.isEmpty {
                emptyTabView(icon: .taskCross, message: L(emptyKey))
            } else {
                scrollableCardList {
                    ForEach(records) { record in
                        let cardID = "history-\(record.id)"
                        let items = historyMenuItems(for: record)
                        TaskHistoryCard(
                            cardID: cardID,
                            record: record,
                            isCardMenuOpen: activeMenu?.ownerID == cardID,
                            isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
                            isRightClickEnabled: isRightClickEnabled,
                            onOpenButtonMenu: { anchor in
                                toggleMenu(for: cardID, anchor: anchor, items: items)
                            },
                            onOpenContextMenu: { windowPoint in
                                openContextMenu(for: cardID, at: windowPoint, items: items)
                            }
                        )
                        .id(cardID)
                        .workbenchLazyItemID(cardID)
                    }
                }
            }
        }
    }

    private var tabLazyTextItems: [WorkbenchLazyTextItem]? {
        switch tasks.selectedTab {
        case .current:
            guard !tasks.current.isEmpty else { return nil }
            return tasks.current.map { entry in
                WorkbenchLazyTextItem(
                    id: "current-\(entry.id)",
                    lines: [
                        entry.record.displayTitle,
                        entry.record.state == .running
                            ? entry.record.runningStageText(progress: entry.progress)
                            : entry.record.queuedSummaryText
                    ]
                )
            }
        case .completed, .incomplete:
            let records = tasks.selectedTab == .completed ? tasks.completed : tasks.incomplete
            let includeError = tasks.selectedTab == .incomplete
            guard !records.isEmpty else { return nil }
            return records.map { record in
                var lines = [record.displayTitle, record.historySubtitleText]
                if includeError, let errorMessage = record.displayErrorMessage {
                    lines.append(errorMessage)
                }
                return WorkbenchLazyTextItem(id: "history-\(record.id)", lines: lines)
            }
        }
    }

    func currentMenuItems(for entry: TaskQueueEntry) -> [WorkbenchCardMenuItem] {
        let isCancellable = entry.record.state != .running || entry.canBeRemovedWhileRunning
        return [
            WorkbenchCardMenuItem(
                title: L("task_detail.get_info"),
                icon: .info,
                isEnabled: true,
                isDestructive: false,
                action: {
                    tasks.openTaskDetail(id: entry.id)
                }
            ),
            WorkbenchCardMenuItem(
                title: L("task.menu.remove"),
                icon: .minusCircle,
                isEnabled: isCancellable,
                isDestructive: true,
                action: {
                    handleRemoveTask(entry: entry)
                }
            )
        ]
    }

    func historyMenuItems(for record: TaskRecord) -> [WorkbenchCardMenuItem] {
        [
            WorkbenchCardMenuItem(
                title: L("task_detail.get_info"),
                icon: .info,
                isEnabled: true,
                isDestructive: false,
                action: {
                    tasks.openTaskDetail(id: record.id)
                }
            ),
            WorkbenchCardMenuItem(
                title: L("task.menu.delete"),
                icon: .trash,
                isEnabled: true,
                isDestructive: true,
                action: {
                    handleDeleteRecord(record: record)
                }
            )
        ]
    }

    private func handleRemoveTask(entry: TaskQueueEntry) {
        guard let liveEntry = tasks.current.first(where: { $0.id == entry.id }) else {
            appState.toast.show(TaskToastRequest.taskStatusChanged)
            return
        }

        guard liveEntry.record.state != .running || liveEntry.canBeRemovedWhileRunning else {
            appState.toast.show(TaskToastRequest.taskStatusChanged)
            return
        }

        confirmRemove(liveEntry.record)
    }

    private func handleDeleteRecord(record: TaskRecord) {
        let exists = tasks.completed.contains(where: { $0.id == record.id }) ||
                     tasks.incomplete.contains(where: { $0.id == record.id })
        guard exists else {
            appState.toast.show(TaskToastRequest.taskStatusChanged)
            return
        }

        confirmDelete(record)
    }

    private func confirmRemove(_ record: TaskRecord) {
        confirmation.session = WorkbenchConfirmationSession(
            title: L("task.confirm.remove.title"),
            message: record.removeConfirmationMessage,
            destructiveTitle: L("common.remove"),
            cancelTitle: L("common.cancel"),
            onDestructive: {
                tasks.removeCurrentTask(id: record.id)
                confirmation.session = nil
            },
            onCancel: {
                confirmation.session = nil
            }
        )
    }

    private func confirmDelete(_ record: TaskRecord) {
        confirmation.session = WorkbenchConfirmationSession(
            title: L("task.confirm.delete.title"),
            message: record.deleteConfirmationMessage,
            destructiveTitle: L("excerpt.delete"),
            cancelTitle: L("common.cancel"),
            onDestructive: {
                tasks.deleteRecord(id: record.id)
                confirmation.session = nil
            },
            onCancel: {
                confirmation.session = nil
            }
        )
    }

    private func toggleMenu(for cardID: String, anchor: MenuAnchorHandle, items: [WorkbenchCardMenuItem]) {
        if activeMenu?.ownerID == cardID, activeMenu?.isButtonAnchored == true {
            activeMenu = nil
            return
        }
        workbenchAccessibility?.clearMainFocus(keepTextInputFocus: false)
        activeMenu = WorkbenchCardMenuPresentation(
            ownerID: cardID,
            anchor: .handle(anchor),
            items: items
        )
    }

    private func openContextMenu(for cardID: String, at windowPoint: CGPoint, items: [WorkbenchCardMenuItem]) {
        workbenchAccessibility?.clearMainFocus(keepTextInputFocus: false)
        activeMenu = WorkbenchCardMenuPresentation(
            ownerID: cardID,
            anchor: .windowPoint(windowPoint),
            items: items
        )
    }

    private func emptyTabView(icon: AppEmptyStateIcon, message: String) -> some View {
        WorkbenchEmptyHint(icon: icon, message: message)
            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
            .padding(.bottom, WorkbenchControlMetrics.redesignDialogInset)
    }

    private func scrollableCardList<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        let rows = content()
        return WorkbenchScrollView(
            accessibilityRevealTopInset: 0,
            accessibilityRevealBottomInset: WorkbenchControlMetrics.redesignDialogInset,
            lazyTextItems: tabLazyTextItems
        ) {
            LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
                rows
            }
            .workbenchAccessibilityFocusRange(
                id: "taskPanel.cards",
                source: .slots(currentTabSlotIDs),
                revealItemID: AccessibilityNodeID.taskCardID(from:)
            )
            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
            .padding(.bottom, WorkbenchControlMetrics.redesignDialogInset)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .id(tasks.selectedTab)
    }
}

private struct TaskCurrentCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let cardID: String
    let entry: TaskQueueEntry
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    let isRightClickEnabled: Bool
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    var body: some View {
        let _ = localization.language
        WorkbenchBaselineRowCard(
            icon: entry.record.icon,
            isCardMenuOpen: isCardMenuOpen,
            isButtonMenuOpen: isButtonMenuOpen,
            isRightClickEnabled: isRightClickEnabled,
            moreAccessibilityNodeID: AccessibilityNodeID.taskCardAction(cardID),
            onOpenButtonMenu: onOpenButtonMenu,
            onOpenContextMenu: onOpenContextMenu
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                TaskCardTitleView(title: entry.record.displayTitle)

                if entry.record.state == .running {
                    TaskCurrentRunningContent(record: entry.record, progress: entry.progress)
                } else {
                    TaskCurrentQueuedContent(entry: entry)
                }
            }
        }
    }
}

private struct TaskCurrentQueuedContent: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let entry: TaskQueueEntry

    var body: some View {
        WorkbenchSelectableText(
            entry.record.queuedSummaryText,
            fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
            weight: .regular,
            color: WorkbenchRedesignColors.textMuted,
            lineLimit: 1,
            truncationMode: .middle,
            truncationTooltipScenarioID: "truncated.task_card.subtitle",
            lazyLineIndex: 1
        )
    }
}

private struct TaskCurrentRunningContent: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let record: TaskRecord
    @ObservedObject var progress: TaskProgressModel

    var body: some View {
        let _ = localization.language
        WorkbenchSelectableText(
            record.runningStageText(progress: progress),
            fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
            weight: .regular,
            color: WorkbenchRedesignColors.textMuted,
            lineLimit: 1,
            truncationMode: .middle,
            truncationTooltipScenarioID: "truncated.task_card.subtitle",
            lazyLineIndex: 1
        )

        if record.kind != .removeFolder {
            TaskProgressBarRow(fraction: record.runningProgressFraction(progress: progress))
        }
    }
}

private struct TaskProgressBarRow: View {
    let fraction: Double

    var body: some View {
        WorkbenchProgressBar(fraction: fraction)
            .frame(maxHeight: .infinity, alignment: .center)
            .frame(height: WorkbenchControlMetrics.redesignTaskCardLine3Height)
            .accessibilityIdentifier("task-progress-bar")
    }
}

private struct TaskHistoryCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let cardID: String
    let record: TaskRecord
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    let isRightClickEnabled: Bool
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    var body: some View {
        let _ = localization.language
        WorkbenchBaselineRowCard(
            icon: record.icon,
            isCardMenuOpen: isCardMenuOpen,
            isButtonMenuOpen: isButtonMenuOpen,
            isRightClickEnabled: isRightClickEnabled,
            moreAccessibilityNodeID: AccessibilityNodeID.taskCardAction(cardID),
            onOpenButtonMenu: onOpenButtonMenu,
            onOpenContextMenu: onOpenContextMenu
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                TaskCardTitleView(title: record.displayTitle)

                WorkbenchSelectableText(
                    record.historySubtitleText,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                    weight: .regular,
                    color: WorkbenchRedesignColors.textMuted,
                    lineLimit: 1,
                    truncationMode: .middle,
                    truncationTooltipScenarioID: "truncated.task_card.subtitle",
                    lazyLineIndex: 1
                )

                if record.state == .incomplete, let errorMessage = record.displayErrorMessage {
                    WorkbenchSelectableText(
                        errorMessage,
                        fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                        weight: .regular,
                        color: WorkbenchRedesignColors.dangerText,
                        lineLimit: 1,
                        truncationMode: .tail,
                        truncationTooltipScenarioID: "truncated.task_card.error",
                        lazyLineIndex: 2
                    )
                    .frame(height: WorkbenchControlMetrics.redesignTaskCardLine3Height, alignment: .leading)
                }
            }
        }
    }
}

private struct TaskCardTitleView: View {
    let title: String

    var body: some View {
        WorkbenchSelectableText(
            title,
            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
            weight: WorkbenchControlMetrics.redesignFontWeightControl,
            color: WorkbenchRedesignColors.textPrimary,
            lineLimit: 1,
            truncationMode: .middle,
            truncationTooltipScenarioID: "truncated.task_card.title"
        )
    }
}

struct TaskDetailChangeRow: Identifiable, Equatable {
    let id: String
    let label: String
    let value: String
}

struct TaskDetailChangeGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let rows: [TaskDetailChangeRow]
}

extension TaskRecord {
    var detailFolderCountText: String {
        guard let details = changeDetails else {
            return "\(folderCount)"
        }
        return L(
            "task_detail.folder_count.with_changes",
            folderCount,
            details.addedFolders.count,
            details.removedFolders.count
        )
    }

    var detailVideoCountText: String {
        guard let details = changeDetails else {
            return "\(videoCount)"
        }
        return L(
            "task_detail.media_count.with_changes",
            videoCount,
            details.addedVideos.count,
            details.removedVideos.count,
            details.modifiedVideos.count
        )
    }

    var detailSubtitleCountText: String {
        guard let details = changeDetails else {
            return "\(itemCount)"
        }
        return L(
            "task_detail.media_count.with_changes",
            itemCount,
            details.addedSubtitles.count,
            details.removedSubtitles.count,
            details.modifiedSubtitles.count
        )
    }

    var detailChangeGroups: [TaskDetailChangeGroup] {
        guard state == .completed,
              kind == .index || kind == .addFolder,
              let details = changeDetails
        else {
            return []
        }

        func makeRows(
            prefix: String,
            segments: [(key: String, segmentID: String, paths: [String])]
        ) -> [TaskDetailChangeRow] {
            var rows: [TaskDetailChangeRow] = []
            for segment in segments {
                for (index, path) in segment.paths.enumerated() {
                    rows.append(
                        TaskDetailChangeRow(
                            id: "\(prefix)-\(segment.segmentID)-\(index)",
                            label: L(segment.key, index + 1),
                            value: RemoteAddressParser.decodedDisplayAddress(path)
                        )
                    )
                }
            }
            return rows
        }

        var groups: [TaskDetailChangeGroup] = []
        if details.hasFolderChanges {
            groups.append(
                TaskDetailChangeGroup(
                    id: "folders",
                    title: L("task_detail.section.folder_changes"),
                    rows: makeRows(
                        prefix: "folder",
                        segments: [
                            ("task_detail.change.added_folder", "added", details.addedFolders),
                            ("task_detail.change.removed_folder", "removed", details.removedFolders)
                        ]
                    )
                )
            )
        }
        if details.hasVideoChanges {
            groups.append(
                TaskDetailChangeGroup(
                    id: "videos",
                    title: L("task_detail.section.video_changes"),
                    rows: makeRows(
                        prefix: "video",
                        segments: [
                            ("task_detail.change.added_video", "added", details.addedVideos),
                            ("task_detail.change.removed_video", "removed", details.removedVideos),
                            ("task_detail.change.modified_video", "modified", details.modifiedVideos)
                        ]
                    )
                )
            )
        }
        if details.hasSubtitleChanges {
            groups.append(
                TaskDetailChangeGroup(
                    id: "subtitles",
                    title: L("task_detail.section.subtitle_changes"),
                    rows: makeRows(
                        prefix: "subtitle",
                        segments: [
                            ("task_detail.change.added_subtitle", "added", details.addedSubtitles),
                            ("task_detail.change.removed_subtitle", "removed", details.removedSubtitles),
                            ("task_detail.change.modified_subtitle", "modified", details.modifiedSubtitles)
                        ]
                    )
                )
            )
        }
        return groups
    }
}

struct TaskDetailDialog: View {
    private static let lazyChangeRowThreshold = 12

    let record: TaskRecord
    let progress: TaskProgressModel?
    let onClose: () -> Void
    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        let changeGroups = record.detailChangeGroups
        let totalChangeRows = changeGroups.reduce(0) { $0 + $1.rows.count }

        Group {
            if totalChangeRows > Self.lazyChangeRowThreshold {
                lazyChangeDetailDialog(changeGroups: changeGroups)
            } else {
                WorkbenchDetailDialogContainer(
                    dialogTitle: L("task_detail.title"),
                    icon: record.icon,
                    headerTitle: record.typeTitle,
                    onClose: onClose
                ) {
                    businessGroups
                    taskStatusGroup
                    ForEach(changeGroups) { group in
                        SettingsGroup(title: group.title) {
                            ForEach(Array(group.rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 {
                                    SettingsRowDivider()
                                }
                                FileDetailRow(
                                    label: row.label,
                                    value: row.value,
                                    singleLineLabel: true
                                )
                            }
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    private func lazyChangeDetailDialog(changeGroups: [TaskDetailChangeGroup]) -> some View {
        let indexInfoTitle = L("task_detail.section.index_info")
        let indexInfoRows: [(id: String, label: String, value: String)] = [
            ("index-info-0", L("task_detail.path"), Self.decodedPathOrDash(record.oldPaths.first)),
            ("index-info-1", L("file_detail.folder_count"), record.detailFolderCountText),
            ("index-info-2", L("file_detail.video_count"), record.detailVideoCountText),
            ("index-info-3", L("file_detail.subtitle_count"), record.detailSubtitleCountText)
        ]
        let statusTitle = L("task_detail.section.task_status")
        let statusRows: [(id: String, label: String, value: String)] = [
            ("task-status-0", L("task_detail.status"), record.statusDetailText),
            ("task-status-1", L("task_detail.created"), MediaDetailFormatter.dateText(record.createdAt)),
            ("task-status-2", L("task_detail.started"), MediaDetailFormatter.dateText(record.startedAt)),
            ("task-status-3", L("task_detail.completed"), MediaDetailFormatter.dateText(record.stateChangedAt))
        ]

        var lazyItems: [WorkbenchLazyTextItem] = []
        lazyItems.reserveCapacity(12 + changeGroups.reduce(0) { $0 + 1 + $1.rows.count })
        lazyItems.append(WorkbenchLazyTextItem(id: "detail-header", lines: [record.typeTitle]))
        lazyItems.append(WorkbenchLazyTextItem(id: "index-info-title", lines: [indexInfoTitle]))
        for row in indexInfoRows {
            lazyItems.append(WorkbenchLazyTextItem(id: row.id, lines: [row.label, row.value], joinsLinesWithTab: true))
        }
        lazyItems.append(WorkbenchLazyTextItem(id: "task-status-title", lines: [statusTitle]))
        for row in statusRows {
            lazyItems.append(WorkbenchLazyTextItem(id: row.id, lines: [row.label, row.value], joinsLinesWithTab: true))
        }
        for group in changeGroups {
            lazyItems.append(WorkbenchLazyTextItem(id: "change-title-\(group.id)", lines: [group.title]))
            for row in group.rows {
                lazyItems.append(WorkbenchLazyTextItem(id: row.id, lines: [row.label, row.value], joinsLinesWithTab: true))
            }
        }

        return WorkbenchDialogContainer(
            title: L("task_detail.title"),
            width: WorkbenchControlMetrics.redesignDialogWidthXLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .fixedHeight(
                WorkbenchControlMetrics.redesignDialogMaxHeight,
                wrapsInDefaultScrollView: false
            ),
            closesOnEscape: true,
            onClose: onClose
        ) {
            WorkbenchScrollView(lazyTextItems: lazyItems) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    WorkbenchDetailHeaderRow(icon: record.icon, title: record.typeTitle)
                        .workbenchLazyItemID("detail-header")
                        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing4)

                    SettingsGroup(title: indexInfoTitle, titleLazyItemID: "index-info-title") {
                        ForEach(Array(indexInfoRows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 {
                                SettingsRowDivider()
                            }
                            FileDetailRow(label: row.label, value: row.value)
                                .workbenchLazyItemID(row.id)
                        }
                    }
                    .padding(.bottom, WorkbenchControlMetrics.redesignSpacing4)

                    SettingsGroup(title: statusTitle, titleLazyItemID: "task-status-title") {
                        ForEach(Array(statusRows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 {
                                SettingsRowDivider()
                            }
                            FileDetailRow(label: row.label, value: row.value)
                                .workbenchLazyItemID(row.id)
                        }
                    }

                    ForEach(changeGroups) { group in
                        WorkbenchSelectableText(
                            group.title,
                            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                            weight: .semibold,
                            color: WorkbenchRedesignColors.textPrimary,
                            lineLimit: nil,
                            alignment: .leading
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing4)
                        .padding(.top, WorkbenchControlMetrics.redesignSpacing4)
                        .padding(.bottom, WorkbenchControlMetrics.redesignSpacing2)
                        .workbenchLazyItemID("change-title-\(group.id)")

                        ForEach(Array(group.rows.enumerated()), id: \.element.id) { index, row in
                            TaskChangeCardSegmentRow(
                                label: row.label,
                                value: row.value,
                                isFirst: index == 0,
                                isLast: index == group.rows.count - 1
                            )
                            .workbenchLazyItemID(row.id)
                        }
                    }
                }
                .padding(.top, WorkbenchControlMetrics.redesignSpacing1)
                .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                .padding(.bottom, WorkbenchControlMetrics.redesignDialogInset)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private static func decodedPathOrDash(_ path: String?) -> String {
        guard let path = path?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty,
              path != "-" else {
            return "-"
        }
        return RemoteAddressParser.decodedDisplayAddress(path)
    }

    @ViewBuilder
    private var businessGroups: some View {
        switch record.kind {
        case .ankiExport:
            SettingsGroup(title: L("task_detail.section.export_info")) {
                FileDetailRow(label: L("task_detail.file_name"), value: record.fileName)
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.location"),
                    value: Self.decodedPathOrDash(record.folderPath)
                )
                SettingsRowDivider()
                FileDetailRow(label: L("task_detail.card_count"), value: "\(record.itemCount)")
                if record.state == .running, let progress {
                    TaskDetailAnkiCountRows(progress: progress)
                } else if record.state != .queued {
                    SettingsRowDivider()
                    FileDetailRow(
                        label: L("task_detail.succeeded_count"),
                        value: "\(record.ankiSucceededCount)"
                    )
                    SettingsRowDivider()
                    FileDetailRow(
                        label: L("task_detail.failed_count"),
                        value: "\(record.ankiFailedCount)"
                    )
                }
            }
        case .index:
            if !record.fileName.isEmpty {
                SettingsGroup(title: L("task_detail.section.index_info")) {
                    FileDetailRow(
                        label: L("task_detail.path"),
                        value: Self.decodedPathOrDash(record.oldPaths.first)
                    )
                    completedIndexMediaCountRows(includeFolderCount: true)
                }
            } else {
                let hasLockedTargets = record.state != .queued
                    && (record.startedAt != nil || !record.oldPaths.isEmpty)
                SettingsGroup(title: L("task_detail.section.index_info")) {
                    FileDetailRow(
                        label: L("file_detail.folder_count"),
                        value: record.state == .completed ? record.detailFolderCountText : "-"
                    )
                    completedIndexMediaCountRows(includeFolderCount: false)
                }

                if hasLockedTargets && !record.oldPaths.isEmpty {
                    SettingsGroup(title: L("task_detail.section.target_folders")) {
                        WorkbenchDetailIndexedRows(
                            values: record.oldPaths.map { RemoteAddressParser.decodedDisplayAddress($0) }
                        )
                    }
                }
            }
        case .addFolder:
            SettingsGroup(title: L("task_detail.section.index_info")) {
                FileDetailRow(
                    label: L("task_detail.path"),
                    value: Self.decodedPathOrDash(record.oldPaths.first)
                )
                completedIndexMediaCountRows(includeFolderCount: true)
            }
        case .removeFolder:
            SettingsGroup(title: L("task_detail.section.folder_info")) {
                FileDetailRow(
                    label: L("task_detail.path"),
                    value: Self.decodedPathOrDash(record.oldPaths.first)
                )
            }
        }
    }

    @ViewBuilder
    private func completedIndexMediaCountRows(includeFolderCount: Bool) -> some View {
        if record.state == .completed {
            if includeFolderCount {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("file_detail.folder_count"),
                    value: record.detailFolderCountText
                )
            }
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.video_count"),
                value: record.detailVideoCountText
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.subtitle_count"),
                value: record.detailSubtitleCountText
            )
        }
    }

    private var taskStatusGroup: some View {
        SettingsGroup(title: L("task_detail.section.task_status")) {
            FileDetailRow(
                label: L("task_detail.status"),
                value: record.statusDetailText
            )

            if record.state == .running, let progress {
                TaskDetailRunningRows(record: record, progress: progress)
            }

            if record.state == .incomplete {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.failure_reason"),
                    value: record.displayErrorMessage ?? "-",
                    valueColor: WorkbenchRedesignColors.dangerText
                )
            }

            SettingsRowDivider()
            FileDetailRow(
                label: L("task_detail.created"),
                value: MediaDetailFormatter.dateText(record.createdAt)
            )

            if record.state != .queued {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.started"),
                    value: MediaDetailFormatter.dateText(record.startedAt)
                )
            }

            if record.state == .completed {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.completed"),
                    value: MediaDetailFormatter.dateText(record.stateChangedAt)
                )
            }

            if record.state == .incomplete {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.ended"),
                    value: MediaDetailFormatter.dateText(record.stateChangedAt)
                )
            }
        }
    }
}

private struct TaskChangeCardSegmentRow: View {
    let label: String
    let value: String
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !isFirst {
                SettingsRowDivider()
            }
            FileDetailRow(label: label, value: value, singleLineLabel: true)
        }
        .frame(maxWidth: .infinity)
        .background(
            TaskChangeCardFillShape(
                radius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
                roundTop: isFirst,
                roundBottom: isLast
            )
            .fill(WorkbenchRedesignColors.tableBg)
        )
        .overlay(
            TaskChangeCardBorderShape(
                radius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
                lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth,
                isFirst: isFirst,
                isLast: isLast
            )
            .stroke(
                WorkbenchRedesignColors.borderControl,
                lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
            )
            .allowsHitTesting(false)
        )
    }
}

private struct TaskChangeCardFillShape: Shape {
    let radius: CGFloat
    let roundTop: Bool
    let roundBottom: Bool

    func path(in rect: CGRect) -> Path {
        let topR = roundTop ? min(radius, rect.width / 2, rect.height / 2) : 0
        let botR = roundBottom ? min(radius, rect.width / 2, rect.height / 2) : 0
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + topR, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - topR, y: rect.minY))
        if topR > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - topR, y: rect.minY + topR),
                radius: topR,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - botR))
        if botR > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - botR, y: rect.maxY - botR),
                radius: botR,
                startAngle: .degrees(0),
                endAngle: .degrees(90),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX + botR, y: rect.maxY))
        if botR > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + botR, y: rect.maxY - botR),
                radius: botR,
                startAngle: .degrees(90),
                endAngle: .degrees(180),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topR))
        if topR > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + topR, y: rect.minY + topR),
                radius: topR,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
        }
        path.closeSubpath()
        return path
    }
}

private struct TaskChangeCardBorderShape: Shape {
    let radius: CGFloat
    let lineWidth: CGFloat
    let isFirst: Bool
    let isLast: Bool

    func path(in rect: CGRect) -> Path {
        let half = lineWidth / 2
        let minX = rect.minX + half
        let maxX = rect.maxX - half
        let topY = rect.minY + (isFirst ? half : 0)
        let botY = rect.maxY - (isLast ? half : 0)
        let r = max(0, min(radius - half, (maxX - minX) / 2, (botY - topY) / 2))

        var path = Path()
        if isFirst && isLast {
            path.addRoundedRect(
                in: CGRect(x: minX, y: topY, width: max(0, maxX - minX), height: max(0, botY - topY)),
                cornerSize: CGSize(width: r, height: r),
                style: .continuous
            )
        } else if isFirst {
            path.move(to: CGPoint(x: minX, y: botY))
            path.addLine(to: CGPoint(x: minX, y: topY + r))
            path.addArc(
                center: CGPoint(x: minX + r, y: topY + r),
                radius: r,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: maxX - r, y: topY))
            path.addArc(
                center: CGPoint(x: maxX - r, y: topY + r),
                radius: r,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: maxX, y: botY))
        } else if isLast {
            path.move(to: CGPoint(x: minX, y: topY))
            path.addLine(to: CGPoint(x: minX, y: botY - r))
            path.addArc(
                center: CGPoint(x: minX + r, y: botY - r),
                radius: r,
                startAngle: .degrees(180),
                endAngle: .degrees(90),
                clockwise: true
            )
            path.addLine(to: CGPoint(x: maxX - r, y: botY))
            path.addArc(
                center: CGPoint(x: maxX - r, y: botY - r),
                radius: r,
                startAngle: .degrees(90),
                endAngle: .degrees(0),
                clockwise: true
            )
            path.addLine(to: CGPoint(x: maxX, y: topY))
        } else {
            path.move(to: CGPoint(x: minX, y: topY))
            path.addLine(to: CGPoint(x: minX, y: botY))
            path.move(to: CGPoint(x: maxX, y: topY))
            path.addLine(to: CGPoint(x: maxX, y: botY))
        }
        return path
    }
}

private struct TaskDetailAnkiCountRows: View {
    @ObservedObject var progress: TaskProgressModel

    var body: some View {
        Group {
            SettingsRowDivider()
            FileDetailRow(
                label: L("task_detail.succeeded_count"),
                value: "\(progress.exportedCount)"
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("task_detail.failed_count"),
                value: "\(progress.failedCount)"
            )
        }
    }
}

private struct TaskDetailRunningRows: View {
    let record: TaskRecord
    @ObservedObject var progress: TaskProgressModel

    var body: some View {
        Group {
            SettingsRowDivider()
            FileDetailRow(
                label: L("task_detail.current_stage"),
                value: record.runningStageText(progress: progress)
            )

            if record.kind != .removeFolder {
                SettingsRowDivider()
                TaskDetailProgressRow(
                    label: L("task_detail.progress"),
                    fraction: record.runningProgressFraction(progress: progress)
                )
            }
        }
    }
}

private struct TaskDetailProgressRow: View {
    let label: String
    let fraction: Double

    private var clampedFraction: Double {
        max(0, min(1, fraction))
    }

    var body: some View {
        WorkbenchDetailRow(label: label, alignment: .center) {
            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing3) {
                WorkbenchProgressBar(fraction: clampedFraction)
                    .frame(width: WorkbenchControlMetrics.redesignTaskDetailProgressBarWidth)

                WorkbenchSelectableText(
                    "\(Int((clampedFraction * 100).rounded()))%",
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    monospacedDigits: true,
                    color: WorkbenchRedesignColors.textPrimary,
                    lineLimit: 1
                )
            }
        }
    }
}
