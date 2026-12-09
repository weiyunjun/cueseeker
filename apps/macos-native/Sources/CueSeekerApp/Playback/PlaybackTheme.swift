import AppKit
import SwiftUI

/// Defines the global cinematic theme parameters and styles for CueSeeker playback interface.
/// Discards standard system light/dark color scheme variation in favor of a cohesive, high-contrast dark theater environment.
public enum PlaybackTheme {

    // MARK: - Subtitle Focus Colors

    private static let subtitleFocusCueSelectedOpacity = 1.0
    private static let subtitleFocusCueGroupSelectedOpacity = 0.75
    private static let subtitleFocusCueUnselectedOpacity = 0.30
    private static let cueMetadataSelectedOpacity = 0.54
    private static let cueMetadataUnselectedOpacity = 0.24

    private static func subtitleFocusDynamicColor(
        light: NSColor,
        dark: NSColor
    ) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? dark
                : light
        }
    }

    /// --color-subtitle-focus-overlay-bg
    public static var subtitleFocusOverlayBackground: Color {
        Color(nsColor: subtitleFocusOverlayBackgroundNative)
    }

    static let subtitleFocusOverlayBackgroundNative = subtitleFocusDynamicColor(
        light: NSColor.hex("#F4F4F4"),
        dark: NSColor.hex("#161616")
    )

    /// --color-subtitle-focus-cue-selected
    public static var subtitleFocusCueSelected: Color {
        Color(nsColor: subtitleFocusCueSelectedNative)
    }

    /// --color-subtitle-focus-cue-group-selected
    public static var subtitleFocusCueGroupSelected: Color {
        Color(nsColor: subtitleFocusCueGroupSelectedNative)
    }

    /// --color-subtitle-focus-cue-unselected
    public static var subtitleFocusCueUnselected: Color {
        Color(nsColor: subtitleFocusCueUnselectedNative)
    }

    static let subtitleFocusCueSelectedNative = subtitleFocusDynamicColor(
        light: NSColor.hex(
            "#1A1A1A",
            alpha: CGFloat(subtitleFocusCueSelectedOpacity)
        ),
        dark: NSColor.hex(
            "#EDEDED",
            alpha: CGFloat(subtitleFocusCueSelectedOpacity)
        )
    )
    static let subtitleFocusCueGroupSelectedNative = subtitleFocusDynamicColor(
        light: NSColor.hex(
            "#1A1A1A",
            alpha: CGFloat(subtitleFocusCueGroupSelectedOpacity)
        ),
        dark: NSColor.hex(
            "#EDEDED",
            alpha: CGFloat(subtitleFocusCueGroupSelectedOpacity)
        )
    )
    static let subtitleFocusCueUnselectedNative = subtitleFocusDynamicColor(
        light: NSColor.hex(
            "#1A1A1A",
            alpha: CGFloat(subtitleFocusCueUnselectedOpacity)
        ),
        dark: NSColor.hex(
            "#EDEDED",
            alpha: CGFloat(subtitleFocusCueUnselectedOpacity)
        )
    )

    /// --color-playback-cue-timeline-muted
    static let cueTimelineMutedNative = subtitleFocusDynamicColor(
        light: NSColor.hex("#D6D6D6"),
        dark: NSColor.hex("#444444")
    )

    /// --color-playback-cue-metadata-selected
    static let cueMetadataSelectedNative = subtitleFocusDynamicColor(
        light: NSColor.hex(
            "#1A1A1A",
            alpha: CGFloat(cueMetadataSelectedOpacity)
        ),
        dark: NSColor.hex(
            "#EDEDED",
            alpha: CGFloat(cueMetadataSelectedOpacity)
        )
    )

    /// --color-playback-cue-metadata-unselected
    static let cueMetadataUnselectedNative = subtitleFocusDynamicColor(
        light: NSColor.hex(
            "#1A1A1A",
            alpha: CGFloat(cueMetadataUnselectedOpacity)
        ),
        dark: NSColor.hex(
            "#EDEDED",
            alpha: CGFloat(cueMetadataUnselectedOpacity)
        )
    )

    private static func interpolatedSubtitleFocusColor(
        from unselected: NSColor,
        to selected: NSColor,
        progress: CGFloat
    ) -> NSColor {
        let clamped = progress.isFinite ? min(1, max(0, progress)) : 0
        if clamped <= 0 {
            return unselected
        }
        if clamped >= 1 {
            return selected
        }
        return NSColor(name: nil) { appearance in
            var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0, a0: CGFloat = 0
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            appearance.performAsCurrentDrawingAppearance {
                let start = unselected.usingColorSpace(.sRGB) ?? unselected
                let end = selected.usingColorSpace(.sRGB) ?? selected
                start.getRed(&r0, green: &g0, blue: &b0, alpha: &a0)
                end.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            }
            return NSColor(
                srgbRed: r0 + (r1 - r0) * clamped,
                green: g0 + (g1 - g0) * clamped,
                blue: b0 + (b1 - b0) * clamped,
                alpha: a0 + (a1 - a0) * clamped
            )
        }
    }

    static func subtitleFocusCuePrimaryNative(
        selectionProgress: CGFloat
    ) -> NSColor {
        interpolatedSubtitleFocusColor(
            from: subtitleFocusCueUnselectedNative,
            to: subtitleFocusCueSelectedNative,
            progress: selectionProgress
        )
    }

    static func subtitleFocusCueGroupNative(
        selectionProgress: CGFloat
    ) -> NSColor {
        interpolatedSubtitleFocusColor(
            from: subtitleFocusCueUnselectedNative,
            to: subtitleFocusCueGroupSelectedNative,
            progress: selectionProgress
        )
    }

    static func cueMetadataNative(isSelected: Bool) -> NSColor {
        cueMetadataNative(selectionProgress: isSelected ? 1 : 0)
    }

    static func cueMetadataNative(selectionProgress: CGFloat) -> NSColor {
        interpolatedSubtitleFocusColor(
            from: cueMetadataUnselectedNative,
            to: cueMetadataSelectedNative,
            progress: selectionProgress
        )
    }
    // MARK: - Player Chrome Colors

    /// --color-player-stage-bg
    public static var stageBackground: Color {
        Color.black
    }

    /// --color-player-control-bg-hover
    public static var controlHoverBackground: Color {
        Color.white.opacity(0.16)
    }

    /// --color-player-control-bg-pressed
    public static var controlPressedBackground: Color {
        Color.white.opacity(0.24)
    }

    /// --color-player-cue-toggle-bg-hover: rgba(255,255,255,0.10)
    public static let cueToggleHoverBackground = Color.white.opacity(0.10)
    /// --color-player-cue-toggle-bg-pressed: rgba(255,255,255,0.16)
    public static let cueTogglePressedBackground = Color.white.opacity(0.16)
    /// --color-player-cue-control-active: rgba(255,255,255,0.80)
    public static let cueControlActive = Color.white.opacity(0.80)
    /// --color-player-cue-stepper-bg: rgba(255,255,255,0.05)
    public static let cueStepperBackground = Color.white.opacity(0.05)
    /// --color-player-cue-stepper-border: rgba(255,255,255,0.12)
    public static let cueStepperBorder = Color.white.opacity(0.12)
    /// --color-player-cue-stepper-bg-disabled: rgba(255,255,255,0.02)
    public static let cueStepperDisabledBackground = Color.white.opacity(0.02)
    /// --color-player-cue-stepper-border-disabled: rgba(255,255,255,0.06)
    public static let cueStepperDisabledBorder = Color.white.opacity(0.06)

    /// --color-player-menu-bg
    public static var menuBackground: Color {
        Color.black.opacity(0.55)
    }

    /// --color-player-menu-item-hover-bg
    public static var menuItemHoverBackground: Color {
        Color.white.opacity(0.12)
    }

    /// --color-player-menu-divider
    public static var menuDivider: Color {
        Color.white.opacity(0.10)
    }

    /// --color-player-scrollbar-thumb-default
    public static var scrollbarThumbDefault: Color {
        Color(nsColor: scrollbarThumbDefaultNative)
    }

    static let scrollbarThumbDefaultNative = NSColor.white.withAlphaComponent(0.24)

    /// --color-player-scrollbar-thumb-interactive
    public static var scrollbarThumbInteractive: Color {
        Color(nsColor: scrollbarThumbInteractiveNative)
    }

    static let scrollbarThumbInteractiveNative = NSColor.white.withAlphaComponent(0.38)

    /// --color-player-keycap-bg
    public static var keycapBackground: Color {
        Color.white.opacity(0.14)
    }

    /// --color-player-focus-ring: Light rgba(255,255,255,0.78); Dark rgba(255,255,255,0.78)
    public static var focusRing: Color {
        Color.white.opacity(0.78)
    }

    /// --color-player-text-primary
    public static var textPrimary: Color {
        Color.white.opacity(0.94)
    }

    /// --color-player-text-secondary
    public static var textSecondary: Color {
        Color.white.opacity(0.62)
    }

    /// --color-player-text-tertiary
    public static var textTertiary: Color {
        Color.white.opacity(0.34)
    }

    /// --color-player-progress-fill
    public static var progressFill: Color {
        Color.accentColor
    }

    /// --color-player-progress-track
    public static var progressTrack: Color {
        Color.white.opacity(0.24)
    }

    /// --color-player-progress-hover-track
    public static var progressHoverTrack: Color {
        Color.white.opacity(0.38)
    }

    /// --color-playback-feedback-spinner-track: Light rgba(255,255,255,0.24); Dark rgba(255,255,255,0.24)
    public static var feedbackSpinnerTrack: Color {
        Color.white.opacity(0.24)
    }

    /// --color-playback-feedback-spinner-indicator: Light rgba(255,255,255,0.80); Dark rgba(255,255,255,0.80)
    public static var feedbackSpinnerIndicator: Color {
        Color.white.opacity(0.80)
    }

    /// --color-player-window-close
    public static var windowClose: Color {
        Color(red: 1.0, green: 95 / 255, blue: 87 / 255)
    }

    /// --color-player-window-minimize
    public static var windowMinimize: Color {
        Color(red: 254 / 255, green: 188 / 255, blue: 46 / 255)
    }

    /// --color-player-window-zoom
    public static var windowZoom: Color {
        Color(red: 40 / 255, green: 200 / 255, blue: 64 / 255)
    }

    /// --color-player-window-control-border
    public static var windowControlBorder: Color {
        Color.black.opacity(0.18)
    }

    /// --color-player-window-control-glyph
    public static var windowControlGlyph: Color {
        Color.black.opacity(0.55)
    }

    /// --color-player-topbar-gradient-start
    public static var topbarGradientStart: Color {
        Color(red: 18 / 255, green: 18 / 255, blue: 24 / 255).opacity(0.66)
    }

    /// --color-player-topbar-gradient-end
    public static var topbarGradientEnd: Color {
        Color(red: 18 / 255, green: 18 / 255, blue: 24 / 255).opacity(0)
    }

    /// --shadow-player-overlay
    public static var overlayShadowColor: Color {
        Color.black.opacity(0.42)
    }

    public static let overlayShadowRadius: CGFloat = 24
    public static let overlayShadowYOffset: CGFloat = 12

    /// --shadow-player-topbar-title
    public static var topbarTitleShadowColor: Color {
        Color.black.opacity(0.50)
    }

    public static let topbarTitleShadowRadius: CGFloat = 2
    public static let topbarTitleShadowYOffset: CGFloat = 1

    /// Premium cinematic semi-translucent pure black surface backing.
    public static var cinematicBacking: Color {
        menuBackground
    }

    /// Dark translucent capsule fill when hovered.
    public static var capsuleHoverFill: Color {
        controlHoverBackground
    }

    /// Compatibility alias for active playback progress track.
    public static var progressRed: Color {
        progressFill
    }

    /// --color-player-error-bg: the error banner reads over any picture, so
    /// the fill is opaque rather than a scrim.
    public static var errorBackground: Color {
        Color(red: 180 / 255, green: 35 / 255, blue: 24 / 255)
    }

    /// --color-player-error-content
    public static var errorContent: Color {
        Color.white
    }

    /// Semi-translucent gray for timeline hovered track extension.
    public static var scrubberHoverTrack: Color {
        progressHoverTrack
    }

    /// Background track color for the scrubber timeline.
    public static var scrubberTrackBackground: Color {
        progressTrack
    }
}

