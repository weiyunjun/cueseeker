import SwiftUI
import AppKit

extension NSColor {
    static func hex(_ hex: String, alpha: CGFloat = 1.0) -> NSColor {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (r, g, b) = ((int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (r, g, b) = (int >> 16, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (0, 0, 0)
        }
        return NSColor(
            red: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: alpha
        )
    }

    static func dynamic(lightHex: String, lightAlpha: CGFloat = 1.0, darkHex: String, darkAlpha: CGFloat = 1.0) -> NSColor {
        return NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
                return .hex(darkHex, alpha: darkAlpha)
            } else {
                return .hex(lightHex, alpha: lightAlpha)
            }
        }
    }

    static func controlAccent(lightAlpha: CGFloat, darkAlpha: CGFloat) -> NSColor {
        return NSColor(name: nil) { appearance in
            let alpha = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? darkAlpha : lightAlpha
            return NSColor.controlAccentColor.withAlphaComponent(alpha)
        }
    }

    static func controlAccentBlendedWithWhite(fraction: CGFloat) -> NSColor {
        return NSColor(name: nil) { _ in
            guard let base = NSColor.controlAccentColor.usingColorSpace(.sRGB) else {
                return NSColor.controlAccentColor
            }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            base.getRed(&r, green: &g, blue: &b, alpha: &a)
            return NSColor(
                srgbRed: r * (1.0 - fraction) + fraction,
                green: g * (1.0 - fraction) + fraction,
                blue: b * (1.0 - fraction) + fraction,
                alpha: a
            )
        }
    }
}

enum WorkbenchRedesignColors {
    // AppKit Custom Drawing Layer Dynamic Tokens
    enum NS {
        // Text
        static let textPrimary = NSColor.dynamic(lightHex: "#1F1F1F", darkHex: "#E4E4E4")
        static let textSecondary = NSColor.dynamic(lightHex: "#494949", darkHex: "#B9B9B9")
        static let textMuted = NSColor.dynamic(lightHex: "#717171", darkHex: "#979797")
        static let textPlaceholder = NSColor.dynamic(lightHex: "#9A9A9A", darkHex: "#606060")
        static let textDisabled = NSColor.dynamic(lightHex: "#9A9A9A", darkHex: "#606060")

        // Icon
        static let iconOnDark = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#FFFFFF")
        static let emptyIconBadgeFill = NSColor.dynamic(
            lightHex: "#717171",
            lightAlpha: WorkbenchControlMetrics.redesignEmptyIconBadgeFillOpacity,
            darkHex: "#979797",
            darkAlpha: WorkbenchControlMetrics.redesignEmptyIconBadgeFillOpacity
        )
        static let emptyIconBase = NSColor.dynamic(
            lightHex: "#717171",
            lightAlpha: WorkbenchControlMetrics.redesignEmptyIconBaseOpacity,
            darkHex: "#979797",
            darkAlpha: WorkbenchControlMetrics.redesignEmptyIconBaseOpacity
        )
        static let emptyIconMid = NSColor.dynamic(
            lightHex: "#717171",
            lightAlpha: WorkbenchControlMetrics.redesignEmptyIconMidOpacity,
            darkHex: "#979797",
            darkAlpha: WorkbenchControlMetrics.redesignEmptyIconMidOpacity
        )
        static let emptyIconForeground = textMuted

