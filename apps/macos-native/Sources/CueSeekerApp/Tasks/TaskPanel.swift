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

    static let twoLineCardHeight: CGFloat = WorkbenchControlMetrics.redesignCardBaselineHeight
    static let threeLineCardHeight: CGFloat =
        WorkbenchControlMetrics.redesignCardBaselineHeight
        + WorkbenchControlMetrics.redesignSpacing1
        + WorkbenchControlMetrics.redesignTaskCardLine3Height

    static func cardHeight(for entry: TaskQueueEntry) -> CGFloat {
        (entry.record.state == .running && entry.record.kind != .removeFolder)
            ? threeLineCardHeight
            : twoLineCardHeight
    }

    static func cardHeight(for record: TaskRecord) -> CGFloat {
        (record.state == .incomplete && record.displayErrorMessage != nil)
            ? threeLineCardHeight
            : twoLineCardHeight
    }

    private var currentTabSlotIDs: [String] {
        switch tasks.selectedTab {
        case .current:
            return tasks.current.flatMap {
                let cardID = "current-\($0.id)"
                return [
                    AccessibilityNodeID.taskCard(cardID),
                    AccessibilityNodeID.taskCardAction(cardID)
                ]
            }
        case .completed:
            return tasks.completed.flatMap {
                let cardID = "history-\($0.id)"
                return [
                    AccessibilityNodeID.taskCard(cardID),
                    AccessibilityNodeID.taskCardAction(cardID)
                ]
            }
        case .incomplete:
            return tasks.incomplete.flatMap {
                let cardID = "history-\($0.id)"
                return [
                    AccessibilityNodeID.taskCard(cardID),
                    AccessibilityNodeID.taskCardAction(cardID)
                ]
            }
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
                let cardIDs = tasks.current.map { "current-\($0.id)" }
                let heights = tasks.current.map(Self.cardHeight(for:))
                TaskWindowedCardList(
                    tabID: tasks.selectedTab,
                    cardIDs: cardIDs,
                    itemHeights: heights,
                    slotIDs: currentTabSlotIDs,
                    lazyTextItems: tabLazyTextItems,
                    activeMenuOwnerID: activeMenu?.ownerID
                ) { index in
                    let entry = tasks.current[index]
                    let cardID = cardIDs[index]
                    let items = currentMenuItems(for: entry)
                    TaskCurrentCard(
                        cardID: cardID,
                        entry: entry,
                        cardHeight: heights[index],
                        isCardMenuOpen: activeMenu?.ownerID == cardID,
                        isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
                        isRightClickEnabled: isRightClickEnabled,
                        onTap: {
                            tasks.openTaskDetail(id: entry.id)
                        },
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
        case .completed, .incomplete:
            let records = tasks.selectedTab == .completed ? tasks.completed : tasks.incomplete
            let emptyKey = tasks.selectedTab == .completed ? "task.empty.completed" : "task.empty.incomplete"
            if records.isEmpty {
                emptyTabView(icon: .taskCross, message: L(emptyKey))
            } else {
                let cardIDs = records.map { "history-\($0.id)" }
                let heights = records.map(Self.cardHeight(for:))
                TaskWindowedCardList(
                    tabID: tasks.selectedTab,
                    cardIDs: cardIDs,
                    itemHeights: heights,
                    slotIDs: currentTabSlotIDs,
                    lazyTextItems: tabLazyTextItems,
                    activeMenuOwnerID: activeMenu?.ownerID
                ) { index in
                    let record = records[index]
                    let cardID = cardIDs[index]
                    let items = historyMenuItems(for: record)
                    TaskHistoryCard(
                        cardID: cardID,
                        record: record,
                        cardHeight: heights[index],
                        isCardMenuOpen: activeMenu?.ownerID == cardID,
                        isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
                        isRightClickEnabled: isRightClickEnabled,
                        onTap: {
                            tasks.openTaskDetail(id: record.id)
                        },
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
                if !tasks.removeCurrentTask(id: record.id) {
                    appState.toast.show(TaskToastRequest.taskStatusChanged)
                }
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

}

private struct TaskWindowedCardList<CardContent: View>: View {
    let tabID: TaskQueueTab
    let cardIDs: [String]
    let itemHeights: [CGFloat]
    let slotIDs: [String]
    let lazyTextItems: [WorkbenchLazyTextItem]?
    let activeMenuOwnerID: String?
    @ViewBuilder let cardContent: (Int) -> CardContent

    @State private var scrollController = WorkbenchScrollViewController()
    @State private var viewportOffsetY: CGFloat = 0
    @State private var observedViewportHeight: CGFloat = WorkbenchControlMetrics.redesignTaskPanelHeight
    @State private var focusedNodeID: String?

    var body: some View {
        let plan = WorkbenchVerticalListPlan.make(
            itemHeights: itemHeights,
            spacing: WorkbenchControlMetrics.redesignSpacing4
        )
        let indexByCardID = Dictionary(
            cardIDs.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let bottomInset = WorkbenchControlMetrics.redesignDialogInset
        let expectedContentHeight = plan.totalHeight + bottomInset

        GeometryReader { geo in
            let viewportHeight = max(1, geo.size.height > 0 ? geo.size.height : observedViewportHeight)
            var pinnedIndices: Set<Int> = []
            let _ = {
                if let activeMenuOwnerID, let idx = indexByCardID[activeMenuOwnerID] {
                    pinnedIndices.insert(idx)
                }
                if let focusedNodeID,
                   let focusedCardID = AccessibilityNodeID.taskCardID(from: focusedNodeID),
                   let idx = indexByCardID[focusedCardID]
                {
                    pinnedIndices.insert(idx)
                }
                scrollController.onVerticalScrollChange = { offset, height in
                    if abs(offset - viewportOffsetY) > 0.5 {
                        viewportOffsetY = offset
                    }
                    if height > 0, abs(height - observedViewportHeight) > 0.5 {
                        observedViewportHeight = height
                    }
                }
            }()
            let visibleRange = max(0, viewportOffsetY) ... (max(0, viewportOffsetY) + viewportHeight)
            let mountedIndices = plan.visibleIndices(
                in: visibleRange,
                overscan: 360,
                pinnedIndices: pinnedIndices
            )

            WorkbenchScrollView(
                accessibilityRevealTopInset: 0,
                accessibilityRevealBottomInset: bottomInset,
                controller: scrollController,
                lazyTextItems: lazyTextItems
            ) {
                WorkbenchVerticalListLayout(totalHeight: plan.totalHeight) {
                    ForEach(mountedIndices, id: \.self) { index in
                        cardContent(index)
                            .layoutValue(key: WorkbenchVerticalListSlotKey.self, value: plan.slots[index])
                    }
                }
                .workbenchAccessibilityFocusRange(
                    id: "taskPanel.cards",
                    source: .slots(slotIDs),
                    ownsReveal: true,
                    onFocusChange: { nodeID in
                        focusedNodeID = nodeID
                    },
                    reveal: { nodeID, _ in
                        focusedNodeID = nodeID
                        guard let cardID = AccessibilityNodeID.taskCardID(from: nodeID),
                              let index = indexByCardID[cardID],
                              plan.slots.indices.contains(index)
                        else {
                            return
                        }
                        let slot = plan.slots[index]
                        scrollController.scroll(
                            to: .range(minY: slot.minY, maxY: slot.maxY),
                            alignment: .minimal(topPadding: 0, bottomPadding: bottomInset),
                            expectedMinContentHeight: expectedContentHeight
                        )
                    }
                )
                .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                .padding(.bottom, bottomInset)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .id(tabID)
    }
}

private struct TaskCurrentCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let cardID: String
    let entry: TaskQueueEntry
    let cardHeight: CGFloat
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    let isRightClickEnabled: Bool
    let onTap: () -> Void
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    var body: some View {
        let _ = localization.language
        WorkbenchBaselineRowCard(
            icon: entry.record.icon,
            isCardMenuOpen: isCardMenuOpen,
            isButtonMenuOpen: isButtonMenuOpen,
            isRightClickEnabled: isRightClickEnabled,
            cardAccessibilityNodeID: AccessibilityNodeID.taskCard(cardID),
            moreAccessibilityNodeID: AccessibilityNodeID.taskCardAction(cardID),
            onTap: onTap,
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
        .frame(height: cardHeight, alignment: .topLeading)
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
    let cardHeight: CGFloat
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    let isRightClickEnabled: Bool
    let onTap: () -> Void
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    var body: some View {
        let _ = localization.language
        WorkbenchBaselineRowCard(
            icon: record.icon,
            isCardMenuOpen: isCardMenuOpen,
            isButtonMenuOpen: isButtonMenuOpen,
            isRightClickEnabled: isRightClickEnabled,
            cardAccessibilityNodeID: AccessibilityNodeID.taskCard(cardID),
            moreAccessibilityNodeID: AccessibilityNodeID.taskCardAction(cardID),
            onTap: onTap,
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
        .frame(height: cardHeight, alignment: .topLeading)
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

struct TaskDetailInfoSection: Equatable {
    struct Row: Equatable {
        let label: String
        let value: String
    }

    let title: String
    let rows: [Row]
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

    static func detailDecodedPathOrDash(_ path: String?) -> String {
        guard let path = path?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty,
              path != "-"
        else {
            return "-"
        }
        return RemoteAddressParser.decodedDisplayAddress(path)
    }

    var detailSingleFolderSection: TaskDetailInfoSection? {
        switch kind {
        case .addFolder,
             .index where !fileName.isEmpty:
            var rows = [
                TaskDetailInfoSection.Row(
                    label: L("task_detail.path"),
                    value: Self.detailDecodedPathOrDash(oldPaths.first)
                )
            ]
            if state == .completed {
                rows.append(.init(label: L("file_detail.folder_count"), value: detailFolderCountText))
                rows.append(.init(label: L("file_detail.video_count"), value: detailVideoCountText))
                rows.append(.init(label: L("file_detail.subtitle_count"), value: detailSubtitleCountText))
            }
            return TaskDetailInfoSection(title: L("task_detail.section.index_info"), rows: rows)
        case .removeFolder:
            var rows = [
                TaskDetailInfoSection.Row(
                    label: L("task_detail.path"),
                    value: Self.detailDecodedPathOrDash(oldPaths.first)
                )
            ]
            if state == .completed {
                rows.append(.init(label: L("task_detail.removed_folder_count"), value: "\(folderCount)"))
                rows.append(.init(label: L("task_detail.removed_video_count"), value: "\(videoCount)"))
                rows.append(.init(label: L("task_detail.removed_subtitle_count"), value: "\(itemCount)"))
            }
            return TaskDetailInfoSection(title: L("task_detail.section.remove_info"), rows: rows)
        case .ankiExport, .index:
            return nil
        }
    }

    var detailChangeGroups: [TaskDetailChangeGroup] {
        guard state == .completed,
              kind == .index || kind == .addFolder || kind == .removeFolder,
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
                            ("task_detail.change.added", "added", details.addedFolders),
                            ("task_detail.change.removed", "removed", details.removedFolders)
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
                            ("task_detail.change.added", "added", details.addedVideos),
                            ("task_detail.change.removed", "removed", details.removedVideos),
                            ("task_detail.change.modified", "modified", details.modifiedVideos)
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
                            ("task_detail.change.added", "added", details.addedSubtitles),
                            ("task_detail.change.removed", "removed", details.removedSubtitles),
                            ("task_detail.change.modified", "modified", details.modifiedSubtitles)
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
        let businessSection = record.detailSingleFolderSection
        let totalChangeRows = changeGroups.reduce(0) { $0 + $1.rows.count }
        let lazyTextItems = totalChangeRows > Self.lazyChangeRowThreshold
            ? businessSection.map { makeLazyTextItems(businessSection: $0, changeGroups: changeGroups) }
            : nil
        let usesLazy = lazyTextItems != nil

        WorkbenchDetailDialogContainer(
            dialogTitle: L("task_detail.title"),
            icon: record.icon,
            headerTitle: record.typeTitle,
            headerLazyItemID: Self.lazyID("detail-header", enabled: usesLazy),
            lazyTextItems: lazyTextItems,
            onClose: onClose
        ) {
            businessGroups(businessSection: businessSection, usesLazy: usesLazy)
            taskStatusGroup(usesLazy: usesLazy)
            ForEach(changeGroups) { group in
                SettingsGroup(
                    title: group.title,
                    titleLazyItemID: Self.lazyID("change-title-\(group.id)", enabled: usesLazy),
                    isLazy: usesLazy
                ) {
                    ForEach(Array(group.rows.enumerated()), id: \.element.id) { index, row in
                        VStack(spacing: 0) {
                            if index > 0 {
                                SettingsRowDivider()
                            }
                            FileDetailRow(
                                label: row.label,
                                value: row.value,
                                singleLineLabel: true
                            )
                        }
                        .workbenchLazyItemID(Self.lazyID(row.id, enabled: usesLazy))
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    private static func lazyID(_ id: String, enabled: Bool) -> AnyHashable? {
        enabled ? AnyHashable(id) : nil
    }

    private func makeLazyTextItems(
        businessSection: TaskDetailInfoSection,
        changeGroups: [TaskDetailChangeGroup]
    ) -> [WorkbenchLazyTextItem] {
        var items: [WorkbenchLazyTextItem] = [
            WorkbenchLazyTextItem(id: "detail-header", lines: [record.typeTitle]),
            WorkbenchLazyTextItem(id: "business-info-title", lines: [businessSection.title])
        ]
        for (index, row) in businessSection.rows.enumerated() {
            items.append(
                WorkbenchLazyTextItem(
                    id: "business-info-\(index)",
                    lines: [row.label, row.value],
                    joinsLinesWithTab: true
                )
            )
        }
        items.append(contentsOf: [
            WorkbenchLazyTextItem(id: "task-status-title", lines: [L("task_detail.section.task_status")]),
            WorkbenchLazyTextItem(
                id: "task-status-0",
                lines: [L("task_detail.status"), record.statusDetailText],
                joinsLinesWithTab: true
            ),
            WorkbenchLazyTextItem(
                id: "task-status-1",
                lines: [L("task_detail.created"), MediaDetailFormatter.dateText(record.createdAt)],
                joinsLinesWithTab: true
            ),
            WorkbenchLazyTextItem(
                id: "task-status-2",
                lines: [L("task_detail.started"), MediaDetailFormatter.dateText(record.startedAt)],
                joinsLinesWithTab: true
            ),
            WorkbenchLazyTextItem(
                id: "task-status-3",
                lines: [L("task_detail.completed"), MediaDetailFormatter.dateText(record.stateChangedAt)],
                joinsLinesWithTab: true
            )
        ])
        items.reserveCapacity(items.count + changeGroups.reduce(0) { $0 + 1 + $1.rows.count })
        for group in changeGroups {
            items.append(WorkbenchLazyTextItem(id: "change-title-\(group.id)", lines: [group.title]))
            for row in group.rows {
                items.append(WorkbenchLazyTextItem(id: row.id, lines: [row.label, row.value], joinsLinesWithTab: true))
            }
        }
        return items
    }

    @ViewBuilder
    private func businessGroups(
        businessSection: TaskDetailInfoSection?,
        usesLazy: Bool
    ) -> some View {
        if let businessSection {
            SettingsGroup(
                title: businessSection.title,
                titleLazyItemID: Self.lazyID("business-info-title", enabled: usesLazy)
            ) {
                ForEach(Array(businessSection.rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 {
                        SettingsRowDivider()
                    }
                    FileDetailRow(label: row.label, value: row.value)
                        .workbenchLazyItemID(Self.lazyID("business-info-\(index)", enabled: usesLazy))
                }
            }
        } else {
            switch record.kind {
            case .ankiExport:
                SettingsGroup(title: L("task_detail.section.export_info")) {
                    FileDetailRow(label: L("task_detail.file_name"), value: record.fileName)
                    SettingsRowDivider()
                    FileDetailRow(
                        label: L("task_detail.location"),
                        value: TaskRecord.detailDecodedPathOrDash(record.folderPath)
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
                let hasLockedTargets = record.state != .queued
                    && (record.startedAt != nil || !record.oldPaths.isEmpty)
                SettingsGroup(title: L("task_detail.section.index_info")) {
                    FileDetailRow(
                        label: L("file_detail.folder_count"),
                        value: record.state == .completed ? record.detailFolderCountText : "-"
                    )
                    if record.state == .completed {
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

                if hasLockedTargets && !record.oldPaths.isEmpty {
                    SettingsGroup(title: L("task_detail.section.target_folders")) {
                        WorkbenchDetailIndexedRows(
                            values: record.oldPaths.map { RemoteAddressParser.decodedDisplayAddress($0) }
                        )
                    }
                }
            case .addFolder, .removeFolder:
                EmptyView()
            }
        }
    }

    private func taskStatusGroup(usesLazy: Bool) -> some View {
        SettingsGroup(
            title: L("task_detail.section.task_status"),
            titleLazyItemID: Self.lazyID("task-status-title", enabled: usesLazy)
        ) {
            FileDetailRow(
                label: L("task_detail.status"),
                value: record.statusDetailText
            )
            .workbenchLazyItemID(Self.lazyID("task-status-0", enabled: usesLazy))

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
            .workbenchLazyItemID(Self.lazyID("task-status-1", enabled: usesLazy))

            if record.state != .queued {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.started"),
                    value: MediaDetailFormatter.dateText(record.startedAt)
                )
                .workbenchLazyItemID(Self.lazyID("task-status-2", enabled: usesLazy))
            }

            if record.state == .completed {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.completed"),
                    value: MediaDetailFormatter.dateText(record.stateChangedAt)
                )
                .workbenchLazyItemID(Self.lazyID("task-status-3", enabled: usesLazy))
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
