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

    private var isCurrentTabEmpty: Bool {
        switch tasks.selectedTab {
        case .current: tasks.current.isEmpty
        case .completed: tasks.completed.isEmpty
        case .incomplete: tasks.incomplete.isEmpty
        }
    }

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
            onClose: {
                activeMenu = nil
                tasks.closePanel()
            },
            content: {
                // The list reaches the dialog's sides and bottom: the scrollbar
                // runs in the inset, and the last card ends one inset above the
                // bottom edge.
                WorkbenchOptionalViewportReader(
                    isActive: isCurrentTabEmpty,
                    fallbackSize: CGSize(
                        width: WorkbenchControlMetrics.redesignDialogWidthXLarge,
                        height: WorkbenchControlMetrics.redesignTaskPanelHeight - 76
                    )
                ) { viewportSize in
                    ScrollViewReader { scrollProxy in
                        WorkbenchScrollView(lazyTextItems: tabLazyTextItems) {
                            tabContent(
                                viewportHeight: viewportSize.height,
                                scrollProxy: scrollProxy
                            )
                            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                            .padding(.bottom, WorkbenchControlMetrics.redesignDialogInset)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .id(tasks.selectedTab)
                    }
                }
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
                                selectablePositions: menu.items.indices.filter { menu.items[$0].isEnabled },
                                allPositions: Array(menu.items.indices),
                                telemetry: (
                                    menuID: menu.isButtonAnchored ? "task_card_button_menu" : "task_card_context_menu",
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
            },
            headerCenter: {
                WorkbenchTabs(
                    items: TaskQueueTab.allCases.map {
                        .init(
                            value: $0,
                            label: $0.label,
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
    private func tabContent(
        viewportHeight: CGFloat,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let isRightClickEnabled = confirmation.session == nil && tasks.detailTaskID == nil
        switch tasks.selectedTab {
        case .current:
            cardList(isEmpty: tasks.current.isEmpty, emptyMessage: L("task.empty.current"), viewportHeight: viewportHeight, scrollProxy: scrollProxy) {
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
        case .completed, .incomplete:
            let records = tasks.selectedTab == .completed ? tasks.completed : tasks.incomplete
            let emptyKey = tasks.selectedTab == .completed ? "task.empty.completed" : "task.empty.incomplete"
            historyTabContent(
                records: records,
                emptyMessage: L(emptyKey),
                isRightClickEnabled: isRightClickEnabled,
                viewportHeight: viewportHeight,
                scrollProxy: scrollProxy
            )
        }
    }

    @ViewBuilder
    private func historyTabContent(
        records: [TaskRecord],
        emptyMessage: String,
        isRightClickEnabled: Bool,
        viewportHeight: CGFloat,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        cardList(isEmpty: records.isEmpty, emptyMessage: emptyMessage, viewportHeight: viewportHeight, scrollProxy: scrollProxy) {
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

    @ViewBuilder
    private func cardList<Content: View>(
        isEmpty: Bool,
        emptyMessage: String,
        viewportHeight: CGFloat,
        scrollProxy: ScrollViewProxy,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if isEmpty {
            WorkbenchEmptyHint(icon: .taskTray, message: emptyMessage)
                .frame(
                    minHeight: max(
                        WorkbenchControlMetrics.redesignTaskPanelHeight / 2,
                        viewportHeight - WorkbenchControlMetrics.redesignDialogInset
                    )
                )
        } else {
            LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                content()
            }
            .workbenchAccessibilityFocusRange(
                id: "taskPanel.cards",
                slots: currentTabSlotIDs,
                reveal: { nodeID, forward in
                    if let cardID = AccessibilityNodeID.taskCardID(from: nodeID) {
                        scrollProxy.scrollTo(cardID, anchor: forward ? .bottom : .top)
                    }
                }
            )
        }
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
            truncationMode: .middle
        )
    }
}

struct TaskDetailDialog: View {
    let record: TaskRecord
    let progress: TaskProgressModel?
    let onClose: () -> Void
    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        WorkbenchDetailDialogContainer(
            dialogTitle: L("task_detail.title"),
            icon: record.icon,
            headerTitle: record.typeTitle,
            onClose: onClose
        ) {
            businessGroups
            taskStatusGroup
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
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
        case .renameFolder:
            SettingsGroup(title: L("task_detail.section.rename_info")) {
                FileDetailRow(
                    label: L("task_detail.original_path"),
                    value: Self.decodedPathOrDash(record.oldPaths.first)
                )
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.new_path"),
                    value: Self.decodedPathOrDash(record.newPaths.first)
                )
            }
        case .renameFiles:
            SettingsGroup(title: L("task_detail.section.rename_info")) {
                FileDetailRow(
                    label: L("task_detail.location"),
                    value: Self.decodedPathOrDash(record.renameFilesLocation)
                )
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.file_count"),
                    value: "\(record.itemCount)"
                )
            }

            SettingsGroup(title: L("task_detail.section.original_file_names")) {
                WorkbenchDetailIndexedRows(
                    values: record.oldPaths.map { LibraryRenamer.lastPathComponent(of: $0) }
                )
            }

            SettingsGroup(title: L("task_detail.section.new_file_names")) {
                WorkbenchDetailIndexedRows(
                    values: record.newPaths.map { LibraryRenamer.lastPathComponent(of: $0) }
                )
            }
        case .index:
            if !record.fileName.isEmpty {
                SettingsGroup(title: L("task_detail.section.index_info")) {
                    FileDetailRow(
                        label: L("task_detail.path"),
                        value: Self.decodedPathOrDash(record.oldPaths.first)
                    )
                    if record.state == .completed {
                        SettingsRowDivider()
                        FileDetailRow(
                            label: L("task_detail.indexed_subtitles"),
                            value: "\(record.itemCount)"
                        )
                    }
                }
            } else {
                SettingsGroup(title: L("task_detail.section.index_info")) {
                    FileDetailRow(
                        label: L("task_detail.folder_count"),
                        value: "\(record.oldPaths.count)"
                    )
                    if record.state == .completed {
                        SettingsRowDivider()
                        FileDetailRow(
                            label: L("task_detail.indexed_subtitles"),
                            value: "\(record.itemCount)"
                        )
                    }
                }

                SettingsGroup(title: L("task_detail.section.target_folders")) {
                    WorkbenchDetailIndexedRows(
                        values: record.oldPaths.map { RemoteAddressParser.decodedDisplayAddress($0) }
                    )
                }
            }
        case .addFolder:
            SettingsGroup(title: L("task_detail.section.folder_info")) {
                FileDetailRow(
                    label: L("task_detail.path"),
                    value: Self.decodedPathOrDash(record.oldPaths.first)
                )
                if record.state == .completed {
                    SettingsRowDivider()
                    FileDetailRow(
                        label: L("task_detail.indexed_subtitles"),
                        value: "\(record.itemCount)"
                    )
                }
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
