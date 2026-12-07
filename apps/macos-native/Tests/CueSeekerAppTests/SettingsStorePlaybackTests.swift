import AppKit
import CueSeekerCore
import CueSeekerPlayback
import Foundation
import Testing
@testable import CueSeekerApp

@MainActor
@Test
func settingsStoreDefaultsToValidOnOffPlaylistCueState() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 500)
        #expect(store.seekForwardIntervalSeconds == 5)
        #expect(store.seekBackwardIntervalSeconds == 5)
        #expect(store.defaultCurrentCuePreference == .last)
        #expect(store.playbackDecodeMode == .hardware)
        #expect(store.srtSubtitleStyle.size == 70)
        #expect(!store.isCueQueueControlBarPinned)
        #expect(!store.showsPlayerRemainingTime)
    }
}

@MainActor
@Test
func settingsStorePersistsPlayerRemainingTimeModeAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(!store.showsPlayerRemainingTime)

        store.showsPlayerRemainingTime = true
        let remainingReload = SettingsStore(userDefaults: userDefaults)
        #expect(remainingReload.showsPlayerRemainingTime)

        remainingReload.showsPlayerRemainingTime = false
        let totalReload = SettingsStore(userDefaults: userDefaults)
        #expect(!totalReload.showsPlayerRemainingTime)
    }
}

@Test
func playbackChromeRightTimeFormattingCoversTotalRemainingScrubAndNoDuration() {
    #expect(PlaybackChromeMetrics.timeButtonHeight == 22)
    #expect(PlaybackChromeMetrics.timeButtonHorizontalPadding == 6)
    #expect(PlaybackChromeMetrics.timeButtonTopOverflow == 2)

    // Total duration mode stays fixed regardless of playback or scrub position.
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 30, duration: 125.9, showsRemainingTime: false) == "02:05")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 110, duration: 125.9, showsRemainingTime: false) == "02:05")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 10, duration: 3661.4, showsRemainingTime: false) == "01:01:01")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: 0, showsRemainingTime: false) == "00:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: .nan, showsRemainingTime: false) == "00:00")

    // Remaining time mode tracks current/scrub time and prefixes "-".
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 30, duration: 125.9, showsRemainingTime: true) == "-01:35")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 110, duration: 125.9, showsRemainingTime: true) == "-00:15")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 130, duration: 125.9, showsRemainingTime: true) == "-00:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 1, duration: 3661.4, showsRemainingTime: true) == "-01:01:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: 0, showsRemainingTime: true) == "-00:00")
    #expect(PlaybackChromeMetrics.formattedRightTime(currentSeconds: 0, duration: .infinity, showsRemainingTime: true) == "-00:00")

    #expect(PlaybackChromeMetrics.displayedSeconds(for: 12.9) == 12)
    #expect(PlaybackChromeMetrics.displayedSeconds(for: -4) == 0)
    #expect(PlaybackChromeMetrics.displayedSeconds(for: .nan) == 0)
}

@MainActor
@Test
func settingsStorePersistsCueQueueControlBarPinnedAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(!store.isCueQueueControlBarPinned)

        store.isCueQueueControlBarPinned = true
        let pinnedReload = SettingsStore(userDefaults: userDefaults)
        #expect(pinnedReload.isCueQueueControlBarPinned)

        pinnedReload.isCueQueueControlBarPinned = false
        let unpinnedReload = SettingsStore(userDefaults: userDefaults)
        #expect(!unpinnedReload.isCueQueueControlBarPinned)
    }
}

@MainActor
@Test
func settingsStorePersistsOnlyTheThreeValidPlaylistCueStates() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)

        store.autoSwitchToNextCuesInPlaylistEnabled = true
        store.setAutoSwitchCueSequenceGapMilliseconds(750)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(store.autoSwitchToNextCuesInPlaylistEnabled)

        store.autoPauseAfterCueFinishesEnabled = false

        #expect(!store.autoPauseAfterCueFinishesEnabled)
        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)

        store.autoSwitchToNextCuesInPlaylistEnabled = true

        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)

        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(!reloadedStore.autoPauseAfterCueFinishesEnabled)
        #expect(!reloadedStore.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(reloadedStore.autoSwitchCueSequenceGapMilliseconds == 750)
    }
}

