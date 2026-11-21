import CoreGraphics

/// Where a menu sits relative to the thing it hangs off.
///
/// The direction is decided once, when the menu opens, and is never revisited.
/// A caller keeps the offset this returns and travels with its anchor, so a list
/// scrolling under an open menu carries the menu along instead of flipping it to
/// the other side halfway through the scroll.
///
/// Every menu surface in the App lays out top-left down, so one convention is
/// enough. Gaps and edge insets stay with the caller: each menu keeps the
/// spacing it already had.
enum MenuPlacement {
    /// The menu's frame when it opens. `anchor` is the button's rectangle, or a
    /// zero-size rectangle at the pointer for a menu opened by right-click.
    ///
    /// Both right-click (`0×0`) and button (`CGRect`) anchors share the same
    /// placement rule: spacing -> dual-axis mirror flip -> edge-clamp slide
    /// inside the container -> height shrink when `shrinksToFit` is true.
    ///
    /// Vertically: below the anchor first, above it when the menu would not fit
    /// below. When neither single side can hold the menu whole, the menu keeps
    /// its full height whenever the container's total vertical room can hold it
    /// and slides along the container edge. Only when the container's total
    /// vertical room is shorter than the menu does a scrolling menu
    /// (`shrinksToFit: true`) cut its height down to the container's room.
    ///
    /// Horizontally: aligns leading edges (`anchor.minX`) first; when that
    /// overflows `maxX`, flips to align trailing edges (`anchor.maxX`) whenever
    /// `anchor.maxX - menuSize.width >= minX`; otherwise clamps within
    /// `[minX, maxX - menuSize.width]`. When vertical edge sliding forces a
    /// button-anchored menu (`anchor.width > 0 && anchor.width < menuSize.width`)
    /// to overlap the trigger button vertically, the menu shifts horizontally to
    /// the side of the button (`gap` clearance, trying right then left) so the
    /// `Open` trigger remains uncovered.
    static func openingFrame(
        anchor: CGRect,
        menuSize: CGSize,
        in container: CGRect,
        gap: CGFloat,
        edgeInset: CGFloat = 0,
        shrinksToFit: Bool = false,
        prefersTrailingAlignment: Bool = false
    ) -> CGRect {
        let minX = container.minX + edgeInset
        let maxX = container.maxX - edgeInset
        let minY = container.minY + edgeInset
        let maxY = container.maxY - edgeInset

        let availableHeight = max(0, maxY - minY)
        let roomBelow = maxY - (anchor.maxY + gap)
        let roomAbove = (anchor.minY - gap) - minY

        let height = shrinksToFit
            ? min(menuSize.height, availableHeight)
            : menuSize.height
        var y: CGFloat
        if height <= roomBelow {
            y = anchor.maxY + gap
        } else if height <= roomAbove {
            y = anchor.minY - gap - height
        } else {
            y = anchor.maxY + gap
        }
        y = clamp(y, min: minY, max: maxY - height)

        var x = alignedHorizontalOrigin(
            anchor: anchor,
            menuWidth: menuSize.width,
            minX: minX,
            maxX: maxX,
            prefersTrailingAlignment: prefersTrailingAlignment
        )
        let overlapsButtonVertically = anchor.width > 0
            && anchor.width < menuSize.width
            && y < anchor.maxY
            && y + height > anchor.minY
        if overlapsButtonVertically {
            if prefersTrailingAlignment {
                if anchor.minX - gap - menuSize.width >= minX {
                    x = anchor.minX - gap - menuSize.width
                } else if anchor.maxX + gap + menuSize.width <= maxX {
                    x = anchor.maxX + gap
                }
            } else if anchor.maxX + gap + menuSize.width <= maxX {
                x = anchor.maxX + gap
            } else if anchor.minX - gap - menuSize.width >= minX {
                x = anchor.minX - gap - menuSize.width
            }
            x = clamp(x, min: minX, max: maxX - menuSize.width)
        }

        return CGRect(
            origin: CGPoint(x: x, y: y),
            size: CGSize(width: menuSize.width, height: height)
        )
    }

    struct DropdownVerticalPlacement: Equatable {
        let opensBelow: Bool
        let maximumHeight: CGFloat
    }