        // Background
        // Dark gets lighter toward the top: Sidebar, page, table and Settings
        // cards, dialogs, menus. Fills that sit on several of those surfaces
        // are translucent white in dark, so they always read lighter than the
        // surface under them.
        static let bgSurface = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#1C1C1F")
        static let bgCanvas = bgSurface
        static let bgHover = NSColor.dynamic(lightHex: "#F3F4F6", darkHex: "#FFFFFF", darkAlpha: 0.12)
        static let bgPressed = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#FFFFFF", darkAlpha: 0.16)
        static let menuItemSelectedBg = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#FFFFFF", darkAlpha: 0.16)
        static let bgDisabled = NSColor.dynamic(lightHex: "#F3F4F6", darkHex: "#FFFFFF", darkAlpha: 0.04)
        static let bgControl = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#FFFFFF", darkAlpha: 0.08)
        static let bgDialog = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#1C1C1F")
        static let bgPopover = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#36363B")
        static let tableBg = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#2E2E34")
        static let appSidebarBg = NSColor.dynamic(lightHex: "#F6F7F9", darkHex: "#111113")
        static let appSidebarItemSelectedBg = NSColor.controlAccentColor
        static let appSidebarItemSelectedContent = iconOnDark
        // Shortcut action buttons and their keycaps. Named after the surface
        // they sit on rather than the interface that uses them: the Command
        // Panel and the workbench Selection Action Overlay are both popover
        // surfaces and share one set. Each surface carries its own light
        // values so the keycap always reads one step apart from the background
        // under it; dark is translucent and follows the surface by itself.
        static let overlaySurfaceShortcutButtonHoverBg = NSColor.dynamic(lightHex: "#000000", lightAlpha: 0.06, darkHex: "#FFFFFF", darkAlpha: 0.10)
        static let overlaySurfaceShortcutButtonPressedBg = NSColor.dynamic(lightHex: "#000000", lightAlpha: 0.12, darkHex: "#FFFFFF", darkAlpha: 0.16)
        static let overlaySurfaceKeycapBg = NSColor.dynamic(lightHex: "#000000", lightAlpha: 0.08, darkHex: "#FFFFFF", darkAlpha: 0.10)
        static let overlaySurfaceKeycapHoverBg = NSColor.dynamic(lightHex: "#000000", lightAlpha: 0.14, darkHex: "#FFFFFF", darkAlpha: 0.16)
        static let overlaySurfaceKeycapPressedBg = NSColor.dynamic(lightHex: "#000000", lightAlpha: 0.20, darkHex: "#FFFFFF", darkAlpha: 0.22)
        static let popoverSurfaceShortcutButtonHoverBg = NSColor.dynamic(lightHex: "#F3F4F6", darkHex: "#FFFFFF", darkAlpha: 0.12)
        static let popoverSurfaceShortcutButtonPressedBg = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#FFFFFF", darkAlpha: 0.16)
        static let popoverSurfaceKeycapBg = NSColor.dynamic(lightHex: "#E6E6E6", darkHex: "#FFFFFF", darkAlpha: 0.10)
        static let popoverSurfaceKeycapHoverBg = NSColor.dynamic(lightHex: "#D6D6D6", darkHex: "#FFFFFF", darkAlpha: 0.18)
        static let popoverSurfaceKeycapPressedBg = NSColor.dynamic(lightHex: "#C6C6C6", darkHex: "#FFFFFF", darkAlpha: 0.24)
        static let badgeNeutralBg = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#FFFFFF", darkAlpha: 0.20)

        // Border
        static let borderControl = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#4A4A52")
        static let borderControlHover = NSColor.dynamic(lightHex: "#D1D5DB", darkHex: "#52525B")
        static let borderMuted = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#4A4A52")
        static let borderDivider = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#FFFFFF", darkAlpha: 0.10)
        static let borderDisabled = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#FFFFFF", darkAlpha: 0.10)
        static let borderCheckbox = NSColor.dynamic(lightHex: "#D0D5DD", darkHex: "#5A5A62")
        static let settingsColorSwatchInnerStroke = NSColor.dynamic(
            lightHex: "#000000",
            lightAlpha: 0.12,
            darkHex: "#FFFFFF",
            darkAlpha: 0.18
        )
        static let settingsColorSwatchSelectedRing = NSColor.dynamic(
            lightHex: "#000000",
            lightAlpha: 0.22,
            darkHex: "#FFFFFF",
            darkAlpha: 0.28
        )

        // Active Accent
        static let accent = NSColor.controlAccentColor
        static let textActive = NSColor.controlAccentColor
        static let iconActive = NSColor.controlAccentColor
        static let borderActive = NSColor.controlAccentColor
        static let bgActive = NSColor.controlAccent(lightAlpha: 0.12, darkAlpha: 0.22)
        static let bgActiveHover = NSColor.controlAccent(lightAlpha: 0.18, darkAlpha: 0.30)
        static let cardIconAccentBase = NSColor.controlAccent(
            lightAlpha: WorkbenchControlMetrics.redesignCardIconAccentBaseOpacity,
            darkAlpha: WorkbenchControlMetrics.redesignCardIconAccentBaseOpacity
        )
        static let cardIconAccentFolderTab = NSColor.controlAccent(
            lightAlpha: WorkbenchControlMetrics.redesignCardIconAccentFolderTabOpacity,
            darkAlpha: WorkbenchControlMetrics.redesignCardIconAccentFolderTabOpacity
        )
        static let cardIconAccentAnkiLine = NSColor.controlAccent(
            lightAlpha: WorkbenchControlMetrics.redesignCardIconAccentAnkiLineOpacity,
            darkAlpha: WorkbenchControlMetrics.redesignCardIconAccentAnkiLineOpacity
        )
        static let cardIconAccentForeground = NSColor.controlAccentColor
        static let emptyIconSearchCard = NSColor.controlAccent(
            lightAlpha: WorkbenchControlMetrics.redesignEmptyIconSearchCardOpacity,
            darkAlpha: WorkbenchControlMetrics.redesignEmptyIconSearchCardOpacity
        )
        static let emptyIconCollageBack = NSColor.controlAccent(
            lightAlpha: WorkbenchControlMetrics.redesignEmptyIconCollageBackOpacity,
            darkAlpha: WorkbenchControlMetrics.redesignEmptyIconCollageBackOpacity
        )
        static let emptyIconSearchLine = NSColor.controlAccent(
            lightAlpha: WorkbenchControlMetrics.redesignEmptyIconSearchLineOpacity,
            darkAlpha: WorkbenchControlMetrics.redesignEmptyIconSearchLineOpacity
        )
        static let emptyIconMagnifierFill = NSColor.controlAccent(
            lightAlpha: WorkbenchControlMetrics.redesignEmptyIconMagnifierFillOpacity,
            darkAlpha: WorkbenchControlMetrics.redesignEmptyIconMagnifierFillOpacity
        )