@MainActor
@Test
func settingsStoreMigratesAndNormalizesPersistedOffOnPlaylistCueState() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(false, forKey: "onlyPlayCuesInPlaylistEnabled")
        userDefaults.set(true, forKey: "autoSwitchToNextCuesInPlaylistEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(!store.autoPauseAfterCueFinishesEnabled)
        #expect(!store.autoSwitchToNextCuesInPlaylistEnabled)
        #expect(!userDefaults.bool(
            forKey: "autoSwitchToNextCuesInPlaylistEnabled"
        ))
        #expect(userDefaults.object(forKey: "onlyPlayCuesInPlaylistEnabled") == nil)
        #expect(!userDefaults.bool(forKey: "autoPauseAfterCueFinishesEnabled"))
    }
}

@MainActor
@Test
func settingsStoreMigratesStoredAutoStopPreferenceOverLegacyOnlyPlayValue() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(false, forKey: "onlyPlayCuesInPlaylistEnabled")
        userDefaults.set(true, forKey: "autoStopAfterCueFinishesEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(userDefaults.object(forKey: "onlyPlayCuesInPlaylistEnabled") == nil)
        #expect(userDefaults.object(forKey: "autoStopAfterCueFinishesEnabled") == nil)
        #expect(userDefaults.bool(forKey: "autoPauseAfterCueFinishesEnabled"))
    }
}

@MainActor
@Test
func settingsStoreKeepsStoredAutoPausePreferenceOverLegacyAutoStopValue() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(false, forKey: "autoStopAfterCueFinishesEnabled")
        userDefaults.set(true, forKey: "autoPauseAfterCueFinishesEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(userDefaults.object(forKey: "autoStopAfterCueFinishesEnabled") == nil)
        #expect(userDefaults.bool(forKey: "autoPauseAfterCueFinishesEnabled"))
    }
}

@MainActor
@Test
func settingsStoreMigratesEnabledLegacyAutoPlayToBothPlaylistBehaviors() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        userDefaults.set(true, forKey: "autoPlayCueSequenceEnabled")

        let store = SettingsStore(userDefaults: userDefaults)

        #expect(store.autoPauseAfterCueFinishesEnabled)
        #expect(store.autoSwitchToNextCuesInPlaylistEnabled)

        userDefaults.set(false, forKey: "autoPlayCueSequenceEnabled")
        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(reloadedStore.autoPauseAfterCueFinishesEnabled)
        #expect(reloadedStore.autoSwitchToNextCuesInPlaylistEnabled)
    }
}

@MainActor
@Test
func settingsStoreClampsCueSequenceAutoSwitchGap() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)

        store.setAutoSwitchCueSequenceGapMilliseconds(-1)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 0)

        store.setAutoSwitchCueSequenceGapMilliseconds(10_001)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 10_000)

        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(reloadedStore.autoSwitchCueSequenceGapMilliseconds == 10_000)
    }
}

