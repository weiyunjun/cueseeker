import Combine
import CueSeekerCore
import Foundation

protocol RemoteFolderDialogConfigProtocol: Equatable, Sendable {
    var name: String { get }
    var rootURL: URL { get }
    func scopedConfig(for folderURL: URL) -> Self
}

extension WebDAVRootConfig: RemoteFolderDialogConfigProtocol {}
extension SMBRootConfig: RemoteFolderDialogConfigProtocol {}
extension FTPRootConfig: RemoteFolderDialogConfigProtocol {}
extension NFSRootConfig: RemoteFolderDialogConfigProtocol {}

enum RemoteFolderDialogStep: Equatable {
    case connection
    case browser
}

struct RemoteFolderConnectResult: Sendable {
    let config: any RemoteFolderDialogConfigProtocol
    let items: [WebDAVBrowserItem]
}

struct RemoteFolderBreadcrumbNode: Identifiable, Equatable {
    let url: URL
    let title: String

    var id: String {
        url.mediaPath
    }

    init(url: URL, title: String? = nil) {
        let normalized = url.standardizedMediaURL
        self.url = normalized
        self.title = title ?? RemoteAddressParser.defaultDisplayName(for: normalized)
    }
}

struct RemoteFolderDialogStyle {
    let titleKey: String
    let connectTitleKey: String
    let emptyFolderItemsKey: String
    let folderIcon: AppIcon
    let connectAccessibilityID: String
    let backAccessibilityID: String
    let addAccessibilityID: String
    let browserFallbackID: String

    init(schemePrefix: String, folderIcon: AppIcon) {
        self.titleKey = "\(schemePrefix).dialog.title"
        self.connectTitleKey = "\(schemePrefix).connect"
        self.emptyFolderItemsKey = "\(schemePrefix).empty_folder_items"
        self.folderIcon = folderIcon
        self.connectAccessibilityID = "\(schemePrefix)-connect"
        self.backAccessibilityID = "\(schemePrefix)-back"
        self.addAccessibilityID = "\(schemePrefix)-add"
        self.browserFallbackID = "\(schemePrefix)-browser"
    }
}

@MainActor
class RemoteFolderDialogSessionBase: ObservableObject, Identifiable {
    typealias Step = RemoteFolderDialogStep
    typealias BreadcrumbNode = RemoteFolderBreadcrumbNode

    let id = UUID()
    @Published var step: RemoteFolderDialogStep = .connection
    @Published var address: String = "" {
        didSet {
            let decoded = RemoteAddressParser.decodedDisplayAddress(address)
            if address != decoded {
                address = decoded
            }
        }
    }
    @Published var validationMessage: String? = nil
    var validationMessageKey: String? = nil
    private var validationErrorPayload: String? = nil
    @Published var isSubmitting: Bool = false

    @Published var breadcrumbNodes: [RemoteFolderBreadcrumbNode] = []
    @Published var items: [WebDAVBrowserItem] = []
    @Published var selectedFolderPaths: Set<String> = []
    @Published var existingRootFolders: [URL] = []
    @Published var isLoadingDirectory: Bool = false
    @Published var directoryErrorMessage: String? = nil
    private var directoryErrorPayload: String? = nil

    var validationTask: Task<Void, Never>?
    var directoryTask: Task<Void, Never>?

    var isAtHostRoot: Bool { false }
    var hasBaseConfig: Bool { false }
    var baseConfigRootURL: URL? { nil }
    var protocolKind: RemoteMediaProtocol { fatalError("Subclass must override") }

    var dialogStyle: RemoteFolderDialogStyle {
        switch protocolKind {
        case .webdav:
            RemoteFolderDialogStyle(schemePrefix: "webdav", folderIcon: .folderWebdav)
        case .smb:
            RemoteFolderDialogStyle(schemePrefix: "smb", folderIcon: .folderSmb)
        case .ftp:
            RemoteFolderDialogStyle(schemePrefix: "ftp", folderIcon: .folderFtp)
        case .nfs:
            RemoteFolderDialogStyle(schemePrefix: "nfs", folderIcon: .folderNfs)
        }
    }

    var accessibilityDialogID: WorkbenchDialogAccessibilityID {
        switch protocolKind {
        case .webdav: .webdav
        case .smb: .smb
        case .ftp: .ftp
        case .nfs: .nfs
        }
    }

