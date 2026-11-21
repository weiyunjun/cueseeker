import CoreGraphics
import Testing
@testable import CueSeekerApp

@Suite
struct MenuPlacementTests {
    private let gap = WorkbenchControlMetrics.redesignSpacing1
    private let inset = WorkbenchControlMetrics.redesignSpacing2

    @Test
    func buttonAndCornerPointAnchorsMatchAcrossAllFourQuadrants() {
        let container = CGRect(x: 0, y: 0, width: 600, height: 560)
        let menuSize = CGSize(width: 220, height: 180)

        let topLeftButton = CGRect(x: 40, y: 40, width: 32, height: 32)
        let topRightButton = CGRect(x: 500, y: 40, width: 32, height: 32)
        let bottomLeftButton = CGRect(x: 40, y: 460, width: 32, height: 32)
        let bottomRightButton = CGRect(x: 500, y: 460, width: 32, height: 32)

        let downRightButtonFrame = MenuPlacement.openingFrame(
            anchor: topLeftButton,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        let downRightPointFrame = MenuPlacement.openingFrame(
            anchor: CGRect(x: topLeftButton.minX, y: topLeftButton.maxY, width: 0, height: 0),
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(downRightButtonFrame == CGRect(x: 40, y: 76, width: 220, height: 180))
        #expect(downRightButtonFrame == downRightPointFrame)

        let downLeftButtonFrame = MenuPlacement.openingFrame(
            anchor: topRightButton,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        let downLeftPointFrame = MenuPlacement.openingFrame(
            anchor: CGRect(x: topRightButton.maxX, y: topRightButton.maxY, width: 0, height: 0),
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(downLeftButtonFrame == CGRect(x: 312, y: 76, width: 220, height: 180))
        #expect(downLeftButtonFrame.maxX == topRightButton.maxX)
        #expect(downLeftButtonFrame == downLeftPointFrame)

        let upRightButtonFrame = MenuPlacement.openingFrame(
            anchor: bottomLeftButton,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        let upRightPointFrame = MenuPlacement.openingFrame(
            anchor: CGRect(x: bottomLeftButton.minX, y: bottomLeftButton.minY, width: 0, height: 0),
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(upRightButtonFrame == CGRect(x: 40, y: 276, width: 220, height: 180))
        #expect(upRightButtonFrame == upRightPointFrame)

        let upLeftButtonFrame = MenuPlacement.openingFrame(
            anchor: bottomRightButton,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        let upLeftPointFrame = MenuPlacement.openingFrame(
            anchor: CGRect(x: bottomRightButton.maxX, y: bottomRightButton.minY, width: 0, height: 0),
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(upLeftButtonFrame == CGRect(x: 312, y: 276, width: 220, height: 180))
        #expect(upLeftButtonFrame.maxX == bottomRightButton.maxX)
        #expect(upLeftButtonFrame == upLeftPointFrame)
    }

    @Test
    func narrowWindowRightColumnButtonAlignsToButtonInsteadOfWindowEdge() {
        let container = CGRect(x: 0, y: 0, width: 600, height: 500)
        // Rightmost cover card `...` button sits inside page + card padding + cover inset,
        // e.g. at x = 520..544, well inside container.maxX - 8 = 592.
        let buttonAnchor = CGRect(x: 520, y: 200, width: 24, height: 24)
        let menuSize = CGSize(width: 220, height: 180)

        let frame = MenuPlacement.openingFrame(
            anchor: buttonAnchor,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )

        #expect(frame.maxX == buttonAnchor.maxX)
        #expect(frame.minX == 324)
        #expect(frame.minY == 228)
    }

    @Test
    func verticalSlideAvoidsCoveringButtonOnRightOrLeftSide() {
        let container = CGRect(x: 0, y: 0, width: 800, height: 420)
        let menuSize = CGSize(width: 220, height: 380)

        let leftButton = CGRect(x: 60, y: 190, width: 32, height: 32)
        let leftButtonMenu = MenuPlacement.openingFrame(
            anchor: leftButton,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(leftButtonMenu.height == 380)
        #expect(leftButtonMenu.minY == 32)
        #expect(leftButtonMenu.maxY == 412)
        #expect(leftButtonMenu.minX == leftButton.maxX + gap)
        #expect(!leftButtonMenu.intersects(leftButton))

        let rightButton = CGRect(x: 700, y: 190, width: 32, height: 32)
        let rightButtonMenu = MenuPlacement.openingFrame(
            anchor: rightButton,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(rightButtonMenu.height == 380)
        #expect(rightButtonMenu.minY == 32)
        #expect(rightButtonMenu.maxY == 412)
        #expect(rightButtonMenu.maxX == rightButton.minX - gap)
        #expect(!rightButtonMenu.intersects(rightButton))

        // Right-click point anchor keeps standard horizontal alignment even when vertically slid.
        let pointAnchor = CGRect(x: 100, y: 200, width: 0, height: 0)
        let pointMenu = MenuPlacement.openingFrame(
            anchor: pointAnchor,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(pointMenu.minX == 100)
        #expect(pointMenu.minY == 32)
        #expect(pointMenu.maxY == 412)
    }

    @Test
    func shrinksToFitRespectsEdgeInsetAndWideAnchorDoesNotSideShift() {
        let container = CGRect(x: 0, y: 0, width: 600, height: 300)
        let menuSize = CGSize(width: 200, height: 420)
        let wideAnchor = CGRect(x: 100, y: 120, width: 220, height: 36)

        let shrunk = MenuPlacement.openingFrame(
            anchor: wideAnchor,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: true
        )
        #expect(shrunk.minY == inset)
        #expect(shrunk.height == 300 - inset * 2)
        #expect(shrunk.minX == wideAnchor.minX)

        let unshrunk = MenuPlacement.openingFrame(
            anchor: wideAnchor,
            menuSize: menuSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: false
        )
        #expect(unshrunk.height == menuSize.height)
    }

    @Test
    func submenuGeometryAppliesEdgeInsetAndPreservesDefaultZeroInset() {
        let visibleRect = CGRect(x: 0, y: 0, width: 600, height: 400)
        let parentMenuFrame = CGRect(x: 372, y: 60, width: 220, height: 280)
        let parentItemFrame = CGRect(x: 6, y: 180, width: 208, height: 32)
        let submenuSize = CGSize(width: 200, height: 420)

        let insetFrame = MenuSubmenuGeometry.frame(
            parentMenuFrame: parentMenuFrame,
            parentItemFrame: parentItemFrame,
            submenuSize: submenuSize,
            visibleRect: visibleRect,
            edgeInset: inset
        )
        // Right side overflows visibleRect.maxX - 8 (592), so it flips to the left of parentMenuFrame.
        #expect(insetFrame.maxX == parentMenuFrame.minX)
        #expect(insetFrame.minX == 172)
        #expect(insetFrame.minY == inset)
        #expect(insetFrame.height == visibleRect.height - inset * 2)
        #expect(insetFrame.maxY == visibleRect.maxY - inset)

        let defaultInsetFrame = MenuSubmenuGeometry.frame(
            parentMenuFrame: parentMenuFrame,
            parentItemFrame: parentItemFrame,
            submenuSize: submenuSize,
            visibleRect: visibleRect
        )
        #expect(defaultInsetFrame.minY == 0)
        #expect(defaultInsetFrame.height == visibleRect.height)
    }

    @Test
    func trailingAlignedPopoverOpensBelowByDefaultAndFlipsAboveNearBottomEdge() {
        let container = CGRect(x: 0, y: 0, width: 696, height: 592)
        let popoverSize = SettingsSubtitleColorPresetsPopover.panelSize

        let upperTrigger = CGRect(x: 560, y: 180, width: 52, height: 30)
        let belowFrame = MenuPlacement.openingFrame(
            anchor: upperTrigger,
            menuSize: popoverSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: false,
            prefersTrailingAlignment: true
        )
        #expect(belowFrame.size == popoverSize)
        #expect(belowFrame.maxX == upperTrigger.maxX)
        #expect(belowFrame.minY == upperTrigger.maxY + gap)

        let bottomTrigger = CGRect(x: 560, y: 500, width: 52, height: 30)
        let flippedAboveFrame = MenuPlacement.openingFrame(
            anchor: bottomTrigger,
            menuSize: popoverSize,
            in: container,
            gap: gap,
            edgeInset: inset,
            shrinksToFit: false,
            prefersTrailingAlignment: true
        )
        #expect(flippedAboveFrame.size == popoverSize)
        #expect(flippedAboveFrame.maxX == bottomTrigger.maxX)
        #expect(flippedAboveFrame.maxY == bottomTrigger.minY - gap)
        #expect(flippedAboveFrame.minY >= container.minY + inset)
        #expect(flippedAboveFrame.maxY <= container.maxY - inset)
    }

    @Test
    func belowAnchorContainerLocksBelowTriggerAndShrinksAboveBottomInset() {
        let dialogContainer = CGRect(x: 0, y: 0, width: 640, height: 520)
        let anchor = CGRect(x: 32, y: 76, width: 320, height: 32)
        let menuGap: CGFloat = 4
        let bottomInset: CGFloat = 16

        let clippedContainer = MenuPlacement.belowAnchorContainer(
            in: dialogContainer,
            anchor: anchor,
            gap: menuGap,
            bottomInset: bottomInset
        )
        #expect(clippedContainer.minY == anchor.maxY + menuGap)
        #expect(clippedContainer.maxY == dialogContainer.maxY - bottomInset)

        let tallFrame = MenuPlacement.openingFrame(
            anchor: anchor,
            menuSize: CGSize(width: 320, height: 220),
            in: clippedContainer,
            gap: menuGap,
            edgeInset: 0,
            shrinksToFit: true
        )
        #expect(tallFrame.minY == anchor.maxY + menuGap)
        #expect(tallFrame.height == 220)

        let shrunkFrame = MenuPlacement.openingFrame(
            anchor: anchor,
            menuSize: CGSize(width: 320, height: 480),
            in: clippedContainer,
            gap: menuGap,
            edgeInset: 0,
            shrinksToFit: true
        )
        let expectedMaxHeight = dialogContainer.maxY - bottomInset - (anchor.maxY + menuGap)
        #expect(shrunkFrame.minY == anchor.maxY + menuGap)
        #expect(shrunkFrame.height == expectedMaxHeight)
        #expect(shrunkFrame.maxY == dialogContainer.maxY - bottomInset)

        let ultraShortContainer = CGRect(x: 0, y: 0, width: 640, height: 118)
        let clampedContainer = MenuPlacement.belowAnchorContainer(
            in: ultraShortContainer,
            anchor: anchor,
            gap: menuGap,
            bottomInset: bottomInset
        )
        #expect(clampedContainer.minY == anchor.maxY + menuGap)
        #expect(clampedContainer.height == 0)

        let clampedFrame = MenuPlacement.openingFrame(
            anchor: anchor,
            menuSize: CGSize(width: 320, height: 220),
            in: clampedContainer,
            gap: menuGap,
            edgeInset: 0,
            shrinksToFit: true
        )
        #expect(clampedFrame.minY == anchor.maxY + menuGap)
        #expect(clampedFrame.height == 0)
    }
}