enum PlaybackSubtitleFocusMetrics {
    /// --padding-subtitle-focus-cue-y
    static let cueVerticalPadding: CGFloat = 8
    /// --gap-subtitle-focus-cue
    static let cueGap: CGFloat = 8
    /// --gap-subtitle-focus-internal-line
    static let internalLineGap: CGFloat = 3
    static var minimumNaturalCueHeight: CGFloat {
        cueLineHeight + cueVerticalPadding * 2
    }
    /// --width-subtitle-focus-content-max
    static let contentMaxWidth: CGFloat = 960
    /// --spacing-8
    static let contentInset: CGFloat = 32
    /// --font-size-subtitle-focus-cue
    static let cueFontSize: CGFloat = 24
    /// --line-height-subtitle-focus-cue
    static let cueLineHeight: CGFloat = 32
    /// --font-weight-subtitle-focus-cue
    static let cueFontWeight = NSFont.Weight.semibold
    /// --font-size-subtitle-focus-cue-group
    static let cueGroupFontSize: CGFloat = 20
    /// --line-height-subtitle-focus-cue-group
    static let cueGroupLineHeight: CGFloat = 28
    /// --font-weight-subtitle-focus-cue-group
    static let cueGroupFontWeight = NSFont.Weight.medium
    /// --gap-playback-cue-metadata
    static let metadataCueGap = WorkbenchControlMetrics.redesignSpacing2
    /// --gap-playback-cue-metadata-item
    static let metadataItemGap = WorkbenchControlMetrics.redesignSpacing3
    /// --font-size-playback-cue-metadata
    static let metadataFontSize: CGFloat = 14
    /// --font-weight-playback-cue-metadata
    static let metadataFontWeight = NSFont.Weight.regular
    /// --line-height-playback-cue-metadata
    static let metadataLineHeight: CGFloat = 16
    static var metadataHeight: CGFloat {
        metadataCueGap + metadataLineHeight
    }
    /// --duration-subtitle-focus-scroll
    static let reelTransitionDuration = 0.4
    /// --easing-subtitle-focus-scroll
    static let scrollEasing = UnitBezier(x1: 0.22, y1: 1, x2: 0.36, y2: 1)
    /// --duration-subtitle-focus-fade-out
    static let focusFadeOutDuration = 0.3
    /// --delay-subtitle-focus-fade-in
    static let focusFadeInDelay = 0.1
    /// --duration-subtitle-focus-fade-in
    static let focusFadeInDuration = 0.3
    /// --easing-subtitle-focus-fade
    static let focusFadeEasing = UnitBezier(x1: 0.37, y1: 0, x2: 0.63, y2: 1)
    static func resolvedReelTransitionDuration(
        reducesMotion: Bool
    ) -> TimeInterval {
        reducesMotion ? 0 : reelTransitionDuration
    }
    static func resolvedFocusFadeOutDuration(
        reducesMotion: Bool
    ) -> TimeInterval {
        reducesMotion ? 0 : focusFadeOutDuration
    }
    static func resolvedFocusFadeInDelay(
        reducesMotion: Bool
    ) -> TimeInterval {
        reducesMotion ? 0 : focusFadeInDelay
    }
    static func resolvedFocusFadeInDuration(
        reducesMotion: Bool
    ) -> TimeInterval {
        reducesMotion ? 0 : focusFadeInDuration
    }
}