    func makeConnector(using _: RemoteMediaRouter) -> (@Sendable () async throws -> RemoteFolderConnectResult)? {
        fatalError("Subclass must override")
    }

    func applyConnectedResult(_: RemoteFolderConnectResult) {
        fatalError("Subclass must override")
    }

    func browseDirectory(at _: URL, using _: RemoteMediaRouter) async throws -> [WebDAVBrowserItem] {
        fatalError("Subclass must override")
    }

    func saveScopedConfigs(for _: [URL], using _: RemoteMediaRouter) {
        fatalError("Subclass must override")
    }

    var currentDirectoryURL: URL? {
        breadcrumbNodes.last?.url ?? baseConfigRootURL
    }

    func isFolderAlreadyAdded(_ folderURL: URL) -> Bool {
        guard !existingRootFolders.isEmpty else {
            return false
        }
        return LibraryRootGroups.coveringRoot(
            of: folderURL.standardizedMediaURL,
            in: existingRootFolders
        ) != nil
    }

    func isFolderItemDisabled(_ item: WebDAVBrowserItem) -> Bool {
        guard item.kind == .folder else {
            return true
        }
        return isFolderAlreadyAdded(item.url)
    }

    var disabledFolderItemIDs: Set<String> {
        guard !existingRootFolders.isEmpty else {
            return []
        }
        var result: Set<String> = []
        for item in items where item.kind == .folder {
            if isFolderAlreadyAdded(item.url) {
                result.insert(item.id)
            }
        }
        return result
    }

    var activeSelectedFolderItems: [WebDAVBrowserItem] {
        guard !selectedFolderPaths.isEmpty else {
            return []
        }
        let disabledIDs = disabledFolderItemIDs
        return items.filter {
            $0.kind == .folder
                && !disabledIDs.contains($0.id)
                && selectedFolderPaths.contains($0.id)
        }
    }

    var browserAddButtonTitle: String {
        let count = activeSelectedFolderItems.count
        if count == 0 {
            return L("remote.browser.add_current_folder")
        } else if count == 1 {
            return L("remote.browser.add_folders.one")
        } else {
            return L("remote.browser.add_folders.other", count)
        }
    }

    var canAddInBrowser: Bool {
        guard step == .browser,
              !isLoadingDirectory,
              directoryErrorMessage == nil,
              let currentDirectoryURL,
              hasBaseConfig
        else {
            return false
        }
        let disabledIDs = disabledFolderItemIDs
        if selectedFolderPaths.contains(where: { id in
            !disabledIDs.contains(id) && items.contains(where: { $0.id == id && $0.kind == .folder })
        }) {
            return true
        }
        if isAtHostRoot {
            return false
        }
        if isFolderAlreadyAdded(currentDirectoryURL) {
            return false
        }
        let folderItems = items.filter { $0.kind == .folder }
        if !folderItems.isEmpty && folderItems.allSatisfy({ disabledIDs.contains($0.id) }) {
            return false
        }
        return true
    }

    func enterBrowser(rootURL: URL, rootName: String, initialItems: [WebDAVBrowserItem]) {
        breadcrumbNodes = [BreadcrumbNode(url: rootURL, title: rootName)]
        items = initialItems
        selectedFolderPaths.removeAll()
        isLoadingDirectory = false
        clearDirectoryError()
        step = .browser
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
    }

    func toggleFolderSelection(_ item: WebDAVBrowserItem) {
        guard item.kind == .folder, !isFolderItemDisabled(item) else {
            return
        }
        if selectedFolderPaths.contains(item.id) {
            selectedFolderPaths.remove(item.id)
        } else {
            selectedFolderPaths.insert(item.id)
        }
    }

    func targetFoldersToAdd() -> [URL] {
        guard let currentDirectoryURL else {
            return []
        }
        let selectedItems = activeSelectedFolderItems
        if !selectedItems.isEmpty {
            return selectedItems.map { $0.url.standardizedMediaURL }
        }
        guard canAddInBrowser else {
            return []
        }
        return [currentDirectoryURL.standardizedMediaURL]
    }

    func returnToConnection() {
        directoryTask?.cancel()
        directoryTask = nil
        selectedFolderPaths.removeAll()
        isLoadingDirectory = false
        clearDirectoryError()
        step = .connection
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
    }