        // Primary Button
        static let primaryButtonBg = NSColor.controlAccentColor
        static let primaryButtonBgHover = NSColor.controlAccentBlendedWithWhite(fraction: 0.12)
        static let primaryButtonBgPressed = NSColor.controlAccentBlendedWithWhite(fraction: 0.22)
        static let primaryButtonText = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#FFFFFF")

        // Focus
        static let borderFocus = NSColor.dynamic(lightHex: "#9CA3AF", darkHex: "#80808A")
        static let focusRing = NSColor.dynamic(
            lightHex: "#18181B",
            lightAlpha: 0.58,
            darkHex: "#F4F4F5",
            darkAlpha: 0.70
        )
        static let libraryCoverActionFocusRing = NSColor.hex("#FFFFFF", alpha: 0.86)
        static let libraryCoverActionFocusRingBacking = NSColor.hex("#000000", alpha: 0.46)

        // Table Row
        static let tableRowHover = NSColor.dynamic(lightHex: "#F9FAFB", darkHex: "#26262B")
        static let tableRowSelected = NSColor.dynamic(lightHex: "#F3F4F6", darkHex: "#2B2B31")
        static let rowHover = NSColor.dynamic(lightHex: "#F9FAFB", darkHex: "#383840")
        static let rowSelected = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#FFFFFF", darkAlpha: 0.08)
        static let rowActionBgPressed = NSColor.dynamic(lightHex: "#D1D5DB", darkHex: "#FFFFFF", darkAlpha: 0.14)
        static let fileFolderCardBgPressed = NSColor.dynamic(lightHex: "#F3F4F6", darkHex: "#3E3E47")

        // Checkbox
        // A monochrome glyph: the outline circle unchecked, the filled circle
        // with a cut-out mark when checked or mixed. No background of its own.
        static let bgCheckboxChecked = NSColor.controlAccentColor

        // Segmented Control
        static let segmentedControlSelectedBg = NSColor.controlAccentColor
        static let segmentedControlSelectedContent = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#FFFFFF")

        // Danger
        static let dangerText = NSColor.dynamic(lightHex: "#B42318", darkHex: "#FCA5A5")
        static let dangerBorder = NSColor.dynamic(lightHex: "#B42318", lightAlpha: 0.32, darkHex: "#FCA5A5", darkAlpha: 0.35)
        static let dangerBorderHover = NSColor.dynamic(lightHex: "#B42318", lightAlpha: 0.50, darkHex: "#FCA5A5", darkAlpha: 0.55)
        static let dangerBgHover = NSColor.dynamic(lightHex: "#FEF3F2", darkHex: "#FCA5A5", darkAlpha: 0.16)
        static let dangerBgPressed = NSColor.dynamic(lightHex: "#FEE4E2", darkHex: "#FCA5A5", darkAlpha: 0.24)

        // Success
        static let successText = NSColor.dynamic(lightHex: "#047857", darkHex: "#6EE7B7")

        // Warning
        static let warningText = NSColor.dynamic(lightHex: "#B45309", darkHex: "#FCD34D")

        // File Group Header
        static let fileGroupHeaderBg = NSColor.dynamic(lightHex: "#F8F9FB", darkHex: "#FFFFFF", darkAlpha: 0.04)

        // Scrollbar
        static let scrollbarThumbDefault = NSColor.dynamic(lightHex: "#000000", lightAlpha: 0.18, darkHex: "#FFFFFF", darkAlpha: 0.22)
        static let scrollbarThumbInteractive = NSColor.dynamic(lightHex: "#000000", lightAlpha: 0.34, darkHex: "#FFFFFF", darkAlpha: 0.38)
        static let scrollbarTrack = NSColor.clear

        // Chip
        static let chipLanguageBg = NSColor.dynamic(lightHex: "#DBEAFE", darkHex: "#172A4A")
        static let chipLanguageText = NSColor.dynamic(lightHex: "#0040FF", darkHex: "#93C5FD")

