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
    @Environment(\.workbenchDialogID) private var dialogID
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    @State private var activeMenu: WorkbenchCardMenuPresentation?

    var body: some View {
        let _ = localization.language
        WorkbenchAccessibilityReader { accessibility in
            VStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
                headerRow(accessibility: accessibility)

                // The list reaches the dialog's sides and bottom: the scrollbar
                // runs in the inset, and the last card ends one inset above the
                // bottom edge.
                GeometryReader { geometry in
                    WorkbenchScrollView(lazyTextItems: tabLazyTextItems) {
                        tabContent(viewportHeight: geometry.size.height, accessibility: accessibility)
                            .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                            .padding(.bottom, WorkbenchControlMetrics.redesignDialogInset)
                    }
                    .id(tasks.selectedTab)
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
                }
            }
        }
        .padding(.top, WorkbenchControlMetrics.redesignDialogTopPadding)
        .workbenchDialogWidth(WorkbenchControlMetrics.redesignDialogWidthXLarge)
        .frame(height: WorkbenchControlMetrics.redesignTaskPanelHeight)
        .background(WorkbenchRedesignColors.bgDialog)
        .workbenchDialogCloseButton(
            closesOnEscape: confirmation.session == nil && tasks.detailTaskID == nil,
            onClose: {
                activeMenu = nil
                tasks.closePanel()
            }
        )
    }

    private func headerRow(accessibility: WorkbenchAccessibilityCoordinator?) -> some View {
        let titleText = L("task.title")
        let focusedTab = TaskQueueTab.allCases.first {
            accessibility?.isDialogFocused(.taskPanelTab($0), dialogID: dialogID) == true
        }

        return WorkbenchAdaptiveHeaderBar(
            leadingInset: WorkbenchControlMetrics.redesignDialogInset,
            trailingInset: WorkbenchControlMetrics.redesignDialogInset,
            minimumGap: WorkbenchControlMetrics.redesignSpacing3
        ) {
            WorkbenchSelectableText(
                titleText,
                fullCopyText: titleText,
                fontSize: WorkbenchControlMetrics.redesignDialogTitleFontSize,
                weight: WorkbenchControlMetrics.redesignFontWeightDialogTitle,
                color: WorkbenchRedesignColors.textPrimary,
                lineLimit: 1,
                truncationMode: .tail,
                alignment: .leading,
                truncationTooltipScenarioID: "truncated.dialog.title"
            )
        } center: {
            WorkbenchTabs(
                items: TaskQueueTab.allCases.map {
                    .init(
                        value: $0,
                        label: $0.label,
                        accessibilityIdentifier: "task-tab-\($0.rawValue)"
                    )
                },
                selection: tasks.selectedTab,
                focusedValue: focusedTab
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
        } trailing: {
            Color.clear
                .frame(width: WorkbenchControlMetrics.redesignDialogCloseGlyphInk, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func tabContent(
        viewportHeight: CGFloat,
        accessibility: WorkbenchAccessibilityCoordinator?
    ) -> some View {
        let isRightClickEnabled = confirmation.session == nil && tasks.detailTaskID == nil
        let focusedDialogTarget = accessibility?.activeDialogID == dialogID
            ? accessibility?.focusedDialogTarget
            : nil
        switch tasks.selectedTab {
        case .current:
            cardList(isEmpty: tasks.current.isEmpty, emptyMessage: L("task.empty.current"), viewportHeight: viewportHeight) {
                ForEach(tasks.current) { entry in
                    let cardID = "current-\(entry.id)"
                    let items = currentMenuItems(for: entry)
                    TaskCurrentCard(
                        cardID: cardID,
                        entry: entry,
                        isCardMenuOpen: activeMenu?.ownerID == cardID,
                        isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
                        isActionFocused: focusedDialogTarget == .taskCardActionButton(cardID),
                        isRightClickEnabled: isRightClickEnabled,
                        onOpenButtonMenu: { anchor in
                            toggleMenu(for: cardID, anchor: anchor, items: items)
                        },
                        onOpenContextMenu: { windowPoint in
                            openContextMenu(for: cardID, at: windowPoint, items: items)
                        }
                    )
                    .workbenchLazyItemID(cardID)
                }
            }
        case .completed:
            cardList(isEmpty: tasks.completed.isEmpty, emptyMessage: L("task.empty.completed"), viewportHeight: viewportHeight) {
                ForEach(tasks.completed) { record in
                    let cardID = "history-\(record.id)"
                    let items = historyMenuItems(for: record)
                    TaskHistoryCard(
                        cardID: cardID,
                        record: record,
                        isCardMenuOpen: activeMenu?.ownerID == cardID,
                        isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
                        isActionFocused: focusedDialogTarget == .taskCardActionButton(cardID),
                        isRightClickEnabled: isRightClickEnabled,
                        onOpenButtonMenu: { anchor in
                            toggleMenu(for: cardID, anchor: anchor, items: items)
                        },
                        onOpenContextMenu: { windowPoint in
                            openContextMenu(for: cardID, at: windowPoint, items: items)
                        }
                    )
                    .workbenchLazyItemID(cardID)
                }
            }
        case .incomplete:
            cardList(isEmpty: tasks.incomplete.isEmpty, emptyMessage: L("task.empty.incomplete"), viewportHeight: viewportHeight) {
                ForEach(tasks.incomplete) { record in
                    let cardID = "history-\(record.id)"
                    let items = historyMenuItems(for: record)
                    TaskHistoryCard(
                        cardID: cardID,
                        record: record,
                        isCardMenuOpen: activeMenu?.ownerID == cardID,
                        isButtonMenuOpen: activeMenu?.ownerID == cardID && activeMenu?.isButtonAnchored == true,
                        isActionFocused: focusedDialogTarget == .taskCardActionButton(cardID),
                        isRightClickEnabled: isRightClickEnabled,
                        onOpenButtonMenu: { anchor in
                            toggleMenu(for: cardID, anchor: anchor, items: items)
                        },
                        onOpenContextMenu: { windowPoint in
                            openContextMenu(for: cardID, at: windowPoint, items: items)
                        }
                    )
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
        case .completed:
            guard !tasks.completed.isEmpty else { return nil }
            return tasks.completed.map {
                WorkbenchLazyTextItem(id: "history-\($0.id)", lines: [$0.displayTitle, $0.historySubtitleText])
            }
        case .incomplete:
            guard !tasks.incomplete.isEmpty else { return nil }
            return tasks.incomplete.map { record in
                var lines = [record.displayTitle, record.historySubtitleText]
                if let errorMessage = record.displayErrorMessage { lines.append(errorMessage) }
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
            message: removeMessage(for: record),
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

    private func removeMessage(for record: TaskRecord) -> String {
        switch record.kind {
        case .ankiExport:
            return L("task.confirm.remove.message", record.fileName)
        case .index:
            return L("task.confirm.remove.index")
        case .addFolder:
            return L("task.confirm.remove.add_folder", record.fileName)
        case .renameFolder, .renameFiles, .removeFolder:
            return ""
        }
    }

    private func confirmDelete(_ record: TaskRecord) {
        confirmation.session = WorkbenchConfirmationSession(
            title: L("task.confirm.delete.title"),
            message: record.kind == .ankiExport
                ? L("task.confirm.delete.message", record.fileName)
                : L("task.confirm.delete.other"),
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
        }
    }
}

private struct TaskCurrentCard: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    let cardID: String
    let entry: TaskQueueEntry
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    var isActionFocused: Bool = false
    let isRightClickEnabled: Bool
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @State private var moreMenuAnchor = MenuAnchorHandle()
    @State private var isPressingMoreButton = false

    var body: some View {
        let _ = localization.language
        TaskCardContainer(
            isCardMenuOpen: isCardMenuOpen,
            isActionFocused: isActionFocused,
            isRightClickEnabled: isRightClickEnabled,
            onOpenContextMenu: onOpenContextMenu
        ) { isHovered in
            WorkbenchCardIcon(icon: entry.record.icon)

            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                TaskCardTitleView(title: entry.record.displayTitle)

                if entry.record.state == .running {
                    TaskCurrentRunningContent(entry: entry)
                } else {
                    TaskCurrentQueuedContent(entry: entry)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            WorkbenchIconButton(
                icon: .dotsThree,
                isOpen: isButtonMenuOpen,
                isFocused: isActionFocused,
                hoverBackground: (isCardMenuOpen && !isButtonMenuOpen)
                    ? Color.clear
                    : WorkbenchRedesignColors.rowSelected,
                pressedBackground: WorkbenchRedesignColors.rowActionBgPressed,
                onPressChange: { if $0 { isPressingMoreButton = true } },
                action: {
                    onOpenButtonMenu(moreMenuAnchor)
                }
            )
            .background(MenuAnchorProbe(handle: moreMenuAnchor))
            .onAppear {
                workbenchAccessibility?.registerCardAction(scope: .taskCard, id: cardID) {
                    onOpenButtonMenu(moreMenuAnchor)
                }
            }
            .onDisappear {
                workbenchAccessibility?.unregisterCardAction(scope: .taskCard, id: cardID)
            }
            .frame(
                width: WorkbenchControlMetrics.redesignIconButtonSize,
                height: WorkbenchControlMetrics.redesignIconButtonSize
            )
            .opacity(isHovered || isCardMenuOpen || isActionFocused ? 1 : 0)
            .allowsHitTesting(isHovered || isCardMenuOpen || isActionFocused || isPressingMoreButton)
            .padding(.top, WorkbenchControlMetrics.redesignCardTrailingIconButtonTopOffset)
        }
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
    let entry: TaskQueueEntry

    var body: some View {
        switch entry.record.kind {
        case .ankiExport:
            TaskRunningAnkiContent(progress: entry.progress, itemCount: entry.record.itemCount)
        case .renameFolder, .renameFiles:
            TaskRunningRenameContent(progress: entry.progress)
        case .index, .addFolder:
            TaskRunningIndexContent(progress: entry.progress)
        case .removeFolder:
            WorkbenchSelectableText(
                L("task.progress.removing"),
                fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                weight: .regular,
                color: WorkbenchRedesignColors.textMuted,
                lineLimit: 1,
                truncationMode: .middle,
                lazyLineIndex: 1
            )
        }
    }
}

private struct TaskRunningAnkiContent: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var progress: TaskProgressModel
    let itemCount: Int

    var body: some View {
        WorkbenchSelectableText(
            L("task.progress.exported", progress.exportedCount, itemCount, progress.failedCount),
            fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
            weight: .regular,
            color: WorkbenchRedesignColors.textMuted,
            lineLimit: 1,
            truncationMode: .middle,
            lazyLineIndex: 1
        )

        TaskProgressBarRow(fraction: fraction)
    }

    private var fraction: Double {
        guard itemCount > 0 else { return 0 }
        return min(1, Double(progress.exportedCount + progress.failedCount) / Double(itemCount))
    }
}

private struct TaskRunningRenameContent: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var progress: TaskProgressModel

    var body: some View {
        WorkbenchSelectableText(
            progress.renameStage.label,
            fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
            weight: .regular,
            color: WorkbenchRedesignColors.textMuted,
            lineLimit: 1,
            truncationMode: .middle,
            lazyLineIndex: 1
        )

        TaskProgressBarRow(fraction: progress.renameStage.fraction)
    }
}

private struct TaskRunningIndexContent: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @ObservedObject var progress: TaskProgressModel

    var body: some View {
        WorkbenchSelectableText(
            progress.indexProgress.label,
            fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
            weight: .regular,
            color: WorkbenchRedesignColors.textMuted,
            lineLimit: 1,
            truncationMode: .middle,
            lazyLineIndex: 1
        )

        TaskProgressBarRow(fraction: progress.indexProgress.fraction)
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
    var isActionFocused: Bool = false
    let isRightClickEnabled: Bool
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void

    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @State private var moreMenuAnchor = MenuAnchorHandle()
    @State private var isPressingMoreButton = false

    var body: some View {
        let _ = localization.language
        TaskCardContainer(
            isCardMenuOpen: isCardMenuOpen,
            isActionFocused: isActionFocused,
            isRightClickEnabled: isRightClickEnabled,
            onOpenContextMenu: onOpenContextMenu
        ) { isHovered in
            WorkbenchCardIcon(icon: record.icon)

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
             .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            WorkbenchIconButton(
                icon: .dotsThree,
                isOpen: isButtonMenuOpen,
                isFocused: isActionFocused,
                hoverBackground: (isCardMenuOpen && !isButtonMenuOpen)
                    ? Color.clear
                    : WorkbenchRedesignColors.rowSelected,
                pressedBackground: WorkbenchRedesignColors.rowActionBgPressed,
                onPressChange: { if $0 { isPressingMoreButton = true } },
                action: {
                    onOpenButtonMenu(moreMenuAnchor)
                }
            )
            .background(MenuAnchorProbe(handle: moreMenuAnchor))
            .onAppear {
                workbenchAccessibility?.registerCardAction(scope: .taskCard, id: cardID) {
                    onOpenButtonMenu(moreMenuAnchor)
                }
            }
            .onDisappear {
                workbenchAccessibility?.unregisterCardAction(scope: .taskCard, id: cardID)
            }
            .frame(
                width: WorkbenchControlMetrics.redesignIconButtonSize,
                height: WorkbenchControlMetrics.redesignIconButtonSize
            )
            .opacity(isHovered || isCardMenuOpen || isActionFocused ? 1 : 0)
            .allowsHitTesting(isHovered || isCardMenuOpen || isActionFocused || isPressingMoreButton)
            .padding(.top, WorkbenchControlMetrics.redesignCardTrailingIconButtonTopOffset)
         }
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

private struct TaskCardContainer<Content: View>: View {
    let isCardMenuOpen: Bool
    var isActionFocused: Bool = false
    let isRightClickEnabled: Bool
    let onOpenContextMenu: (CGPoint) -> Void
    @ViewBuilder let content: (Bool) -> Content

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            content(isHovered)
        }
        .padding(WorkbenchControlMetrics.redesignSpacing4)
        .frame(
            maxWidth: .infinity,
            minHeight: WorkbenchControlMetrics.redesignCardBaselineHeight,
            alignment: .topLeading
        )
        .background {
            ZStack {
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                    style: .continuous
                )
                .fill((isHovered || isCardMenuOpen) ? WorkbenchRedesignColors.rowHover : WorkbenchRedesignColors.tableBg)

                WorkbenchAccessibilityScrollRevealProbe(isActive: isActionFocused)

                WorkbenchCardRightClickMonitor(
                    isEnabled: isRightClickEnabled,
                    interfaceLayers: interfaceLayers,
                    layer: layerContext.layer,
                    sublayer: layerContext.sublayer
                ) { windowPoint in
                    onOpenContextMenu(windowPoint)
                }
            }
        }
        .overlay(
            RoundedRectangle(
                cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                style: .continuous
            )
            .strokeBorder(
                WorkbenchRedesignColors.borderControl,
                lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
            )
        )
        .contentShape(RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
            style: .continuous
        ))
        .onPointerHover { isHovered = $0 }
    }
}

extension TaskRecord {
    var icon: AppIcon {
        switch kind {
        case .ankiExport:
            return .ankiStar
        case .renameFolder, .renameFiles:
            return .pencilSimple
        case .index:
            return .arrowClockwise
        case .addFolder:
            return .folderPlus
        case .removeFolder:
            return .folderMinus
        }
    }

    var displayTitle: String {
        "\(titleActionPrefix)\(titleTargetName)"
    }

    var queuedSummaryText: String {
        switch kind {
        case .ankiExport:
            return "\(L("task.status.queued"))  \(L("task.card_count", itemCount))"
        case .renameFolder, .renameFiles, .index, .addFolder, .removeFolder:
            return L("task.status.queued")
        }
    }

    var historySubtitleText: String {
        let time = tableSandboxExcerptDateAddedDisplayText(for: stateChangedAt)
        switch kind {
        case .ankiExport:
            let displayedCardCount = state == .completed ? ankiSucceededCount : itemCount
            return "\(L("task.card_count", displayedCardCount))  \(time)"
        case .renameFolder, .index, .addFolder, .removeFolder:
            return time
        case .renameFiles:
            return "\(L("task.files_count", itemCount))  \(time)"
        }
    }

    var titleActionPrefix: String {
        switch kind {
        case .ankiExport:
            return L("task.title.anki_export")
        case .renameFolder:
            return L("task.title.rename_folder")
        case .renameFiles:
            return L("task.title.rename_files")
        case .index:
            return fileName.isEmpty ? L("task.title.index") : L("task.title.index_folder")
        case .addFolder:
            return L("task.title.add_folder")
        case .removeFolder:
            return L("task.title.remove")
        }
    }

    var titleTargetName: String {
        switch kind {
        case .ankiExport:
            return fileName
        case .renameFolder:
            if !fileName.isEmpty {
                return fileName
            }
            return LibraryRenamer.lastPathComponent(of: newPaths.first ?? "")
        case .renameFiles:
            if !fileName.isEmpty {
                return fileName
            }
            return (LibraryRenamer.lastPathComponent(of: newPaths.first ?? "") as NSString).deletingPathExtension
        case .index:
            return fileName
        case .addFolder, .removeFolder:
            if !fileName.isEmpty {
                return fileName
            }
            return IndexingStore.displayName(for: URL.fromMediaPath(oldPaths.first ?? ""))
        }
    }

    var typeTitle: String {
        switch kind {
        case .ankiExport:
            return L("task.name.anki_export")
        case .renameFolder:
            return L("rename.folder")
        case .renameFiles:
            return L("rename.files")
        case .index:
            return fileName.isEmpty ? L("task.title.index") : L("task.name.index")
        case .addFolder:
            return L("task.name.add_folder")
        case .removeFolder:
            return L("task.name.remove_folder")
        }
    }

    var statusDetailText: String {
        switch state {
        case .running:
            return L("task_detail.status.in_progress")
        case .queued:
            return L("task_detail.status.queued")
        case .completed:
            return L("task_detail.status.completed")
        case .incomplete:
            return L("task_detail.status.incomplete")
        }
    }

    var renameFilesLocation: String {
        if !folderPath.isEmpty {
            return folderPath
        }
        if let firstOldPath = oldPaths.first, !firstOldPath.isEmpty {
            return LibraryRenamer.parentPath(of: firstOldPath)
        }
        return "-"
    }

    @MainActor
    func runningStageText(progress: TaskProgressModel) -> String {
        switch kind {
        case .ankiExport:
            return L("task.progress.exported", progress.exportedCount, itemCount, progress.failedCount)
        case .renameFolder, .renameFiles:
            return progress.renameStage.label
        case .index, .addFolder:
            return progress.indexProgress.label
        case .removeFolder:
            return L("task.progress.removing")
        }
    }

    @MainActor
    func runningProgressFraction(progress: TaskProgressModel) -> Double {
        switch kind {
        case .ankiExport:
            guard itemCount > 0 else { return 0 }
            return min(1, Double(progress.exportedCount + progress.failedCount) / Double(itemCount))
        case .renameFolder, .renameFiles:
            return progress.renameStage.fraction
        case .index, .addFolder:
            return progress.indexProgress.fraction
        case .removeFolder:
            return 0
        }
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
                value: WorkbenchFileDetailDialog.dateText(record.createdAt)
            )

            if record.state != .queued {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.started"),
                    value: WorkbenchFileDetailDialog.dateText(record.startedAt)
                )
            }

            if record.state == .completed {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.completed"),
                    value: WorkbenchFileDetailDialog.dateText(record.stateChangedAt)
                )
            }

            if record.state == .incomplete {
                SettingsRowDivider()
                FileDetailRow(
                    label: L("task_detail.ended"),
                    value: WorkbenchFileDetailDialog.dateText(record.stateChangedAt)
                )
            }
        }
    }
}

private struct TaskDetailAnkiCountRows: View {
    @ObservedObject var progress: TaskProgressModel
    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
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
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }
}

private struct TaskDetailRunningRows: View {
    let record: TaskRecord
    @ObservedObject var progress: TaskProgressModel
    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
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
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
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
