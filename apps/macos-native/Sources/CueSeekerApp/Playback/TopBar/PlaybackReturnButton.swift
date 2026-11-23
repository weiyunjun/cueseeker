import SwiftUI

/// The way back to the Workbench from the playback page: an Icon Button after
/// the native window controls, in the player top bar and again in the
/// Playback Overlay's top bar, at the same place in both. Both bars are the
/// window controls' band, so centring the button in the bar puts it on the
/// controls' centre line.
struct PlaybackReturnButton: View {
    /// The colors of the surface the button is drawn on.
    var iconColor: Color? = nil
    let hoverBackground: Color
    var pressedBackground: Color = WorkbenchRedesignColors.bgPressed
    var scenarioID: String = "player.topbar.return"
    var tooltipLabel: String? = nil
    var tooltipShortcut: TooltipShortcut = .none
    var accessibilityLabel: String? = nil
    var isPlayerChrome: Bool = false
    var accessibilityNodeID: String? = nil
    let action: () -> Void
    @Environment(\.isAppFullscreen) private var isAppFullscreen
    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        WorkbenchIconButton(
            icon: .caretLeft,
            isPlayerChrome: isPlayerChrome,
            hoverBackground: hoverBackground,
            pressedBackground: pressedBackground,
            iconColor: iconColor,
            accessibilityNodeID: accessibilityNodeID,
            action: action
        )
        .workbenchTooltip(
            scenarioID: scenarioID,
            label: tooltipLabel ?? L("tooltip.playback.return_to_workbench"),
            shortcut: tooltipShortcut
        )
        .accessibilityLabel(accessibilityLabel ?? L("playback.close_and_return"))
        .accessibilityIdentifier("playback-return")
        .playerInteractiveRegion()
        .padding(.leading, leadingInset)
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    /// After the window controls: their inset, their measured width, then
    /// the gap. In fullscreen the system titlebar owns them, so the button
    /// takes the bar's own leading padding instead of their empty band.
    private var leadingInset: CGFloat {
        PlaybackChromeMetrics.topbarReturnLeadingInset(
            isFullscreen: isAppFullscreen
        )
    }
}