        // Watch Status
        static let watchStatusUnwatchedBg = NSColor.dynamic(lightHex: "#F3F4F6", darkHex: "#27272A")
        static let watchStatusUnwatchedText = NSColor.dynamic(lightHex: "#667085", darkHex: "#A1A1AA")
        static let watchStatusUnwatchedBorder = NSColor.dynamic(lightHex: "#D0D5DD", darkHex: "#3F3F46")
        static let watchStatusWatchingBg = NSColor.dynamic(lightHex: "#DBEAFE", darkHex: "#172A4A")
        static let watchStatusWatchingText = NSColor.dynamic(lightHex: "#0040FF", darkHex: "#93C5FD")
        static let watchStatusWatchingBorder = NSColor.dynamic(lightHex: "#93C5FD", darkHex: "#2563EB")
        static let watchStatusFinishedBg = NSColor.dynamic(lightHex: "#D1FAE5", darkHex: "#123A2A")
        static let watchStatusFinishedText = NSColor.dynamic(lightHex: "#047857", darkHex: "#6EE7B7")
        static let watchStatusFinishedBorder = NSColor.dynamic(lightHex: "#6EE7B7", darkHex: "#059669")

        // Library Media
        static let libraryProgressFill = NSColor.controlAccentColor
        static let libraryProgressTrack = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#303036")
        static let libraryTimeBadgeBg = NSColor.dynamic(
            lightHex: "#0F172A",
            lightAlpha: WorkbenchControlMetrics.redesignLibraryCoverActionBackgroundLightOpacity,
            darkHex: "#0F172A",
            darkAlpha: WorkbenchControlMetrics.redesignLibraryCoverActionBackgroundDarkOpacity
        )
        static let libraryTimeBadgeText = NSColor.dynamic(lightHex: "#FFFFFF", darkHex: "#FFFFFF")
        static let libraryCoverActionBg = libraryTimeBadgeBg
        static let libraryCoverActionBgHover = NSColor.dynamic(
            lightHex: "#0F172A",
            lightAlpha: WorkbenchControlMetrics.redesignLibraryCoverActionHoverBackgroundLightOpacity,
            darkHex: "#0F172A",
            darkAlpha: WorkbenchControlMetrics.redesignLibraryCoverActionHoverBackgroundDarkOpacity
        )
        static let libraryCoverActionBgPressed = NSColor.dynamic(
            lightHex: "#0F172A",
            lightAlpha: WorkbenchControlMetrics.redesignLibraryCoverActionPressedBackgroundLightOpacity,
            darkHex: "#0F172A",
            darkAlpha: WorkbenchControlMetrics.redesignLibraryCoverActionPressedBackgroundDarkOpacity
        )
        static let libraryCoverPlaceholderBg = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#2E2E33")
        static let libraryCoverPlaceholderIconBase = NSColor.dynamic(
            lightHex: "#6B7280",
            lightAlpha: 0.16,
            darkHex: "#FFFFFF",
            darkAlpha: 0.09
        )
        static let libraryCoverPlaceholderIconMid = NSColor.dynamic(
            lightHex: "#6B7280",
            lightAlpha: 0.24,
            darkHex: "#FFFFFF",
            darkAlpha: 0.14
        )
        static let libraryCoverPlaceholderIconForeground = NSColor.dynamic(
            lightHex: "#6B7280",
            lightAlpha: 0.36,
            darkHex: "#FFFFFF",
            darkAlpha: 0.24
        )
        static let libraryCoverCropAccent = NSColor.controlAccentColor
        static let libraryCoverCropMask = NSColor.shadowColor.withAlphaComponent(0.55)
        static let libraryCoverEditOverlay = libraryCoverCropMask
        static let libraryCoverEditOverlayPressed = NSColor.shadowColor.withAlphaComponent(0.68)
        static let libraryCoverEditOverlayContent = iconOnDark
        static let libraryMediaCardHoverBg = NSColor.controlAccent(lightAlpha: 0.08, darkAlpha: 0.12)
        static let libraryMediaCardSelectedBg = NSColor.controlAccent(lightAlpha: 0.16, darkAlpha: 0.22)
        static let filterChipSelectedBgHover = NSColor.controlAccent(lightAlpha: 0.12, darkAlpha: 0.18)
        static let filterChipSelectedBgPressed = NSColor.controlAccent(lightAlpha: 0.16, darkAlpha: 0.24)

        // Spinner
        static let spinnerTrack = NSColor.dynamic(lightHex: "#E5E7EB", darkHex: "#3F3F46")
        static let spinnerIndicator = NSColor.dynamic(lightHex: "#717171", darkHex: "#878787")

