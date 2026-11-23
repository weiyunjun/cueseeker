import SwiftUI

/// Standard `68px` dual-line baseline-locked row card used by File Cards
/// (`L-04.6`) and Task Cards (`L-06.10`). Locks the leading `36x36` icon and
/// trailing `+2px` `dots-three` control to the baseline position so multi-line
/// text or line-3 progress/error content only expands the bottom edge.
struct WorkbenchBaselineRowCard<Content: View>: View {
    let icon: AppIcon
    var showsCardChrome: Bool = true
    var showsChevron: Bool = false
    let isCardMenuOpen: Bool
    let isButtonMenuOpen: Bool
    var isRightClickEnabled: Bool = true
    var cardAccessibilityNodeID: String? = nil
    var moreAccessibilityNodeID: String? = nil
    var onTap: (() -> Void)? = nil
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.interfaceLayers) private var interfaceLayers
    @Environment(\.interfaceLayerContext) private var layerContext
    @State private var moreMenuAnchor = MenuAnchorHandle()
    @State private var isHovered = false
    @State private var isPressed = false

    private var rowCornerRadius: CGFloat {
        showsCardChrome ? WorkbenchControlMetrics.redesignCornerRadius : 0
    }

    private var cardBackgroundColor: Color {
        if onTap != nil && isPressed {
            return WorkbenchRedesignColors.fileFolderCardBgPressed
        }
        if isHovered || isCardMenuOpen {
            return WorkbenchRedesignColors.rowHover
        }
        return showsCardChrome ? WorkbenchRedesignColors.tableBg : Color.clear
    }

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: rowCornerRadius,
            style: .continuous
        )
        let allowsBodyHitTesting = (onTap == nil)

        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchCardIcon(icon: icon)
                .allowsHitTesting(false)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(allowsBodyHitTesting)

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing2) {
                WorkbenchIconButton(
                    icon: .dotsThree,
                    isOpen: isButtonMenuOpen,
                    surface: .rowAction,
                    isRevealed: isHovered || isCardMenuOpen,
                    suppressesHoverHighlight: isCardMenuOpen && !isButtonMenuOpen,
                    accessibilityNodeID: moreAccessibilityNodeID,
                    action: {
                        onOpenButtonMenu(moreMenuAnchor)
                    }
                )
                .background(MenuAnchorProbe(handle: moreMenuAnchor))

                if showsChevron {
                    AppIconImage(
                        .caretRight,
                        size: WorkbenchControlMetrics.redesignCardChevronSize
                    )
                    .foregroundStyle(WorkbenchRedesignColors.textMuted)
                    .frame(
                        width: WorkbenchControlMetrics.redesignCardChevronSize,
                        height: WorkbenchControlMetrics.redesignIconButtonSize
                    )
                    .allowsHitTesting(false)
                }
            }
            .padding(.top, WorkbenchControlMetrics.redesignCardTrailingIconButtonTopOffset)
        }
        .padding(WorkbenchControlMetrics.redesignSpacing4)
        .frame(
            maxWidth: .infinity,
            minHeight: WorkbenchControlMetrics.redesignCardBaselineHeight,
            alignment: .topLeading
        )
        .background {
            ZStack {
                shape.fill(cardBackgroundColor)

                if let onTap {
                    Button(action: onTap) {
                        Color.clear
                            .contentShape(shape)
                    }
                    .buttonStyle(PressableButtonStyle(isPressed: $isPressed, isHovered: $isHovered))
                    .focusable(false)
                }

                WorkbenchCardRightClickMonitor(
                    isEnabled: isRightClickEnabled,
                    interfaceLayers: interfaceLayers,
                    layer: layerContext.layer,
                    sublayer: layerContext.sublayer
                ) { windowPoint in
                    onOpenContextMenu(windowPoint)
                }
            }
        }
        .overlay(
            shape
                .strokeBorder(
                    WorkbenchRedesignColors.borderControl,
                    lineWidth: showsCardChrome ? WorkbenchControlMetrics.redesignControlBorderWidth : 0
                )
                .allowsHitTesting(false)
        )
        .workbenchControlAccessibility(
            nodeID: cardAccessibilityNodeID,
            cornerRadius: rowCornerRadius,
            onActivate: {
                guard let onTap else { return false }
                onTap()
                return true
            }
        )
        .workbenchAccessibilityRevealContainer()
        .contentShape(shape)
        .onPointerHover { isHovered = $0 }
    }
}
