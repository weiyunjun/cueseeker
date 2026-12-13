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
    var showsFocusRingOverlay: Bool = true
    var onTap: (() -> Void)? = nil
    let onOpenButtonMenu: (MenuAnchorHandle) -> Void
    let onOpenContextMenu: (CGPoint) -> Void
    @ViewBuilder let content: () -> Content

    @State private var moreMenuAnchor = MenuAnchorHandle()
    @State private var isHovered = false
    @State private var isMoreButtonHovered = false
    @State private var isCardFocused = false

    private var rowCornerRadius: CGFloat {
        showsCardChrome ? WorkbenchControlMetrics.redesignCornerRadius : 0
    }

    private var cardBackgroundColor: Color {
        if isHovered || isCardMenuOpen {
            return WorkbenchRedesignColors.rowHover
        }
        return showsCardChrome ? WorkbenchRedesignColors.tableBg : Color.clear
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: rowCornerRadius, style: .continuous)
        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchCardIcon(icon: icon)
                .allowsHitTesting(false)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.workbenchInsideClickableRowCard, onTap != nil)

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing2) {
                WorkbenchIconButton(
                    icon: .dotsThree,
                    isOpen: isButtonMenuOpen,
                    surface: .rowAction,
                    isRevealed: isHovered || isCardMenuOpen,
                    suppressesHoverHighlight: isCardMenuOpen && !isButtonMenuOpen,
                    accessibilityNodeID: moreAccessibilityNodeID,
                    onHoverChange: { isMoreButtonHovered = $0 },
                    action: { onOpenButtonMenu(moreMenuAnchor) }
                )
                .background(MenuAnchorProbe(handle: moreMenuAnchor))

                if showsChevron {
                    AppIconImage(.caretRight, size: WorkbenchControlMetrics.redesignCardChevronSize)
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
        .background(shape.fill(cardBackgroundColor))
        .overlay(
            shape
                .strokeBorder(
                    WorkbenchRedesignColors.borderControl,
                    lineWidth: (showsCardChrome && !isCardFocused)
                        ? WorkbenchControlMetrics.redesignControlBorderWidth
                        : 0
                )
                .allowsHitTesting(false)
        )
        .contentShape(shape)
        .workbenchCardInteractionSurface(
            tracksDragRegion: false,
            showsHand: onTap != nil && !isMoreButtonHovered,
            keepsHoverDuringTextDrag: onTap != nil,
            focusRingCornerRadius: rowCornerRadius,
            focusRingStyle: .inner,
            showsFocusRingOverlay: showsFocusRingOverlay,
            accessibilityNodeID: cardAccessibilityNodeID,
            isAccessibilityEnabled: true,
            onHoverChange: { isHovered = $0 },
            onAccessibilityFocusChange: { isCardFocused = $0 },
            rightClickEnabled: isRightClickEnabled,
            onRightClick: onOpenContextMenu,
            onCardTap: onTap,
            excludedTapAnchor: moreMenuAnchor,
            onAccessibilityActivate: {
                guard let onTap else { return false }
                onTap()
                return true
            }
        )
    }
}