        // Cover Summary
        static let coverSummaryScrim = NSColor.black
        static let coverSummaryText = NSColor.white
        // --color-cover-summary-description-popover-backdrop-bg: Light #4C4C54, Dark #4C4C54
        static let coverSummaryDescriptionPopoverBackdropBg = NSColor.dynamic(
            lightHex: "#4C4C54",
            darkHex: "#4C4C54"
        )

        // Shadow Color
        // One colour for both themes. On a dark page a shadow this light
        // changes the pixels under it by about a tenth of what it changes on a
        // white one, so dark separates the popover from the page with the
        // container border instead. If dark ever needs more lift, the popover
        // background goes up a step; the shadow does not get heavier.
        static let shadowPopover = NSColor.hex("#0F172A", alpha: 0.10)

        // Dialog
        // What the system sheet drew around a dialog, measured from it on
        // macOS 15.5: the veil over what the dialog covers, the shadow, the
        // hairline just outside the edge and the highlight just inside it.
        // The dark veil is the exception: the measured one barely darkened a
        // dark page, so it is black at half strength.
        // --color-dialog-scrim
        static let dialogScrim = NSColor.dynamic(
            lightHex: "#AAAAAA",
            lightAlpha: 0.60,
            darkHex: "#000000",
            darkAlpha: 0.50
        )
        // --color-command-panel-scrim
        static let commandPanelScrim = NSColor.dynamic(
            lightHex: "#000000",
            lightAlpha: 0.32,
            darkHex: "#000000",
            darkAlpha: 0.32
        )
        static let dialogShadow = NSColor.dynamic(
            lightHex: "#000000",
            lightAlpha: 0.25,
            darkHex: "#000000",
            darkAlpha: 0.43
        )
        static let dialogOutline = NSColor.dynamic(
            lightHex: "#000000",
            lightAlpha: 0.19,
            darkHex: "#000000",
            darkAlpha: 0.94
        )
        static let dialogEdgeHighlight = NSColor.dynamic(
            lightHex: "#FFFFFF",
            lightAlpha: 0,
            darkHex: "#FFFFFF",
            darkAlpha: 0.20
        )

        // Toast
        // --color-toast-bg: same as --color-bg-popover (Light #FFFFFF, Dark #36363B)
        static let toastBg = bgPopover
        // --color-toast-border: same as --color-border-control (Light #E5E7EB, Dark #4A4A52)
        static let toastBorder = borderControl
        // --color-text-secondary (Light #494949, Dark #B9B9B9)
        static let toastText = textSecondary

        // Tooltip
        // --color-bg-popover (Light #FFFFFF, Dark #36363B)
        static let tooltipBg = bgPopover
        // --color-border-control (Light #E5E7EB, Dark #4A4A52)
        static let tooltipBorder = borderControl
        // --color-text-secondary (Light #494949, Dark #B9B9B9)
        static let tooltipText = textSecondary
    }

    // SwiftUI Wrapper Tokens
    // Text
    static let textPrimary = Color(nsColor: NS.textPrimary)
    static let textSecondary = Color(nsColor: NS.textSecondary)
    static let textMuted = Color(nsColor: NS.textMuted)
    static let textPlaceholder = Color(nsColor: NS.textPlaceholder)
    static let textDisabled = Color(nsColor: NS.textDisabled)

    // Icon
    static let iconOnDark = Color(nsColor: NS.iconOnDark)
    static let emptyIconBadgeFill = Color(nsColor: NS.emptyIconBadgeFill)
    static let emptyIconBase = Color(nsColor: NS.emptyIconBase)
    static let emptyIconMid = Color(nsColor: NS.emptyIconMid)
    static let emptyIconForeground = Color(nsColor: NS.emptyIconForeground)

