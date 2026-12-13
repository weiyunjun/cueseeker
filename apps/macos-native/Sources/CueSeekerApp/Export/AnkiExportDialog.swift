import SwiftUI

private struct AnkiAddMenuItem: Identifiable, Equatable {
    let side: AnkiExportSide
    let items: [AnkiCardItem]

    var id: AnkiExportSide { side }
}

private struct AnkiRowDragState: Equatable {
    let side: AnkiExportSide
    let item: AnkiCardItem
    let startIndex: Int
    var targetIndex: Int
}

/// The Export to Anki dialog: what goes on the cards, and where the package
/// goes. Between the title and the buttons it scrolls when the window is too
/// short for it.
struct AnkiExportDialog: View {
    private static let cardRowSpacing: CGFloat = WorkbenchControlMetrics.redesignSpacing3
    private static let rowStepHeight: CGFloat =
        WorkbenchControlMetrics.redesignFilterChipHeight + cardRowSpacing

    @ObservedObject var session: AnkiExportSession
    var menuGate: MenuGate? = nil
    let onChooseFolder: () -> Void
    let onExport: () -> Void
    let onClose: () -> Void

    @Environment(\.workbenchAccessibility) private var workbenchAccessibility

    @State private var activeMenu: AnkiAddMenuItem?
    @State private var frontAddAnchor = MenuAnchorHandle()
    @State private var backAddAnchor = MenuAnchorHandle()
    @State private var dragState: AnkiRowDragState?
    @State private var dragTranslationY: CGFloat = 0
    @State private var languageRevision = 0

    private static func cardListCoordinateSpaceName(for side: AnkiExportSide) -> String {
        "AnkiExportDialog.cardList.\(side.rawValue)"
    }