    /// Resolves vertical direction and available-height cap for button-triggered
    /// dropdown menus (`DROPDOWN_COLLISION_AVOIDANCE` + `--available-height`):
    /// prefers below, flips above only when below cannot fit while above can,
    /// and otherwise picks the taller vertical side and shrinks `maximumHeight`
    /// to that side's available room without covering the trigger or shifting
    /// horizontally to its sides.
    static func dropdownVerticalPlacement(
        anchor: CGRect,
        wantedHeight: CGFloat,
        in container: CGRect,
        gap: CGFloat,
        edgeInset: CGFloat = WorkbenchControlMetrics.redesignSpacing2,
        maximumHeight: CGFloat
    ) -> DropdownVerticalPlacement {
        let minY = container.minY + edgeInset
        let maxY = container.maxY - edgeInset
        let roomBelow = max(0, maxY - (anchor.maxY + gap))
        let roomAbove = max(0, (anchor.minY - gap) - minY)

        if wantedHeight <= roomBelow {
            return DropdownVerticalPlacement(opensBelow: true, maximumHeight: maximumHeight)
        }
        if wantedHeight <= roomAbove {
            return DropdownVerticalPlacement(opensBelow: false, maximumHeight: maximumHeight)
        }
        let opensBelow = roomBelow >= roomAbove
        let chosenRoom = opensBelow ? roomBelow : roomAbove
        return DropdownVerticalPlacement(
            opensBelow: opensBelow,
            maximumHeight: min(maximumHeight, chosenRoom)
        )
    }

    /// Computes the opening frame of a button-triggered dropdown strictly below
    /// or above `anchor` within `container` inset by `edgeInset`.
    static func dropdownFrame(
        anchor: CGRect,
        menuSize: CGSize,
        in container: CGRect,
        gap: CGFloat,
        edgeInset: CGFloat = WorkbenchControlMetrics.redesignSpacing2,
        prefersTrailingAlignment: Bool = false,
        placement: DropdownVerticalPlacement? = nil
    ) -> CGRect {
        let resolvedPlacement = placement ?? dropdownVerticalPlacement(
            anchor: anchor,
            wantedHeight: menuSize.height,
            in: container,
            gap: gap,
            edgeInset: edgeInset,
            maximumHeight: menuSize.height
        )
        let minX = container.minX + edgeInset
        let maxX = container.maxX - edgeInset
        let minY = container.minY + edgeInset
        let maxY = container.maxY - edgeInset
        let sideRoom = resolvedPlacement.opensBelow
            ? max(0, maxY - (anchor.maxY + gap))
            : max(0, (anchor.minY - gap) - minY)
        let height = min(menuSize.height, sideRoom)
        let y = resolvedPlacement.opensBelow
            ? (anchor.maxY + gap)
            : (anchor.minY - gap - height)
        let x = alignedHorizontalOrigin(
            anchor: anchor,
            menuWidth: menuSize.width,
            minX: minX,
            maxX: maxX,
            prefersTrailingAlignment: prefersTrailingAlignment
        )
        return CGRect(
            origin: CGPoint(x: x, y: y),
            size: CGSize(width: menuSize.width, height: height)
        )
    }

    private static func alignedHorizontalOrigin(
        anchor: CGRect,
        menuWidth: CGFloat,
        minX: CGFloat,
        maxX: CGFloat,
        prefersTrailingAlignment: Bool
    ) -> CGFloat {
        var x = prefersTrailingAlignment
            ? anchor.maxX - menuWidth
            : anchor.minX
        if prefersTrailingAlignment {
            if x < minX, anchor.minX + menuWidth <= maxX {
                x = anchor.minX
            }
        } else if x + menuWidth > maxX, anchor.maxX - menuWidth >= minX {
            x = anchor.maxX - menuWidth
        }
        return clamp(x, min: minX, max: maxX - menuWidth)
    }

    /// Constrains placement strictly below `anchor` with `gap` above and
    /// `bottomInset` above the container's bottom edge, so wide header
    /// switchers shrink and scroll below the trigger instead of flipping or
    /// sliding up over the trigger or dialog header.
    static func belowAnchorContainer(
        in container: CGRect,
        anchor: CGRect,
        gap: CGFloat,
        bottomInset: CGFloat = 0
    ) -> CGRect {
        let minY = anchor.maxY + gap
        let maxY = max(minY, container.maxY - bottomInset)
        return CGRect(
            x: container.minX,
            y: minY,
            width: container.width,
            height: maxY - minY
        )
    }

    /// The offset to carry: add it to the anchor's origin to keep the menu in
    /// the place `openingFrame` chose, whatever the anchor does afterwards.
    static func offset(from anchor: CGRect, to menuFrame: CGRect) -> CGSize {
        CGSize(
            width: menuFrame.minX - anchor.minX,
            height: menuFrame.minY - anchor.minY
        )
    }

    /// The menu's frame after its anchor moved. Pure translation: the side the
    /// menu opened on and its distance from the anchor both stay put.
    static func followingFrame(
        anchor: CGRect,
        offset: CGSize,
        menuSize: CGSize
    ) -> CGRect {
        CGRect(
            origin: CGPoint(
                x: anchor.minX + offset.width,
                y: anchor.minY + offset.height
            ),
            size: menuSize
        )
    }

    private static func clamp(
        _ value: CGFloat,
        min lower: CGFloat,
        max upper: CGFloat
    ) -> CGFloat {
        guard upper > lower else {
            return lower
        }
        return Swift.min(Swift.max(lower, value), upper)
    }
}