enum PlaybackCueTimelineMetrics {
    /// --gap-playback-cue-timeline-marker-inline
    static let markerHorizontalGap = WorkbenchControlMetrics.redesignSpacing6
    /// --width-playback-cue-timeline-connector
    static let connectorWidth: CGFloat = 1
    /// --gap-playback-cue-timeline-connector-marker
    static let connectorMarkerGap = WorkbenchControlMetrics.redesignSpacing2
}

enum PlaybackCollageSelectionMetrics {
    /// Provisional --size-playback-collage-checkbox: 31px icon box (document: 24px)
    static let checkboxSize: CGFloat = 31
}

enum PlaybackOverlayMetrics {
    static let tabGap = WorkbenchControlMetrics.redesignSpacing4
    static let tabHorizontalPadding = WorkbenchControlMetrics.redesignSpacing2
    static let tabIndicatorGap = WorkbenchControlMetrics.redesignSpacing1
    static let tabFontSize = WorkbenchControlMetrics.redesignFontSizeBody
    static let tabFontWeight = WorkbenchControlMetrics.redesignFontWeightTab
    static let tabIndicatorWidth = WorkbenchControlMetrics.redesignTabIndicatorWidth
    static let tabIndicatorHeight = WorkbenchControlMetrics.redesignTabIndicatorHeight
    static let tabSelectionMotionDuration = WorkbenchControlMetrics.redesignSidebarMotionDuration