    var body: some View {
        let _ = languageRevision
        WorkbenchDialogContainer(
            title: L("anki_export.title"),
            width: WorkbenchControlMetrics.redesignDialogWidthLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .scrollFitContent(),
            onClose: {
                activeMenu = nil
                onClose()
            }
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                // Section 1: Front & Back Card Columns
                HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing5) {
                    cardSideColumn(side: .front)
                        .environment(\.workbenchAccessibilityGroup, 0)
                    cardSideColumn(side: .back)
                        .environment(\.workbenchAccessibilityGroup, 1)
                }

                // Section 2 & 3: File Name and Location (horizontal form rows)
                Grid(
                    alignment: .topLeading,
                    horizontalSpacing: WorkbenchControlMetrics.redesignSpacing4,
                    verticalSpacing: WorkbenchControlMetrics.redesignSpacing3
                ) {
                    WorkbenchDialogFormTextField(
                        label: L("anki_export.file_name"),
                        placeholder: "",
                        text: $session.fileName,
                        validationMessage: session.validationMessage,
                        reservesValidationLine: true,
                        maxCharacterCount: 200,
                        accessibilityNodeID: AccessibilityNodeID.ankiFileName
                    )

                    WorkbenchDialogFormTextField(
                        label: L("anki_export.location"),
                        placeholder: "",
                        text: $session.locationPath,
                        validationMessage: session.locationValidationMessage,
                        reservesValidationLine: true,
                        maxCharacterCount: 1024,
                        accessibilityNodeID: AccessibilityNodeID.ankiLocation,
                        accessibilityIdentifier: "anki-export-location"
                    ) {
                        WorkbenchIconButton(
                            icon: .folderOpen,
                            accessibilityNodeID: "anki.chooseFolder",
                            action: {
                                activeMenu = nil
                                onChooseFolder()
                            }
                        )
                        .workbenchTooltip(
                            scenarioID: "anki_export.location.choose_folder",
                            label: L("tooltip.anki_export.choose_folder")
                        )
                        .accessibilityLabel(L("anki_export.choose_folder"))
                        .padding(.trailing, -WorkbenchControlMetrics.redesignSpacing1)
                    }
                }
                .environment(\.workbenchAccessibilityGroup, 2)
            }
        } footer: {
            actions
        }
        .onDisappear {
            activeMenu = nil
        }
        .workbenchPopover(
            item: $activeMenu,
            menuGate: menuGate,
            configuration: { menuItem in
                WorkbenchPopoverConfiguration(
                    anchor: .handle(addAnchor(for: menuItem.side)),
                    kind: .excerptDestinationMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    edgeInset: WorkbenchControlMetrics.redesignSpacing2,
                    boundary: .dropdown(),
                    shrinksToFit: true,
                    selectablePositions: Array(menuItem.items.indices),
                    telemetry: (
                        menuID: "anki_add_field_menu_\(menuItem.side.rawValue)",
                        trigger: "add_button"
                    ),
                    measureSize: { maximumHeight, _ in
                        WorkbenchCardMenuPopover.panelSize(
                            for: menuItem.items.map { WorkbenchCardMenuItem(title: $0.title) {} },
                            maximumHeight: maximumHeight
                        )
                    },
                    onActivate: { position in
                        guard menuItem.items.indices.contains(position) else {
                            return
                        }
                        session.addItem(menuItem.items[position], to: menuItem.side)
                    }
                )
            },
            content: { menuItem, layout, highlight, dismiss in
                WorkbenchCardMenuPopover(
                    items: menuItem.items.map { item in
                        WorkbenchCardMenuItem(title: item.title) {
                            session.addItem(item, to: menuItem.side)
                        }
                    },
                    highlight: highlight,
                    maximumHeight: layout.maximumHeight,
                    onDismiss: dismiss
                )
            }
        )
        .onChange(of: session.fileName) { _ in
            if session.hasAttemptedValidation {
                session.validate()
            }
        }
        .onChange(of: session.locationPath) { _ in
            if session.hasAttemptedValidation {
                session.validate()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
            if session.hasAttemptedValidation {
                session.validate()
            }
        }
    }

    /// One side column (Front or Back) with header row (`Front`/`Back` + `+` button)
    /// and a fixed-height 312px white card box below.
    private func cardSideColumn(side: AnkiExportSide) -> some View {
        let items = session.items(for: side)
        let remaining = session.remainingItems(for: side)
        let validationError = session.validationError(for: side)

        return VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing2) {
            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing1) {
                WorkbenchSelectableText(
                    side == .front ? L("anki_export.side.front") : L("anki_export.side.back"),
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: .semibold,
                    color: WorkbenchRedesignColors.textPrimary,
                    lineLimit: 1
                )
                .padding(.leading, WorkbenchControlMetrics.redesignSpacing2)

                WorkbenchIconButton(
                    icon: .plus,
                    isOpen: activeMenu?.side == side,
                    iconSize: WorkbenchControlMetrics.redesignAnkiExportAddIconSize,
                    boxSize: WorkbenchControlMetrics.redesignAnkiExportAddButtonSize,
                    accessibilityNodeID: "anki.add.\(side.rawValue)",
                    action: {
                        handleAddButtonTap(for: side)
                    }
                )
                .background(MenuAnchorProbe(handle: addAnchor(for: side)))
                .disabled(remaining.isEmpty)
                .workbenchTooltip(
                    scenarioID: "anki_export.card.add_item",
                    isActive: activeMenu?.side != side,
                    label: remaining.isEmpty
                        ? L("tooltip.disabled.anki_export.all_items_added")
                        : L("tooltip.anki_export.add_item")
                )
                .accessibilityIdentifier("anki-export-add-\(side.rawValue)")

                Spacer(minLength: 0)
            }

            ZStack {
                if items.isEmpty {
                    if let error = validationError {
                        WorkbenchSelectableText(
                            error,
                            fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                            color: WorkbenchRedesignColors.dangerText,
                            lineLimit: nil,
                            alignment: .center
                        )
                        .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    VStack(spacing: Self.cardRowSpacing) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            let isDragging = isDraggingRow(side: side, item: item)
                            AnkiCardBadgeRow(
                                item: item,
                                removeNodeID: "anki.remove.\(side.rawValue).\(item.id)",
                                onRemove: {
                                    activeMenu = nil
                                    session.removeItem(item, from: side)
                                }
                            )
                            .offset(y: rowVerticalOffset(side: side, index: index, item: item))
                            .opacity(isDragging ? WorkbenchControlMetrics.redesignAnkiExportDraggingOpacity : 1.0)
                            .zIndex(isDragging ? 10 : 0)
                            .gesture(
                                rowDragGesture(
                                    side: side,
                                    startIndex: index,
                                    item: item,
                                    itemCount: items.count
                                )
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .coordinateSpace(name: Self.cardListCoordinateSpaceName(for: side))
                }
            }
            .padding(WorkbenchControlMetrics.redesignSpacing2)
            .frame(maxWidth: .infinity)
            .frame(height: WorkbenchControlMetrics.redesignAnkiExportCardBoxHeight)
            .background(WorkbenchRedesignColors.bgControl)
            .clipShape(RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignCornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignCornerRadius)
                    .stroke(
                        validationError != nil
                            ? WorkbenchRedesignColors.dangerText
                            : WorkbenchRedesignColors.borderControl,
                        lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                    )
            )
        }
        .frame(maxWidth: .infinity)
    }

    private func isDraggingRow(side: AnkiExportSide, item: AnkiCardItem) -> Bool {
        dragState?.side == side && dragState?.item == item
    }

    private func rowVerticalOffset(
        side: AnkiExportSide,
        index: Int,
        item: AnkiCardItem
    ) -> CGFloat {
        guard let currentDrag = dragState, currentDrag.side == side else {
            return 0
        }
        if currentDrag.item == item {
            return dragTranslationY
        }
        if currentDrag.startIndex < currentDrag.targetIndex,
           index > currentDrag.startIndex,
           index <= currentDrag.targetIndex {
            return -Self.rowStepHeight
        }
        if currentDrag.startIndex > currentDrag.targetIndex,
           index < currentDrag.startIndex,
           index >= currentDrag.targetIndex {
            return Self.rowStepHeight
        }
        return 0
    }

    private func rowDragGesture(
        side: AnkiExportSide,
        startIndex: Int,
        item: AnkiCardItem,
        itemCount: Int
    ) -> some Gesture {
        DragGesture(
            minimumDistance: 3,
            coordinateSpace: .named(Self.cardListCoordinateSpaceName(for: side))
        )
        .onChanged { value in
            if activeMenu != nil {
                activeMenu = nil
            }
            guard itemCount > 1 else { return }

            let minDeltaY = -CGFloat(startIndex) * Self.rowStepHeight
            let maxDeltaY = CGFloat(itemCount - 1 - startIndex) * Self.rowStepHeight
            let clampedDeltaY = min(max(value.translation.height, minDeltaY), maxDeltaY)
            let offsetSteps = Int((clampedDeltaY / Self.rowStepHeight).rounded())
            let targetIndex = min(max(0, startIndex + offsetSteps), itemCount - 1)

            dragTranslationY = clampedDeltaY

            if dragState?.side != side || dragState?.item != item {
                dragState = AnkiRowDragState(
                    side: side,
                    item: item,
                    startIndex: startIndex,
                    targetIndex: targetIndex
                )
            } else if dragState?.targetIndex != targetIndex {
                withAnimation(.easeInOut(duration: 0.15)) {
                    dragState?.targetIndex = targetIndex
                }
            }
        }
        .onEnded { _ in
            guard let currentDrag = dragState,
                  currentDrag.side == side,
                  currentDrag.item == item
            else {
                return
            }
            let destinationIndex = currentDrag.targetIndex
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                dragState = nil
                dragTranslationY = 0
                session.moveItem(item, on: side, to: destinationIndex)
            }
        }
    }

    private func addAnchor(for side: AnkiExportSide) -> MenuAnchorHandle {
        switch side {
        case .front:
            frontAddAnchor
        case .back:
            backAddAnchor
        }
    }

    private func handleAddButtonTap(for side: AnkiExportSide) {
        workbenchAccessibility?.clearMainFocus(keepTextInputFocus: false)
        let remaining = session.remainingItems(for: side)
        guard !remaining.isEmpty else { return }

        if remaining.count == 1 {
            activeMenu = nil
            session.addItem(remaining[0], to: side)
            return
        }

        if activeMenu?.side == side {
            activeMenu = nil
        } else {
            activeMenu = AnkiAddMenuItem(side: side, items: remaining)
        }
    }

    private var actions: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            Spacer(minLength: 0)

            WorkbenchButton(
                title: L("common.cancel"),
                accessibilityNodeID: "anki.cancel",
                action: {
                    activeMenu = nil
                    onClose()
                }
            )
            .keyboardShortcut(.cancelAction)

            WorkbenchPrimaryButton(
                title: L("anki_export.export"),
                accessibilityNodeID: "anki.export",
                action: {
                    activeMenu = nil
                    onExport()
                }
            )
        }
    }
}

