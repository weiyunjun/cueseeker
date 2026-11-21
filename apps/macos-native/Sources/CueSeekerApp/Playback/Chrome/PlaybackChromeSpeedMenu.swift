import AppKit
import SwiftUI

struct PlaybackChromeSpeedMenu: View {
    let selectedSpeed: Double
    var maximumHeight: CGFloat = MenuMetrics.maximumHeight
    var suppressesInteraction = false
    @ObservedObject var highlight: MenuHighlightModel
    let onSelect: (Double) -> Void

    private var checkedPosition: Int? {
        PlaybackViewModel.speedPresets.firstIndex { abs(selectedSpeed - $0) < 0.01 }
    }

    var body: some View {
        WorkbenchPopoverPanel(
            surface: .playerChrome,
            maximumHeight: maximumHeight,
            checkedPosition: checkedPosition,
            highlight: highlight
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(
                    Array(PlaybackViewModel.speedPresets.enumerated()),
                    id: \.element
                ) { position, speed in
                    Button {
                        guard !suppressesInteraction else {
                            return
                        }
                        DebugInteractionLatencyProbe.measureMenuItemAction(
                            menuID: "player_speed_menu",
                            item: PlaybackViewModel.formatSpeed(speed)
                        ) {
                            onSelect(speed)
                        }
                    } label: {
                        HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                            AppIconImage(
                                .check,
                                size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                            )
                            .opacity(abs(selectedSpeed - speed) < 0.01 ? 1 : 0)
                            .frame(
                                width: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS,
                                height: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                            )

                            Text(PlaybackViewModel.formatSpeed(speed))
                                .font(.system(
                                    size: WorkbenchControlMetrics.redesignFontSizeControl,
                                    weight: .medium
                                ))
                                .monospacedDigit()

                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(PlaybackTheme.textPrimary)
                        .padding(.horizontal, WorkbenchControlMetrics.redesignMenuItemHorizontalPadding)
                        .frame(maxWidth: .infinity)
                        .frame(height: WorkbenchControlMetrics.redesignMenuItemHeight)
                        .contentShape(
                            RoundedRectangle(
                                cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius,
                                style: .continuous
                            )
                        )
                    }
                    .buttonStyle(
                        PlaybackChromeMenuButtonStyle(
                            isHighlighted: highlight.isSelected(position),
                            isHovered: highlight.isHovered(position),
                            isAccessibilityFocused: highlight.isAccessibilityFocused(position),
                            suppressesInteraction: suppressesInteraction,
                            onHoverChange: { isHovered in
                                highlight.noteHover(isHovered, at: position)
                            }
                        )
                    )
                    .focusable(false)
                    .workbenchMenuRow(position)
                }
            }
        }
    }
}

struct PlaybackChromeMenuButtonStyle: ButtonStyle {
    let isHighlighted: Bool
    var isHovered: Bool = false
    var isAccessibilityFocused: Bool = false
    let suppressesInteraction: Bool
    let onHoverChange: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(
                    cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius,
                    style: .continuous
                )
                .fill(backgroundColor)
            )
            .cueSeekerInteractiveControl()
            .overlay(
                Group {
                    if isAccessibilityFocused {
                        RoundedRectangle(
                            cornerRadius: WorkbenchControlMetrics.redesignMenuItemRadius
                                + WorkbenchControlMetrics.redesignFocusRingPathExpansion,
                            style: .continuous
                        )
                        .stroke(
                            PlaybackTheme.focusRing,
                            lineWidth: WorkbenchControlMetrics.redesignFocusRingWidth
                        )
                        .padding(-WorkbenchControlMetrics.redesignFocusRingPathExpansion)
                        .allowsHitTesting(false)
                    }
                }
            )
            .onPointerHover(ignoresLayerFreeze: true) { isHovered in
                onHoverChange(suppressesInteraction ? false : isHovered)
            }
            .onChange(of: suppressesInteraction) { isSuppressed in
                if isSuppressed {
                    onHoverChange(false)
                }
            }
    }

    private var backgroundColor: Color {
        guard !suppressesInteraction else {
            return .clear
        }
        if isHighlighted || isHovered {
            return PlaybackTheme.menuItemHoverBackground
        }
        return .clear
    }
}
