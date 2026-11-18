import SwiftUI
import CueSeekerCore

@MainActor
final class WebDAVFolderDialogSession: RemoteFolderDialogSession<WebDAVRootConfig> {
    @Published var username: String = ""
    @Published var password: String = ""

    override var protocolKind: RemoteMediaProtocol { .webdav }

    override var connectionAccessibilityTargets: [WorkbenchDialogAccessibilityTarget] {
        [.remoteAddressField, .remoteUsernameField, .remotePasswordField]
    }

    override func makeConnector(
        using router: RemoteMediaRouter
    ) -> (@Sendable () async throws -> RemoteFolderConnectResult)? {
        guard WebDAVAddress.parseURL(from: address) != nil else {
            setValidationError(key: "webdav.error.invalid_address")
            return nil
        }
        let rawAddress = address
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = password
        let client = router.webdavClient
        return {
            let connected = try await client.connectAndBrowseDirectory(
                address: rawAddress,
                username: trimmedUsername,
                password: password
            )
            return RemoteFolderConnectResult(config: connected.config, items: connected.items)
        }
    }

    override func browseDirectory(
        at folderURL: URL,
        using router: RemoteMediaRouter
    ) async throws -> [WebDAVBrowserItem] {
        guard let baseConfig else { return [] }
        return try await router.webdavClient.browseDirectory(at: folderURL, baseConfig: baseConfig)
    }

    override func saveScopedConfigs(for folders: [URL], using router: RemoteMediaRouter) {
        saveScopedConfigs(for: folders) { router.webdavConfigurationStore.save($0) }
    }
}

struct WebDAVFolderDialog: View {
    private static let dialogStyle = RemoteFolderDialogStyle(
        schemePrefix: "webdav",
        folderIcon: .folderWebdav
    )

    @ObservedObject var session: WebDAVFolderDialogSession
    let onConfirm: () -> Void
    let onClose: () -> Void
    var onBack: (() -> Void)? = nil
    var onOpenFolder: ((WebDAVBrowserItem) -> Void)? = nil
    var onSelectBreadcrumb: ((WebDAVFolderDialogSession.BreadcrumbNode) -> Void)? = nil

    @FocusState private var isAddressFocused: Bool
    @FocusState private var isUsernameFocused: Bool
    @FocusState private var isPasswordFocused: Bool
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
                label: L("webdav.field.address"),
                placeholder: "",
                text: $session.address,
                focus: $isAddressFocused,
                normalizeDraft: WebDAVAddress.decodedDisplayAddress,
                dialogInputKind: .remoteAddress
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("webdav-address")

            WorkbenchDialogFormTextField(
                label: L("webdav.field.username"),
                placeholder: "",
                text: $session.username,
                focus: $isUsernameFocused,
                dialogInputKind: .remoteUsername
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("webdav-username")

            WorkbenchDialogFormPasswordField(
                label: L("webdav.field.password"),
                placeholder: "",
                text: $session.password,
                validationMessage: session.validationMessage,
                reservesValidationLine: true,
                focus: $isPasswordFocused,
                dialogInputKind: .remotePassword
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("webdav-password")
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }
}
