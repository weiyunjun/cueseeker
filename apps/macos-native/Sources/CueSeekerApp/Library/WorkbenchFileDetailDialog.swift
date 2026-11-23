import CueSeekerCore
import SwiftUI

struct WorkbenchFileDetailDialog: View {
    private static let scrollContentTopAntiClipPadding: CGFloat = 2

    @ObservedObject var session: FileDetailDialogSession
    var menuGate: MenuGate? = nil
    let onClose: () -> Void

    @Environment(\.workbenchDialogAvailableSize) private var availableSize
    @Environment(\.workbenchAccessibility) private var workbenchAccessibility
    @State private var languageRevision = 0
    @State private var isMenuOpen = false
    @State private var switcherAnchor = MenuAnchorHandle()
    @State private var scrollController = WorkbenchScrollViewController()

    var body: some View {
        let _ = languageRevision
        if case .folder(let folderInfo) = session.kind {
            WorkbenchDetailDialogContainer(
                dialogTitle: session.dialogTitle,
                icon: session.icon,
                headerTitle: session.fileName,
                onClose: onClose
            ) {
                folderContent(folderInfo)
            }
        } else {
            fileDetailDialogBody
        }
    }

    private var fileDetailDialogBody: some View {
        WorkbenchDialogContainer(
            title: session.dialogTitle,
            width: WorkbenchControlMetrics.redesignDialogWidthXLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .scrollFitContent(
                scrollController: scrollController,
                scrollContentID: session.selectedItemID,
                scrollTopAntiClipPadding: Self.scrollContentTopAntiClipPadding
            ),
            closesOnEscape: !isMenuOpen,
            onClose: {
                isMenuOpen = false
                onClose()
            },
            content: {
                VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                    switch session.kind {
                    case .folder(let folderInfo):
                        folderContent(folderInfo)
                    case .video(let videoInfo):
                        videoContent(videoInfo)
                    case .subtitle(let subtitleInfo):
                        subtitleContent(subtitleInfo)
                    }
                }
            },
            subheader: {
                FileDetailPairedSwitcherTrigger(
                    icon: session.icon,
                    title: session.fileName,
                    isOpen: isMenuOpen,
                    accessibilityNodeID: "fileDetail.pairedSwitcher",
                    action: {
                        toggleMenu()
                    }
                )
                .background(MenuAnchorProbe(handle: switcherAnchor))
                .accessibilityIdentifier("file-detail-paired-switcher-trigger")
            }
        )
        .onDisappear {
            isMenuOpen = false
        }
        .workbenchPopover(
            isPresented: $isMenuOpen,
            menuGate: menuGate,
            configuration: {
                WorkbenchPopoverConfiguration(
                    anchor: .handle(switcherAnchor),
                    kind: .excerptDestinationMenu,
                    gap: WorkbenchControlMetrics.redesignSpacing1,
                    boundary: .belowAnchor(bottomInset: WorkbenchControlMetrics.redesignSpacing4),
                    shrinksToFit: true,
                    selectablePositions: Array(session.pairedItems.indices),
                    telemetry: (menuID: "file_detail_paired_switcher_menu", trigger: "dropdown_button"),
                    onActivate: { position in
                        selectPairedItem(at: position)
                    }
                )
            },
            content: { layout, highlight, dismiss in
                FileDetailPairedSwitcherMenuPopover(
                    items: session.pairedItems,
                    width: layout.anchorWidth > 0
                        ? layout.anchorWidth
                        : max(
                            1,
                            min(WorkbenchControlMetrics.redesignDialogWidthXLarge, availableSize.width)
                                - 2 * WorkbenchControlMetrics.redesignDialogInset
                        ),
                    maximumHeight: layout.maximumHeight,
                    highlight: highlight,
                    onSelect: { index in
                        dismiss()
                        selectPairedItem(at: index)
                    }
                )
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
        .onChange(of: session.selectedIndex) { _ in
            scrollController.scrollToTop()
        }
    }

    private func toggleMenu() {
        if isMenuOpen {
            isMenuOpen = false
        } else {
            workbenchAccessibility?.clearMainFocus(keepTextInputFocus: false)
            isMenuOpen = true
        }
    }

    private func selectPairedItem(at index: Int) {
        let startedAt = ProcessInfo.processInfo.systemUptime
        session.selectItem(at: index)
        DebugInteractionLatencyProbe.recordDialogInternalTransition(
            dialogID: "file_detail",
            action: "switch_paired_item",
            startedAt: startedAt,
            itemCount: session.pairedItems.count
        )
    }

    // MARK: - Folder Content

    @ViewBuilder
    private func folderContent(_ info: FileDetailFolderInfo) -> some View {
        SettingsGroup(title: L("file_detail.section.folder_info")) {
            FileDetailRow(
                label: L("file_detail.path"),
                value: RemoteAddressParser.decodedDisplayAddress(info.path)
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.folder_count"),
                value: "\(info.folderCount)"
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.video_count"),
                value: "\(info.videoCount)"
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.subtitle_count"),
                value: "\(info.subtitleCount)"
            )
        }

        SettingsGroup(title: L("file_detail.section.index_info")) {
            FileDetailRow(
                label: L("file_detail.added"),
                value: MediaDetailFormatter.dateText(info.addedAt)
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.updated"),
                value: MediaDetailFormatter.dateText(info.updatedAt)
            )
        }
    }

    // MARK: - Video Content

    @ViewBuilder
    private func videoContent(_ info: FileDetailVideoInfo) -> some View {
        let locale = AppLocalization.locale
        SettingsGroup(title: L("file_detail.video")) {
            FileDetailRow(
                label: L("file_detail.resolution"),
                value: MediaDetailFormatter.resolutionText(width: info.videoWidth, height: info.videoHeight)
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.frame_rate"),
                value: MediaDetailFormatter.frameRateText(info.frameRate)
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.codec"),
                value: MediaDetailFormatter.codecText(info.videoCodec)
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.bit_depth"),
                value: MediaDetailFormatter.bitDepthText(info.videoBitDepth)
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.pixel_format"),
                value: MediaDetailFormatter.pixelFormatText(info.videoPixelFormat)
            )
            ForEach(
                Array(MediaDetailFormatter.hdrProperties(for: info.hdrMetadata, locale: locale).enumerated()),
                id: \.offset
            ) { _, item in
                SettingsRowDivider()
                FileDetailRow(label: L(item.labelKey), value: item.value)
            }
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.duration"),
                value: MediaDetailFormatter.durationText(info.duration)
            )
        }

        let validAudioTracks = info.audioTracks
            .map { MediaDetailFormatter.audioTrackProperties(for: $0, locale: locale) }
            .filter { !$0.isEmpty }
        ForEach(Array(validAudioTracks.enumerated()), id: \.offset) { index, items in
            SettingsGroup(title: "\(L("file_detail.audio")) #\(index + 1)") {
                ForEach(Array(items.enumerated()), id: \.offset) { itemIndex, item in
                    if itemIndex > 0 {
                        SettingsRowDivider()
                    }
                    FileDetailRow(label: L(item.labelKey), value: item.value)
                }
            }
        }

        SettingsGroup(title: L("file_detail.subtitles")) {
            WorkbenchDetailIndexedRows(
                values: info.subtitles.map { URL.fromMediaPath($0.subtitlePath).lastPathComponent }
            )
        }

        fileDetailsSection(
            path: info.path,
            fileSize: info.fileSize,
            bitrate: MediaDetailFormatter.bitrateText(fileSize: info.fileSize, duration: info.duration),
            containerFormat: info.containerFormat,
            modifiedAt: info.modifiedAt
        )
    }

