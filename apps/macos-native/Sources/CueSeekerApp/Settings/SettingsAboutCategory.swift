import AppKit
import SwiftUI

/// Settings / About page: project overview, manual release update check, and repository link.
struct SettingsAboutCategory: View {
    @EnvironmentObject private var localization: AppLocalizationStore
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var isRepositoryHovered = false
    @StateObject private var repositoryHotspot = SettingsLinkHotspotBox()

    var body: some View {
        // Read localization language to force body evaluation when switching languages.
        let _ = localization.language
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing6) {
            projectInfoSection

            SettingsGroup {
                SettingsRow(L("settings.about.update.title")) {
                    HStack(spacing: WorkbenchControlMetrics.redesignSpacing3) {
                        updateStatusIndicator
                        updateActionButton
                    }
                }

                SettingsRowDivider()

                SettingsRow(L("settings.about.repository.title")) {
                    repositoryLinkHotspot
                }
            }
        }
    }

    private var projectInfoSection: some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            VStack(alignment: .center, spacing: 0) {
                Image(nsImage: settingsStore.aboutAppIconImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(
                        width: WorkbenchControlMetrics.redesignAboutAppIconSize,
                        height: WorkbenchControlMetrics.redesignAboutAppIconSize
                    )
                    .accessibilityHidden(true)

                Color.clear
                    .frame(height: WorkbenchControlMetrics.redesignSpacing3)

                WorkbenchSelectableText(
                    L("app.name"),
                    fontSize: WorkbenchControlMetrics.redesignFontSizePageTitle,
                    weight: WorkbenchControlMetrics.redesignFontWeightPageTitle,
                    color: WorkbenchRedesignColors.textPrimary,
                    lineLimit: 1,
                    alignment: .center
                )
                .fixedSize(horizontal: true, vertical: true)

                Color.clear
                    .frame(height: WorkbenchControlMetrics.redesignSpacing1)

                WorkbenchSelectableText(
                    L("settings.about.version", settingsStore.appShortVersion),
                    fontSize: WorkbenchControlMetrics.redesignFontSizeCaption,
                    weight: .regular,
                    color: WorkbenchRedesignColors.textMuted,
                    lineLimit: 1,
                    alignment: .center
                )
                .fixedSize(horizontal: true, vertical: true)
            }
            .frame(maxWidth: .infinity)

            WorkbenchSelectableText(
                L("settings.about.description"),
                fontSize: WorkbenchControlMetrics.redesignFontSizeBody,
                weight: .regular,
                color: WorkbenchRedesignColors.textSecondary,
                lineLimit: nil,
                lineHeight: WorkbenchControlMetrics.redesignLineHeightCoverSummaryDescription,
                alignment: .leading
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, WorkbenchControlMetrics.redesignSpacing4)
        }
        .padding(.top, WorkbenchControlMetrics.redesignSpacing4)
    }

    @ViewBuilder
    private var updateStatusIndicator: some View {
        switch settingsStore.releaseUpdateState {
        case .idle, .checking:
            EmptyView()
        case .upToDate:
            WorkbenchStatusIndicator(
                L("settings.about.update.up_to_date"),
                icon: .checkCircle,
                textColor: WorkbenchRedesignColors.textSecondary,
                iconColor: WorkbenchRedesignColors.textSecondary
            )
        case .available(let version, _):
            WorkbenchStatusIndicator(
                L("settings.about.update.available", version),
                icon: nil,
                textColor: WorkbenchRedesignColors.textActive
            )
        case .failed:
            WorkbenchStatusIndicator(
                L("settings.about.update.failed"),
                icon: .warning,
                textColor: WorkbenchRedesignColors.dangerText,
                iconColor: WorkbenchRedesignColors.dangerText
            )
        }
    }

    private var updateActionButton: some View {
        let title: String
        let icon: AppIcon?
        let showsSpinner: Bool
        let isPrimary: Bool
        let isDisabled: Bool
        let action: () -> Void

        switch settingsStore.releaseUpdateState {
        case .idle, .upToDate, .failed:
            title = L("settings.about.update.check")
            icon = .arrowClockwise
            showsSpinner = false
            isPrimary = false
            isDisabled = false
            action = { settingsStore.checkForUpdates() }
        case .checking:
            title = L("settings.about.update.checking")
            icon = nil
            showsSpinner = true
            isPrimary = false
            isDisabled = true
            action = {}
        case .available(let version, let releaseURL):
            title = L("settings.about.update.download", version)
            icon = .linkSimple
            showsSpinner = false
            isPrimary = true
            isDisabled = false
            action = { NSWorkspace.shared.open(releaseURL) }
        }

        return WorkbenchButton(
            title: title,
            icon: icon,
            showsSpinner: showsSpinner,
            variant: isPrimary ? .primary : .neutral,
            accessibilityNodeID: AccessibilityNodeID.settingsAboutUpdateAction,
            action: action
        )
        .disabled(isDisabled)
    }

    private var repositoryLinkHotspot: some View {
        HStack(spacing: 0) {
            WorkbenchSelectableText(
                L("settings.about.repository.link"),
                fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                weight: WorkbenchControlMetrics.redesignFontWeightControl,
                color: WorkbenchRedesignColors.textSecondary,
                lineLimit: 1,
                preferredPointerShape: isRepositoryHovered ? .grab : .arrow,
                showsUnderline: isRepositoryHovered,
                onTap: {
                    settingsStore.openGitHubRepository()
                },
                tapContainsWindowPoint: { windowPoint in
                    repositoryHotspot.containsWindowPoint(windowPoint)
                }
            )
            .fixedSize(horizontal: true, vertical: true)

            HStack(spacing: 0) {
                Color.clear
                    .frame(
                        width: WorkbenchControlMetrics.redesignSpacing2,
                        height: WorkbenchControlMetrics.redesignButtonIconSize
                    )

                AppIconImage(
                    .linkSimple,
                    size: WorkbenchControlMetrics.redesignButtonIconSize
                )
                .foregroundStyle(WorkbenchRedesignColors.textSecondary)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .overlay(
                SettingsPointerCursorArea(
                    pointerShape: isRepositoryHovered ? .grab : .arrow,
                    hotspotContainsWindowPoint: { windowPoint in
                        repositoryHotspot.containsWindowPoint(windowPoint)
                    },
                    onTap: {
                        settingsStore.openGitHubRepository()
                    }
                )
            )
            .cueSeekerInteractiveControl()
        }
        .background(SettingsLinkHotspotAnchor(box: repositoryHotspot))
        .contentShape(Rectangle())
        .onPointerHover(showsHand: true) { isHovered in
            isRepositoryHovered = isHovered
        }
        .onDisappear {
            isRepositoryHovered = false
        }
        .accessibilityLabel(L("settings.about.repository.link"))
        .accessibilityAddTraits(.isLink)
        .workbenchAccessibilityNode(
            id: "settings.about.repositoryLink",
            cornerRadius: WorkbenchControlMetrics.redesignFieldRadius,
            onActivate: {
                settingsStore.openGitHubRepository()
                return true
            }
        )
    }
}