    static var tabSelectionAnimation: Animation {
        WorkbenchControlMetrics.redesignTabMotionEasing.animation(
            duration: tabSelectionMotionDuration
        )
    }

    static func tabIndicatorFrame(for tabRect: CGRect) -> CGRect {
        CGRect(
            x: tabRect.midX - tabIndicatorWidth / 2,
            y: tabRect.maxY - tabIndicatorHeight,
            width: tabIndicatorWidth,
            height: tabIndicatorHeight
        )
    }

    static func interpolatedTabTextColor(progress: Double) -> NSColor {
        let clamped = min(1, max(0, progress))
        if clamped <= 0 {
            return WorkbenchRedesignColors.NS.textMuted
        }
        if clamped >= 1 {
            return WorkbenchRedesignColors.NS.textPrimary
        }
        return NSColor(name: nil) { appearance in
            var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0, a0: CGFloat = 0
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            appearance.performAsCurrentDrawingAppearance {
                let start = WorkbenchRedesignColors.NS.textMuted.usingColorSpace(.sRGB)
                    ?? WorkbenchRedesignColors.NS.textMuted
                let end = WorkbenchRedesignColors.NS.textPrimary.usingColorSpace(.sRGB)
                    ?? WorkbenchRedesignColors.NS.textPrimary
                start.getRed(&r0, green: &g0, blue: &b0, alpha: &a0)
                end.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            }
            let t = CGFloat(clamped)
            return NSColor(
                srgbRed: r0 + (r1 - r0) * t,
                green: g0 + (g1 - g0) * t,
                blue: b0 + (b1 - b0) * t,
                alpha: a0 + (a1 - a0) * t
            )
        }
    }
}