@MainActor
@Test
func settingsStoreStepsCueSequenceAutoSwitchGapByHundredMillisecondsAndClampsAtBoundaries() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 500)
        #expect(store.canDecreaseAutoSwitchCueSequenceGap)
        #expect(store.canIncreaseAutoSwitchCueSequenceGap)

        store.decreaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 400)

        store.increaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 500)

        store.setAutoSwitchCueSequenceGapMilliseconds(100)
        #expect(store.canDecreaseAutoSwitchCueSequenceGap)
        store.decreaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 0)
        #expect(!store.canDecreaseAutoSwitchCueSequenceGap)
        #expect(store.canIncreaseAutoSwitchCueSequenceGap)

        store.decreaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 0)

        store.setAutoSwitchCueSequenceGapMilliseconds(9_900)
        #expect(store.canIncreaseAutoSwitchCueSequenceGap)
        store.increaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 10_000)
        #expect(!store.canIncreaseAutoSwitchCueSequenceGap)
        #expect(store.canDecreaseAutoSwitchCueSequenceGap)

        store.increaseAutoSwitchCueSequenceGapMilliseconds()
        #expect(store.autoSwitchCueSequenceGapMilliseconds == 10_000)

        let reloadedStore = SettingsStore(userDefaults: userDefaults)
        #expect(reloadedStore.autoSwitchCueSequenceGapMilliseconds == 10_000)
    }
}

@MainActor
@Test
func settingsStoreKeepsTheSRTSubtitleStyleAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.srtSubtitleStyle == SRTSubtitleStyle())
        #expect(store.srtSubtitleStyle.size == 70)

        store.srtSubtitleStyle.size = 42
        store.srtSubtitleStyle.borderType = .backgroundBox
        store.srtSubtitleStyle.horizontalAlignment = .left

        let reloadedStore = SettingsStore(userDefaults: userDefaults)

        #expect(reloadedStore.srtSubtitleStyle == store.srtSubtitleStyle)
        #expect(reloadedStore.srtSubtitleStyle.size == 42)

        reloadedStore.restoreDefaultSubtitleStyle()
        #expect(reloadedStore.srtSubtitleStyle == SRTSubtitleStyle())
        #expect(reloadedStore.srtSubtitleStyle.size == 70)
    }
}

@MainActor
@Test
func settingsStoreMapsLegacyAutoDecodeModeToHardwareAndPreservesSoftware() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let freshStore = SettingsStore(userDefaults: userDefaults)
        #expect(freshStore.playbackDecodeMode == .hardware)

        userDefaults.set("auto", forKey: "playbackDecodeMode")
        let migratedAutoStore = SettingsStore(userDefaults: userDefaults)
        #expect(migratedAutoStore.playbackDecodeMode == .hardware)

        migratedAutoStore.playbackDecodeMode = .software
        let softwareReload = SettingsStore(userDefaults: userDefaults)
        #expect(softwareReload.playbackDecodeMode == .software)
    }
}

@MainActor
@Test
func settingsStoreClampsAndPersistsSeekIntervalsAcrossLaunches() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.seekForwardIntervalSeconds == 5)
        #expect(store.seekBackwardIntervalSeconds == 5)

        store.setSeekForwardIntervalSeconds(0)
        store.setSeekBackwardIntervalSeconds(99)
        #expect(store.seekForwardIntervalSeconds == 1)
        #expect(store.seekBackwardIntervalSeconds == 60)

        store.setSeekForwardIntervalSeconds(12)
        store.setSeekBackwardIntervalSeconds(3)

        let reloaded = SettingsStore(userDefaults: userDefaults)
        #expect(reloaded.seekForwardIntervalSeconds == 12)
        #expect(reloaded.seekBackwardIntervalSeconds == 3)

        userDefaults.set(-4, forKey: "seekForwardIntervalSeconds")
        userDefaults.set(120, forKey: "seekBackwardIntervalSeconds")
        let clampedReload = SettingsStore(userDefaults: userDefaults)
        #expect(clampedReload.seekForwardIntervalSeconds == 1)
        #expect(clampedReload.seekBackwardIntervalSeconds == 60)
    }
}