    // MARK: - Subtitle Content

    @ViewBuilder
    private func subtitleContent(_ info: FileDetailSubtitleInfo) -> some View {
        SettingsGroup(title: L("file_detail.subtitle_specs")) {
            FileDetailRow(label: L("file_detail.encoding"), value: info.encoding)
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.raw_lines"),
                value: "\(info.rawCueCount)"
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.valid_lines"),
                value: "\(info.cueCount)"
            )
        }

        SettingsGroup(title: L("file_detail.associated_video")) {
            let videoNames: [String] = {
                guard let videoPath = info.associatedVideoPath, !videoPath.isEmpty else { return [] }
                return [URL.fromMediaPath(videoPath).lastPathComponent]
            }()
            WorkbenchDetailIndexedRows(values: videoNames)
        }

        fileDetailsSection(
            path: info.path,
            fileSize: info.fileSize,
            modifiedAt: info.modifiedAt
        )
    }

    // MARK: - File Details Common Section

    private func fileDetailsSection(
        path: String,
        fileSize: Int64,
        bitrate: String? = nil,
        containerFormat: String? = nil,
        modifiedAt: Date?
    ) -> some View {
        SettingsGroup(title: L("file_detail.file_details")) {
            FileDetailRow(label: L("file_detail.file_size"), value: MediaDetailFormatter.fileSizeText(fileSize))
            if let bitrate {
                SettingsRowDivider()
                FileDetailRow(label: L("file_detail.bitrate"), value: bitrate)
            }
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.format"),
                value: MediaDetailFormatter.fileFormatText(path: path, containerFormat: containerFormat)
            )
            SettingsRowDivider()
            FileDetailRow(
                label: L("file_detail.path"),
                value: RemoteAddressParser.decodedDisplayAddress(path)
            )
            SettingsRowDivider()
            FileDetailRow(label: L("file_detail.modified"), value: MediaDetailFormatter.dateText(modifiedAt))
        }
    }
}

struct FileDetailPairedSwitcherTrigger: View {
    let icon: AppIcon
    let title: String
    let isOpen: Bool
    var accessibilityNodeID: String? = nil
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                WorkbenchCardIcon(
                    icon: icon,
                    size: WorkbenchControlMetrics.redesignDetailFileIconContainerSize
                )