enum PlaybackChromeMetrics {
    /// --height-player-bottom-control-bar: 90px
    static let height: CGFloat = 90
    /// --height-player-bottom-controls-row: 44px
    static let bottomControlsRowHeight: CGFloat = 44
    /// --padding-player-speed-button-x: 10px
    static let speedButtonHorizontalPadding: CGFloat = 10
    /// --width-player-volume-slider: 68px
    static let volumeSliderWidth: CGFloat = 68
    /// --size-player-volume-thumb: 10px
    static let volumeThumbSize: CGFloat = 10
    /// --width-player-volume-value: 32px
    static let volumeValueWidth: CGFloat = 32
    /// --padding-player-volume-trailing: 10px
    static let volumeTrailingPadding: CGFloat = 10
    /// --duration-player-volume-expand: 0.18s
    static let volumeExpandDuration: Double = 0.18
    static let volumeExpandedWidth: CGFloat =
        WorkbenchControlMetrics.redesignIconButtonSize
        + volumeSliderWidth
        + WorkbenchControlMetrics.redesignSpacing1
        + volumeValueWidth
        + volumeTrailingPadding

    static let progressHitAreaHeight: CGFloat = 18
    static let progressTrackHeight: CGFloat = 3
    static let progressTrackHoverHeight: CGFloat = 6
    static let progressTimeCapsuleHeight: CGFloat = 22
    /// --height-player-time-button: 22px
    static let timeButtonHeight: CGFloat = 22
    /// --padding-player-time-button-x: 6px
    static let timeButtonHorizontalPadding: CGFloat = 6
    static let timeButtonTopOverflow: CGFloat = max(
        0,
        (timeButtonHeight - progressHitAreaHeight) / 2
    )
    static let progressThumbSize: CGFloat = 12
    static let windowControlButtonSize: CGFloat = 13
    static let windowControlGlyphSize: CGFloat = 7
    /// --duration-player-ui-idle-hide: 3s
    static let idleHideDuration: TimeInterval = 3

