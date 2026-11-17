import AppKit
import Carbon.HIToolbox
import Foundation
import SwiftUI
import Testing
@testable import CueSeekerApp

@Suite("Tooltip System & Usage Registry", .serialized)
struct TooltipTests {
    @Test
    func geometryDefaultsToTopCenteredAndFlipsToBottomWhenTopSafeMarginOverflows() {
        let visibleRect = CGRect(x: 0, y: 0, width: 800, height: 600)
        let size = CGSize(width: 120, height: 28)

        let normalAnchor = CGRect(x: 386, y: 200, width: 28, height: 28)
        let normalFrame = TooltipGeometry.frame(
            anchor: normalAnchor,
            size: size,
            visibleRect: visibleRect
        )
        #expect(normalFrame.midX == normalAnchor.midX)
        #expect(normalFrame.maxY == normalAnchor.minY - TooltipGeometry.gap)

        // Anchor too close to top edge (200 -> 20): 20 - 8 - 28 = -16 < 8 -> flips to bottom.
        let topEdgeAnchor = CGRect(x: 386, y: 20, width: 28, height: 28)
        let flippedFrame = TooltipGeometry.frame(
            anchor: topEdgeAnchor,
            size: size,
            visibleRect: visibleRect
        )
        #expect(flippedFrame.midX == topEdgeAnchor.midX)
        #expect(flippedFrame.minY == topEdgeAnchor.maxY + TooltipGeometry.gap)
    }

    @Test
    func geometryShiftsHorizontallyWithinWindowSafeMargins() {
        let visibleRect = CGRect(x: 0, y: 0, width: 800, height: 600)
        let size = CGSize(width: 200, height: 28)

        let leftAnchor = CGRect(x: 12, y: 100, width: 28, height: 28)
        let leftFrame = TooltipGeometry.frame(
            anchor: leftAnchor,
            size: size,
            visibleRect: visibleRect
        )
        #expect(leftFrame.minX == TooltipGeometry.windowSafeMargin)

        let rightAnchor = CGRect(x: 760, y: 100, width: 28, height: 28)
        let rightFrame = TooltipGeometry.frame(
            anchor: rightAnchor,
            size: size,
            visibleRect: visibleRect
        )
        #expect(rightFrame.maxX == visibleRect.maxX - TooltipGeometry.windowSafeMargin)
    }