                Text(title)
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeBody,
                        weight: WorkbenchControlMetrics.redesignFontWeightControl
                    ))
                    .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: 2 * WorkbenchControlMetrics.redesignDetailFileTitleLineHeight,
                        alignment: .leading
                    )

                AppIconImage(
                    .caretDown,
                    size: WorkbenchControlMetrics.redesignCardChevronSize
                )
                .foregroundStyle(WorkbenchRedesignColors.textSecondary)
                .frame(
                    width: WorkbenchControlMetrics.redesignCardChevronSize,
                    height: WorkbenchControlMetrics.redesignCardChevronSize
                )
            }
            .padding(.vertical, WorkbenchControlMetrics.redesignSpacing3)
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
                    style: .continuous
                )
                .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
                    style: .continuous
                )
                .strokeBorder(
                    borderColor,
                    lineWidth: WorkbenchControlMetrics.redesignControlBorderWidth
                )
            )
            .workbenchControlAccessibility(
                nodeID: accessibilityNodeID,
                cornerRadius: WorkbenchControlMetrics.redesignSettingsGroupRadius,
                onActivate: {
                    action()
                    return true
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
        .focusable(false)
        .onPointerHover { isHovered = $0 }
    }

    static func resolvedBackgroundColor(isPressed: Bool, isOpen: Bool, isHovered: Bool) -> Color {
        if isPressed {
            return WorkbenchRedesignColors.bgPressed
        }
        if isOpen || isHovered {
            return WorkbenchRedesignColors.bgHover
        }
        return WorkbenchRedesignColors.tableBg
    }

    static func resolvedBorderColor(isPressed: Bool, isOpen: Bool, isHovered: Bool) -> Color {
        if isPressed || isOpen || isHovered {
            return WorkbenchRedesignColors.borderControlHover
        }
        return WorkbenchRedesignColors.borderControl
    }

    private var backgroundColor: Color {
        Self.resolvedBackgroundColor(isPressed: isPressed, isOpen: isOpen, isHovered: isHovered)
    }

    private var borderColor: Color {
        Self.resolvedBorderColor(isPressed: isPressed, isOpen: isOpen, isHovered: isHovered)
    }
}

struct FileDetailPairedSwitcherMenuPopover: View {
    let items: [FileDetailPairedItem]
    let width: CGFloat
    let maximumHeight: CGFloat
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (Int) -> Void

    var body: some View {
        WorkbenchPopoverPanel(
            maximumHeight: maximumHeight,
            fixedWidth: width,
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { position, item in
                    FileDetailPairedMenuItemRow(
                        title: item.name,
                        icon: item.isVideo ? .video : .subtitles,
                        isHighlighted: highlight.isSelected(position),
                        isRowHovered: highlight.isHovered(position),
                        isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                        action: {
                            onSelect(position)
                        },
                        onHoverChange: { isHovered in
                            highlight.noteHover(isHovered, at: position)
                        }
                    )
                    .workbenchMenuRow(position)
                }
            }
        }
    }
}

struct FileDetailPairedMenuItemRow: View {
    let title: String
    let icon: AppIcon
    var isHighlighted = false
    var isRowHovered = false
    var isAccessibilityFocused = false
    let action: () -> Void
    var onHoverChange: ((Bool) -> Void)?

    private static let iconFirstLineTopOffset: CGFloat = max(
        0,
        (WorkbenchControlMetrics.redesignDetailFileTitleLineHeight
            - WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS) / 2
    )

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing2) {
                AppIconImage(
                    icon,
                    size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                )
                .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                .frame(
                    width: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS,
                    height: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                )
                .padding(.top, Self.iconFirstLineTopOffset)

                Text(title)
                    .font(.system(
                        size: WorkbenchControlMetrics.redesignFontSizeControl,
                        weight: .regular
                    ))
                    .foregroundStyle(WorkbenchRedesignColors.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, WorkbenchControlMetrics.redesignMenuItemHorizontalPadding)
            .padding(.vertical, WorkbenchControlMetrics.redesignSettingsRowVerticalPadding)
            .frame(
                maxWidth: .infinity,
                minHeight: WorkbenchControlMetrics.redesignMenuItemHeight,
                alignment: .topLeading
            )
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius,
                    style: .continuous
                )
                .fill(isHighlighted || isRowHovered ? WorkbenchRedesignColors.bgHover : Color.clear)
            )
            .overlay(
                Group {
                    if isAccessibilityFocused {
                        RoundedRectangle(
                            cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius
                                + WorkbenchControlMetrics.redesignFocusRingPathExpansion,
                            style: .continuous
                        )
                        .stroke(
                            WorkbenchRedesignColors.focusRing,
                            lineWidth: WorkbenchControlMetrics.redesignFocusRingWidth
                        )
                        .padding(-WorkbenchControlMetrics.redesignFocusRingPathExpansion)
                        .allowsHitTesting(false)
                    }
                }
            )
            .contentShape(Rectangle())
            .onPointerHover(ignoresLayerFreeze: true) { inside in
                onHoverChange?(inside)
            }
        }
        .buttonStyle(StaticButtonStyle())
        .focusable(false)
    }
}