    // Background
    static let bgSurface = Color(nsColor: NS.bgSurface)
    static let bgCanvas = Color(nsColor: NS.bgCanvas)
    static let bgHover = Color(nsColor: NS.bgHover)
    static let bgPressed = Color(nsColor: NS.bgPressed)
    static let menuItemSelectedBg = Color(nsColor: NS.menuItemSelectedBg)
    static let bgDisabled = Color(nsColor: NS.bgDisabled)
    static let bgControl = Color(nsColor: NS.bgControl)
    static let bgDialog = Color(nsColor: NS.bgDialog)
    static let bgPopover = Color(nsColor: NS.bgPopover)
    static let tableBg = Color(nsColor: NS.tableBg)
    static let appSidebarBg = Color(nsColor: NS.appSidebarBg)
    static let appSidebarItemSelectedBg = Color(nsColor: NS.appSidebarItemSelectedBg)
    static let appSidebarItemSelectedContent = Color(nsColor: NS.appSidebarItemSelectedContent)
    static let overlaySurfaceShortcutButtonHoverBg = Color(nsColor: NS.overlaySurfaceShortcutButtonHoverBg)
    static let overlaySurfaceShortcutButtonPressedBg = Color(nsColor: NS.overlaySurfaceShortcutButtonPressedBg)
    static let overlaySurfaceKeycapBg = Color(nsColor: NS.overlaySurfaceKeycapBg)
    static let overlaySurfaceKeycapHoverBg = Color(nsColor: NS.overlaySurfaceKeycapHoverBg)
    static let overlaySurfaceKeycapPressedBg = Color(nsColor: NS.overlaySurfaceKeycapPressedBg)
    static let popoverSurfaceShortcutButtonHoverBg = Color(nsColor: NS.popoverSurfaceShortcutButtonHoverBg)
    static let popoverSurfaceShortcutButtonPressedBg = Color(nsColor: NS.popoverSurfaceShortcutButtonPressedBg)
    static let popoverSurfaceKeycapBg = Color(nsColor: NS.popoverSurfaceKeycapBg)
    static let popoverSurfaceKeycapHoverBg = Color(nsColor: NS.popoverSurfaceKeycapHoverBg)
    static let popoverSurfaceKeycapPressedBg = Color(nsColor: NS.popoverSurfaceKeycapPressedBg)
    static let badgeNeutralBg = Color(nsColor: NS.badgeNeutralBg)
    static let badgeNeutralText = textSecondary

    // Cover Summary
    static let coverSummaryScrim = Color(nsColor: NS.coverSummaryScrim)
    static let coverSummaryText = Color(nsColor: NS.coverSummaryText)
    static let coverSummaryDescriptionPopoverBackdropBg = Color(
        nsColor: NS.coverSummaryDescriptionPopoverBackdropBg
    )

    // Border
    static let borderControl = Color(nsColor: NS.borderControl)
    static let borderControlHover = Color(nsColor: NS.borderControlHover)
    static let borderMuted = Color(nsColor: NS.borderMuted)
    static let borderDivider = Color(nsColor: NS.borderDivider)
    static let borderDisabled = Color(nsColor: NS.borderDisabled)
    static let borderCheckbox = Color(nsColor: NS.borderCheckbox)
    static let settingsColorSwatchInnerStroke = Color(nsColor: NS.settingsColorSwatchInnerStroke)
    static let settingsColorSwatchSelectedRing = Color(nsColor: NS.settingsColorSwatchSelectedRing)

    // Active Blue
    static let accent = Color(nsColor: NS.accent)
    static let textActive = Color(nsColor: NS.textActive)
    static let iconActive = Color(nsColor: NS.iconActive)
    static let borderActive = Color(nsColor: NS.borderActive)
    static let bgActive = Color(nsColor: NS.bgActive)
    static let bgActiveHover = Color(nsColor: NS.bgActiveHover)
    static let cardIconAccentBase = Color(nsColor: NS.cardIconAccentBase)
    static let cardIconAccentFolderTab = Color(nsColor: NS.cardIconAccentFolderTab)
    static let cardIconAccentAnkiLine = Color(nsColor: NS.cardIconAccentAnkiLine)
    static let cardIconAccentForeground = Color(nsColor: NS.cardIconAccentForeground)
    static let emptyIconSearchCard = Color(nsColor: NS.emptyIconSearchCard)
    static let emptyIconCollageBack = Color(nsColor: NS.emptyIconCollageBack)
    static let emptyIconSearchLine = Color(nsColor: NS.emptyIconSearchLine)
    static let emptyIconMagnifierFill = Color(nsColor: NS.emptyIconMagnifierFill)

    // Primary Button
    static let primaryButtonBg = Color.accentColor
    static let primaryButtonBgHover = Color(nsColor: NS.primaryButtonBgHover)
    static let primaryButtonBgPressed = Color(nsColor: NS.primaryButtonBgPressed)
    static let primaryButtonText = Color(nsColor: NS.primaryButtonText)

    // Focus
    static let borderFocus = Color(nsColor: NS.borderFocus)
    static let focusRing = Color(nsColor: NS.focusRing)
    static let libraryCoverActionFocusRing = Color(nsColor: NS.libraryCoverActionFocusRing)
    static let libraryCoverActionFocusRingBacking = Color(nsColor: NS.libraryCoverActionFocusRingBacking)

    // Table Row
    static let tableRowHover = Color(nsColor: NS.tableRowHover)
    static let tableRowSelected = Color(nsColor: NS.tableRowSelected)
    static let rowHover = Color(nsColor: NS.rowHover)
    static let rowSelected = Color(nsColor: NS.rowSelected)
    static let rowActionBgPressed = Color(nsColor: NS.rowActionBgPressed)
    static let fileFolderCardBgPressed = Color(nsColor: NS.fileFolderCardBgPressed)

