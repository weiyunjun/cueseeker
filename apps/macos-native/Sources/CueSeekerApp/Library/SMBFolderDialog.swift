import SwiftUI
import CueSeekerCore

@MainActor
final class SMBFolderDialogSession: RemoteFolderDialogSession<SMBRootConfig> {
    @Published var port: String = SMBAddress.defaultPortString
    @Published var username: String = ""
    @Published var password: String = ""

    override var protocolKind: RemoteMediaProtocol { .smb }

    override var connectionAccessibilityTargets: [WorkbenchDialogAccessibilityTarget] {
        [.remoteAddressField, .remotePortField, .remoteUsernameField, .remotePasswordField]
    }

    override var isAtHostRoot: Bool {
        guard let currentDirectoryURL else { return false }
        return SMBAddress.isHostRoot(currentDirectoryURL)
    }

    override func makeConnector(
        using router: RemoteMediaRouter
    ) -> (@Sendable () async throws -> RemoteFolderConnectResult)? {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = password
        let client = router.smbClient
        return validateHostPortAndBuildConnector(
            errorPrefix: "smb",
            rawPort: port,
            parseURL: { SMBAddress.parseURL(from: $0, portOverride: $1) },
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
        return try await router.smbClient.browseDirectory(at: folderURL, baseConfig: baseConfig)
    }

    override func saveScopedConfigs(for folders: [URL], using router: RemoteMediaRouter) {
        saveScopedConfigs(for: folders) { router.smbConfigurationStore.save($0) }
    }
}

struct SMBFolderDialog: View {
    private static let dialogStyle = RemoteFolderDialogStyle(
        schemePrefix: "smb",
        folderIcon: .folderSmb
    )

    @ObservedObject var session: SMBFolderDialogSession
    let onConfirm: () -> Void
    let onClose: () -> Void
    var onBack: (() -> Void)? = nil
    var onOpenFolder: ((WebDAVBrowserItem) -> Void)? = nil
    var onSelectBreadcrumb: ((SMBFolderDialogSession.BreadcrumbNode) -> Void)? = nil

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
                label: L("smb.field.address"),
                placeholder: "",
                text: $session.address,
                focus: $isAddressFocused,
                normalizeDraft: SMBAddress.decodedDisplayAddress,
                dialogInputKind: .remoteAddress
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("smb-address")

            WorkbenchDialogFormTextField(
                label: L("smb.field.port"),
                placeholder: "",
                text: $session.port,
                focus: $isPortFocused,
                dialogInputKind: .remotePort
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("smb-port")

            WorkbenchDialogFormTextField(
                label: L("smb.field.username"),
                placeholder: "",
                text: $session.username,
                focus: $isUsernameFocused,
                dialogInputKind: .remoteUsername
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("smb-username")

            WorkbenchDialogFormPasswordField(
                label: L("smb.field.password"),
                placeholder: "",
                text: $session.password,
                validationMessage: session.validationMessage,
                reservesValidationLine: true,
                focus: $isPasswordFocused,
                dialogInputKind: .remotePassword
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("smb-password")
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }
}
