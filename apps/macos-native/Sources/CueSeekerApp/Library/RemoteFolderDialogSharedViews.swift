import CueSeekerCore
import SwiftUI

struct RemoteFolderDialog: View {
    @ObservedObject var session: RemoteFolderDialogSessionBase
    let onConfirm: () -> Void
    let onClose: () -> Void
    var onBack: (() -> Void)? = nil
    var onOpenFolder: ((WebDAVBrowserItem) -> Void)? = nil
    var onSelectBreadcrumb: ((RemoteFolderBreadcrumbNode) -> Void)? = nil

    var body: some View {
        RemoteFolderDialogContainer(
            session: session,
            style: session.dialogStyle,
            onConfirm: onConfirm,
            onClose: onClose,
            onBack: onBack,
            onOpenFolder: onOpenFolder,
            onSelectBreadcrumb: onSelectBreadcrumb
        ) {
            switch session {
            case let webdav as WebDAVFolderDialogSession:
                WebDAVConnectionFields(session: webdav)
            case let smb as SMBFolderDialogSession:
                RemoteHostPortConnectionFields(
                    session: smb,
                    schemePrefix: "smb",
                    normalizeAddress: SMBAddress.decodedDisplayAddress
                )
            case let ftp as FTPFolderDialogSession:
                RemoteHostPortConnectionFields(
                    session: ftp,
                    schemePrefix: "ftp",
                    normalizeAddress: FTPAddress.decodedDisplayAddress
                )
            case let nfs as NFSFolderDialogSession:
                NFSConnectionFields(session: nfs)
            default:
                EmptyView()
            }
        }
    }
}

private struct WebDAVConnectionFields: View {
    @ObservedObject var session: WebDAVFolderDialogSession