    /// How long each line of the error banner stays: 5s. See
    /// `docs/human/requirements/20260921-Bug-Missing Files Treated As Missing
    /// Database Records.md`.
    static let errorDuration: TimeInterval = 5
    /// --radius-player-error: 10px
    static let errorRadius: CGFloat = 10
    /// --font-size-player-error: 13px
    static let errorFontSize: CGFloat = 13
    /// --line-height-player-error: 20px
    static let errorLineHeight: CGFloat = 20
    /// --size-player-error-icon: 16px
    static let errorIconSize: CGFloat = 16
    /// --padding-player-error-x: 12px
    static let errorHorizontalPadding: CGFloat = 12
    /// --padding-player-error-y: 10px
    static let errorVerticalPadding: CGFloat = 10
    /// What the documented line height adds to the font's own line, set half
    /// above and half below each line as CSS line-height does.
    static let errorLeading: CGFloat = {
        let font = NSFont.systemFont(ofSize: errorFontSize, weight: .medium)
        return max(0, errorLineHeight - (font.ascender - font.descender + font.leading))
    }()

    /// --width-playback-feedback-max: 520px
    static let feedbackMaxWidth: CGFloat = 520
    /// --radius-playback-feedback: 10px
    static let feedbackRadius: CGFloat = 10
    /// --size-playback-feedback-icon: 23px
    static let feedbackIconSize: CGFloat = 23
    static let feedbackSpinnerSize: CGFloat = feedbackIconSize
    /// --font-size-playback-feedback: 18px
    static let feedbackFontSize: CGFloat = 18
    /// --line-height-playback-feedback: 26px
    static let feedbackLineHeight: CGFloat = 26
    /// Extra vertical room added to 18pt medium text to reach the 26px line box.
    static let feedbackLeading: CGFloat = {
        let font = NSFont.systemFont(ofSize: feedbackFontSize, weight: .medium)
        return max(0, feedbackLineHeight - (font.ascender - font.descender + font.leading))
    }()
    /// --delay-playback-loading-feedback: 300ms
    static let loadingFeedbackDelay: TimeInterval = 0.30
    static let loadingFeedbackDelayMilliseconds: UInt64 = 300

    static let chromeHorizontalPadding: CGFloat = 24
    /// --padding-player-chrome-x + --spacing-2: 32px
    static let progressRowHorizontalPadding: CGFloat =
        chromeHorizontalPadding + WorkbenchControlMetrics.redesignSpacing2
    static let chromeBottomPadding: CGFloat = 12
    static let progressTopPadding: CGFloat = 16
    static let progressTimeCapsuleHorizontalPadding: CGFloat = 8
    /// --padding-player-topbar-x: 16px
    static let topbarHorizontalPadding = WorkbenchControlMetrics.redesignSpacing4

    /// --spacing-1: 4px
    static let controlsGap = WorkbenchControlMetrics.redesignSpacing1
    /// --spacing-3: 12px
    static let progressTimeGap = WorkbenchControlMetrics.redesignSpacing3
    static let windowControlsGap: CGFloat = 8
    /// --gap-player-window-controls-return: 16px
    static let windowControlsReturnGap = WorkbenchControlMetrics.redesignSpacing4
    static let speedMenuGap: CGFloat = 8