@MainActor
@Test
func settingsStorePersistsDefaultCurrentCuePreferenceAndMenuAvoidsTruncation() {
    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let store = SettingsStore(userDefaults: userDefaults)
        #expect(store.defaultCurrentCuePreference == .last)

        store.defaultCurrentCuePreference = .first
        let firstReload = SettingsStore(userDefaults: userDefaults)
        #expect(firstReload.defaultCurrentCuePreference == .first)

        firstReload.defaultCurrentCuePreference = .last
        let lastReload = SettingsStore(userDefaults: userDefaults)
        #expect(lastReload.defaultCurrentCuePreference == .last)

        userDefaults.set("unexpected", forKey: "defaultCurrentCuePreference")
        let fallbackReload = SettingsStore(userDefaults: userDefaults)
        #expect(fallbackReload.defaultCurrentCuePreference == .last)
    }

    let shortTitlesPanelSize = SettingsDefaultCurrentCueMenu.panelSize(
        titles: ["First", "Last"]
    )
    #expect(shortTitlesPanelSize.width == WorkbenchControlMetrics.redesignSettingsPopupWidth)
    #expect(
        shortTitlesPanelSize.height
            == CGFloat(SubtitleFocusDefaultCuePreference.allCases.count)
                * WorkbenchControlMetrics.redesignMenuItemHeight
                + MenuMetrics.padding * 2
    )

    for localizedTitles in [
        ["First Matching Cue", "Last Matching Cue"],
        ["符合要求的第一句", "符合要求的最后一句"],
        ["符合要求的第一句", "符合要求的最後一句"],
    ] {
        let panelSize = SettingsDefaultCurrentCueMenu.panelSize(titles: localizedTitles)
        #expect(panelSize.width >= WorkbenchControlMetrics.redesignSettingsPopupWidth)
        let stackWidth = SettingsDefaultCurrentCueMenu.itemStackWidth(for: localizedTitles)
        #expect(panelSize.width == stackWidth + MenuMetrics.padding * 2)
    }
}

@MainActor
@Test
func settingsLanguageMenuMatchesPopupWidthAndHeight() {
    #expect(
        SettingsLanguageMenu.panelSize.width
            == WorkbenchControlMetrics.redesignSettingsPopupWidth
    )
    #expect(
        SettingsLanguageMenu.panelSize.height
            == CGFloat(AppLanguage.allCases.count) * WorkbenchControlMetrics.redesignMenuItemHeight
                + MenuMetrics.padding * 2
    )
}

@MainActor
@Test
func compactDatabaseConfirmationUsesUnifiedConfirmationSessionAndBlocksTermination() throws {
    let tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("CueSeekerCompactConfirmationTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    withTemporaryPlaybackSettingsUserDefaults { userDefaults in
        let app = AppCoordinator(
            userDefaults: userDefaults,
            databaseURL: tempRoot.appendingPathComponent("index.sqlite")
        )
        #expect(!app.isBlockingConfirmationPresented)
        #expect(app.settings.confirmation.session == nil)

        app.requestCompactDatabaseConfirmation()

        #expect(app.isBlockingConfirmationPresented)
        guard let session = app.settings.confirmation.session else {
            Issue.record("Expected Settings compact database confirmation session")
            return
        }
        #expect(session.title == L("settings.maintenance.compact_title"))
        #expect(session.message == L("settings.maintenance.compact_message"))
        #expect(session.actions.count == 2)
        #expect(session.actions[0].style == .neutral)
        #expect(session.actions[0].isDefault)
        #expect(session.actions[0].isCancel)
        #expect(session.actions[1].style == .destructive)
        #expect(session.actions[1].title == L("settings.maintenance.compact_confirm"))

        session.actions[0].action()
        #expect(app.settings.confirmation.session == nil)
        #expect(!app.isBlockingConfirmationPresented)
    }
}

@MainActor
private func withTemporaryPlaybackSettingsUserDefaults(_ body: (UserDefaults) -> Void) {
    _ = NSApplication.shared
    let suiteName = "CueSeekerPlaybackSettingsTests-\(UUID().uuidString)"
    let userDefaults = UserDefaults.temporary(suiteName: suiteName)!
    defer {
        userDefaults.removePersistentDomainAndPlist(forName: suiteName)
    }

    body(userDefaults)
}