@MainActor
private final class SettingsLinkHotspotBox: ObservableObject {
    weak var anchorView: NSView?

    func containsWindowPoint(_ windowPoint: CGPoint) -> Bool {
        guard let anchorView,
              anchorView.window != nil,
              !anchorView.isHiddenOrHasHiddenAncestor
        else {
            return false
        }
        let visibleBounds = anchorView.bounds.intersection(anchorView.visibleRect)
        guard !visibleBounds.isEmpty else {
            return false
        }
        return anchorView.convert(visibleBounds, to: nil).standardized.contains(windowPoint)
    }
}

private struct SettingsLinkHotspotAnchor: NSViewRepresentable {
    let box: SettingsLinkHotspotBox

    func makeNSView(context: Context) -> SettingsLinkHotspotProbeView {
        let view = SettingsLinkHotspotProbeView()
        box.anchorView = view
        return view
    }

    func updateNSView(_ nsView: SettingsLinkHotspotProbeView, context: Context) {
        box.anchorView = nsView
    }
}

private final class SettingsLinkHotspotProbeView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Cursor-rect and non-drag click surface for the non-text segment of the link hotspot inside the Settings window.
private struct SettingsPointerCursorArea: NSViewRepresentable {
    let pointerShape: PointerShape
    let hotspotContainsWindowPoint: ((CGPoint) -> Bool)?
    let onTap: () -> Void

    func makeNSView(context: Context) -> SettingsPointerCursorAreaNSView {
        let view = SettingsPointerCursorAreaNSView()
        view.pointerShape = pointerShape
        view.hotspotContainsWindowPoint = hotspotContainsWindowPoint
        view.onTap = onTap
        return view
    }

    func updateNSView(_ nsView: SettingsPointerCursorAreaNSView, context: Context) {
        nsView.pointerShape = pointerShape
        nsView.hotspotContainsWindowPoint = hotspotContainsWindowPoint
        nsView.onTap = onTap
    }
}

@MainActor
private final class SettingsPointerCursorAreaNSView: NSView, PointerShapeProviding {
    var pointerShape: PointerShape = .arrow
    var hotspotContainsWindowPoint: ((CGPoint) -> Bool)?
    var onTap: (() -> Void)?
    private var isTrackingPress = false

    override var isFlipped: Bool { true }

    func pointerShape(atWindowPoint point: CGPoint) -> PointerShape {
        let localPoint = convert(point, from: nil)
        let isInside = hotspotContainsWindowPoint?(point) ?? bounds.contains(localPoint)
        return isInside ? pointerShape : .arrow
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: AppPointerShape.rectCursor(for: window))
    }

    override func cursorUpdate(with event: NSEvent) {
        AppPointerShape.restate(in: window)
    }

    override func mouseDown(with event: NSEvent) {
        isTrackingPress = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingPress else {
            super.mouseDragged(with: event)
            return
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isTrackingPress else {
            super.mouseUp(with: event)
            return
        }
        isTrackingPress = false
        let windowPoint = event.locationInWindow
        let localPoint = convert(windowPoint, from: nil)
        if hotspotContainsWindowPoint?(windowPoint) ?? bounds.contains(localPoint) {
            onTap?()
        }
    }
}
