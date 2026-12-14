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

    private var rowCornerRadius: CGFloat {
        showsCardChrome ? WorkbenchControlMetrics.redesignCornerRadius : 0
    }

    var body: some View {
        HStack(alignment: .top, spacing: WorkbenchControlMetrics.redesignSpacing4) {
            WorkbenchCardIcon(icon: icon)
                .allowsHitTesting(false)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.workbenchInsideClickableRowCard, onTap != nil)

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: WorkbenchControlMetrics.redesignSpacing2) {
                Color.clear
                    .frame(
                        width: WorkbenchControlMetrics.redesignIconButtonSize,
                        height: WorkbenchControlMetrics.redesignIconButtonSize
                    )
                    .allowsHitTesting(false)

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
        .contentShape(Rectangle())
        .modifier(WorkbenchCardInteractionSurfaceModifier(spec: WorkbenchCardSurfaceSpec(
            chromeKind: .row(showsCardChrome: showsCardChrome, showsChevron: showsChevron, isCardMenuOpen: isCardMenuOpen, isButtonMenuOpen: isButtonMenuOpen),
            tracksDragRegion: false, showsHand: onTap != nil,
            focusRingCornerRadius: rowCornerRadius, showsFocusRingOverlay: showsFocusRingOverlay,
            accessibilityNodeID: cardAccessibilityNodeID, moreAccessibilityNodeID: moreAccessibilityNodeID,
            isAccessibilityEnabled: true, rightClickEnabled: isRightClickEnabled,
            onRightClick: onOpenContextMenu, onCardTap: onTap, moreMenuAnchor: moreMenuAnchor,
            onOpenMoreMenu: { onOpenButtonMenu(moreMenuAnchor) },
            onAccessibilityActivate: { guard let onTap else { return false }; onTap(); return true },
            onAccessibilityActivateMoreMenu: { onOpenButtonMenu(moreMenuAnchor) }
        )))
    }
}