    /// Provisional --max-width-player-audio-track-menu: the widest the audio
    /// track submenus grow to; longer names wrap inside it.
    static let audioTrackMenuMaxWidth: CGFloat = 300

    static let timeFontSize: CGFloat = 12
    static let progressTimeFontSize: CGFloat = 10

    /// --spacing-1: 4px
    static let progressTimeCapsuleGap = WorkbenchControlMetrics.redesignSpacing1
    static let progressTimeCapsuleYOffset: CGFloat = -(progressTimeCapsuleHeight + progressTimeCapsuleGap)
    /// --width-player-progress-thumbnail: 240px
    static let progressThumbnailWidth: CGFloat = 240
    /// --radius-library-cover: 8px
    static let progressThumbnailRadius = WorkbenchControlMetrics.redesignLibraryCoverRadius
    /// --spacing-1: 4px
    static let progressThumbnailGap = WorkbenchControlMetrics.redesignSpacing1
    /// --spacing-1: 4px
    static let progressWindowEdgeClampInset = WorkbenchControlMetrics.redesignSpacing1

    static func progressThumbnailSize(aspectRatio: Double) -> CGSize {
        let resolvedAspectRatio = (aspectRatio.isFinite && aspectRatio > 0)
            ? CGFloat(aspectRatio)
            : WorkbenchControlMetrics.redesignLibraryCoverAspectRatio
        let height = (progressThumbnailWidth / resolvedAspectRatio).rounded()
        return CGSize(width: progressThumbnailWidth, height: max(1, height))
    }

    static func progressThumbnailYOffset(thumbnailHeight: CGFloat) -> CGFloat {
        progressTimeCapsuleYOffset - progressThumbnailGap - max(0, thumbnailHeight)
    }

    static let windowControlBorderWidth: CGFloat = 0.5
    static let windowControlZoomGlyphSize: CGFloat = windowControlGlyphSize - 2

