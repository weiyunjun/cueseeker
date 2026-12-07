import AppKit
import SwiftUI

// Custom video-page top bar: the return button after the native window
// controls, which `AppWindowControls` places at the leading edge, the centered
// video title over the topbar gradient, and the App's Task and Settings
// entries at the trailing edge. Player UI. Maps prototype v6 `.video-topbar`.
struct LiquidGlassVideoTopBar: View {
    private static let titleNSFont = NSFont.systemFont(
        ofSize: WorkbenchControlMetrics.redesignFontSizeBody,
        weight: .semibold
    )
    private static let ellipsisWidth = ceil(
        ("…" as NSString).size(withAttributes: [.font: titleNSFont]).width
    )

    let title: String
    let titleBaseName: String
    let titlePreservedSuffix: String
    let onReturn: () -> Void
    @Environment(\.isPlayerUIVisible) private var isPlayerUIVisible

    var body: some View {
        // Transparent standard-titlebar base: empty-area drag moves the window
        // and double-click performs the system AppleActionOnDoubleClick (zoom
        // or minimize).
        TitlebarBackgroundView(
            backgroundColor: Color.clear,
            allowsHitTesting: isPlayerUIVisible
        )
        .overlay {
            LinearGradient(
                colors: [
                    PlaybackTheme.topbarGradientStart,
                    PlaybackTheme.topbarGradientEnd
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .overlay {
            WorkbenchAdaptiveHeaderBar(
                leadingInset: 0,
                trailingInset: WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding,
                minimumGap: WorkbenchControlMetrics.redesignSpacing3,
                keepsCenterOnMidline: true
            ) {
                PlaybackReturnButton(
                    iconColor: PlaybackTheme.textPrimary,
                    hoverBackground: PlaybackTheme.controlHoverBackground,
                    pressedBackground: PlaybackTheme.controlPressedBackground,
                    isPlayerChrome: true,
                    accessibilityNodeID: AccessibilityNodeID.playerReturn,
                    action: onReturn
                )
                .environment(\.workbenchAccessibilityGroup, 0)
            } center: {
                titleView
            } trailing: {
                TopbarAppEntries(
                    showsCommandPanel: true,
                    iconColor: PlaybackTheme.textPrimary,
                    hoverBackground: PlaybackTheme.controlHoverBackground,
                    pressedBackground: PlaybackTheme.controlPressedBackground,
                    countBackground: PlaybackTheme.controlHoverBackground,
                    countTextColor: PlaybackTheme.textSecondary,
                    isPlayerChrome: true,
                    commandPanelNodeID: AccessibilityNodeID.playerCommandPanel,
                    taskNodeID: AccessibilityNodeID.playerTask,
                    settingsNodeID: AccessibilityNodeID.playerSettings
                )
                .environment(\.workbenchAccessibilityGroup, 1)
            }
            .environment(\.workbenchAccessibilitySection, 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .playerInteractiveRegion()
    }

    private var titleView: some View {
        Text(verbatim: title)
            .font(.system(size: WorkbenchControlMetrics.redesignFontSizeBody, weight: .semibold))
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(0)
            .overlay {
                GeometryReader { proxy in
                    let fullWidth = (title as NSString)
                        .size(withAttributes: [.font: Self.titleNSFont])
                        .width
                    let isTruncated = fullWidth > proxy.size.width + 0.5
                    let suffixWidth = titlePreservedSuffix.isEmpty
                        ? 0
                        : ceil(
                            (titlePreservedSuffix as NSString)
                                .size(withAttributes: [.font: Self.titleNSFont])
                                .width
                        )
                    let showsSuffixPreserving = isTruncated
                        && !titlePreservedSuffix.isEmpty
                        && !titleBaseName.isEmpty
                        && proxy.size.width >= suffixWidth + Self.ellipsisWidth

                    Group {
                        if showsSuffixPreserving {
                            HStack(spacing: 0) {
                                Text(verbatim: titleBaseName)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .layoutPriority(0)
                                Text(verbatim: titlePreservedSuffix)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .layoutPriority(1)
                            }
                        } else {
                            Text(verbatim: title)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .font(.system(size: WorkbenchControlMetrics.redesignFontSizeBody, weight: .semibold))
                    .foregroundStyle(PlaybackTheme.textPrimary)
                    .shadow(
                        color: PlaybackTheme.topbarTitleShadowColor,
                        radius: PlaybackTheme.topbarTitleShadowRadius,
                        y: PlaybackTheme.topbarTitleShadowYOffset
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
                    .accessibilityHidden(true)
                }
            }
            .workbenchTruncatedTextTooltip(
                scenarioID: "truncated.player.title",
                text: title,
                font: Self.titleNSFont
            )
            .allowsHitTesting(false)
    }
}
