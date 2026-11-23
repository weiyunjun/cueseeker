import Foundation
import CueSeekerCore

@MainActor
extension AppCoordinator {
    func openRemoteFolderDialog(for protocolKind: RemoteMediaProtocol) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard !tasks.hasLibraryTask, !indexing.databaseMaintenanceStatus.isCompacting else {
            return
        }
        let session = Self.makeRemoteFolderDialogSession(for: protocolKind)
        session.existingRootFolders = indexing.selectedFolders
        library.remoteFolderDialog.activeSession = session
        reconcileWorkbenchAccessibilityFocus()
        reconcileDialogAccessibilityFocus()
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: Self.remoteDialogProbeID(for: session),
            trigger: "open_remote_dialog",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    func closeRemoteFolderDialog() {
        library.remoteFolderDialog.activeSession?.cancelValidation()
        library.remoteFolderDialog.activeSession = nil
        reconcileDialogAccessibilityFocus()
        reconcileWorkbenchAccessibilityFocus()
    }

    func confirmRemoteFolderDialog(_ session: RemoteFolderDialogSessionBase) {
        switch session.step {
        case .connection:
            connectRemoteFolderDialog(session)
        case .browser:
            confirmRemoteBrowserAdd(session)
        }
    }

    func navigateBackInRemoteFolderDialog(_ session: RemoteFolderDialogSessionBase) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard library.remoteFolderDialog.activeSession?.id == session.id else {
            return
        }
        session.returnToConnection()
        DebugInteractionLatencyProbe.recordDialogInternalTransition(
            dialogID: Self.remoteDialogProbeID(for: session),
            transition: "step2_to_step1_connection",
            trigger: "back_button",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    func openRemoteSubfolder(
        _ item: WebDAVBrowserItem,
        in session: RemoteFolderDialogSessionBase
    ) {
        guard library.remoteFolderDialog.activeSession?.id == session.id,
              session.step == .browser,
              item.kind == .folder,
              session.hasBaseConfig
        else {
            return
        }

        session.existingRootFolders = indexing.selectedFolders
        let targetNode = RemoteFolderBreadcrumbNode(
            url: item.url,
            title: item.name
        )
        if let existingIndex = session.breadcrumbNodes.firstIndex(where: { $0.id == targetNode.id }) {
            session.breadcrumbNodes = Array(session.breadcrumbNodes.prefix(existingIndex + 1))
        } else {
            session.breadcrumbNodes.append(targetNode)
        }
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
        loadRemoteBrowserDirectory(
            at: targetNode.url,
            in: session,
            trigger: "open_subfolder"
        )
    }

    func navigateRemoteBreadcrumb(
        to node: RemoteFolderBreadcrumbNode,
        in session: RemoteFolderDialogSessionBase
    ) {
        guard library.remoteFolderDialog.activeSession?.id == session.id,
              session.step == .browser,
              session.hasBaseConfig,
              let targetIndex = session.breadcrumbNodes.firstIndex(where: { $0.id == node.id })
        else {
            return
        }

        session.existingRootFolders = indexing.selectedFolders
        if targetIndex < session.breadcrumbNodes.count - 1 {
            PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
        }
        session.breadcrumbNodes = Array(session.breadcrumbNodes.prefix(targetIndex + 1))
        loadRemoteBrowserDirectory(
            at: node.url,
            in: session,
            trigger: "breadcrumb_click"
        )
    }

    // MARK: - Shared Remote Dialog State Machine

    private static func makeRemoteFolderDialogSession(
        for protocolKind: RemoteMediaProtocol
    ) -> RemoteFolderDialogSessionBase {
        switch protocolKind {
        case .webdav:
            return WebDAVFolderDialogSession()
        case .smb:
            return SMBFolderDialogSession()
        case .ftp:
            return FTPFolderDialogSession()
        case .nfs:
            return NFSFolderDialogSession()
        }
    }

    private static func remoteDialogProbeID(
        for session: RemoteFolderDialogSessionBase
    ) -> String {
        "remote_folder_\(String(describing: type(of: session)))"
    }

    static func remoteDialogValidationTextInputNodeID(
        forValidationMessageKey key: String?
    ) -> String? {
        guard let key else {
            return nil
        }
        if key.hasSuffix(".invalid_address") {
            return AccessibilityNodeID.remoteAddress
        }
        if key.hasSuffix(".invalid_port") {
            return AccessibilityNodeID.remotePort
        }
        return nil
    }

    private func connectRemoteFolderDialog(_ session: RemoteFolderDialogSessionBase) {
        guard library.remoteFolderDialog.activeSession?.id == session.id,
              session.step == .connection,
              !session.isSubmitting,
              !tasks.hasLibraryTask,
              !indexing.databaseMaintenanceStatus.isCompacting
        else {
            return
        }
        guard let connect = session.makeConnector(using: remoteRouter) else {
            if let invalidNodeID = Self.remoteDialogValidationTextInputNodeID(
                forValidationMessageKey: session.validationMessageKey
            ) {
                workbenchAccessibility.focusTextInput(
                    nodeID: invalidNodeID,
                    in: .dialog(session.accessibilityDialogID)
                )
            }
            return
        }

        let startedAt = DebugInteractionLatencyProbe.now()
        session.clearValidationError()
        session.isSubmitting = true
        let syncPrepFinishedAt = DebugInteractionLatencyProbe.now()
        session.validationTask = Task { @MainActor [weak self, weak session] in
            do {
                let connected = try await connect()
                guard !Task.isCancelled,
                      let self,
                      let session,
                      self.library.remoteFolderDialog.activeSession?.id == session.id
                else {
                    return
                }
                session.isSubmitting = false
                session.validationTask = nil
                session.existingRootFolders = self.indexing.selectedFolders
                session.applyConnectedResult(connected)
                DebugInteractionLatencyProbe.recordDialogInternalTransition(
                    dialogID: Self.remoteDialogProbeID(for: session),
                    transition: "step1_to_step2_browser",
                    trigger: "connect",
                    startedAt: startedAt,
                    syncPrepFinishedAt: syncPrepFinishedAt,
                    asyncLoadFinishedAt: DebugInteractionLatencyProbe.now()
                )
                AppLogger.shared.info(
                    .network,
                    "Remote folder connected",
                    details: "scheme=\(session.baseConfigRootURL?.scheme ?? "unknown") items=\(connected.items.count)"
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      let self,
                      let session,
                      self.library.remoteFolderDialog.activeSession?.id == session.id
                else {
                    return
                }
                session.isSubmitting = false
                session.validationTask = nil
                let errorText = Self.errorMessage(for: error)
                session.setRawValidationError(errorText)
                DebugInteractionLatencyProbe.recordDialogInternalTransition(
                    dialogID: Self.remoteDialogProbeID(for: session),
                    transition: "step1_connect_failed",
                    trigger: "connect",
                    startedAt: startedAt,
                    syncPrepFinishedAt: syncPrepFinishedAt,
                    asyncLoadFinishedAt: DebugInteractionLatencyProbe.now()
                )
                AppLogger.shared.warn(
                    .network,
                    "Remote folder connection failed",
                    details: "error=\"\(errorText)\""
                )
            }
        }
    }

    private func loadRemoteBrowserDirectory(
        at folderURL: URL,
        in session: RemoteFolderDialogSessionBase,
        trigger: String
    ) {
        let startedAt = DebugInteractionLatencyProbe.now()
        session.directoryTask?.cancel()
        session.selectedFolderPaths.removeAll()
        session.directoryErrorMessage = nil
        session.isLoadingDirectory = true
        let syncPrepFinishedAt = DebugInteractionLatencyProbe.now()
        let targetID = folderURL.standardizedMediaURL.mediaPath
        let remoteRouter = self.remoteRouter

        session.directoryTask = Task { @MainActor [weak self, weak session] in
            do {
                guard let session else {
                    return
                }
                let loadedItems = try await session.browseDirectory(at: folderURL, using: remoteRouter)
                guard !Task.isCancelled,
                      let self,
                      self.library.remoteFolderDialog.activeSession?.id == session.id,
                      session.step == .browser,
                      session.currentDirectoryURL?.mediaPath == targetID
                else {
                    return
                }
                session.items = loadedItems
                session.isLoadingDirectory = false
                session.directoryErrorMessage = nil
                session.directoryTask = nil
                DebugInteractionLatencyProbe.recordDialogInternalTransition(
                    dialogID: Self.remoteDialogProbeID(for: session),
                    transition: "browse_directory",
                    trigger: trigger,
                    startedAt: startedAt,
                    syncPrepFinishedAt: syncPrepFinishedAt,
                    asyncLoadFinishedAt: DebugInteractionLatencyProbe.now()
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      let self,
                      let session,
                      self.library.remoteFolderDialog.activeSession?.id == session.id,
                      session.step == .browser,
                      session.currentDirectoryURL?.mediaPath == targetID
                else {
                    return
                }
                session.items = []
                session.isLoadingDirectory = false
                let errorText = Self.errorMessage(for: error)
                session.directoryErrorMessage = errorText
                session.directoryTask = nil
                DebugInteractionLatencyProbe.recordDialogInternalTransition(
                    dialogID: Self.remoteDialogProbeID(for: session),
                    transition: "browse_directory_failed",
                    trigger: trigger,
                    startedAt: startedAt,
                    syncPrepFinishedAt: syncPrepFinishedAt,
                    asyncLoadFinishedAt: DebugInteractionLatencyProbe.now()
                )
                AppLogger.shared.warn(
                    .network,
                    "Remote directory browse failed",
                    details: "folder=\"\(folderURL.lastPathComponent)\" error=\"\(errorText)\""
                )
            }
        }
    }

    private func confirmRemoteBrowserAdd(_ session: RemoteFolderDialogSessionBase) {
        guard library.remoteFolderDialog.activeSession?.id == session.id,
              session.canAddInBrowser,
              session.hasBaseConfig,
              !tasks.hasLibraryTask,
              !indexing.databaseMaintenanceStatus.isCompacting
        else {
            return
        }

        let targetFolders = session.targetFoldersToAdd()
        guard !targetFolders.isEmpty else {
            return
        }

        session.saveScopedConfigs(for: targetFolders, using: remoteRouter)
        session.cancelValidation()
        library.remoteFolderDialog.activeSession = nil
        reconcileDialogAccessibilityFocus()
        reconcileWorkbenchAccessibilityFocus()
        addFolders(targetFolders)
    }
}