    /// --padding-player-cue-control-bar: 8px
    static let cueQueueBarPadding: CGFloat = 8
    /// --padding-player-cue-progress-leading: 4px
    static let cueQueueProgressLeadingPadding: CGFloat = 4
    /// --gap-player-cue-control-bar-row: 6px (top info row to bottom controls row gap)
    static let cueQueueBarRowGap: CGFloat = 6
    /// --spacing-5: 20px (fixed gap between queue progress and left-aligned source display)
    static let cueQueueInfoRowGap = WorkbenchControlMetrics.redesignSpacing5
    /// --spacing-1: 4px (English "Source:" trailing gap & source icon to text gap)
    static let cueQueueSourceGap = WorkbenchControlMetrics.redesignSpacing1
    /// --spacing-2: 8px (bottom row toggles and gap stepper spacing)
    static let cueQueueBarItemGap = WorkbenchControlMetrics.redesignSpacing2
    /// --radius-player-cue-control-bar: 10px
    static let cueQueueBarRadius: CGFloat = 10
    /// --height-player-cue-info-row: 22px
    static let cueQueueInfoRowHeight: CGFloat = 22
    /// --height-player-cue-control: 28px
    static let cueQueueControlHeight: CGFloat = 28
    /// --height-player-cue-control-bar: 72px (22 + 28 + 6 + 2 * 8)
    static let cueQueueBarHeight: CGFloat =
        cueQueueInfoRowHeight + cueQueueControlHeight + cueQueueBarRowGap + cueQueueBarPadding * 2
    /// --radius-player-cue-control: 6px
    static let cueQueueControlRadius: CGFloat = 6
    /// --font-size-player-cue-progress: 18px
    static let cueQueueProgressFontSize: CGFloat = 18
    /// --font-size-caption: 12px (toggle label)
    static let cueQueueToggleFontSize = WorkbenchControlMetrics.redesignFontSizeCaption
    /// --size-player-cue-toggle-icon: 16px
    static let cueQueueToggleIconSize: CGFloat = 16
    /// --font-size-caption: 12px (source label and value)
    static let cueQueueSourceFontSize = WorkbenchControlMetrics.redesignFontSizeCaption
    /// --size-player-cue-stepper-button: 22px
    static let cueQueueStepperButtonSize: CGFloat = 22
    /// --size-player-cue-stepper-icon: 14px
    static let cueQueueStepperIconSize: CGFloat = 14
    /// --size-player-cue-source-icon: 14px
    static let cueQueueSourceIconSize: CGFloat = 14
    /// Fixed total width of C-12.7 framed Gap Stepper, aligned with C-01.4 Number Field:
    /// 2 × stepperPadding (3) + 2 × stepperButtonSize (22) + 2 × spacing2 (8)
    /// + measured max digits (12pt semibold monospaced) + spacing1 (4) + measured "ms" (12pt regular).
    static func cueQueueGapStepperWidth(maximumMilliseconds: Int) -> CGFloat {
        let maxDigits = max(String(abs(maximumMilliseconds)).count, 1)
        let sample = String(repeating: "8", count: maxDigits)
        let digitsFont = NSFont.monospacedSystemFont(
            ofSize: timeFontSize,
            weight: .semibold
        )
        let digitsWidth = ceil((sample as NSString).size(withAttributes: [.font: digitsFont]).width)
        let unitWidth = WorkbenchNumberField.measuredUnitWidth("ms", fontSize: timeFontSize)
        return 2 * WorkbenchControlMetrics.redesignNumberStepperPadding
            + 2 * cueQueueStepperButtonSize
            + 2 * WorkbenchControlMetrics.redesignSpacing2
            + digitsWidth
            + WorkbenchControlMetrics.redesignSpacing1
            + unitWidth
    }
    @MainActor
    static let defaultCueQueueGapStepperWidth = cueQueueGapStepperWidth(
        maximumMilliseconds: SettingsStore.autoSwitchCueSequenceGapMaximumMilliseconds
    )
    /// --gap-player-cue-control-bar-bottom: 4px (--spacing-1) above the 18px scrubber hit area
    static let cueQueueBarBottomGap = WorkbenchControlMetrics.redesignSpacing1

    /// From the top of the 18px progress scrubber hit area down through the
    /// 44px controls row and 12px bottom padding (`74px`). The 16px
    /// `progressTopPadding` above it belongs to the playback stage tap area.
    static let bottomControlRegionHeight: CGFloat =
        progressHitAreaHeight + bottomControlsRowHeight + chromeBottomPadding

    /// Where the return button starts in the player and Playback Overlay top
    /// bars: after the window controls, or at the bar's own padding once the
    /// system titlebar has taken them over in fullscreen.
    @MainActor
    static func topbarReturnLeadingInset(isFullscreen: Bool) -> CGFloat {
        guard !isFullscreen else {
            return topbarHorizontalPadding
        }

        return WorkbenchControlMetrics.redesignSpacing6
            + AppWindowControls.clusterWidth
            + windowControlsReturnGap
    }

    /// What a centred title may occupy: the bar minus twice the wider side
    /// (including the `--spacing-3` safety gap), so it stays on the bar's
    /// centre line and reaches neither the leading nor the trailing controls.
    static func topbarCenterMaxWidth(
        barWidth: CGFloat,
        leadingOccupiedWidth: CGFloat,
        trailingOccupiedWidth: CGFloat,
        safetyGap: CGFloat = WorkbenchControlMetrics.redesignSpacing3
    ) -> CGFloat {
        let resolvedBarWidth = max(0, barWidth)
        let resolvedLeading = max(0, leadingOccupiedWidth)
        let resolvedTrailing = max(0, trailingOccupiedWidth)
        let resolvedGap = max(0, safetyGap)
        return max(
            0,
            resolvedBarWidth - 2 * (max(resolvedLeading, resolvedTrailing) + resolvedGap)
        )
    }
}