    func cancelValidation() {
        validationTask?.cancel()
        validationTask = nil
        directoryTask?.cancel()
        directoryTask = nil
        isSubmitting = false
        isLoadingDirectory = false
    }

    func setValidationError(key: String) {
        validationMessageKey = key
        validationErrorPayload = nil
        validationMessage = L(key)
    }

    func setEncodedValidationError(_ payload: String) {
        validationMessageKey = nil
        validationErrorPayload = payload
        validationMessage = TaskErrorCodec.displayText(for: payload)
    }

    func clearValidationError() {
        validationMessageKey = nil
        validationErrorPayload = nil
        validationMessage = nil
    }

    func setEncodedDirectoryError(_ payload: String) {
        directoryErrorPayload = payload
        directoryErrorMessage = TaskErrorCodec.displayText(for: payload)
    }

    func clearDirectoryError() {
        directoryErrorPayload = nil
        directoryErrorMessage = nil
    }

    func refreshLocalizedValidationMessage() {
        if let key = validationMessageKey, validationMessage != nil {
            validationMessage = L(key)
        } else if let payload = validationErrorPayload, validationMessage != nil {
            validationMessage = TaskErrorCodec.displayText(for: payload)
        }
        if let payload = directoryErrorPayload, directoryErrorMessage != nil {
            directoryErrorMessage = TaskErrorCodec.displayText(for: payload)
        }
    }
}

@MainActor
class RemoteFolderDialogSession<Config: RemoteFolderDialogConfigProtocol>: RemoteFolderDialogSessionBase {
    @Published var baseConfig: Config? = nil

    override var hasBaseConfig: Bool {
        baseConfig != nil
    }

    override var baseConfigRootURL: URL? {
        baseConfig?.rootURL
    }

    override func applyConnectedResult(_ result: RemoteFolderConnectResult) {
        guard let config = result.config as? Config else {
            return
        }
        baseConfig = config
        enterBrowser(rootURL: config.rootURL, rootName: config.name, initialItems: result.items)
    }

    func validateHostPortAndBuildConnector(
        errorPrefix: String,
        rawPort: String,
        parseURL: (String, Int) -> URL?,
        connect: @escaping @Sendable (_ address: String, _ port: String) async throws -> (config: Config, items: [WebDAVBrowserItem])
    ) -> (@Sendable () async throws -> RemoteFolderConnectResult)? {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAddress.isEmpty else {
            setValidationError(key: "\(errorPrefix).error.invalid_address")
            return nil
        }
        guard let parsedPort = RemoteAddressParser.parsePort(rawPort) else {
            setValidationError(key: "\(errorPrefix).error.invalid_port")
            return nil
        }
        guard parseURL(trimmedAddress, parsedPort) != nil else {
            setValidationError(key: "\(errorPrefix).error.invalid_address")
            return nil
        }
        let rawAddress = address
        return {
            let connected = try await connect(rawAddress, rawPort)
            return RemoteFolderConnectResult(config: connected.config, items: connected.items)
        }
    }

    func saveScopedConfigs(
        for folders: [URL],
        save: (Config) -> Void
    ) {
        guard let baseConfig else {
            return
        }
        for folder in folders {
            save(baseConfig.scopedConfig(for: folder))
        }
    }
}

@MainActor
class RemoteHostPortFolderDialogSession<Config: RemoteFolderDialogConfigProtocol>: RemoteFolderDialogSession<Config> {
    @Published var port: String
    @Published var username: String = ""
    @Published var password: String = ""

    init(defaultPort: String) {
        self.port = defaultPort
        super.init()
    }
}

@MainActor
final class WebDAVFolderDialogSession: RemoteFolderDialogSession<WebDAVRootConfig> {
    @Published var username: String = ""
    @Published var password: String = ""

    override var protocolKind: RemoteMediaProtocol { .webdav }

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

@MainActor
final class SMBFolderDialogSession: RemoteHostPortFolderDialogSession<SMBRootConfig> {
    init() {
        super.init(defaultPort: SMBAddress.defaultPortString)
    }

    override var protocolKind: RemoteMediaProtocol { .smb }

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

@MainActor
final class FTPFolderDialogSession: RemoteHostPortFolderDialogSession<FTPRootConfig> {
    init() {
        super.init(defaultPort: FTPAddress.defaultPortString)
    }