    var body: some View {
        let addressLabel = L("webdav.field.address")
        let usernameLabel = L("webdav.field.username")
        let passwordLabel = L("webdav.field.password")
        Group {
            WorkbenchDialogFormTextField(
                label: addressLabel,
                placeholder: "",
                text: $session.address,
                maxCharacterCount: 1024,
                normalizeDraft: WebDAVAddress.decodedDisplayAddress,
                accessibilityNodeID: AccessibilityNodeID.remoteAddress
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("webdav-address")

            WorkbenchDialogFormTextField(
                label: usernameLabel,
                placeholder: "",
                text: $session.username,
                maxCharacterCount: 256,
                accessibilityNodeID: AccessibilityNodeID.remoteUsername
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("webdav-username")

            WorkbenchDialogFormPasswordField(
                label: passwordLabel,
                placeholder: "",
                text: $session.password,
                validationMessage: session.validationMessage,
                reservesValidationLine: true,
                maxCharacterCount: 256,
                accessibilityNodeID: AccessibilityNodeID.remotePassword
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("webdav-password")
        }
        .workbenchDialogFormLabelColumnWidth(for: [addressLabel, usernameLabel, passwordLabel])
    }
}

private struct RemoteHostPortConnectionFields<Config: RemoteFolderDialogConfigProtocol>: View {
    @ObservedObject var session: RemoteHostPortFolderDialogSession<Config>
    let schemePrefix: String
    let normalizeAddress: (String) -> String

    var body: some View {
        let addressLabel = L("\(schemePrefix).field.address")
        let portLabel = L("\(schemePrefix).field.port")
        let usernameLabel = L("\(schemePrefix).field.username")
        let passwordLabel = L("\(schemePrefix).field.password")
        Group {
            WorkbenchDialogFormTextField(
                label: addressLabel,
                placeholder: "",
                text: $session.address,
                maxCharacterCount: 1024,
                normalizeDraft: normalizeAddress,
                accessibilityNodeID: AccessibilityNodeID.remoteAddress
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("\(schemePrefix)-address")

            WorkbenchDialogFormTextField(
                label: portLabel,
                placeholder: "",
                text: $session.port,
                maxCharacterCount: 5,
                accessibilityNodeID: AccessibilityNodeID.remotePort
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("\(schemePrefix)-port")

            WorkbenchDialogFormTextField(
                label: usernameLabel,
                placeholder: "",
                text: $session.username,
                maxCharacterCount: 256,
                accessibilityNodeID: AccessibilityNodeID.remoteUsername
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("\(schemePrefix)-username")

            WorkbenchDialogFormPasswordField(
                label: passwordLabel,
                placeholder: "",
                text: $session.password,
                validationMessage: session.validationMessage,
                reservesValidationLine: true,
                maxCharacterCount: 256,
                accessibilityNodeID: AccessibilityNodeID.remotePassword
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("\(schemePrefix)-password")
        }
        .workbenchDialogFormLabelColumnWidth(for: [addressLabel, portLabel, usernameLabel, passwordLabel])
    }
}

private struct NFSConnectionFields: View {
    @ObservedObject var session: NFSFolderDialogSession

    var body: some View {
        WorkbenchDialogFormTextField(
            label: L("nfs.field.address"),
            placeholder: "",
            text: $session.address,
            validationMessage: session.validationMessage,
            reservesValidationLine: true,
            showsErrorBorder: false,
            maxCharacterCount: 1024,
            normalizeDraft: NFSAddress.decodedDisplayAddress,
            accessibilityNodeID: AccessibilityNodeID.remoteAddress
        )
        .disabled(session.isSubmitting)
        .accessibilityIdentifier("nfs-address")
    }
}

struct RemoteFolderDialogContainer<
    Session: RemoteFolderDialogSessionBase,
    ConnectionFields: View
>: View {
    @ObservedObject var session: Session
    let style: RemoteFolderDialogStyle
    let onConfirm: () -> Void
    let onClose: () -> Void
    var onBack: (() -> Void)? = nil
    var onOpenFolder: ((WebDAVBrowserItem) -> Void)? = nil
    var onSelectBreadcrumb: ((RemoteFolderBreadcrumbNode) -> Void)? = nil
    @ViewBuilder let connectionFields: () -> ConnectionFields

    @State private var languageRevision = 0
    @StateObject private var browserScrollBridge = WorkbenchScrollViewBridge()

    var body: some View {
        let _ = languageRevision
        Group {
            switch session.step {
            case .connection:
                connectionStepView
            case .browser:
                browserStepView
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
            session.objectWillChange.send()
        }
    }

    private var connectionStepView: some View {
        WorkbenchDialogContainer(
            title: L(style.titleKey),
            width: WorkbenchControlMetrics.redesignDialogWidthMedium,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            onClose: onClose
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing5) {
                connectionFields()
            }
        } footer: {
            connectionActions
        }
    }

    private var connectionActions: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            Spacer(minLength: 0)

            WorkbenchButton(
                title: L("common.cancel"),
                accessibilityNodeID: "remote.cancel",
                action: onClose
            )
            .keyboardShortcut(.cancelAction)

            WorkbenchPrimaryButton(
                title: session.isSubmitting ? L("remote.connecting") : L(style.connectTitleKey),
                showsSpinner: session.isSubmitting,
                accessibilityNodeID: "remote.connect",
                action: submitConnectionIfIdle
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier(style.connectAccessibilityID)
        }
    }

    private var browserStepView: some View {
        WorkbenchDialogContainer(
            title: L(style.titleKey),
            width: WorkbenchControlMetrics.redesignDialogWidthXLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .fixedHeight(
                WorkbenchControlMetrics.redesignTaskPanelHeight,
                wrapsInDefaultScrollView: false
            ),
            reservesScrollFocusRingClearance: false,
            externalScrollBridge: browserScrollBridge,
            onClose: onClose,
            content: {
                browserContent
            },
            footer: {
                browserActions
            },
            subheader: {
                if !session.breadcrumbNodes.isEmpty {
                    let count = session.breadcrumbNodes.count
                    WorkbenchBreadcrumbBar(
                        items: Array(session.breadcrumbNodes.enumerated()).map { index, node in
                            WorkbenchBreadcrumbItem(
                                id: node.id,
                                title: node.title,
                                accessibilityNodeID: index < count - 1 ? "remote.breadcrumb.\(node.id)" : nil,
                                onSelect: index < count - 1 ? { onSelectBreadcrumb?(node) } : nil
                            )
                        }
                    )
                }
            }
        )
    }

    @ViewBuilder
    private var browserContent: some View {
        if session.isLoadingDirectory {
            ZStack {
                WorkbenchSpinner()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage = session.directoryErrorMessage {
            WorkbenchEmptyHint(icon: .folderQuestion, message: errorMessage)
                .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if session.items.isEmpty {
            WorkbenchEmptyHint(icon: .folder, message: L(style.emptyFolderItemsKey))
                .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let disabledIDs = session.disabledFolderItemIDs
            let lazyTextItems = session.items.map { item in
                let isInteractiveFolder = item.kind == .folder && !disabledIDs.contains(item.id)
                return WorkbenchLazyTextItem(id: item.id, lines: isInteractiveFolder ? [] : [item.name])
            }
            let folderSlots: [String] = session.items.flatMap { item in
                guard item.kind == .folder else { return [String]() }
                var ids: [String] = []
                if !disabledIDs.contains(item.id) {
                    ids.append(AccessibilityNodeID.remoteFolderCard(item.id))
                }
                ids.append(AccessibilityNodeID.remoteFolderEnter(item.id))
                return ids
            }
            WorkbenchScrollView(
                accessibilityRevealTopInset: 0,
                accessibilityRevealBottomInset: 0,
                lazyTextItems: lazyTextItems,
                bridge: browserScrollBridge
            ) {
                LazyVStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
                    ForEach(session.items) { item in
                        WebDAVBrowserCard(
                            item: item,
                            folderIcon: style.folderIcon,
                            isDisabled: item.kind == .folder && disabledIDs.contains(item.id),
                            isSelected: item.kind == .folder && session.selectedFolderPaths.contains(item.id),
                            onToggleSelection: {
                                session.toggleFolderSelection(item)
                            },
                            onOpenFolder: {
                                onOpenFolder?(item)
                            }
                        )
                        .id(item.id)
                        .workbenchLazyItemID(item.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, WorkbenchControlMetrics.redesignDialogInset)
                .workbenchAccessibilityFocusRange(
                    id: "remote.folder.list",
                    source: .slots(folderSlots),
                    revealItemID: AccessibilityNodeID.remoteFolderItemID(from:)
                )
            }
            .id(session.currentDirectoryURL?.mediaPath ?? style.browserFallbackID)
        }
    }

    private var browserActions: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchButton(
                title: L("common.back"),
                accessibilityNodeID: "remote.back",
                action: {
                    if let onBack {
                        onBack()
                    } else {
                        session.returnToConnection()
                    }
                }
            )
            .accessibilityIdentifier(style.backAccessibilityID)

            Spacer(minLength: 0)

            WorkbenchButton(
                title: L("common.cancel"),
                accessibilityNodeID: "remote.cancel",
                action: onClose
            )
            .keyboardShortcut(.cancelAction)

            WorkbenchPrimaryButton(
                title: session.browserAddButtonTitle,
                accessibilityNodeID: "remote.add",
                action: submitAddIfReady
            )
            .disabled(!session.canAddInBrowser)
            .accessibilityIdentifier(style.addAccessibilityID)
        }
    }

    private func submitConnectionIfIdle() {
        guard !session.isSubmitting else {
            return
        }
        onConfirm()
    }

    private func submitAddIfReady() {
        guard session.canAddInBrowser else {
            return
        }
        onConfirm()
    }
}

struct WebDAVBrowserCard: View {
    static let enterButtonWidth: CGFloat =
        WorkbenchControlMetrics.redesignCardChevronSize
        + WorkbenchControlMetrics.redesignControlPaddingX * 2

    let item: WebDAVBrowserItem
    var folderIcon: AppIcon = .folderWebdav
    var isDisabled: Bool = false
    let isSelected: Bool
    var addedBadgeTitle: String? = nil
    let onToggleSelection: () -> Void
    let onOpenFolder: () -> Void

    @State private var isCardHovered = false
    @State private var isCardPressed = false
    @State private var isEnterButtonHovered = false
    @State private var isEnterButtonPressed = false
    private let localizationRevision = AppLocalizationRevisionStore.shared.revision
    @ObservedObject private var localizationObserver = AppLocalizationRevisionStore.shared

    private var isCardInteractive: Bool {
        item.kind == .folder && !isDisabled
    }

    private var icon: AppIcon {
        switch item.kind {
        case .folder: folderIcon
        case .video: .video
        case .subtitle: .subtitles
        }
    }

    private var backgroundFillColor: Color {
        guard isCardInteractive else {
            return WorkbenchRedesignColors.tableBg
        }
        if isSelected {
            return isCardPressed
                ? WorkbenchRedesignColors.filterChipSelectedBgPressed
                : (isCardHovered ? WorkbenchRedesignColors.filterChipSelectedBgHover : WorkbenchRedesignColors.filterChipSelectedBg)
        }
        return isCardPressed
            ? WorkbenchRedesignColors.fileFolderCardBgPressed
            : (isCardHovered ? WorkbenchRedesignColors.rowHover : WorkbenchRedesignColors.tableBg)
    }

    private var borderStrokeColor: Color {
        (isCardInteractive && isSelected)
            ? WorkbenchRedesignColors.filterChipSelectedContent
            : WorkbenchRedesignColors.borderControl
    }

    private var enterButtonBackgroundFillColor: Color {
        isEnterButtonPressed
            ? WorkbenchRedesignColors.fileFolderCardBgPressed
            : (isEnterButtonHovered ? WorkbenchRedesignColors.rowHover : WorkbenchRedesignColors.tableBg)
    }

    private var enterButtonIconColor: Color {
        (isEnterButtonHovered || isEnterButtonPressed)
            ? WorkbenchRedesignColors.textPrimary
            : WorkbenchRedesignColors.textMuted
    }

    var body: some View {
        let _ = (localizationRevision, localizationObserver.revision)
        let shape = RoundedRectangle(
            cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
            style: .continuous
        )

        HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                WorkbenchCardIcon(icon: icon)
                    .allowsHitTesting(false)

                WorkbenchSelectableText(
                    item.name,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                    weight: WorkbenchControlMetrics.redesignFontWeightControl,
                    color: WorkbenchRedesignColors.textPrimary,
                    lineLimit: 1,
                    truncationMode: .tail,
                    isSelectable: !isCardInteractive,
                    truncationTooltipScenarioID: "truncated.remote_folder.item_name"
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(!isCardInteractive)

                if item.kind == .folder && isDisabled {
                    WorkbenchBadge(
                        title: addedBadgeTitle ?? L("remote.browser.added"),
                        foregroundColor: WorkbenchRedesignColors.watchStatusFinishedText,
                        fillColor: WorkbenchRedesignColors.watchStatusFinishedBg,
                        borderColor: WorkbenchRedesignColors.watchStatusFinishedBorder
                    )
                    .allowsHitTesting(false)
                }
            }
            .padding(WorkbenchControlMetrics.redesignSpacing4)
            .frame(
                maxWidth: .infinity,
                minHeight: WorkbenchControlMetrics.redesignCardBaselineHeight,
                alignment: .leading
            )
            .background {
                ZStack {
                    shape.fill(backgroundFillColor)

                    if isCardInteractive {
                        Button(action: onToggleSelection) {
                            Color.clear
                                .contentShape(shape)
                        }
                        .buttonStyle(PressableButtonStyle(isPressed: $isCardPressed, isHovered: $isCardHovered))
                        .focusable(false)
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    borderStrokeColor,
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
                .allowsHitTesting(false)
            )
            .workbenchControlAccessibility(
                nodeID: isCardInteractive ? AccessibilityNodeID.remoteFolderCard(item.id) : nil,
                cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                focusRingStyle: .inner,
                onActivate: {
                    guard isCardInteractive else { return false }
                    onToggleSelection()
                    return true
                }
            )
            .contentShape(shape)
            .onPointerHover { hovering in
                isCardHovered = isCardInteractive ? hovering : false
            }

            if item.kind == .folder {
                Button(action: onOpenFolder) {
                    AppIconImage(
                        .caretRight,
                        size: WorkbenchControlMetrics.redesignCardChevronSize
                    )
                    .foregroundStyle(enterButtonIconColor)
                    .padding(.horizontal, WorkbenchControlMetrics.redesignControlPaddingX)
                    .frame(
                        width: Self.enterButtonWidth,
                        height: WorkbenchControlMetrics.redesignCardBaselineHeight
                    )
                    .contentShape(shape)
                }
                .buttonStyle(PressableButtonStyle(isPressed: $isEnterButtonPressed, isHovered: $isEnterButtonHovered))
                .focusable(false)
                .background(shape.fill(enterButtonBackgroundFillColor))
                .overlay(
                    shape.strokeBorder(
                        WorkbenchRedesignColors.borderControl,
                        lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                    )
                    .allowsHitTesting(false)
                )
                .workbenchControlAccessibility(
                    nodeID: AccessibilityNodeID.remoteFolderEnter(item.id),
                    cornerRadius: WorkbenchControlMetrics.redesignCornerRadius,
                    focusRingStyle: .inner,
                    onActivate: {
                        onOpenFolder()
                        return true
                    }
                )
                .onPointerHover { isEnterButtonHovered = $0 }
            } else {
                Color.clear
                    .frame(
                        width: Self.enterButtonWidth,
                        height: WorkbenchControlMetrics.redesignCardBaselineHeight
                    )
                    .allowsHitTesting(false)
            }
        }
    }
}