    @MainActor
    @Test
    func dynamicPlaybackShortcutFormattingResolvesDefaultModifiedClearedAndConflictedKeys() {
        var keymap = PlaybackShortcutKeymap()

        // Default keys
        #expect(
            TooltipShortcut.action(.playPause).resolvedText(keymap: keymap) == "Space"
        )
        #expect(
            TooltipShortcut.action(.playPause).resolvedKeycaps(keymap: keymap) == [.text("Space")]
        )
        #expect(
            TooltipShortcut.action(.previous).resolvedText(keymap: keymap) == "A"
        )
        #expect(
            TooltipShortcut.action(.next).resolvedText(keymap: keymap) == "D"
        )
        #expect(
            TooltipShortcut.action(.repeatCue).resolvedText(keymap: keymap) == "R"
        )
        #expect(
            TooltipShortcut.action(.copyScreenshot).resolvedText(keymap: keymap) == "P"
        )
        #expect(
            TooltipShortcut.action(.toggleSubtitles).resolvedText(keymap: keymap) == "Q"
        )
        #expect(
            TooltipShortcut.action(.toggleFullscreen).resolvedText(keymap: keymap) == "F"
        )
        #expect(
            TooltipShortcut.action(.copyCollage).resolvedText(keymap: keymap) == "P"
        )
        #expect(
            TooltipShortcut.action(.openCommandPanel).resolvedText(keymap: keymap) == "K"
        )
        #expect(
            TooltipShortcut.action(.openPlaybackOverlay).resolvedText(keymap: keymap) == "↩"
        )
        #expect(
            TooltipShortcut.action(.openPlaybackOverlay).resolvedKeycaps(keymap: keymap) == [.returnKey]
        )
        #expect(
            TooltipShortcut.fixed("⌘,").resolvedKeycaps(keymap: keymap) == [.text("⌘"), .text(",")]
        )
        #expect(
            TooltipShortcut.fixed("Esc").resolvedKeycaps(keymap: keymap) == [.text("Esc")]
        )

        // Modified key (Shift + V -> ⇧V)
        keymap.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_ANSI_V), shift: true),
            for: .toggleSubtitles
        )
        #expect(
            TooltipShortcut.action(.toggleSubtitles).resolvedText(keymap: keymap) == "⇧V"
        )
        #expect(
            TooltipShortcut.action(.toggleSubtitles).resolvedKeycaps(keymap: keymap) == [.text("⇧"), .text("V")]
        )

        // Multi-modifier + Space (⌃⌥⇧⌘Space)
        let multiSpace = PlaybackShortcutKey(
            keyCode: UInt16(kVK_Space),
            command: true,
            option: true,
            control: true,
            shift: true
        )
        #expect(multiSpace.tooltipDisplayText == "⌃⌥⇧⌘Space")
        #expect(
            multiSpace.keycaps == [
                .text("⌃"),
                .text("⌥"),
                .text("⇧"),
                .text("⌘"),
                .text("Space"),
            ]
        )

        // Cleared key -> omitted (nil / empty)
        keymap.set(nil, for: .repeatCue)
        #expect(
            TooltipShortcut.action(.repeatCue).resolvedText(keymap: keymap) == nil
        )
        #expect(
            TooltipShortcut.action(.repeatCue).resolvedKeycaps(keymap: keymap).isEmpty
        )

        // Conflicting key -> omitted (nil / empty) for both conflicting actions
        keymap.set(
            PlaybackShortcutKey(keyCode: UInt16(kVK_Space)),
            for: .copyScreenshot
        )
        #expect(
            TooltipShortcut.action(.playPause).resolvedText(keymap: keymap) == nil
        )
        #expect(
            TooltipShortcut.action(.playPause).resolvedKeycaps(keymap: keymap).isEmpty
        )
        #expect(
            TooltipShortcut.action(.copyScreenshot).resolvedText(keymap: keymap) == nil
        )
        #expect(
            TooltipShortcut.action(.copyScreenshot).resolvedKeycaps(keymap: keymap).isEmpty
        )
    }

    @MainActor
    @Test
    func tooltipCenterEnforcesOneSecondHoverDelayWarmupSkipWindowAndForcedReset() async throws {
        var currentTime = Date(timeIntervalSinceReferenceDate: 10_000)
        let center = TooltipCenter(
            skipWindowDelay: 0.3,
            now: { currentTime }
        )
        let targetA = UUID()
        let targetB = UUID()
        let targetC = UUID()
        let anchorA = CGRect(x: 100, y: 100, width: 28, height: 28)
        let anchorB = CGRect(x: 200, y: 100, width: 28, height: 28)
        let anchorC = CGRect(x: 300, y: 100, width: 28, height: 28)

        // 1. Exiting before 1s (tooltip not shown yet) does NOT open the skip window
        center.hoverBegan(
            targetID: targetA,
            surface: .main,
            scenarioID: "topbar.entry.tasks",
            anchorRect: anchorA,
            content: .standard(
                label: "Tasks",
                shortcut: .none,
                wrapsText: false
            ),
            hoverDelay: 0.04
        )
        #expect(center.activeItem == nil)
        center.hoverEnded(targetID: targetA)
        #expect(center.lastHoverDismissedAt == nil)

        // Entering targetA again still requires waiting the full hoverDelay
        center.hoverBegan(
            targetID: targetA,
            surface: .main,
            scenarioID: "topbar.entry.tasks",
            anchorRect: anchorA,
            content: .standard(
                label: "Tasks",
                shortcut: .none,
                wrapsText: false
            ),
            hoverDelay: 0.04
        )
        #expect(center.activeItem == nil)

        try await Task.sleep(nanoseconds: 70_000_000)
        #expect(center.activeItem?.targetID == targetA)
        #expect(center.activeItem?.scenarioID == "topbar.entry.tasks")

        // 2. Exiting a shown tooltip via hoverEnded opens the 300ms skip window;
        // entering targetB within 300ms (e.g. 150ms later) shows targetB immediately without waiting.
        center.hoverEnded(targetID: targetA)
        #expect(center.activeItem == nil)
        #expect(center.lastHoverDismissedAt == currentTime)

        currentTime = currentTime.addingTimeInterval(0.15)
        center.hoverBegan(
            targetID: targetB,
            surface: .main,
            scenarioID: "topbar.entry.settings",
            anchorRect: anchorB,
            content: .standard(
                label: "Settings",
                shortcut: .fixed("⌘,"),
                wrapsText: false
            ),
            hoverDelay: 1.0
        )
        #expect(center.activeItem?.targetID == targetB)
        #expect(center.activeItem?.scenarioID == "topbar.entry.settings")

        // 3. Entering an adjacent targetC directly while targetB is still active also shows immediately.
        center.hoverBegan(
            targetID: targetC,
            surface: .main,
            scenarioID: "topbar.navigation.back",
            anchorRect: anchorC,
            content: .standard(
                label: "Back",
                shortcut: .none,
                wrapsText: false
            ),
            hoverDelay: 1.0
        )
        #expect(center.activeItem?.targetID == targetC)

        // 4. Exiting targetC and waiting > 300ms (e.g. 350ms) expires the skip window;
        // next hover restores the full hoverDelay wait.
        center.hoverEnded(targetID: targetC)
        #expect(center.activeItem == nil)
        currentTime = currentTime.addingTimeInterval(0.35)

        center.hoverBegan(
            targetID: targetB,
            surface: .main,
            scenarioID: "topbar.entry.settings",
            anchorRect: anchorB,
            content: .standard(
                label: "Settings",
                shortcut: .fixed("⌘,"),
                wrapsText: false
            ),
            hoverDelay: 0.04
        )
        #expect(center.activeItem == nil)
        try await Task.sleep(nanoseconds: 70_000_000)
        #expect(center.activeItem?.targetID == targetB)

        // 5. Forced hide (click/scroll/key/menu/dialog via hideImmediately / dismissFromUserInteraction)
        // immediately clears the skip window and suppresses re-showing until pointer exits,
        // and moving to another button within 300ms still requires the full hoverDelay wait.
        center.dismissFromUserInteraction()
        #expect(center.activeItem == nil)
        #expect(center.lastHoverDismissedAt == nil)

        center.updateAnchor(
            targetID: targetB,
            anchorRect: anchorB,
            content: .standard(
                label: "Settings",
                shortcut: .fixed("⌘,"),
                wrapsText: false
            )
        )
        try await Task.sleep(nanoseconds: 60_000_000)
        #expect(center.activeItem == nil)

        currentTime = currentTime.addingTimeInterval(0.05)
        center.hoverEnded(targetID: targetB)
        center.hoverBegan(
            targetID: targetA,
            surface: .main,
            scenarioID: "topbar.entry.tasks",
            anchorRect: anchorA,
            content: .standard(
                label: "Tasks",
                shortcut: .none,
                wrapsText: false
            ),
            hoverDelay: 0.04
        )
        // Must NOT show immediately because previous tooltip was force-hidden
        #expect(center.activeItem == nil)
        try await Task.sleep(nanoseconds: 70_000_000)
        #expect(center.activeItem?.targetID == targetA)

        // Also verify that if a tooltip exits normally (opening skip window) and then a key/click/menu
        // occurs before entering the next button, hideImmediately() clears the skip window timestamp.
        center.hoverEnded(targetID: targetA)
        #expect(center.lastHoverDismissedAt != nil)
        center.hideImmediately()
        #expect(center.lastHoverDismissedAt == nil)

        currentTime = currentTime.addingTimeInterval(0.05)
        center.hoverBegan(
            targetID: targetB,
            surface: .main,
            scenarioID: "topbar.entry.settings",
            anchorRect: anchorB,
            content: .standard(
                label: "Settings",
                shortcut: .fixed("⌘,"),
                wrapsText: false
            ),
            hoverDelay: 0.04
        )
        #expect(center.activeItem == nil)
        try await Task.sleep(nanoseconds: 70_000_000)
        #expect(center.activeItem?.targetID == targetB)

        center.hoverEnded(targetID: targetB)
        #expect(center.activeItem == nil)
    }

    @Test
    func truncationDetectionRequiresIntrinsicWidthToExceedRenderedWidth() {
        #expect(!TooltipGeometry.isTextTruncated(intrinsicWidth: 100, renderedWidth: 100))
        #expect(!TooltipGeometry.isTextTruncated(intrinsicWidth: 100.3, renderedWidth: 100))
        #expect(TooltipGeometry.isTextTruncated(intrinsicWidth: 140, renderedWidth: 100))
        #expect(!TooltipGeometry.isTextTruncated(intrinsicWidth: 140, renderedWidth: 0))
    }

    @MainActor
    @Test
    func tooltipOverlayViewRendersActiveItemInHostingViewWithoutReentrancyCrash() {
        let suiteName = "TooltipTests.\(UUID().uuidString)"
        let userDefaults = UserDefaults.temporary(suiteName: suiteName)!
        defer { userDefaults.removePersistentDomainAndPlist(forName: suiteName) }
        let settings = SettingsStore(userDefaults: userDefaults)
        let center = TooltipCenter()
        let rootView = TooltipOverlayView(surface: .main, center: center)
            .environmentObject(settings.playbackShortcuts)
            .environmentObject(settings.localization)
            .frame(width: 800, height: 600)

        let host = NSHostingView(rootView: rootView)
        host.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let targetA = UUID()
        center.hoverBegan(
            targetID: targetA,
            surface: .main,
            scenarioID: "topbar.entry.tasks",
            anchorRect: CGRect(x: 120, y: 20, width: 28, height: 28),
            content: .standard(
                label: "Tasks",
                shortcut: .none,
                wrapsText: false
            )
        )
        center.revealPendingNowForTesting()
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        #expect(center.activeItem?.targetID == targetA)

        // Switching to a CueState tooltip and laying out must also complete cleanly.
        let targetB = UUID()
        center.hoverBegan(
            targetID: targetB,
            surface: .main,
            scenarioID: "table.cue_state.unavailable",
            anchorRect: CGRect(x: 240, y: 120, width: 16, height: 16),
            content: .cueState(.unavailable(.videoMissing))
        )
        center.revealPendingNowForTesting()
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        #expect(center.activeItem?.targetID == targetB)

        center.dismiss()
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        #expect(center.activeItem == nil)
        window.orderOut(nil)

        let singleLineBubble = NSHostingView(
            rootView: TooltipStandardBubbleView(
                label: "Tasks",
                keycaps: [],
                wrapsText: false
            )
        )
        singleLineBubble.layoutSubtreeIfNeeded()
        #expect(abs(singleLineBubble.fittingSize.height - WorkbenchControlMetrics.redesignHeight) < 0.5)

        let shortcutBubble = NSHostingView(
            rootView: TooltipStandardBubbleView(
                label: "Settings",
                keycaps: [.text("⌘"), .text(",")],
                wrapsText: false
            )
        )
        shortcutBubble.layoutSubtreeIfNeeded()
        #expect(abs(shortcutBubble.fittingSize.height - WorkbenchControlMetrics.redesignHeight) < 0.5)

        // Short truncated-text tooltip (wrapsText: true) must shrink-wrap to its single-line
        // width rather than expanding to the 280px maximum width.
        let shortNonWrappedBubble = NSHostingView(
            rootView: TooltipStandardBubbleView(
                label: "Recent",
                keycaps: [],
                wrapsText: false
            )
        )
        shortNonWrappedBubble.layoutSubtreeIfNeeded()
        let shortWrappedBubble = NSHostingView(
            rootView: TooltipStandardBubbleView(
                label: "Recent",
                keycaps: [],
                wrapsText: true
            )
        )
        shortWrappedBubble.layoutSubtreeIfNeeded()
        #expect(abs(shortWrappedBubble.fittingSize.width - shortNonWrappedBubble.fittingSize.width) < 1.0)
        #expect(shortWrappedBubble.fittingSize.width < 120)
        #expect(abs(shortWrappedBubble.fittingSize.height - WorkbenchControlMetrics.redesignHeight) < 0.5)

        // Long truncated-text tooltip must cap container width at 280px and wrap across multiple lines.
        let longWrappedBubble = NSHostingView(
            rootView: TooltipStandardBubbleView(
                label: String(repeating: "VeryLongVideoDisplayTitleSegment ", count: 8),
                keycaps: [],
                wrapsText: true
            )
        )
        longWrappedBubble.layoutSubtreeIfNeeded()
        #expect(abs(longWrappedBubble.fittingSize.width - WorkbenchControlMetrics.redesignTooltipMaxWidth) < 1.0)
        #expect(longWrappedBubble.fittingSize.height > WorkbenchControlMetrics.redesignHeight)

        #expect(TooltipGeometry.inlineShortcutSpacing == WorkbenchControlMetrics.redesignSpacing2)
        #expect(TooltipGeometry.keycapSpacing == WorkbenchControlMetrics.redesignSpacing1)
        #expect(TooltipGeometry.maxWidth == WorkbenchControlMetrics.redesignTooltipMaxWidth)
        #expect(
            TooltipGeometry.truncatedTextMaxWidth
                == WorkbenchControlMetrics.redesignTooltipMaxWidth - WorkbenchControlMetrics.redesignControlPaddingX * 2
        )
        #expect(TooltipCenter.defaultHoverDelay == WorkbenchControlMetrics.redesignTooltipHoverDelay)
        #expect(TooltipCenter.defaultSkipWindowDelay == WorkbenchControlMetrics.redesignTooltipSkipWindowDelay)
        #expect(WorkbenchControlMetrics.redesignTooltipSkipWindowDelay == 0.3)

        // Player Chrome tooltips preserve isPlayerChrome == true through TooltipCenter.
        let playerChromeTarget = UUID()
        center.hoverBegan(
            targetID: playerChromeTarget,
            surface: .main,
            scenarioID: "player.bottom.screenshot",
            anchorRect: CGRect(x: 320, y: 540, width: 28, height: 28),
            content: .standard(
                label: "Copy Current Screenshot",
                shortcut: .action(.copyScreenshot),
                wrapsText: false
            ),
            isPlayerChrome: true
        )
        center.revealPendingNowForTesting()
        #expect(center.activeItem?.targetID == playerChromeTarget)
        #expect(center.activeItem?.isPlayerChrome == true)
        center.dismiss()

        let workbenchTooltipBubble = TooltipStandardBubbleView(
            label: "Settings",
            keycaps: [.text("⌘"), .text(",")],
            wrapsText: false,
            isPlayerChrome: false
        )
        #expect(workbenchTooltipBubble.showsSurfaceBorder == true)
        #expect(workbenchTooltipBubble.resolvedLabelColor == WorkbenchRedesignColors.tooltipText)
        #expect(workbenchTooltipBubble.resolvedKeycapBackground == WorkbenchRedesignColors.popoverSurfaceKeycapBg)
        #expect(workbenchTooltipBubble.resolvedKeycapForeground == WorkbenchRedesignColors.textMuted)

        let playerChromeTooltipBubble = TooltipStandardBubbleView(
            label: "Play",
            keycaps: [.text("Space")],
            wrapsText: false,
            isPlayerChrome: true
        )
        #expect(playerChromeTooltipBubble.showsSurfaceBorder == false)
        #expect(playerChromeTooltipBubble.resolvedLabelColor == PlaybackTheme.textPrimary)
        #expect(playerChromeTooltipBubble.resolvedKeycapBackground == PlaybackTheme.keycapBackground)
        #expect(playerChromeTooltipBubble.resolvedKeycapForeground == PlaybackTheme.textPrimary)
    }

    @MainActor
    @Test
    func allTooltipLocalizationKeysAndLegacyCopyUpdatesResolveInAllThreeLanguages() {
        let requiredKeys = [
            "topbar.back",
            "topbar.forward",
            "topbar.show_sidebar",
            "topbar.hide_sidebar",
            "task.entry",
            "topbar.settings",
            "playback.play",
            "playback.pause",
            "playback.mute",
            "playback.repeat",
            "settings.shortcuts.action.repeatCue",
            "settings.shortcuts.action.openCommandPanel",
            "settings.shortcuts.action.openPlaybackOverlay",
            "common.close",
            "table.state.content_changed",
            "table.state.changed_after_reindex",
            "table.state.previous",
            "table.state.current",
            "table.state.unavailable",
            "tooltip.topbar.back.disabled",
            "tooltip.topbar.forward.disabled",
            "tooltip.playback.return_to_workbench",
            "tooltip.playback_overlay.return_to_playback",
            "tooltip.command_panel.back",
            "tooltip.player.previous.cue",
            "tooltip.player.previous.cue.disabled",
            "tooltip.player.previous.video",
            "tooltip.player.previous.video.disabled",
            "tooltip.player.next.cue",
            "tooltip.player.next.cue.disabled",
            "tooltip.player.next.video",
            "tooltip.player.next.video.disabled",
            "tooltip.player.unmute",
            "tooltip.player.repeat.disabled",
            "tooltip.player.copy_screenshot",
            "tooltip.player.speed",
            "tooltip.player.fullscreen.enter",
            "tooltip.player.fullscreen.exit",
            "tooltip.player.fullscreen.disabled",
            "tooltip.input.search.clear",
            "tooltip.input.shortcut.clear",
            "tooltip.settings.shortcuts.restore_default",
            "tooltip.anki_export.choose_folder",
            "tooltip.anki_export.add_item",
            "tooltip.disabled.anki_export.all_items_added",
            "tooltip.disabled.cover_summary.no_playable_content",
            "tooltip.disabled.file.task_or_compaction_running",
            "tooltip.disabled.file.index_now.no_folder",
            "tooltip.disabled.filter.reset",
            "tooltip.disabled.settings.play.auto_switch",
            "playback.auto_pause",
            "playback.auto_switch",
            "tooltip.player.auto_switch_gap.disabled",
            "tooltip.player.auto_switch_gap.decrease",
            "tooltip.player.auto_switch_gap.decrease.disabled",
            "tooltip.player.auto_switch_gap.increase",
            "tooltip.player.auto_switch_gap.increase.disabled",
            "tooltip.disabled.settings.subtitle.restore_defaults",
            "tooltip.disabled.settings.maintenance.actions",
            "tooltip.disabled.edit_cover.save"
        ]

        let concreteLanguages: [AppLanguage] = [
            .english,
            .simplifiedChinese,
            .traditionalChinese
        ]
        for language in concreteLanguages {
            for key in requiredKeys {
                let value = localized(key, language: language)
                #expect(!value.isEmpty, "Missing localization for \(key) in \(language.rawValue)")
                #expect(value != key, "Unresolved key \(key) in \(language.rawValue)")
            }
        }

        // Verify legacy copy updates explicitly
        #expect(localized("topbar.back", language: .simplifiedChinese) == "后退")
        #expect(localized("topbar.back", language: .traditionalChinese) == "後退")
        #expect(localized("playback.repeat", language: .english) == "Replay Current Cue")
        #expect(localized("playback.repeat", language: .simplifiedChinese) == "重播当前台词")
        #expect(localized("playback.repeat", language: .traditionalChinese) == "重播目前台詞")
        #expect(localized("settings.shortcuts.action.repeatCue", language: .english) == "Replay Current Cue")
        #expect(localized("settings.shortcuts.action.repeatCue", language: .simplifiedChinese) == "重播当前台词")
        #expect(localized("settings.shortcuts.action.repeatCue", language: .traditionalChinese) == "重播目前台詞")

        let step = SettingsStore.autoSwitchCueSequenceGapStepMilliseconds
        let minGap = SettingsStore.autoSwitchCueSequenceGapMinimumMilliseconds
        let maxGap = SettingsStore.autoSwitchCueSequenceGapMaximumMilliseconds
        #expect(
            String(format: localized("tooltip.player.auto_switch_gap.decrease", language: .english), step)
                == "Decrease Auto Switch Gap (100ms)"
        )
        #expect(
            String(format: localized("tooltip.player.auto_switch_gap.decrease.disabled", language: .simplifiedChinese), minGap)
                == "已达到最小间隔 (0ms)"
        )
        #expect(
            String(format: localized("tooltip.player.auto_switch_gap.increase.disabled", language: .traditionalChinese), maxGap)
                == "已達到最大間隔 (10000ms)"
        )
    }

    @MainActor
    @Test
    func tooltipRemainsVisibleAcrossWindowFocusLossAndDismissesOnWindowClose() {
        let center = TooltipCenter()
        let target = UUID()
        center.hoverBegan(
            targetID: target,
            surface: .main,
            scenarioID: "topbar.entry.tasks",
            anchorRect: CGRect(x: 120, y: 20, width: 28, height: 28),
            content: .standard(label: "Tasks", shortcut: .none, wrapsText: false)
        )
        center.revealPendingNowForTesting()
        #expect(center.activeItem?.targetID == target)

        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: nil)
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        #expect(center.activeItem?.targetID == target)

        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        #expect(center.activeItem == nil)
    }

    @MainActor
    @Test
    func tooltipCenterBlocksWhileMousePressedOrHoverSuppressed() async throws {
        var currentTime = Date(timeIntervalSinceReferenceDate: 20_000)
        var isBlocked = false
        var isSuppressed = false
        let center = TooltipCenter(
            skipWindowDelay: 0.3,
            now: { currentTime },
            isPointerInteractionBlocked: { isBlocked },
            isHoverSuppressed: { isSuppressed }
        )
        let targetA = UUID()
        let targetB = UUID()
        let anchorA = CGRect(x: 40, y: 40, width: 80, height: 24)
        let anchorB = CGRect(x: 140, y: 40, width: 80, height: 24)

        // Establish a dismissed tooltip so the 300ms skip window would otherwise be open.
        center.hoverBegan(
            targetID: targetA,
            scenarioID: "topbar.entry.tasks",
            anchorRect: anchorA,
            content: .standard(label: "Tasks", shortcut: .none, wrapsText: false),
            hoverDelay: 0.04
        )
        center.revealPendingNowForTesting()
        center.hoverEnded(targetID: targetA)
        #expect(center.lastHoverDismissedAt == currentTime)

        // Held mouse button or active text drag must block starting or revealing targetB.
        isBlocked = true
        currentTime = currentTime.addingTimeInterval(0.05)
        center.hoverBegan(
            targetID: targetB,
            scenarioID: "topbar.entry.settings",
            anchorRect: anchorB,
            content: .standard(label: "Settings", shortcut: .none, wrapsText: false),
            hoverDelay: 0.04
        )
        #expect(center.hoveredTarget == nil)
        #expect(center.activeItem == nil)
        center.revealPendingNowForTesting()
        #expect(center.activeItem == nil)

        // Stationary pointer suppression must also block hoverBegan.
        isBlocked = false
        isSuppressed = true
        center.hoverBegan(
            targetID: targetB,
            scenarioID: "topbar.entry.settings",
            anchorRect: anchorB,
            content: .standard(label: "Settings", shortcut: .none, wrapsText: false),
            hoverDelay: 0.04
        )
        #expect(center.hoveredTarget == nil)
        #expect(center.activeItem == nil)

        // Once unblocked/unsuppressed, hovering waits the delay before showing.
        isSuppressed = false
        center.hoverBegan(
            targetID: targetB,
            scenarioID: "topbar.entry.settings",
            anchorRect: anchorB,
            content: .standard(label: "Settings", shortcut: .none, wrapsText: false),
            hoverDelay: 0.02
        )
        #expect(center.activeItem == nil)
        for _ in 0..<50 where center.activeItem == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(center.activeItem?.targetID == targetB)
    }

    @MainActor
    @Test
    func tooltipCenterRestartsFullDelayOnlyAfterWakeMovementWithinSameTarget() async throws {
        var currentTime = Date(timeIntervalSinceReferenceDate: 30_000)
        let pointerOrigin = CGPoint(x: 200, y: 200)
        let center = TooltipCenter(
            skipWindowDelay: 0.3,
            now: { currentTime },
            mouseLocation: { pointerOrigin },
            isPointerInteractionBlocked: { false },
            isHoverSuppressed: { false }
        )
        let target = UUID()
        let anchor = CGRect(x: 160, y: 180, width: 120, height: 24)

        center.hoverBegan(
            targetID: target,
            scenarioID: "truncated.dialog.title",
            anchorRect: anchor,
            content: .standard(label: "Long Dialog Title", shortcut: .none, wrapsText: true),
            hoverDelay: 0.02
        )
        center.revealPendingNowForTesting()
        #expect(center.activeItem?.targetID == target)

        center.hideImmediately()
        #expect(center.activeItem == nil)
        #expect(center.suppressedTargetID == target)
        #expect(center.lastHoverDismissedAt == nil)

        // Movement smaller than wakeMovementThreshold (0.5pt) must remain suppressed.
        center.notePointerMoved(atScreenLocation: CGPoint(x: 200.2, y: 200.2))
        #expect(center.suppressedTargetID == target)
        center.revealPendingNowForTesting()
        #expect(center.activeItem == nil)

        // Reaching wakeMovementThreshold clears suppression and restarts the full delay (no instant skip).
        currentTime = currentTime.addingTimeInterval(0.05)
        center.notePointerMoved(
            atScreenLocation: CGPoint(
                x: pointerOrigin.x + PointerHoverScrollState.wakeMovementThreshold,
                y: pointerOrigin.y
            )
        )
        #expect(center.suppressedTargetID == nil)
        #expect(center.activeItem == nil)

        for _ in 0..<50 where center.activeItem == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(center.activeItem?.targetID == target)
    }

    @MainActor
    @Test
    func tooltipCenterActivatesAtUpdatedAnchorAfterTranslationDuringHoverDelay() async throws {
        let center = TooltipCenter()
        let target = UUID()
        let initialAnchor = CGRect(x: 220, y: 12, width: 28, height: 28)
        let translatedAnchor = CGRect(x: 76, y: 12, width: 28, height: 28)
        let finalAnchor = CGRect(x: 112, y: 12, width: 28, height: 28)

        center.hoverBegan(
            targetID: target,
            surface: .main,
            scenarioID: "topbar.sidebar.toggle",
            anchorRect: initialAnchor,
            content: .standard(label: "Hide Sidebar", shortcut: .none, wrapsText: false),
            hoverDelay: 0.04
        )
        #expect(center.activeItem == nil)
        #expect(center.hoveredTarget?.item.anchorRect == initialAnchor)

        center.updateAnchor(targetID: target, anchorRect: translatedAnchor)
        #expect(center.activeItem == nil)
        #expect(center.hoveredTarget?.item.anchorRect == translatedAnchor)

        for _ in 0..<50 where center.activeItem == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(center.activeItem?.targetID == target)
        #expect(center.activeItem?.anchorRect == translatedAnchor)

        center.updateAnchor(targetID: target, anchorRect: finalAnchor)
        #expect(center.activeItem?.anchorRect == finalAnchor)

        center.hoverEnded(targetID: target)
        #expect(center.activeItem == nil)
    }

    private func localized(_ key: String, language: AppLanguage) -> String {
        AppLocalization._bundleForTesting(language).localizedString(
            forKey: key,
            value: key,
            table: nil
        )
    }
}
