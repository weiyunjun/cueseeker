import SwiftUI
import CueSeekerCore

@MainActor
final class NFSFolderDialogSession: RemoteFolderDialogSession<NFSRootConfig> {
    override var protocolKind: RemoteMediaProtocol { .nfs }

    override var connectionAccessibilityTargets: [WorkbenchDialogAccessibilityTarget] {
        [.remoteAddressField]
    }

    override var isAtHostRoot: Bool {
        guard let currentDirectoryURL else { return false }
        return NFSAddress.isHostRoot(currentDirectoryURL)
    }

    override func makeConnector(
        using router: RemoteMediaRouter
    ) -> (@Sendable () async throws -> RemoteFolderConnectResult)? {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAddress.isEmpty,
              NFSAddress.parseURL(from: trimmedAddress) != nil
        else {
            setValidationError(key: "nfs.error.invalid_address")
            return nil
        }
        let rawAddress = address
        let client = router.nfsClient
        return {
            let connected = try await client.connectAndBrowseDirectory(address: rawAddress)
            return RemoteFolderConnectResult(config: connected.config, items: connected.items)
        }
    }

    override func browseDirectory(
        at folderURL: URL,
        using router: RemoteMediaRouter
    ) async throws -> [WebDAVBrowserItem] {
        guard let baseConfig else { return [] }
        return try await router.nfsClient.browseDirectory(at: folderURL, baseConfig: baseConfig)
    }

    override func saveScopedConfigs(for folders: [URL], using router: RemoteMediaRouter) {
        saveScopedConfigs(for: folders) { router.nfsConfigurationStore.save($0) }
    }
}

struct NFSFolderDialog: View {
    private static let dialogStyle = RemoteFolderDialogStyle(
        schemePrefix: "nfs",
        folderIcon: .folderNfs
    )

    @ObservedObject var session: NFSFolderDialogSession
    let onConfirm: () -> Void
    let onClose: () -> Void
    var onBack: (() -> Void)? = nil
    var onOpenFolder: ((WebDAVBrowserItem) -> Void)? = nil
    var onSelectBreadcrumb: ((NFSFolderDialogSession.BreadcrumbNode) -> Void)? = nil

    @FocusState private var isAddressFocused: Bool
    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        RemoteFolderDialogContainer(
            session: session,
            style: Self.dialogStyle,
            onConfirm: onConfirm,
            onClose: onClose,
            onBack: onBack,
            onOpenFolder: onOpenFolder,
            onSelectBreadcrumb: onSelectBreadcrumb
        ) {
            WorkbenchDialogFormTextField(
                label: L("nfs.field.address"),
                placeholder: "",
                text: $session.address,
                validationMessage: session.validationMessage,
                reservesValidationLine: true,
                showsErrorBorder: false,
                focus: $isAddressFocused,
                normalizeDraft: NFSAddress.decodedDisplayAddress,
                dialogInputKind: .remoteAddress
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("nfs-address")
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }
}