    override var protocolKind: RemoteMediaProtocol { .ftp }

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

@MainActor
final class NFSFolderDialogSession: RemoteFolderDialogSession<NFSRootConfig> {
    override var protocolKind: RemoteMediaProtocol { .nfs }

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

@MainActor
extension LibraryDialogCenter {
    private var isRemoteFolderOperationBlocked: Bool {
        (coordinator?.tasks.hasLibraryTask ?? false)
            || (coordinator?.indexing.databaseMaintenanceStatus.isCompacting ?? false)
    }

    private var selectedFolders: [URL] {
        coordinator?.indexing.selectedFolders ?? []
    }

    func openRemoteFolderDialog(for protocolKind: RemoteMediaProtocol) {
        let startedAt = DebugInteractionLatencyProbe.now()
        guard !isRemoteFolderOperationBlocked else {
            return
        }
        let session = Self.makeRemoteFolderDialogSession(for: protocolKind)
        session.existingRootFolders = selectedFolders
        remoteFolderSession = session
        coordinator?.syncDialogVisibilityAccessibilityFocus(isOpen: true)
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: Self.remoteDialogProbeID(for: session),
            trigger: "open_remote_dialog",
            startedAt: startedAt,
            syncPrepFinishedAt: DebugInteractionLatencyProbe.now()
        )
    }

    func closeRemoteFolderDialog() {
        remoteFolderSession?.cancelValidation()
        remoteFolderSession = nil
        coordinator?.syncDialogVisibilityAccessibilityFocus(isOpen: false)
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
        guard remoteFolderSession?.id == session.id else {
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
        guard remoteFolderSession?.id == session.id,
              session.step == .browser,
              item.kind == .folder,
              session.hasBaseConfig
        else {
            return
        }

        session.existingRootFolders = selectedFolders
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
        guard remoteFolderSession?.id == session.id,
              session.step == .browser,
              session.hasBaseConfig,
              let targetIndex = session.breadcrumbNodes.firstIndex(where: { $0.id == node.id })
        else {
            return
        }

        session.existingRootFolders = selectedFolders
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

    private func connectRemoteFolderDialog(_ session: RemoteFolderDialogSessionBase) {
        guard remoteFolderSession?.id == session.id,
              session.step == .connection,
              !session.isSubmitting,
              !isRemoteFolderOperationBlocked
        else {
            return
        }
        guard let connect = session.makeConnector(using: remoteRouter) else {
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
                      self.remoteFolderSession?.id == session.id
                else {
                    return
                }
                session.isSubmitting = false
                session.validationTask = nil
                session.existingRootFolders = self.selectedFolders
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
                      self.remoteFolderSession?.id == session.id
                else {
                    return
                }
                session.isSubmitting = false
                session.validationTask = nil
                let encodedError = TaskErrorCodec.encoded(for: error)
                session.setEncodedValidationError(encodedError)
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
                    details: "error=\"\(TaskErrorCodec.englishText(for: encodedError))\""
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
        session.clearDirectoryError()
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
                      self.remoteFolderSession?.id == session.id,
                      session.step == .browser,
                      session.currentDirectoryURL?.mediaPath == targetID
                else {
                    return
                }
                session.items = loadedItems
                session.isLoadingDirectory = false
                session.clearDirectoryError()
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
                      self.remoteFolderSession?.id == session.id,
                      session.step == .browser,
                      session.currentDirectoryURL?.mediaPath == targetID
                else {
                    return
                }
                session.items = []
                session.isLoadingDirectory = false
                let encodedError = TaskErrorCodec.encoded(for: error)
                session.setEncodedDirectoryError(encodedError)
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
                    details: "folder=\"\(folderURL.lastPathComponent)\" error=\"\(TaskErrorCodec.englishText(for: encodedError))\""
                )
            }
        }
    }

    private func confirmRemoteBrowserAdd(_ session: RemoteFolderDialogSessionBase) {
        guard remoteFolderSession?.id == session.id,
              session.canAddInBrowser,
              session.hasBaseConfig,
              !isRemoteFolderOperationBlocked
        else {
            return
        }

        let targetFolders = session.targetFoldersToAdd()
        guard !targetFolders.isEmpty else {
            return
        }

        session.saveScopedConfigs(for: targetFolders, using: remoteRouter)
        session.cancelValidation()
        remoteFolderSession = nil
        coordinator?.syncDialogVisibilityAccessibilityFocus(isOpen: false)
        coordinator?.addFolders(targetFolders)
    }
}