    // Checkbox
    static let bgCheckboxChecked = Color(nsColor: NS.bgCheckboxChecked)

    // Segmented Control
    static let segmentedControlSelectedBg = Color(nsColor: NS.segmentedControlSelectedBg)
    static let segmentedControlSelectedContent = Color(nsColor: NS.segmentedControlSelectedContent)

    // Danger
    static let dangerText = Color(nsColor: NS.dangerText)
    static let dangerBorder = Color(nsColor: NS.dangerBorder)
    static let dangerBorderHover = Color(nsColor: NS.dangerBorderHover)
    static let dangerBgHover = Color(nsColor: NS.dangerBgHover)
    static let dangerBgPressed = Color(nsColor: NS.dangerBgPressed)

    // Success
    static let successText = Color(nsColor: NS.successText)

    // Warning
    static let warningText = Color(nsColor: NS.warningText)

    // File Group Header
    static let fileGroupHeaderBg = Color(nsColor: NS.fileGroupHeaderBg)

    // Scrollbar
    static let scrollbarThumbDefault = Color(nsColor: NS.scrollbarThumbDefault)
    static let scrollbarThumbInteractive = Color(nsColor: NS.scrollbarThumbInteractive)
    static let scrollbarTrack = Color.clear

    // Chip
    static let chipLanguageBg = Color(nsColor: NS.chipLanguageBg)
    static let chipLanguageText = Color(nsColor: NS.chipLanguageText)

    // Watch Status
    static let watchStatusUnwatchedBg = Color(nsColor: NS.watchStatusUnwatchedBg)
    static let watchStatusUnwatchedText = Color(nsColor: NS.watchStatusUnwatchedText)
    static let watchStatusUnwatchedBorder = Color(nsColor: NS.watchStatusUnwatchedBorder)
    static let watchStatusWatchingBg = Color(nsColor: NS.watchStatusWatchingBg)
    static let watchStatusWatchingText = Color(nsColor: NS.watchStatusWatchingText)
    static let watchStatusWatchingBorder = Color(nsColor: NS.watchStatusWatchingBorder)
    static let watchStatusFinishedBg = Color(nsColor: NS.watchStatusFinishedBg)
    static let watchStatusFinishedText = Color(nsColor: NS.watchStatusFinishedText)
    static let watchStatusFinishedBorder = Color(nsColor: NS.watchStatusFinishedBorder)

    // Library Media
    static let libraryProgressFill = Color.accentColor
    static let libraryProgressTrack = Color(nsColor: NS.libraryProgressTrack)
    static let libraryTimeBadgeBg = Color(nsColor: NS.libraryTimeBadgeBg)
    static let libraryTimeBadgeText = Color(nsColor: NS.libraryTimeBadgeText)
    static let libraryCoverActionBg = Color(nsColor: NS.libraryCoverActionBg)
    static let libraryCoverActionBgHover = Color(nsColor: NS.libraryCoverActionBgHover)
    static let libraryCoverActionBgPressed = Color(nsColor: NS.libraryCoverActionBgPressed)
    static let libraryCoverPlaceholderBg = Color(nsColor: NS.libraryCoverPlaceholderBg)
    static let libraryCoverPlaceholderIconBase = Color(nsColor: NS.libraryCoverPlaceholderIconBase)
    static let libraryCoverPlaceholderIconMid = Color(nsColor: NS.libraryCoverPlaceholderIconMid)
    static let libraryCoverPlaceholderIconForeground = Color(nsColor: NS.libraryCoverPlaceholderIconForeground)
    static let libraryCoverCropAccent = Color(nsColor: NS.libraryCoverCropAccent)
    static let libraryCoverCropMask = Color(nsColor: NS.libraryCoverCropMask)
    static let libraryCoverEditOverlay = Color(nsColor: NS.libraryCoverEditOverlay)
    static let libraryCoverEditOverlayPressed = Color(nsColor: NS.libraryCoverEditOverlayPressed)
    static let libraryCoverEditOverlayContent = Color(nsColor: NS.libraryCoverEditOverlayContent)
    static let libraryMediaCardHoverBg = Color(nsColor: NS.libraryMediaCardHoverBg)
    static let libraryMediaCardSelectedBg = Color(nsColor: NS.libraryMediaCardSelectedBg)

    // Filter Chip
    // --color-filter-chip-selected-content: macOS accent color
    static let filterChipSelectedContent = Color.accentColor
    // --color-filter-chip-selected-bg: Same as --color-library-media-card-hover-bg
    static let filterChipSelectedBg = libraryMediaCardHoverBg
    static let filterChipSelectedBgHover = Color(nsColor: NS.filterChipSelectedBgHover)
    static let filterChipSelectedBgPressed = Color(nsColor: NS.filterChipSelectedBgPressed)

