import SwiftUI
import CueSeekerCore

@MainActor
final class FTPFolderDialogSession: RemoteFolderDialogSession<FTPRootConfig> {
    @Published var port: String = FTPAddress.defaultPortString
    @Published var username: String = ""
    @Published var password: String = ""

    override var protocolKind: RemoteMediaProtocol { .ftp }

    override var connectionAccessibilityTargets: [WorkbenchDialogAccessibilityTarget] {
        [.remoteAddressField, .remotePortField, .remoteUsernameField, .remotePasswordField]
    }

    override func makeConnector(
        using router: RemoteMediaRouter
    ) -> (@Sendable () async throws -> RemoteFolderConnectResult)? {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = password
        let client = router.ftpClient
        return validateHostPortAndBuildConnector(
            errorPrefix: "ftp",
            rawPort: port,
            parseURL: { FTPAddress.parseURL(from: $0, portOverride: $1) },
            connect: { rawAddress, rawPort in
                try await client.connectAndBrowseDirectory(
                    address: rawAddress,
                    port: rawPort,
                    username: trimmedUsername,
                    password: password
                )
            }
        )
    }

    override func browseDirectory(
        at folderURL: URL,
        using router: RemoteMediaRouter
    ) async throws -> [WebDAVBrowserItem] {
        guard let baseConfig else { return [] }
        return try await router.ftpClient.browseDirectory(at: folderURL, baseConfig: baseConfig)
    }

    override func saveScopedConfigs(for folders: [URL], using router: RemoteMediaRouter) {
        saveScopedConfigs(for: folders) { router.ftpConfigurationStore.save($0) }
    }
}

struct FTPFolderDialog: View {
    private static let dialogStyle = RemoteFolderDialogStyle(
        schemePrefix: "ftp",
        folderIcon: .folderFtp
    )

    @ObservedObject var session: FTPFolderDialogSession
    let onConfirm: () -> Void
    let onClose: () -> Void
    var onBack: (() -> Void)? = nil
    var onOpenFolder: ((WebDAVBrowserItem) -> Void)? = nil
    var onSelectBreadcrumb: ((FTPFolderDialogSession.BreadcrumbNode) -> Void)? = nil

    @FocusState private var isAddressFocused: Bool
    @FocusState private var isPortFocused: Bool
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
                label: L("ftp.field.address"),
                placeholder: "",
                text: $session.address,
                focus: $isAddressFocused,
                normalizeDraft: FTPAddress.decodedDisplayAddress,
                dialogInputKind: .remoteAddress
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("ftp-address")

            WorkbenchDialogFormTextField(
                label: L("ftp.field.port"),
                placeholder: "",
                text: $session.port,
                focus: $isPortFocused,
                dialogInputKind: .remotePort
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("ftp-port")

            WorkbenchDialogFormTextField(
                label: L("ftp.field.username"),
                placeholder: "",
                text: $session.username,
                focus: $isUsernameFocused,
                dialogInputKind: .remoteUsername
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("ftp-username")

            WorkbenchDialogFormPasswordField(
                label: L("ftp.field.password"),
                placeholder: "",
                text: $session.password,
                validationMessage: session.validationMessage,
                reservesValidationLine: true,
                focus: $isPasswordFocused,
                dialogInputKind: .remotePassword
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("ftp-password")
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }
}