/// A badge row within Front or Back card area, featuring a 6-dot drag handle on
/// the left and an 'x' remove button on the right.
private struct AnkiCardBadgeRow: View {
    let item: AnkiCardItem
    let removeNodeID: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
            AppIconImage(
                .dotsSixVertical,
                size: WorkbenchControlMetrics.redesignAnkiExportDragHandleSize
            )
            .foregroundStyle(WorkbenchRedesignColors.textMuted)

            Text(item.title)
                .font(.system(
                    size: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: WorkbenchControlMetrics.redesignFontWeightControl
                ))
                .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 0)

            WorkbenchIconButton(
                icon: .x,
                iconColor: WorkbenchRedesignColors.textMuted,
                iconSize: WorkbenchControlMetrics.redesignAnkiExportBadgeRemoveIconSize,
                boxSize: WorkbenchControlMetrics.redesignAnkiExportBadgeRemoveButtonSize,
                cornerRadius: WorkbenchControlMetrics.redesignAnkiExportBadgeRemoveButtonRadius,
                accessibilityNodeID: removeNodeID,
                action: onRemove
            )
            .workbenchTooltip(
                scenarioID: "anki_export.card.remove_item",
                label: L("tooltip.anki_export.remove_item")
            )
        }
        .padding(.leading, WorkbenchControlMetrics.redesignSpacing2 + 2)
        .padding(
            .trailing,
            (WorkbenchControlMetrics.redesignFilterChipHeight
                - WorkbenchControlMetrics.redesignAnkiExportBadgeRemoveButtonSize) / 2
        )
        .frame(height: WorkbenchControlMetrics.redesignFilterChipHeight)
        .background(WorkbenchRedesignColors.bgControl)
        .clipShape(RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: WorkbenchControlMetrics.redesignCornerRadius)
                .stroke(
                    WorkbenchRedesignColors.borderControl,
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
        )
        .contentShape(Rectangle())
        .cueSeekerNativeDragRegion()
    }
}