    // Spinner
    // --color-spinner-track
    static let spinnerTrack = Color(nsColor: NS.spinnerTrack)
    // --color-spinner-indicator
    static let spinnerIndicator = Color(nsColor: NS.spinnerIndicator)

    // Dialog
    static let dialogScrim = Color(nsColor: NS.dialogScrim)
    static let commandPanelScrim = Color(nsColor: NS.commandPanelScrim)
    static let dialogOutline = Color(nsColor: NS.dialogOutline)
    static let dialogEdgeHighlight = Color(nsColor: NS.dialogEdgeHighlight)

    // Toast
    static let toastBg = Color(nsColor: NS.toastBg)
    static let toastBorder = Color(nsColor: NS.toastBorder)
    static let toastText = Color(nsColor: NS.toastText)

    // Tooltip
    static let tooltipBg = Color(nsColor: NS.tooltipBg)
    static let tooltipBorder = Color(nsColor: NS.tooltipBorder)
    static let tooltipText = Color(nsColor: NS.tooltipText)

    // Shadow Dialog
    // --shadow-dialog: 0 18px 40px, one layer in both themes; only its
    // strength differs, as the system sheet's did.
    static let shadowDialog = WorkbenchRedesignShadow(layers: [
        WorkbenchRedesignShadowLayer(
            color: Color(nsColor: NS.dialogShadow),
            radius: 20,
            x: 0,
            y: 18,
            spread: 0
        ),
    ])

    // Shadow Popover
    // Two layers, both shrunk before they are blurred: the main layer lifts
    // the surface, the contact layer bites its edge so the outline stays
    // legible. The shrink is what keeps either layer from reaching past the
    // container's top edge, where a floating surface should cast nothing.
    static let shadowPopover = WorkbenchRedesignShadow(layers: [
        WorkbenchRedesignShadowLayer(
            color: Color(nsColor: NS.shadowPopover),
            radius: 7.5,
            x: 0,
            y: 10,
            spread: -3
        ),
        WorkbenchRedesignShadowLayer(
            color: Color(nsColor: NS.shadowPopover),
            radius: 3,
            x: 0,
            y: 4,
            spread: -4
        ),
    ])
}

/// One blurred copy of the container's shape. `radius` is half the blur the
/// design system records, because a CSS blur radius spans twice the standard
/// deviation that this one takes.
struct WorkbenchRedesignShadowLayer {
    let color: Color
    let radius: CGFloat
    let x: CGFloat
    let y: CGFloat
    /// Negative shrinks the casting shape before it is blurred, so the layer
    /// leaves the container only where its own offset pushes it out.
    let spread: CGFloat
}

struct WorkbenchRedesignShadow {
    let layers: [WorkbenchRedesignShadowLayer]

    var maximumOutset: CGFloat {
        layers.reduce(CGFloat.zero) { current, layer in
            let reach = max(abs(layer.x), abs(layer.y))
                + layer.radius * 4
                + max(0, layer.spread)
            return max(current, reach)
        }
    }
}

/// Clips a background ring or shadow caster to the area strictly outside a
/// rounded rectangle, punching out the container's interior via even-odd fill.
struct WorkbenchExteriorClipShape: Shape {
    let cornerRadius: CGFloat
    let outset: CGFloat
    var cornerStyle: RoundedCornerStyle = .continuous

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect.insetBy(dx: -outset, dy: -outset))
        path.addPath(
            RoundedRectangle(cornerRadius: cornerRadius, style: cornerStyle)
                .path(in: rect)
        )
        return path
    }
}

extension View {
    /// Draws the token's layers behind the caller's own filled shape. SwiftUI
    /// has no spread, so every layer is cast by a copy of that shape shrunk by
    /// the layer's own spread, and an even-odd exterior clip punches out the
    /// interior so the opaque black casters never bleed through during fade
    /// transitions.
    func shadowToken(
        _ shadow: WorkbenchRedesignShadow,
        cornerRadius: CGFloat
    ) -> some View {
        background(
            ZStack {
                ForEach(Array(shadow.layers.enumerated()), id: \.offset) { _, layer in
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .inset(by: -layer.spread)
                        .fill(Color.black)
                        .shadow(
                            color: layer.color,
                            radius: layer.radius,
                            x: layer.x,
                            y: layer.y
                        )
                }
            }
            .clipShape(
                WorkbenchExteriorClipShape(
                    cornerRadius: cornerRadius,
                    outset: shadow.maximumOutset
                ),
                style: FillStyle(eoFill: true)
            )
        )
    }
}
