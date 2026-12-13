import AppKit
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

        // Default vertical alignment shifts up by MenuMetrics.padding so submenu item 0 aligns horizontally with the trigger.
        let midParentFrame = CGRect(x: 40, y: 60, width: 220, height: 200)
        let midTriggerFrame = CGRect(x: 6, y: 40, width: 208, height: 32)
        let compactSubmenuSize = CGSize(width: 180, height: 120)
        let alignedFrame = MenuSubmenuGeometry.frame(
            parentMenuFrame: midParentFrame,
            parentItemFrame: midTriggerFrame,
            submenuSize: compactSubmenuSize,
            visibleRect: visibleRect,
            edgeInset: inset
        )
        #expect(alignedFrame.minX == midParentFrame.maxX)
        #expect(alignedFrame.minY == midParentFrame.minY + midTriggerFrame.minY - MenuMetrics.padding)

        // Top and bottom boundary clamping remain enforced after applying the -MenuMetrics.padding offset.
        let topClampedFrame = MenuSubmenuGeometry.frame(
            parentMenuFrame: CGRect(x: 40, y: 10, width: 220, height: 200),
            parentItemFrame: CGRect(x: 6, y: 6, width: 208, height: 32),
            submenuSize: compactSubmenuSize,
            visibleRect: visibleRect,
            edgeInset: 12
        )
        #expect(topClampedFrame.minY == 12)

        let bottomClampedFrame = MenuSubmenuGeometry.frame(
            parentMenuFrame: CGRect(x: 40, y: 200, width: 220, height: 180),
            parentItemFrame: CGRect(x: 6, y: 140, width: 208, height: 32),
            submenuSize: compactSubmenuSize,
            visibleRect: visibleRect,
            edgeInset: inset
        )
        #expect(bottomClampedFrame.maxY == visibleRect.maxY - inset)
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

    @Test
    func dropdownContainerAndOpeningFramePreferBelowFlipAboveAndShrinkWithoutSideShift() {
        let container = CGRect(x: 0, y: 0, width: 696, height: 372)
        let menuWidth: CGFloat = 260
        let itemStackWidth = menuWidth - MenuMetrics.padding * 2

        // 1. Below room sufficient: stays below and keeps full wanted height.
        let topTrigger = CGRect(x: 476, y: 40, width: 180, height: 30)
        let shortContainer = MenuPlacement.dropdownContainer(
            in: container,
            anchor: topTrigger,
            wantedHeight: 200,
            gap: gap,
            edgeInset: inset
        )
        let shortFrame = MenuPlacement.openingFrame(
            anchor: topTrigger,
            menuSize: CGSize(width: menuWidth, height: 200),
            in: shortContainer,
            gap: gap,
            edgeInset: 0,
            shrinksToFit: true,
            prefersTrailingAlignment: true
        )
        #expect(shortFrame == CGRect(x: 396, y: 74, width: 260, height: 200))
        #expect(!shortFrame.intersects(topTrigger))

        // 2. Below insufficient, above sufficient: flips above without covering trigger.
        let lowTrigger = CGRect(x: 476, y: 290, width: 180, height: 30)
        let flippedContainer = MenuPlacement.dropdownContainer(
            in: container,
            anchor: lowTrigger,
            wantedHeight: 200,
            gap: gap,
            edgeInset: inset
        )
        let flippedFrame = MenuPlacement.openingFrame(
            anchor: lowTrigger,
            menuSize: CGSize(width: menuWidth, height: 200),
            in: flippedContainer,
            gap: gap,
            edgeInset: 0,
            shrinksToFit: true,
            prefersTrailingAlignment: true
        )
        #expect(flippedFrame == CGRect(x: 396, y: 86, width: 260, height: 200))
        #expect(flippedFrame.maxY == lowTrigger.minY - gap)
        #expect(!flippedFrame.intersects(lowTrigger))

        // 3. Neither single side fits whole and below has more room: shrinks to below room
        //    with 8pt inset and widens for scrollbar without jumping left of the trigger.
        let shrunkBelowContainer = MenuPlacement.dropdownContainer(
            in: container,
            anchor: topTrigger,
            wantedHeight: MenuMetrics.maximumHeight,
            gap: gap,
            edgeInset: inset
        )
        #expect(shrunkBelowContainer.minY == topTrigger.maxY + gap)
        #expect(shrunkBelowContainer.height == 290)
        let shrunkBelowSize = MenuMetrics.panelSize(
            itemStackWidth: itemStackWidth,
            contentHeight: MenuMetrics.maximumHeight - MenuMetrics.padding * 2,
            maximumHeight: shrunkBelowContainer.height
        )
        #expect(shrunkBelowSize == CGSize(width: menuWidth + MenuMetrics.scrollbarStrip, height: 290))
        let shrunkBelowFrame = MenuPlacement.openingFrame(
            anchor: topTrigger,
            menuSize: shrunkBelowSize,
            in: shrunkBelowContainer,
            gap: gap,
            edgeInset: 0,
            shrinksToFit: true,
            prefersTrailingAlignment: true
        )
        #expect(shrunkBelowFrame.minY == topTrigger.maxY + gap)
        #expect(shrunkBelowFrame.maxY == container.maxY - inset)
        #expect(shrunkBelowFrame.maxX == topTrigger.maxX)
        #expect(!shrunkBelowFrame.intersects(topTrigger))

        // 4. Neither single side fits whole and above has more room: shrinks to above room.
        let lowerMidTrigger = CGRect(x: 476, y: 270, width: 180, height: 30)
        let shrunkAboveContainer = MenuPlacement.dropdownContainer(
            in: container,
            anchor: lowerMidTrigger,
            wantedHeight: MenuMetrics.maximumHeight,
            gap: gap,
            edgeInset: inset
        )
        #expect(shrunkAboveContainer.minY == container.minY + inset)
        #expect(shrunkAboveContainer.height == 258)
        let shrunkAboveSize = MenuMetrics.panelSize(
            itemStackWidth: itemStackWidth,
            contentHeight: MenuMetrics.maximumHeight - MenuMetrics.padding * 2,
            maximumHeight: shrunkAboveContainer.height
        )
        let shrunkAboveFrame = MenuPlacement.openingFrame(
            anchor: lowerMidTrigger,
            menuSize: shrunkAboveSize,
            in: shrunkAboveContainer,
            gap: gap,
            edgeInset: 0,
            shrinksToFit: true,
            prefersTrailingAlignment: true
        )
        #expect(shrunkAboveFrame.minY == container.minY + inset)
        #expect(shrunkAboveFrame.maxY == lowerMidTrigger.minY - gap)
        #expect(shrunkAboveFrame.maxX == lowerMidTrigger.maxX)
        #expect(!shrunkAboveFrame.intersects(lowerMidTrigger))

        // 5. Equal room tie prefers below; narrow button near right edge flips trailing edge
        //    instead of shifting beside the button.
        let equalContainer = CGRect(x: 0, y: 0, width: 600, height: 300)
        let centeredNarrowTrigger = CGRect(x: 560, y: 138, width: 24, height: 24)
        let tieContainer = MenuPlacement.dropdownContainer(
            in: equalContainer,
            anchor: centeredNarrowTrigger,
            wantedHeight: 300,
            gap: gap,
            edgeInset: inset
        )
        #expect(tieContainer.minY == centeredNarrowTrigger.maxY + gap)
        #expect(tieContainer.height == 126)
        let narrowFrame = MenuPlacement.openingFrame(
            anchor: centeredNarrowTrigger,
            menuSize: CGSize(width: 180, height: 126),
            in: tieContainer,
            gap: gap,
            edgeInset: 0,
            shrinksToFit: true,
            prefersTrailingAlignment: false
        )
        #expect(narrowFrame.maxX == centeredNarrowTrigger.maxX)
        #expect(narrowFrame.minY == centeredNarrowTrigger.maxY + gap)
        #expect(!narrowFrame.intersects(centeredNarrowTrigger))
    }

    @Test
    @MainActor
    func centeredVerticalOffsetAndFontMenuSliceClampAtEndsAndCenterInMiddle() {
        #expect(WorkbenchScrollViewController.centeredVerticalOffset(
            rowMinY: 100,
            rowMaxY: 132,
            contentHeight: 300,
            viewportHeight: 480
        ) == nil)
        #expect(WorkbenchScrollViewController.centeredVerticalOffset(
            rowMinY: 100,
            rowMaxY: 132,
            contentHeight: 300,
            viewportHeight: 0
        ) == nil)
        #expect(WorkbenchScrollViewController.centeredVerticalOffset(
            rowMinY: 6,
            rowMaxY: 38,
            contentHeight: 2000,
            viewportHeight: 300
        ) == 0)
        #expect(WorkbenchScrollViewController.centeredVerticalOffset(
            rowMinY: 1000,
            rowMaxY: 1032,
            contentHeight: 2000,
            viewportHeight: 300
        ) == 866)
        #expect(WorkbenchScrollViewController.centeredVerticalOffset(
            rowMinY: 1962,
            rowMaxY: 1994,
            contentHeight: 2000,
            viewportHeight: 300
        ) == 1700)

        let fonts = (0..<200).map { index in
            SettingsSubtitleFontOption(id: "F\(index)", title: "Font \(index)", fontName: "Font\(index)")
        }
        #expect(SettingsSubtitleFontMenu.checkedPosition(
            selectedFontName: nil,
            availableFonts: fonts,
            systemFontTitle: "System Font"
        ) == 0)
        #expect(SettingsSubtitleFontMenu.initialQuantizedWindowStart(
            selectedFontName: nil,
            availableFonts: fonts,
            systemFontTitle: "System Font",
            maximumHeight: 290
        ) == 0)

        let targetFontIndex = 195
        #expect(SettingsSubtitleFontMenu.checkedPosition(
            selectedFontName: "Font\(targetFontIndex)",
            availableFonts: fonts,
            systemFontTitle: "System Font"
        ) == targetFontIndex + 1)
        let start = SettingsSubtitleFontMenu.initialQuantizedWindowStart(
            selectedFontName: "Font\(targetFontIndex)",
            availableFonts: fonts,
            systemFontTitle: "System Font",
            maximumHeight: 290
        )
        #expect(start > 150)
        #expect(start <= targetFontIndex)
    }

    @Test
    @MainActor
    func revealedVerticalOffsetAndTopDownRowAnchorRangeSupportFlippedAndUnflippedDocuments() {
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 132,
            alignment: .minimal(),
            currentOffset: 0,
            contentHeight: 300,
            viewportHeight: 300
        ) == nil)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 132,
            alignment: .minimal(),
            currentOffset: 50,
            contentHeight: 800,
            viewportHeight: 300
        ) == nil)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 40,
            rowMaxY: 72,
            alignment: .minimal(),
            currentOffset: 100,
            contentHeight: 800,
            viewportHeight: 300
        ) == 40)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 450,
            rowMaxY: 482,
            alignment: .minimal(),
            currentOffset: 100,
            contentHeight: 800,
            viewportHeight: 300
        ) == 182)

        let docBounds = CGRect(x: 0, y: 0, width: 180, height: 140)

        let flippedFirst = WorkbenchScrollViewController.topDownVerticalRange(
            rectInDocument: CGRect(x: 6, y: 6, width: 168, height: 32),
            documentBounds: docBounds,
            isDocumentFlipped: true
        )
        #expect(flippedFirst?.minY == 6)
        #expect(flippedFirst?.maxY == 38)

        let flippedMiddle = WorkbenchScrollViewController.topDownVerticalRange(
            rectInDocument: CGRect(x: 6, y: 38, width: 168, height: 32),
            documentBounds: docBounds,
            isDocumentFlipped: true
        )
        #expect(flippedMiddle?.minY == 38)
        #expect(flippedMiddle?.maxY == 70)

        let flippedLast = WorkbenchScrollViewController.topDownVerticalRange(
            rectInDocument: CGRect(x: 6, y: 102, width: 168, height: 32),
            documentBounds: docBounds,
            isDocumentFlipped: true
        )
        #expect(flippedLast?.minY == 102)
        #expect(flippedLast?.maxY == 134)

        // Unflipped document: top row lives at y=102..134, bottom row lives at y=6..38.
        let unflippedFirst = WorkbenchScrollViewController.topDownVerticalRange(
            rectInDocument: CGRect(x: 6, y: 102, width: 168, height: 32),
            documentBounds: docBounds,
            isDocumentFlipped: false
        )
        #expect(unflippedFirst?.minY == 6)
        #expect(unflippedFirst?.maxY == 38)

        let unflippedLast = WorkbenchScrollViewController.topDownVerticalRange(
            rectInDocument: CGRect(x: 6, y: 6, width: 168, height: 32),
            documentBounds: docBounds,
            isDocumentFlipped: false
        )
        #expect(unflippedLast?.minY == 102)
        #expect(unflippedLast?.maxY == 134)

        #expect(WorkbenchScrollViewController.topDownVerticalRange(
            rectInDocument: CGRect(x: 6, y: 6, width: 168, height: 0),
            documentBounds: docBounds,
            isDocumentFlipped: true
        ) == nil)
    }

    @Test
    @MainActor
    func minimalVerticalOffsetPreservesMenuPaddingAcrossMiddleEdgeAndOversizedRows() {
        let padding = MenuMetrics.padding

        // Non-overflowing menu stays stationary.
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 6,
            rowMaxY: 38,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 200,
            viewportHeight: 200
        ) == nil)

        // Middle rows keep 6px bottom padding when scrolling down and 6px top padding when scrolling up.
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 454,
            rowMaxY: 486,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 800,
            viewportHeight: 300
        ) == 192)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 198,
            rowMaxY: 230,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 240,
            contentHeight: 800,
            viewportHeight: 300
        ) == 192)

        // Rows inside viewport with less than 6px edge clearance top up to 6px.
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 366,
            rowMaxY: 398,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 100,
            contentHeight: 800,
            viewportHeight: 300
        ) == 104)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 103,
            rowMaxY: 135,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 100,
            contentHeight: 800,
            viewportHeight: 300
        ) == 97)

        // Rows already at or inside 6px padding from both edges remain stationary.
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 106,
            rowMaxY: 138,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 100,
            contentHeight: 800,
            viewportHeight: 300
        ) == nil)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 362,
            rowMaxY: 394,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 100,
            contentHeight: 800,
            viewportHeight: 300
        ) == nil)

        // First and last rows clamp cleanly to 0 and maxOffset (including subpixel 0.5px snap).
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 6,
            rowMaxY: 38,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 120,
            contentHeight: 800,
            viewportHeight: 300
        ) == 0)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 6.4,
            rowMaxY: 38.4,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 120,
            contentHeight: 800,
            viewportHeight: 300
        ) == 0)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 6,
            rowMaxY: 38,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 800,
            viewportHeight: 300
        ) == nil)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 762,
            rowMaxY: 794,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 800,
            viewportHeight: 300
        ) == 500)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 761.6,
            rowMaxY: 793.6,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 800,
            viewportHeight: 300
        ) == 500)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 762,
            rowMaxY: 794,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 500,
            contentHeight: 800,
            viewportHeight: 300
        ) == nil)

        // Near-viewport row height clamps effective padding symmetrically to (viewport - row) / 2 without oscillating.
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 154,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 400,
            viewportHeight: 60
        ) == 97)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 154,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 200,
            contentHeight: 400,
            viewportHeight: 60
        ) == 97)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 154,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 97,
            contentHeight: 400,
            viewportHeight: 60
        ) == nil)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 6,
            rowMaxY: 55,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 400,
            viewportHeight: 60
        ) == 0.5)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 6,
            rowMaxY: 55,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0.5,
            contentHeight: 400,
            viewportHeight: 60
        ) == nil)

        // Row height equal to or exceeding viewport degrades effective padding to 0 with no reverse bounce.
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 160,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 400,
            viewportHeight: 60
        ) == 100)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 160,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 100,
            contentHeight: 400,
            viewportHeight: 60
        ) == nil)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 190,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 0,
            contentHeight: 400,
            viewportHeight: 60
        ) == 130)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 190,
            alignment: .minimal(edgePadding: padding),
            currentOffset: 200,
            contentHeight: 400,
            viewportHeight: 60
        ) == 100)

        // Asymmetric minimal reveal keeps 4px top clearance and 16px bottom clearance
        // on full-height scroll pages without clipping the last row's 16px bottom margin.
        let asymmetric = WorkbenchScrollViewController.ScrollAlignment.minimal(
            topPadding: WorkbenchControlMetrics.redesignSpacing1,
            bottomPadding: WorkbenchControlMetrics.redesignSpacing4
        )
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 320,
            rowMaxY: 380,
            alignment: asymmetric,
            currentOffset: 0,
            contentHeight: 800,
            viewportHeight: 360
        ) == 36)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 732,
            rowMaxY: 784,
            alignment: asymmetric,
            currentOffset: 200,
            contentHeight: 800,
            viewportHeight: 360
        ) == 440)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 120,
            rowMaxY: 172,
            alignment: asymmetric,
            currentOffset: 200,
            contentHeight: 800,
            viewportHeight: 360
        ) == 116)
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 100,
            rowMaxY: 150,
            alignment: asymmetric,
            currentOffset: 0,
            contentHeight: 400,
            viewportHeight: 60
        ) == 98)

        // Centered alignment ignores minimal edgePadding and remains unchanged.
        #expect(WorkbenchScrollViewController.verticalOffset(
            rowMinY: 454,
            rowMaxY: 486,
            alignment: .centered,
            currentOffset: 0,
            contentHeight: 800,
            viewportHeight: 300
        ) == 320)
    }

    @Test
    @MainActor
    func verticalScrollOffsetAndTargetDocumentRectHandleFlippedUnflippedAndNonZeroBoundsOrigins() {
        let viewport = CGSize(width: 400, height: 360)
        for (docBounds, isFlipped) in [
            (CGRect(x: -16, y: -240, width: 600, height: 1400), true),
            (CGRect(x: 24, y: -180, width: 600, height: 1400), false),
        ] {
            let initialVisible = NSScrollView.documentVisibleRect(
                forVerticalOffset: 0,
                visibleRect: CGRect(origin: docBounds.origin, size: viewport),
                documentBounds: docBounds,
                isDocumentFlipped: isFlipped
            )
            #expect(NSScrollView.verticalScrollOffset(visibleRect: initialVisible, documentBounds: docBounds, isDocumentFlipped: isFlipped) == 0)

            for (requested, expected): (CGFloat, CGFloat) in [(-40, 0), (185, 185), (1040, 1040), (1500, 1040)] {
                let target = NSScrollView.documentVisibleRect(
                    forVerticalOffset: requested,
                    visibleRect: initialVisible,
                    documentBounds: docBounds,
                    isDocumentFlipped: isFlipped
                )
                #expect(NSScrollView.verticalScrollOffset(visibleRect: target, documentBounds: docBounds, isDocumentFlipped: isFlipped) == expected)
            }

            let rowRect = isFlipped
                ? CGRect(x: docBounds.minX, y: docBounds.minY + 520, width: 600, height: 84)
                : CGRect(x: docBounds.minX, y: docBounds.maxY - 604, width: 600, height: 84)
            let range = WorkbenchScrollViewController.topDownVerticalRange(
                rectInDocument: rowRect, documentBounds: docBounds, isDocumentFlipped: isFlipped
            )!
            let alignment = WorkbenchScrollViewController.ScrollAlignment.minimal(
                topPadding: 0, bottomPadding: WorkbenchControlMetrics.redesignDialogInset
            )
            let targetOffset = WorkbenchScrollViewController.verticalOffset(
                rowMinY: range.minY, rowMaxY: range.maxY, alignment: alignment,
                currentOffset: 0, contentHeight: docBounds.height, viewportHeight: viewport.height
            )!
            #expect(targetOffset == 268)
            let revealed = NSScrollView.documentVisibleRect(
                forVerticalOffset: targetOffset, visibleRect: initialVisible,
                documentBounds: docBounds, isDocumentFlipped: isFlipped
            )
            let settled = NSScrollView.verticalScrollOffset(visibleRect: revealed, documentBounds: docBounds, isDocumentFlipped: isFlipped)
            #expect(settled == 268)
            #expect(WorkbenchScrollViewController.verticalOffset(
                rowMinY: range.minY, rowMaxY: range.maxY, alignment: alignment,
                currentOffset: settled, contentHeight: docBounds.height, viewportHeight: viewport.height
            ) == nil)
        }
    }

    @Test
    @MainActor
    func menuHighlightRemapsBySemanticIDOnLiveInsertionRemovalAndLanguageSwitch() {
        let withGroupPositions = [0, 2, 3, 4]
        let withGroupIDs = [
            0: "library.open_folder",
            2: "row_menu.copy_cue_text",
            3: "row_menu.copy_cue_group_text",
            4: "row_menu.copy_deep_link",
        ]
        let withoutGroupPositions = [0, 2, 3]
        let withoutGroupIDs = [
            0: "library.open_folder",
            2: "row_menu.copy_cue_text",
            3: "row_menu.copy_deep_link",
        ]

        // 1. Highlighted Copy Cue Group Text clears both highlight and accessibility focus when removed.
        let model = MenuHighlightModel()
        model.open(selectablePositions: withGroupPositions, selectableItemIDs: withGroupIDs)
        _ = model.moveAccessibility(forward: true) // 0
        _ = model.moveAccessibility(forward: true) // 2
        _ = model.moveAccessibility(forward: true) // 3 (copy_cue_group_text)
        #expect(model.highlightedPosition == 3)
        #expect(model.accessibilityPosition == 3)
        model.updateSelectablePositions(withoutGroupPositions, selectableItemIDs: withoutGroupIDs, notifies: false)
        #expect(model.highlightedPosition == nil)
        #expect(model.accessibilityPosition == nil)
        #expect(model.selectablePositions == withoutGroupPositions)

        // 2. Highlighted Copy Deep Link remaps across insertion and removal (4 -> 3 -> 4).
        model.open(selectablePositions: withGroupPositions, selectableItemIDs: withGroupIDs)
        _ = model.moveHighlight(by: -1) // 4 (copy_deep_link)
        model.setPinnedPosition(4)
        model.updateSelectablePositions(withoutGroupPositions, selectableItemIDs: withoutGroupIDs, notifies: false)
        #expect(model.highlightedPosition == 3)
        #expect(model.pinnedPosition == 3)
        model.updateSelectablePositions(withGroupPositions, selectableItemIDs: withGroupIDs, notifies: false)
        #expect(model.highlightedPosition == 4)
        #expect(model.pinnedPosition == 4)

        // 3. No highlight before change stays nil after insertion/removal.
        model.open(selectablePositions: withoutGroupPositions, selectableItemIDs: withoutGroupIDs)
        model.updateSelectablePositions(withGroupPositions, selectableItemIDs: withGroupIDs, notifies: false)
        #expect(model.highlightedPosition == nil)
        #expect(model.accessibilityPosition == nil)

        // 4. Semantic IDs remain language-independent (including Delete Excerpt List without shortcutAction).
        let enItems = [
            WorkbenchCardMenuItem(id: "excerpt.edit_list", title: "Edit Excerpt List", shortcutAction: .editExcerptList) {},
            .divider(),
            WorkbenchCardMenuItem(id: "excerpt.delete_list", title: "Delete Excerpt List", isDestructive: true) {},
        ]
        let zhItems = [
            WorkbenchCardMenuItem(id: "excerpt.edit_list", title: "编辑摘录集", shortcutAction: .editExcerptList) {},
            .divider(),
            WorkbenchCardMenuItem(id: "excerpt.delete_list", title: "删除摘录集", isDestructive: true) {},
        ]
        model.open(
            selectablePositions: WorkbenchCardMenuItem.selectablePositions(in: enItems),
            selectableItemIDs: WorkbenchCardMenuItem.selectableItemIDs(in: enItems)
        )
        _ = model.moveHighlight(by: -1) // Delete Excerpt List at position 2
        model.updateSelectablePositions(
            WorkbenchCardMenuItem.selectablePositions(in: zhItems),
            selectableItemIDs: WorkbenchCardMenuItem.selectableItemIDs(in: zhItems),
            notifies: false
        )
        #expect(model.highlightedPosition == 2)
    }

    @Test
    @MainActor
    func menuGateRoutesWestAndNorthControllerButtonsOnlyToUncoveredOptInMenuAndBlocksOthers() {
        let layers = InterfaceLayerRegistry()
        layers.setOpen(.playbackOverlay, true)
        let gate = layers.menuGate

        // 1. No open blocking menu: controller buttons pass through.
        #expect(!gate.routeControllerInput(.button(.west, isRepeat: false)))
        #expect(!gate.routeControllerInput(.button(.north, isRepeat: false)))

        // 2. Color picker is non-blocking: still passes through.
        let colorSession = gate.open(MenuGate.Client(
            owner: .playbackOverlay,
            kind: .colorPicker,
            window: { nil },
            isPointerOnMenu: { _ in false },
            handleKey: { _, _, _ in false },
            dismiss: { _ in }
        ))
        #expect(!gate.routeControllerInput(.button(.west, isRepeat: false)))
        #expect(!gate.routeControllerInput(.button(.north, isRepeat: false)))
        colorSession.close()

        // 3. Opt-in Category 1 footer menu receives .west and .north with repeat state,
        //    while non-forwarded buttons stay modally blocked.
        var received: [(ControllerButton, Bool)] = []
        var cueMenuDismissed = false
        let cueMenuSession = gate.open(MenuGate.Client(
            owner: .playbackOverlay,
            kind: .playbackFooterMoreMenu,
            window: { nil },
            isPointerOnMenu: { _ in false },
            handleKey: { _, _, _ in false },
            handleControllerButton: { button, isRepeat in
                received.append((button, isRepeat))
                return true
            },
            dismiss: { _ in cueMenuDismissed = true }
        ))
        #expect(gate.routeControllerInput(.button(.west, isRepeat: false)))
        #expect(gate.routeControllerInput(.button(.north, isRepeat: true)))
        #expect(gate.routeControllerInput(.button(.auxiliaryLeft, isRepeat: false)))
        #expect(gate.routeControllerInput(.button(.leftTrigger, isRepeat: false)))
        #expect(received.count == 2)
        #expect(received[0].0 == .west && received[0].1 == false)
        #expect(received[1].0 == .north && received[1].1 == true)

        // 4. Higher layer dismisses lower menu; a non-opt-in menu (e.g. Category 2 media menu)
        //    keeps .west / .north modally blocked, and a covered lower opt-in menu never receives them.
        layers.setOpen(.commandPanel, true)
        #expect(cueMenuDismissed)
        let coveredCueMenuSession = gate.open(MenuGate.Client(
            owner: .playbackOverlay,
            kind: .excerptDestinationMenu,
            window: { nil },
            isPointerOnMenu: { _ in false },
            handleKey: { _, _, _ in false },
            handleControllerButton: { button, isRepeat in
                received.append((button, isRepeat))
                return true
            },
            dismiss: { _ in }
        ))
        let mediaMenuSession = gate.open(MenuGate.Client(
            owner: .commandPanel,
            kind: .playbackFooterMoreMenu,
            window: { nil },
            isPointerOnMenu: { _ in false },
            handleKey: { _, _, _ in false },
            dismiss: { _ in }
        ))
        #expect(gate.routeControllerInput(.button(.west, isRepeat: false)))
        #expect(gate.routeControllerInput(.button(.north, isRepeat: false)))
        #expect(received.count == 2)

        // 5. Closing higher layer uncovers lower opt-in menu again.
        mediaMenuSession.close()
        layers.setOpen(.commandPanel, false)
        #expect(gate.routeControllerInput(.button(.north, isRepeat: false)))
        #expect(received.count == 3)
        #expect(received[2].0 == .north && received[2].1 == false)

        coveredCueMenuSession.close()
        cueMenuSession.close()
        #expect(!gate.routeControllerInput(.button(.west, isRepeat: false)))
    }

    @Test
    @MainActor
    func keyboardOpenedMenuHighlightsFirstSelectableItemSuppressesStationaryHoverAndSupportsTransitions() {
        defer {
            MenuHighlightModel.clearArmedNonPointerMenuOpen()
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)

        // 1. Pointer open leaves highlightedPosition == nil; keyboard open highlights first selectable item (skipping disabled/dividers).
        let pointerModel = MenuHighlightModel()
        pointerModel.open(selectablePositions: [2, 4, 5], highlightsFirstItem: false)
        #expect(pointerModel.highlightedPosition == nil)
        #expect(pointerModel.accessibilityPosition == nil)

        let keyboardModel = MenuHighlightModel()
        keyboardModel.open(selectablePositions: [2, 4, 5], highlightsFirstItem: true)
        #expect(keyboardModel.highlightedPosition == 2)
        #expect(keyboardModel.accessibilityPosition == nil)
        #expect(keyboardModel.activeTriggerPosition == 2)
        #expect(keyboardModel.isSuppressedByKeyboard)

        // 2. Previous menu closing (clearSuppressionForOverlayClose + clearInitialHoverCheckpoints) does NOT break stationary hover suppression on the new keyboard-opened menu.
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        _ = MenuHighlightModel.clearInitialHoverCheckpoints()
        #expect(keyboardModel.isSuppressedByKeyboard)
        keyboardModel.noteHover(true, at: 5)
        #expect(keyboardModel.highlightedPosition == 2)

        // 3. Key transitions from initial first-item highlight: Up stays on first, Down goes to second, Esc dismisses in 1 press when accessibility ring is off.
        #expect(keyboardModel.moveHighlight(by: -1))
        #expect(keyboardModel.highlightedPosition == 2)
        #expect(keyboardModel.moveHighlight(by: 1))
        #expect(keyboardModel.highlightedPosition == 4)

        keyboardModel.open(selectablePositions: [2, 4, 5], highlightsFirstItem: true)
        var dismissed = false
        #expect(keyboardModel.handleStandardMenuKey(keyCode: 53, onActivate: {}, onDismiss: { dismissed = true }))
        #expect(dismissed)

        // 4. Tab activates accessibility ring on first selectable item; Shift+Tab moves to last selectable item with ring.
        keyboardModel.open(selectablePositions: [2, 4, 5], highlightsFirstItem: true)
        #expect(keyboardModel.moveAccessibility(forward: true))
        #expect(keyboardModel.highlightedPosition == 2)
        #expect(keyboardModel.accessibilityPosition == 2)

        keyboardModel.open(selectablePositions: [2, 4, 5], highlightsFirstItem: true)
        #expect(keyboardModel.moveAccessibility(forward: false))
        #expect(keyboardModel.highlightedPosition == 5)
        #expect(keyboardModel.accessibilityPosition == 5)

        // 5. All-disabled menu (empty selectablePositions) keeps highlight nil.
        keyboardModel.open(selectablePositions: [], highlightsFirstItem: true)
        #expect(keyboardModel.highlightedPosition == nil)
        #expect(keyboardModel.accessibilityPosition == nil)

        // 6. Armed non-pointer token consumes once and clears cleanly on mouse down.
        MenuHighlightModel.armNextMenuOpenAsNonPointer()
        #expect(MenuHighlightModel.consumeArmedNonPointerMenuOpen())
        #expect(!MenuHighlightModel.consumeArmedNonPointerMenuOpen())
        MenuHighlightModel.armNextMenuOpenAsNonPointer()
        MenuHighlightModel.clearArmedNonPointerMenuOpen()
        #expect(!MenuHighlightModel.consumeArmedNonPointerMenuOpen())
    }

    @Test
    @MainActor
    func submenuOpenTriggerDeterminesFirstItemHighlightIndependentlyFromParent() async {
        enum SubmenuTrigger: Hashable { case save, move }
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)

        let parentHighlight = MenuHighlightModel()
        let submenuHighlight = MenuHighlightModel()
        let submenuState = MenuSubmenuState<SubmenuTrigger>()
        submenuState.parentHighlight = parentHighlight
        submenuState.onOpenParentChange = { parent in
            if parent != nil {
                submenuHighlight.open(
                    selectablePositions: [0, 1],
                    initiallySuppressed: true,
                    highlightsFirstItem: submenuState.opensSubmenuHighlightingFirstItem
                )
            } else {
                submenuHighlight.close()
            }
        }

        // 1. Mouse-opened parent -> keyboard Right arrow opens submenu -> submenu highlights first item.
        parentHighlight.open(selectablePositions: [0, 1], highlightsFirstItem: false)
        #expect(parentHighlight.moveHighlight(by: 1))
        #expect(submenuState.handleMenuKey(
            keyCode: 124,
            isRepeat: false,
            parentHighlight: parentHighlight,
            submenuHighlight: submenuHighlight,
            submenuTriggerForPosition: { $0 == 0 ? .save : nil },
            onActivateParent: { _ in },
            onActivateSubmenu: { _, _ in },
            onDismiss: {}
        ))
        #expect(submenuState.openParent == .save)
        #expect(submenuState.opensSubmenuHighlightingFirstItem == true)
        #expect(submenuHighlight.highlightedPosition == 0)
        #expect(submenuHighlight.accessibilityPosition == nil)

        // Closing submenu resets flag and keeps parent trigger highlighted.
        #expect(submenuState.closeSubmenu())
        #expect(submenuState.opensSubmenuHighlightingFirstItem == false)
        #expect(!submenuHighlight.isOpen)

        // 2. Keyboard Return on submenu trigger also highlights submenu first item.
        #expect(submenuState.handleMenuKey(
            keyCode: 36,
            isRepeat: false,
            parentHighlight: parentHighlight,
            submenuHighlight: submenuHighlight,
            submenuTriggerForPosition: { $0 == 0 ? .save : nil },
            onActivateParent: { _ in },
            onActivateSubmenu: { _, _ in },
            onDismiss: {}
        ))
        #expect(submenuHighlight.highlightedPosition == 0)
        #expect(submenuState.closeSubmenu())

        // 3. Mouse click on submenu trigger (open(_:) default false) opens submenu with NO highlight.
        submenuState.open(.move)
        #expect(submenuState.openParent == .move)
        #expect(submenuState.opensSubmenuHighlightingFirstItem == false)
        #expect(submenuHighlight.highlightedPosition == nil)

        // 4. Keyboard-opened parent -> pointer hover onto trigger waits 100ms, then opens submenu with NO highlight.
        submenuState.reset()
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        parentHighlight.open(selectablePositions: [0, 1], highlightsFirstItem: false)
        submenuState.noteItemHover(true, at: 0, trigger: .save, highlight: parentHighlight)
        #expect(parentHighlight.highlightedPosition == 0)
        #expect(submenuState.openParent == nil)
        try? await Task.sleep(nanoseconds: 140_000_000)
        #expect(submenuState.openParent == .save)
        #expect(submenuState.opensSubmenuHighlightingFirstItem == false)
        #expect(submenuHighlight.highlightedPosition == nil)
    }

    @Test
    func settingsSubtitleFontMenuPrefersTopSliceWhenHighlightingFirstItem() {
        let fonts = (0..<200).map { index in
            let name = String(format: "Font %03d", index)
            return SettingsSubtitleFontOption(
                id: name,
                title: name,
                fontName: name
            )
        }
        let mouseStart = SettingsSubtitleFontMenu.initialQuantizedWindowStart(
            selectedFontName: "Font 150",
            availableFonts: fonts,
            systemFontTitle: "System Font",
            prefersTopSlice: false
        )
        let keyboardStart = SettingsSubtitleFontMenu.initialQuantizedWindowStart(
            selectedFontName: "Font 150",
            availableFonts: fonts,
            systemFontTitle: "System Font",
            prefersTopSlice: true
        )
        #expect(mouseStart > 0)
        #expect(keyboardStart == 0)
    }

    @Test
    @MainActor
    func cardMenuPopoverArithmeticPanelSizeAndLocalKeyboardOpenSuppression() {
        defer {
            PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)
        }
        PointerHoverScrollState.shared.clearSuppressionForOverlayClose(recalculate: false)

        // 1. Pure arithmetic panelSize respects minWidth, icons, dividers, shortcut keycaps, and overflow scrollbar strip.
        let shortItems = [
            WorkbenchCardMenuItem(title: "Edit") {},
            WorkbenchCardMenuItem(title: "Open") {},
        ]
        let shortSize = WorkbenchCardMenuPopover.panelSize(for: shortItems, minWidth: 220)
        #expect(shortSize.width == 220 + MenuMetrics.padding * 2)
        #expect(
            shortSize.height == WorkbenchControlMetrics.redesignMenuItemHeight * 2 + MenuMetrics.padding * 2
        )

        let plainItem = [WorkbenchCardMenuItem(title: "Copy Screenshot") {}]
        let iconItem = [WorkbenchCardMenuItem(title: "Copy Screenshot", icon: .copy) {}]
        let shortcutItems = [
            WorkbenchCardMenuItem(
                title: "Copy Screenshot",
                icon: .copy,
                shortcutAction: .copyScreenshot
            ) {},
            WorkbenchCardMenuItem.divider(),
            WorkbenchCardMenuItem(title: "Delete", icon: .trash, isDestructive: true) {},
        ]
        let plainSize = WorkbenchCardMenuPopover.panelSize(for: plainItem, minWidth: 0)
        let iconSize = WorkbenchCardMenuPopover.panelSize(for: iconItem, minWidth: 0)
        let shortcutSize = WorkbenchCardMenuPopover.panelSize(
            for: shortcutItems,
            minWidth: 0,
            shortcuts: PlaybackShortcutKeymap.defaults
        )
        #expect(
            iconSize.width == plainSize.width
                + WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
                + WorkbenchControlMetrics.redesignSpacing2
        )
        #expect(shortcutSize.width > iconSize.width)
        #expect(
            shortcutSize.height == WorkbenchControlMetrics.redesignMenuItemHeight * 2
                + WorkbenchCardMenuPopover.dividerHeight
                + MenuMetrics.padding * 2
        )

        let overflowItems = (0..<20).map { WorkbenchCardMenuItem(title: "Item \($0)") {} }
        let unclippedWidth = WorkbenchCardMenuPopover.panelSize(
            for: overflowItems,
            minWidth: 160,
            maximumHeight: 1_000
        ).width
        let clippedSize = WorkbenchCardMenuPopover.panelSize(
            for: overflowItems,
            minWidth: 160,
            maximumHeight: 200
        )
        #expect(clippedSize.height == 200)
        #expect(clippedSize.width == unclippedWidth + MenuMetrics.scrollbarStrip)

        // 2. MenuHighlightModel.open(highlightsFirstItem: true) suppresses stationary hover locally
        //    without mutating global PointerHoverScrollState.shared during View.body preparation.
        let model = MenuHighlightModel(surface: .main)
        model.open(selectablePositions: [1, 2], highlightsFirstItem: true)
        #expect(model.highlightedPosition == 1)
        #expect(model.isSuppressedByKeyboard)
        #expect(!PointerHoverScrollState.shared.isSuppressedByKeyboardOrController(for: .main))
        model.noteHover(true, at: 2)
        #expect(model.highlightedPosition == 1)
    }
}
