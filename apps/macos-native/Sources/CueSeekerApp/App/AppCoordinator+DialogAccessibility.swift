import AppKit
import Combine
import CueSeekerCore
import Foundation

@MainActor
extension AppCoordinator {
    // MARK: - Dialog & Confirmation Accessibility (L-06)

    func activeDialogAccessibilityID() -> WorkbenchDialogAccessibilityID? {
        if confirmation.session != nil {
            return .confirmation
        }
        if let detailTaskID = tasks.detailTaskID,
           tasks.taskDetailSnapshot(for: detailTaskID) != nil
        {
            return .taskDetail
        }
        if tasks.isPanelOpen {
            return .taskPanel
        }
        if tasks.ankiExportSession != nil {
            return .ankiExport
        }
        if filterDialog.session != nil {
            return .filter
        }
        if library.fileDetailSession != nil {
            return .fileDetail
        }
        if let remoteSession = library.remoteFolderDialog.activeSession {
            return remoteSession.accessibilityDialogID
        }
        if library.renameSession != nil {
            return .rename
        }
        if excerpt.listEditorSession != nil {
            return .excerptListEditor
        }
        if library.coverEditingSession != nil {
            return .editCover
        }
        return nil
    }

    private func activeDialogSessionPublisher() -> (ObjectIdentifier, AnyPublisher<Void, Never>)? {
        guard let dialogID = activeDialogAccessibilityID() else {
            return nil
        }
        switch dialogID {
        case .editCover:
            guard let session = library.coverEditingSession else { return nil }
            return (ObjectIdentifier(session), session.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        case .excerptListEditor:
            guard let session = excerpt.listEditorSession else { return nil }
            return (ObjectIdentifier(session), session.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        case .rename:
            guard let session = library.renameSession else { return nil }
            return (ObjectIdentifier(session), session.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        case .webdav, .smb, .ftp, .nfs:
            guard let session = library.remoteFolderDialog.activeSession else { return nil }
            return (ObjectIdentifier(session), session.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        case .ankiExport:
            guard let session = tasks.ankiExportSession else { return nil }
            return (ObjectIdentifier(session), session.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        case .filter:
            guard let session = filterDialog.session else { return nil }
            return (ObjectIdentifier(session), session.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        case .fileDetail:
            guard let session = library.fileDetailSession else { return nil }
            return (ObjectIdentifier(session), session.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        case .confirmation, .settingsConfirmation, .taskPanel, .taskDetail:
            return nil
        }
    }

    func updateActiveDialogSessionSubscriptionIfNeeded() {
        guard let (objectID, publisher) = activeDialogSessionPublisher() else {
            activeDialogSessionObjectID = nil
            activeDialogSessionCancellable = nil
            return
        }
        guard activeDialogSessionObjectID != objectID else {
            return
        }
        activeDialogSessionObjectID = objectID
        activeDialogSessionCancellable = publisher.sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconcileDialogAccessibilityFocus()
            }
        }
    }

    func currentDialogAccessibilityTargets() -> [WorkbenchDialogAccessibilityTarget] {
        guard let dialogID = activeDialogAccessibilityID() else {
            return []
        }

        switch dialogID {
        case .editCover:
            guard let session = library.coverEditingSession else { return [] }
            var targets: [WorkbenchDialogAccessibilityTarget] = [.dialogCloseButton]
            if session.selectedSource == nil {
                targets.append(.editCoverChooseImage)
            }
            targets.append(.editCoverCancel)
            targets.append(.editCoverSave)
            return targets

        case .excerptListEditor:
            guard let session = excerpt.listEditorSession else { return [] }
            var targets: [WorkbenchDialogAccessibilityTarget] = [.dialogCloseButton]
            if session.selectedCoverSource == nil {
                targets.append(.excerptEditorChooseImage)
            }
            targets.append(.excerptEditorNameField)
            targets.append(.excerptEditorDescriptionField)
            targets.append(.excerptEditorCancel)
            targets.append(.excerptEditorSave)
            return targets

        case .rename:
            guard library.renameSession != nil else { return [] }
            return [
                .dialogCloseButton,
                .renameNewNameField,
                .renameCancel,
                .renameConfirm,
            ]

        case .webdav, .smb, .ftp, .nfs:
            guard let session = library.remoteFolderDialog.activeSession else { return [] }
            return remoteFolderDialogAccessibilityTargets(for: session)

        case .ankiExport:
            guard let session = tasks.ankiExportSession else { return [] }
            var targets: [WorkbenchDialogAccessibilityTarget] = [.dialogCloseButton]
            targets.append(.ankiAddFront)
            for item in session.items(for: .front) {
                targets.append(.ankiRemoveItem(.front, item))
            }
            targets.append(.ankiAddBack)
            for item in session.items(for: .back) {
                targets.append(.ankiRemoveItem(.back, item))
            }
            targets.append(.ankiFileNameField)
            targets.append(.ankiLocationField)
            targets.append(.ankiChooseFolderButton)
            targets.append(.ankiCancel)
            targets.append(.ankiExport)
            return targets

        case .filter:
            guard let session = filterDialog.session else { return [] }
            var targets: [WorkbenchDialogAccessibilityTarget] = [.dialogCloseButton]
            for section in filterDialogPresentationState(for: session).sections {
                for option in section.options {
                    targets.append(.filterChip(section.id, option.id))
                }
            }
            targets.append(.filterReset)
            targets.append(.filterCancel)
            targets.append(.filterShow)
            return targets

        case .confirmation:
            return confirmationAccessibilityTargets(for: confirmation)

        case .settingsConfirmation:
            return confirmationAccessibilityTargets(for: settings.confirmation)

        case .fileDetail:
            guard let session = library.fileDetailSession else { return [] }
            return session.isFileDetail
                ? [.dialogCloseButton, .fileDetailPairedSwitcher]
                : [.dialogCloseButton]

        case .taskPanel:
            guard tasks.isPanelOpen else { return [] }
            var targets: [WorkbenchDialogAccessibilityTarget] = TaskQueueTab.allCases.map {
                .taskPanelTab($0)
            }
            targets.append(.dialogCloseButton)
            switch tasks.selectedTab {
            case .current:
                for entry in tasks.current {
                    targets.append(.taskCardActionButton("current-\(entry.id)"))
                }
            case .completed:
                for record in tasks.completed {
                    targets.append(.taskCardActionButton("history-\(record.id)"))
                }
            case .incomplete:
                for record in tasks.incomplete {
                    targets.append(.taskCardActionButton("history-\(record.id)"))
                }
            }
            return targets

        case .taskDetail:
            return [.dialogCloseButton]
        }
    }

    private func remoteFolderDialogAccessibilityTargets(
        for session: RemoteFolderDialogSessionBase
    ) -> [WorkbenchDialogAccessibilityTarget] {
        var targets: [WorkbenchDialogAccessibilityTarget] = [.dialogCloseButton]
        switch session.step {
        case .connection:
            targets.append(contentsOf: session.connectionAccessibilityTargets)
            targets.append(.remoteCancel)
            targets.append(.remoteConnect)
        case .browser:
            for node in session.breadcrumbNodes.dropLast() {
                targets.append(.remoteBreadcrumb(node.id))
            }
            if !session.isLoadingDirectory && session.directoryErrorMessage == nil {
                for item in session.items where item.kind == .folder {
                    if !session.isFolderItemDisabled(item) {
                        targets.append(.remoteFolderCard(item.id))
                    }
                    targets.append(.remoteFolderEnterButton(item.id))
                }
            }
            targets.append(.remoteBack)
            targets.append(.remoteCancel)
            targets.append(.remoteAdd)
        }
        return targets
    }

    func isDialogAccessibilityTargetEnabled(_ target: WorkbenchDialogAccessibilityTarget) -> Bool {
        guard let dialogID = activeDialogAccessibilityID() else {
            return false
        }
        switch target {
        case .dialogCloseButton:
            switch dialogID {
            case .editCover:
                return library.coverEditingSession?.isSaving == false
            case .excerptListEditor:
                return excerpt.listEditorSession?.isSaving == false
            default:
                return true
            }

        case .editCoverChooseImage, .editCoverCancel:
            return library.coverEditingSession?.isSaving == false

        case .editCoverSave:
            return library.coverEditingSession?.canSave == true

        case .excerptEditorChooseImage, .excerptEditorCancel, .excerptEditorSave:
            return excerpt.listEditorSession?.isSaving == false

        case .excerptEditorNameField, .excerptEditorDescriptionField:
            return true

        case .renameNewNameField, .renameCancel, .renameConfirm:
            return true

        case .remoteAddressField, .remotePortField, .remoteUsernameField, .remotePasswordField, .remoteConnect:
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID
            else {
                return false
            }
            return !session.isSubmitting

        case .remoteCancel, .remoteBack, .remoteBreadcrumb:
            return true

        case .remoteFolderCard(let itemID):
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID,
                  let item = session.items.first(where: { $0.id == itemID })
            else {
                return false
            }
            return item.kind == .folder && !session.isFolderItemDisabled(item)

        case .remoteFolderEnterButton(let itemID):
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID,
                  let item = session.items.first(where: { $0.id == itemID })
            else {
                return false
            }
            return item.kind == .folder

        case .remoteAdd:
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID
            else {
                return false
            }
            return session.canAddInBrowser

        case .ankiAddFront:
            return tasks.ankiExportSession?.remainingItems(for: .front).isEmpty == false

        case .ankiAddBack:
            return tasks.ankiExportSession?.remainingItems(for: .back).isEmpty == false

        case .ankiRemoveItem, .ankiFileNameField, .ankiLocationField, .ankiChooseFolderButton, .ankiCancel, .ankiExport:
            return true

        case .filterChip, .filterCancel:
            return true

        case .filterReset:
            guard let session = filterDialog.session else { return false }
            return filterDialogPresentationState(for: session).isResetEnabled

        case .filterShow:
            guard let session = filterDialog.session else { return false }
            return filterDialogPresentationState(for: session).isShowEnabled

        case .confirmationAction, .fileDetailPairedSwitcher, .taskPanelTab, .taskCardActionButton:
            return true
        }
    }

    func reconcileDialogAccessibilityFocus() {
        updateActiveDialogSessionSubscriptionIfNeeded()

        guard let currentDialogID = activeDialogAccessibilityID() else {
            if workbenchAccessibility.isDialogActive {
                _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: false)
            } else {
                workbenchAccessibility.unfocusAllTextInputs(in: .dialog)
            }
            return
        }

        if interfaceLayers.hasUncoveredOpenMenu {
            if workbenchAccessibility.isDialogActive {
                _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: false)
            } else {
                workbenchAccessibility.unfocusAllTextInputs(in: .dialog)
            }
            return
        }

        guard case .dialog(let focusedDialogID, _) = workbenchAccessibility.mainFocus else {
            return
        }

        if focusedDialogID != currentDialogID {
            _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
            return
        }

        let targets = currentDialogAccessibilityTargets()
        workbenchAccessibility.reconcileMainFocus(
            matching: {
                if case .dialog(let id, let target) = $0, id == currentDialogID {
                    return target
                }
                return nil
            },
            validTargets: targets,
            keepTextInputFocus: true
        )
    }

    @discardableResult
    func moveDialogAccessibilityFocus(forward: Bool) -> Bool {
        updateActiveDialogSessionSubscriptionIfNeeded()

        guard let activeDialogID = activeDialogAccessibilityID() else {
            if workbenchAccessibility.isDialogActive {
                _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
            }
            return false
        }

        let targets = currentDialogAccessibilityTargets()
        let currentTarget: WorkbenchDialogAccessibilityTarget? = {
            if case .dialog(let id, let target) = workbenchAccessibility.mainFocus,
               id == activeDialogID {
                return target
            }
            return nil
        }()
        guard let nextTarget = WorkbenchAccessibilityCoordinator.nextCyclicTarget(
            in: targets,
            current: currentTarget,
            forward: forward
        ) else {
            _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
            return true
        }

        PointerHoverScrollState.shared.noteSelectionMovedByKeyboardOrController()

        let isEnabled = isDialogAccessibilityTargetEnabled(nextTarget)
        workbenchAccessibility.setMainFocus(
            .dialog(id: activeDialogID, target: nextTarget),
            isTargetEnabled: isEnabled
        )
        return true
    }

    @discardableResult
    func closeTopmostDialogFromAccessibility() -> Bool {
        guard let dialogID = activeDialogAccessibilityID() else {
            return false
        }
        defer {
            reconcileDialogAccessibilityFocus()
        }

        switch dialogID {
        case .confirmation:
            return closeConfirmationAccessibilityDialog(in: confirmation, isSettings: false)
        case .settingsConfirmation:
            return closeSettingsDialogFromAccessibility()
        case .taskDetail:
            tasks.closeTaskDetail()
            return true
        case .taskPanel:
            tasks.closePanel()
            return true
        case .ankiExport:
            closeAnkiExportDialog()
            return true
        case .filter:
            filterDialog.session = nil
            return true
        case .fileDetail:
            library.closeFileDetailDialog()
            return true
        case .nfs, .ftp, .smb, .webdav:
            closeRemoteFolderDialog()
            return true
        case .rename:
            closeRenameDialog()
            return true
        case .excerptListEditor:
            guard excerpt.listEditorSession?.isSaving != true else {
                return false
            }
            excerpt.closeExcerptListEditor()
            return true
        case .editCover:
            guard library.coverEditingSession?.isSaving != true else {
                return false
            }
            library.cancelLibraryCoverEditing()
            return true
        }
    }

    @discardableResult
    func activateDialogAccessibilityTarget(_ target: WorkbenchDialogAccessibilityTarget) -> Bool {
        guard let dialogID = activeDialogAccessibilityID(),
              isDialogAccessibilityTargetEnabled(target)
        else {
            return false
        }
        defer {
            reconcileDialogAccessibilityFocus()
            DispatchQueue.main.async { [weak self] in
                self?.reconcileDialogAccessibilityFocus()
            }
        }

        switch target {
        case .dialogCloseButton:
            return closeTopmostDialogFromAccessibility()

        case .editCoverChooseImage:
            guard let session = library.coverEditingSession else { return false }
            library.beginChoosingLibraryCover(session)
            return true

        case .editCoverCancel:
            return closeTopmostDialogFromAccessibility()

        case .editCoverSave:
            guard let session = library.coverEditingSession, session.canSave else {
                return false
            }
            library.saveLibraryCoverEditing(session)
            return true

        case .excerptEditorChooseImage:
            guard let session = excerpt.listEditorSession else { return false }
            excerpt.beginChoosingExcerptListCover(session)
            return true

        case .excerptEditorNameField:
            workbenchAccessibility.focusTextInput(.dialog(.excerptEditorName))
            return true

        case .excerptEditorDescriptionField:
            workbenchAccessibility.focusTextInput(.dialog(.excerptEditorDescription))
            return true

        case .excerptEditorCancel:
            return closeTopmostDialogFromAccessibility()

        case .excerptEditorSave:
            guard let session = excerpt.listEditorSession else { return false }
            saveExcerptListEditor(session)
            return true

        case .renameNewNameField:
            workbenchAccessibility.focusTextInput(.dialog(.renameNewName))
            return true

        case .renameCancel:
            return closeTopmostDialogFromAccessibility()

        case .renameConfirm:
            guard let session = library.renameSession else { return false }
            confirmRename(session)
            return true

        case .remoteAddressField:
            workbenchAccessibility.focusTextInput(.dialog(.remoteAddress))
            return true

        case .remotePortField:
            workbenchAccessibility.focusTextInput(.dialog(.remotePort))
            return true

        case .remoteUsernameField:
            workbenchAccessibility.focusTextInput(.dialog(.remoteUsername))
            return true

        case .remotePasswordField:
            workbenchAccessibility.focusTextInput(.dialog(.remotePassword))
            return true

        case .remoteCancel:
            return closeTopmostDialogFromAccessibility()

        case .remoteConnect, .remoteAdd:
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID
            else {
                return false
            }
            confirmRemoteFolderDialog(session)
            return true

        case .remoteBack:
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID
            else {
                return false
            }
            navigateBackInRemoteFolderDialog(session)
            return true

        case .remoteBreadcrumb(let nodeID):
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID,
                  let node = session.breadcrumbNodes.dropLast().first(where: { $0.id == nodeID })
            else {
                return false
            }
            navigateRemoteBreadcrumb(to: node, in: session)
            return true

        case .remoteFolderCard(let itemID):
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID,
                  let item = session.items.first(where: { $0.id == itemID }),
                  item.kind == .folder,
                  !session.isFolderItemDisabled(item)
            else {
                return false
            }
            session.toggleFolderSelection(item)
            return true

        case .remoteFolderEnterButton(let itemID):
            guard let session = library.remoteFolderDialog.activeSession,
                  session.accessibilityDialogID == dialogID,
                  let item = session.items.first(where: { $0.id == itemID }),
                  item.kind == .folder
            else {
                return false
            }
            openRemoteSubfolder(item, in: session)
            return true

        case .ankiAddFront:
            guard let trigger = workbenchAccessibility.onTriggerAnkiAddFront else {
                return false
            }
            trigger()
            return true

        case .ankiAddBack:
            guard let trigger = workbenchAccessibility.onTriggerAnkiAddBack else {
                return false
            }
            trigger()
            return true

        case .ankiRemoveItem(let side, let item):
            guard let session = tasks.ankiExportSession else { return false }
            session.removeItem(item, from: side)
            _ = workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
            return true

        case .ankiFileNameField:
            workbenchAccessibility.focusTextInput(.dialog(.ankiFileName))
            return true

        case .ankiLocationField:
            workbenchAccessibility.focusTextInput(.dialog(.ankiLocation))
            return true

        case .ankiChooseFolderButton:
            guard let session = tasks.ankiExportSession else { return false }
            beginChoosingAnkiExportFolder(session)
            return true

        case .ankiCancel:
            return closeTopmostDialogFromAccessibility()

        case .ankiExport:
            guard let session = tasks.ankiExportSession else { return false }
            confirmAnkiExport(session)
            return true

        case .filterChip(let sectionKind, let optionID):
            guard let session = filterDialog.session else { return false }
            let sections = filterDialogPresentationState(for: session).sections
            guard let section = sections.first(where: { $0.id == sectionKind }),
                  let option = section.options.first(where: { $0.id == optionID })
            else {
                return false
            }
            option.toggle()
            return true

        case .filterReset:
            guard let session = filterDialog.session else { return false }
            session.filter = CueFacetFilter()
            return true

        case .filterCancel:
            return closeTopmostDialogFromAccessibility()

        case .filterShow:
            guard let session = filterDialog.session else { return false }
            session.show()
            filterDialog.session = nil
            return true

        case .confirmationAction:
            let isSettings = dialogID == .settingsConfirmation
            return activateConfirmationAccessibilityTarget(
                target,
                in: isSettings ? settings.confirmation : confirmation,
                isSettings: isSettings
            )

        case .fileDetailPairedSwitcher:
            guard let toggle = workbenchAccessibility.onToggleFileDetailPairedMenu else {
                return false
            }
            toggle()
            return true

        case .taskPanelTab(let tab):
            tasks.selectedTab = tab
            return true

        case .taskCardActionButton(let cardID):
            return workbenchAccessibility.activateCardAction(scope: .taskCard, id: cardID)
        }
    }

    func handleDialogKeyDown(_ event: NSEvent) -> Bool {
        guard !interfaceLayers.hasUncoveredOpenMenu,
              activeDialogAccessibilityID() != nil
        else {
            return false
        }
        let hasMarkedText = Self.hasMarkedTextInFocusedEditor()
        if !hasMarkedText {
            reconcileDialogAccessibilityFocus()
        }
        return WorkbenchAccessibilityCoordinator.handleAccessibilityKeyDown(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            isRepeat: event.isARepeat,
            hasMarkedText: hasMarkedText,
            isActive: workbenchAccessibility.isDialogActive,
            isFocusedTextInput: workbenchAccessibility.focusedDialogTarget?.dialogTextInputKind != nil,
            moveFocus: moveDialogAccessibilityFocus,
            clearFocusRing: { workbenchAccessibility.clearMainFocus(keepTextInputFocus: true) },
            onSecondaryExit: closeTopmostDialogFromAccessibility,
            onActivateFocused: {
                guard let focused = workbenchAccessibility.focusedDialogTarget else {
                    return false
                }
                return activateDialogAccessibilityTarget(focused)
            }
        ) ?? false
    }

    @discardableResult
    func handleDialogControllerInput(_ input: ControllerInput) -> Bool {
        guard !interfaceLayers.hasUncoveredOpenMenu,
              activeDialogAccessibilityID() != nil
        else {
            return false
        }
        guard case .button(let button, let isRepeat) = input else {
            return false
        }
        let hasMarkedText = Self.hasMarkedTextInFocusedEditor()
        if !hasMarkedText {
            reconcileDialogAccessibilityFocus()
        }
        return WorkbenchAccessibilityCoordinator.handleAccessibilityControllerButton(
            button,
            isRepeat: isRepeat,
            hasMarkedText: hasMarkedText,
            isActive: workbenchAccessibility.isDialogActive,
            moveFocus: moveDialogAccessibilityFocus,
            clearFocusRing: { workbenchAccessibility.clearMainFocus(keepTextInputFocus: true) },
            onSecondaryExit: closeTopmostDialogFromAccessibility,
            onActivateFocused: {
                guard let focused = workbenchAccessibility.focusedDialogTarget else {
                    return false
                }
                if let inputKind = focused.dialogTextInputKind {
                    let isEnabled = isDialogAccessibilityTargetEnabled(focused)
                    workbenchAccessibility.focusTextInput(.dialog(inputKind), isEnabled: isEnabled)
                    return true
                }
                return activateDialogAccessibilityTarget(focused)
            }
        ) ?? false
    }

    // MARK: - Shared Confirmation Dialog Accessibility

    func confirmationAccessibilityTargets(
        for center: ConfirmationCenter
    ) -> [WorkbenchDialogAccessibilityTarget] {
        guard let session = center.session else {
            return []
        }
        return [.dialogCloseButton] + session.actions.map { .confirmationAction($0.id) }
    }

    @discardableResult
    func closeConfirmationAccessibilityDialog(
        in center: ConfirmationCenter,
        isSettings: Bool
    ) -> Bool {
        guard center.session != nil else {
            return false
        }
        if isSettings, workbenchAccessibility.isSettingsDialogActive {
            _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true)
        }
        center.session = nil
        return true
    }

    @discardableResult
    func activateConfirmationAccessibilityTarget(
        _ target: WorkbenchDialogAccessibilityTarget,
        in center: ConfirmationCenter,
        isSettings: Bool
    ) -> Bool {
        guard let session = center.session else {
            return false
        }
        switch target {
        case .dialogCloseButton:
            return closeConfirmationAccessibilityDialog(in: center, isSettings: isSettings)
        case .confirmationAction(let actionID):
            guard let action = session.actions.first(where: { $0.id == actionID }) else {
                return false
            }
            if isSettings, workbenchAccessibility.isSettingsDialogActive {
                _ = workbenchAccessibility.clearSettingsFocus(keepTextInputFocus: true)
            }
            action.action()
            if isSettings {
                center.session = nil
            }
            return true
        default:
            return false
        }
    }
}
