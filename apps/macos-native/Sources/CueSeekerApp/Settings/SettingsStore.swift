import AppKit
import Carbon.HIToolbox
import Foundation
import SwiftUI
import CueSeekerCore
import CueSeekerPlayback

@MainActor
final class CueGroupPresentationStore: ObservableObject {
    @Published private(set) var isEnabled: Bool

    private let userDefaults: UserDefaults
    private let userDefaultsKey: String

    init(
        isEnabled: Bool,
        userDefaults: UserDefaults,
        userDefaultsKey: String
    ) {
        self.isEnabled = isEnabled
        self.userDefaults = userDefaults
        self.userDefaultsKey = userDefaultsKey
    }

    func set(_ isEnabled: Bool) {
        guard self.isEnabled != isEnabled else {
            return
        }
        self.isEnabled = isEnabled
        userDefaults.set(isEnabled, forKey: userDefaultsKey)
    }

    func setFromUser(_ isEnabled: Bool) {
        set(isEnabled)
    }
}

struct CueGroupPresentationGate: View {
    @ObservedObject var store: CueGroupPresentationStore
    let isActive: Bool
    @Binding var appliedValue: Bool?

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .onAppear {
                applyCurrentValueIfActive()
            }
            .onChange(of: store.isEnabled) { _ in
                applyCurrentValueIfActive()
            }
            .onChange(of: isActive) { isActive in
                if isActive {
                    appliedValue = store.isEnabled
                }
            }
    }

    private func applyCurrentValueIfActive() {
        guard isActive else {
            return
        }
        appliedValue = store.isEnabled
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    private static let appAppearanceModeKey = "appAppearanceMode"
    private static let appLanguageKey = "appLanguage"
    private static let searchFacetExclusionsKey = "searchFacetExclusions"
    private static let searchSortOrderKey = "searchSortOrder"
    private static let excerptFacetExclusionsKey = "excerptFacetExclusionsByListID"
    private static let excerptSortOrderByListIDKey = "excerptSortOrderByListID"
    private static let recentExcerptSaveListKey = "recentExcerptSaveListID"
    private static let ankiExportFrontItemsKey = "ankiExportFrontItems"
    private static let ankiExportBackItemsKey = "ankiExportBackItems"
    private static let ankiExportFolderPathKey = "ankiExportFolderPath"
    private static let showCueGroupKey = "showCueGroup"
    private static let playbackDecodeModeKey = "playbackDecodeMode"
    private static let legacyAutoPlayCueSequenceEnabledKey = "autoPlayCueSequenceEnabled"
    private static let legacyOnlyPlayCuesInPlaylistEnabledKey = "onlyPlayCuesInPlaylistEnabled"
    private static let legacyAutoStopAfterCueFinishesEnabledKey = "autoStopAfterCueFinishesEnabled"
    private static let autoPauseAfterCueFinishesEnabledKey = "autoPauseAfterCueFinishesEnabled"
    private static let autoSwitchToNextCuesInPlaylistEnabledKey = "autoSwitchToNextCuesInPlaylistEnabled"
    private static let autoPlayCueSequenceGapMillisecondsKey = "autoPlayCueSequenceGapMilliseconds"
    private static let seekForwardIntervalSecondsKey = "seekForwardIntervalSeconds"
    private static let seekBackwardIntervalSecondsKey = "seekBackwardIntervalSeconds"
    private static let playbackSpeedIntervalKey = "playbackSpeedInterval"
    private static let defaultCurrentCuePreferenceKey = "defaultCurrentCuePreference"
    private static let autoPlayNextVideoEnabledKey = "autoPlayNextVideoEnabled"
    private static let showsPlayerRemainingTimeKey = "showsPlayerRemainingTime"
    private static let srtSubtitleStyleKey = "srtSubtitleStyle"
    static let autoSwitchCueSequenceGapDefaultMilliseconds = 500
    static let autoSwitchCueSequenceGapMinimumMilliseconds = 0
    static let autoSwitchCueSequenceGapMaximumMilliseconds = 10_000
    static let autoSwitchCueSequenceGapStepMilliseconds = 100
    static let seekIntervalDefaultSeconds = 5
    static let seekIntervalMinimumSeconds = 1
    static let seekIntervalMaximumSeconds = 60
    static let seekIntervalStepSeconds = 1
    static let playbackSpeedIntervalDefault = 0.1
    static let playbackSpeedIntervalMinimum = 0.05
    static let playbackSpeedIntervalMaximum = 1.0
    static let playbackSpeedIntervalStep = 0.05

    @Published var appAppearanceMode: AppAppearanceMode {
        didSet {
            userDefaults.set(appAppearanceMode.rawValue, forKey: Self.appAppearanceModeKey)
            Self.applyAppAppearanceMode(appAppearanceMode)
        }
    }

    var searchFacetFilter: CueFacetFilter {
        didSet {
            Self.saveSearchFacetFilter(searchFacetFilter, to: userDefaults)
        }
    }

    var searchSortOrder: SearchSortOrder {
        didSet {
            userDefaults.set(searchSortOrder.rawValue, forKey: Self.searchSortOrderKey)
        }
    }

    let cueGroupPresentation: CueGroupPresentationStore

    let localization: AppLocalizationStore

    let playbackShortcuts: PlaybackShortcutStore

    let confirmation = ConfirmationCenter()

    var showCueGroup: Bool {
        get { cueGroupPresentation.isEnabled }
        set { cueGroupPresentation.set(newValue) }
    }

    @Published var playbackDecodeMode: PlaybackDecodeMode {
        didSet {
            userDefaults.set(playbackDecodeMode.rawValue, forKey: Self.playbackDecodeModeKey)
        }
    }

    @Published var autoPauseAfterCueFinishesEnabled: Bool {
        didSet {
            if !autoPauseAfterCueFinishesEnabled,
               autoSwitchToNextCuesInPlaylistEnabled {
                autoSwitchToNextCuesInPlaylistEnabled = false
            }
            userDefaults.set(
                autoPauseAfterCueFinishesEnabled,
                forKey: Self.autoPauseAfterCueFinishesEnabledKey
            )
        }
    }

    @Published var autoSwitchToNextCuesInPlaylistEnabled: Bool {
        didSet {
            if autoSwitchToNextCuesInPlaylistEnabled,
               !autoPauseAfterCueFinishesEnabled {
                autoSwitchToNextCuesInPlaylistEnabled = false
            }
            userDefaults.set(
                autoSwitchToNextCuesInPlaylistEnabled,
                forKey: Self.autoSwitchToNextCuesInPlaylistEnabledKey
            )
        }
    }

    @Published private(set) var autoSwitchCueSequenceGapMilliseconds: Int

    @Published private(set) var seekForwardIntervalSeconds: Int

    @Published private(set) var seekBackwardIntervalSeconds: Int

    @Published private(set) var playbackSpeedInterval: Double

    @Published var defaultCurrentCuePreference: SubtitleFocusDefaultCuePreference {
        didSet {
            userDefaults.set(
                defaultCurrentCuePreference.rawValue,
                forKey: Self.defaultCurrentCuePreferenceKey
            )
        }
    }

    @Published var autoPlayNextVideoEnabled: Bool {
        didSet {
            userDefaults.set(
                autoPlayNextVideoEnabled,
                forKey: Self.autoPlayNextVideoEnabledKey
            )
        }
    }

    @Published var showsPlayerRemainingTime: Bool {
        didSet {
            userDefaults.set(
                showsPlayerRemainingTime,
                forKey: Self.showsPlayerRemainingTimeKey
            )
        }
    }

    @Published var srtSubtitleStyle: SRTSubtitleStyle {
        didSet {
            userDefaults.set(
                try? JSONEncoder().encode(srtSubtitleStyle),
                forKey: Self.srtSubtitleStyleKey
            )
        }
    }

    enum ReleaseUpdateState: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, releaseURL: URL)
        case failed
    }

    /// Release check state lives only in memory for the current app run.
    @Published private(set) var releaseUpdateState: ReleaseUpdateState = .idle
    @Published var selectedSettingsCategory: SettingsCategory = .general {
        didSet {
            guard !isMutatingSettingsCategoryFromHistoryNavigation,
                  selectedSettingsCategory != oldValue
            else {
                return
            }
            recordSettingsCategoryInHistory(selectedSettingsCategory)
        }
    }
    @Published private(set) var settingsCategoryHistory: [SettingsCategory] = [.general]
    @Published private(set) var settingsCategoryHistoryIndex: Int = 0
    private enum WindowSizeTransition {
        case zoom, fullscreen
    }

    @Published var activeSubtitleColorPopover: SettingsSubtitleCategory.ColorFieldID?
    @Published private var activeWindowSizeTransition: WindowSizeTransition?
    var isWindowSizeTransitionInProgress: Bool { activeWindowSizeTransition != nil }
    let shortcutRecorder = PlaybackShortcutRecorder()
    var isShortcutRecording: Bool { shortcutRecorder.isRecording }
    let interfaceLayers: InterfaceLayerRegistry
    weak var accessibility: WorkbenchAccessibilityCoordinator?
    var onCategorySwitchCleanup: () -> Void = {}
    private var isMutatingSettingsCategoryFromHistoryNavigation = false
    private var releaseUpdateTask: Task<Void, Never>?
    private var cachedAboutAppIconImage: NSImage?

    var canGoBackInSettings: Bool {
        settingsCategoryHistoryIndex > 0
    }

    var canGoForwardInSettings: Bool {
        settingsCategoryHistoryIndex + 1 < settingsCategoryHistory.count
    }

    private let userDefaults: UserDefaults

    init(
        userDefaults: UserDefaults,
        interfaceLayers: InterfaceLayerRegistry? = nil
    ) {
        self.userDefaults = userDefaults
        self.interfaceLayers = interfaceLayers ?? InterfaceLayerRegistry()
        let hasStoredAutoPausePreference = userDefaults.object(
            forKey: Self.autoPauseAfterCueFinishesEnabledKey
        ) != nil
        let hasLegacyAutoStopPreference = userDefaults.object(
            forKey: Self.legacyAutoStopAfterCueFinishesEnabledKey
        ) != nil
        let hasLegacyOnlyPlayCuesPreference = userDefaults.object(
            forKey: Self.legacyOnlyPlayCuesInPlaylistEnabledKey
        ) != nil
        let hasStoredAutoSwitchPreference = userDefaults.object(
            forKey: Self.autoSwitchToNextCuesInPlaylistEnabledKey
        ) != nil
        let hasLegacyAutoSwitchPreference = userDefaults.object(
            forKey: Self.legacyAutoPlayCueSequenceEnabledKey
        ) != nil
        let legacyAutoSwitchWasEnabled = hasLegacyAutoSwitchPreference
            && userDefaults.bool(forKey: Self.legacyAutoPlayCueSequenceEnabledKey)
        let resolvedAutoPausePreference: Bool
        if hasStoredAutoPausePreference {
            resolvedAutoPausePreference = userDefaults.bool(
                forKey: Self.autoPauseAfterCueFinishesEnabledKey
            )
        } else if hasLegacyAutoStopPreference {
            resolvedAutoPausePreference = userDefaults.bool(
                forKey: Self.legacyAutoStopAfterCueFinishesEnabledKey
            )
        } else if hasLegacyOnlyPlayCuesPreference {
            resolvedAutoPausePreference = userDefaults.bool(
                forKey: Self.legacyOnlyPlayCuesInPlaylistEnabledKey
            )
        } else {
            resolvedAutoPausePreference = true
        }
        let requestedAutoSwitchPreference = legacyAutoSwitchWasEnabled
            || (hasStoredAutoSwitchPreference
                && userDefaults.bool(forKey: Self.autoSwitchToNextCuesInPlaylistEnabledKey))
        let resolvedAutoSwitchPreference = resolvedAutoPausePreference
            && requestedAutoSwitchPreference
        userDefaults.register(defaults: [
            Self.appAppearanceModeKey: AppAppearanceMode.auto.rawValue,
            Self.appLanguageKey: AppLanguage.followSystem.rawValue,
            Self.showCueGroupKey: false,
            Self.playbackDecodeModeKey: PlaybackDecodeMode.hardware.rawValue,
            Self.autoPlayCueSequenceGapMillisecondsKey: Self.autoSwitchCueSequenceGapDefaultMilliseconds,
            Self.seekForwardIntervalSecondsKey: Self.seekIntervalDefaultSeconds,
            Self.seekBackwardIntervalSecondsKey: Self.seekIntervalDefaultSeconds,
            Self.playbackSpeedIntervalKey: Self.playbackSpeedIntervalDefault,
            Self.defaultCurrentCuePreferenceKey: SubtitleFocusDefaultCuePreference.last.rawValue,
            Self.autoPlayNextVideoEnabledKey: true,
            Self.showsPlayerRemainingTimeKey: false
        ])
        self.cueGroupPresentation = CueGroupPresentationStore(
            isEnabled: userDefaults.bool(forKey: Self.showCueGroupKey),
            userDefaults: userDefaults,
            userDefaultsKey: Self.showCueGroupKey
        )
        self.localization = AppLocalizationStore(
            language: Self.loadAppLanguage(from: userDefaults),
            userDefaults: userDefaults,
            userDefaultsKey: Self.appLanguageKey
        )
        self.playbackShortcuts = PlaybackShortcutStore(userDefaults: userDefaults)
        let loadedAppearance = Self.loadAppAppearanceMode(from: userDefaults)
        self.appAppearanceMode = loadedAppearance
        self.searchFacetFilter = Self.loadSearchFacetFilter(from: userDefaults)
        self.searchSortOrder = Self.loadSearchSortOrder(from: userDefaults)
        self.playbackDecodeMode = Self.loadPlaybackDecodeMode(from: userDefaults)
        self.autoPauseAfterCueFinishesEnabled = resolvedAutoPausePreference
        self.autoSwitchToNextCuesInPlaylistEnabled = resolvedAutoSwitchPreference
        self.autoSwitchCueSequenceGapMilliseconds = Self.loadAutoSwitchCueSequenceGapMilliseconds(
            from: userDefaults
        )
        self.seekForwardIntervalSeconds = Self.loadSeekIntervalSeconds(
            forKey: Self.seekForwardIntervalSecondsKey,
            from: userDefaults
        )
        self.seekBackwardIntervalSeconds = Self.loadSeekIntervalSeconds(
            forKey: Self.seekBackwardIntervalSecondsKey,
            from: userDefaults
        )
        self.playbackSpeedInterval = Self.loadPlaybackSpeedInterval(
            from: userDefaults
        )
        self.defaultCurrentCuePreference = Self.loadDefaultCurrentCuePreference(
            from: userDefaults
        )
        self.autoPlayNextVideoEnabled = userDefaults.bool(
            forKey: Self.autoPlayNextVideoEnabledKey
        )
        self.showsPlayerRemainingTime = userDefaults.bool(
            forKey: Self.showsPlayerRemainingTimeKey
        )
        self.srtSubtitleStyle = userDefaults.data(forKey: Self.srtSubtitleStyleKey)
            .flatMap { try? JSONDecoder().decode(SRTSubtitleStyle.self, from: $0) }
            ?? SRTSubtitleStyle()
        userDefaults.set(
            resolvedAutoPausePreference,
            forKey: Self.autoPauseAfterCueFinishesEnabledKey
        )
        userDefaults.set(
            resolvedAutoSwitchPreference,
            forKey: Self.autoSwitchToNextCuesInPlaylistEnabledKey
        )
        if hasLegacyAutoSwitchPreference {
            userDefaults.removeObject(forKey: Self.legacyAutoPlayCueSequenceEnabledKey)
        }
        if hasLegacyOnlyPlayCuesPreference {
            userDefaults.removeObject(forKey: Self.legacyOnlyPlayCuesInPlaylistEnabledKey)
        }
        if hasLegacyAutoStopPreference {
            userDefaults.removeObject(forKey: Self.legacyAutoStopAfterCueFinishesEnabledKey)
        }

        Self.applyAppAppearanceMode(loadedAppearance)
    }

    var canDecreaseAutoSwitchCueSequenceGap: Bool {
        autoSwitchCueSequenceGapMilliseconds > Self.autoSwitchCueSequenceGapMinimumMilliseconds
    }

    var canIncreaseAutoSwitchCueSequenceGap: Bool {
        autoSwitchCueSequenceGapMilliseconds < Self.autoSwitchCueSequenceGapMaximumMilliseconds
    }

    func setAutoSwitchCueSequenceGapMilliseconds(_ milliseconds: Int) {
        autoSwitchCueSequenceGapMilliseconds = Self.clampedAutoSwitchCueSequenceGapMilliseconds(milliseconds)
        userDefaults.set(
            autoSwitchCueSequenceGapMilliseconds,
            forKey: Self.autoPlayCueSequenceGapMillisecondsKey
        )
    }

    func decreaseAutoSwitchCueSequenceGapMilliseconds() {
        setAutoSwitchCueSequenceGapMilliseconds(
            autoSwitchCueSequenceGapMilliseconds - Self.autoSwitchCueSequenceGapStepMilliseconds
        )
    }

    func increaseAutoSwitchCueSequenceGapMilliseconds() {
        setAutoSwitchCueSequenceGapMilliseconds(
            autoSwitchCueSequenceGapMilliseconds + Self.autoSwitchCueSequenceGapStepMilliseconds
        )
    }

    func setSeekForwardIntervalSeconds(_ seconds: Int) {
        seekForwardIntervalSeconds = Self.clampedSeekIntervalSeconds(seconds)
        userDefaults.set(
            seekForwardIntervalSeconds,
            forKey: Self.seekForwardIntervalSecondsKey
        )
    }

    func setSeekBackwardIntervalSeconds(_ seconds: Int) {
        seekBackwardIntervalSeconds = Self.clampedSeekIntervalSeconds(seconds)
        userDefaults.set(
            seekBackwardIntervalSeconds,
            forKey: Self.seekBackwardIntervalSecondsKey
        )
    }

    func setPlaybackSpeedInterval(_ interval: Double) {
        playbackSpeedInterval = Self.clampedPlaybackSpeedInterval(interval)
        userDefaults.set(
            playbackSpeedInterval,
            forKey: Self.playbackSpeedIntervalKey
        )
    }

    func excerptFacetFilter(forListID listID: Int64) -> CueFacetFilter {
        let exclusionsByListID = userDefaults.dictionary(
            forKey: Self.excerptFacetExclusionsKey
        ) ?? [:]
        guard let exclusions = exclusionsByListID[String(listID)]
                as? [String: Any]
        else {
            return CueFacetFilter()
        }
        return Self.loadFacetFilter(exclusions: exclusions)
    }

    func excerptSortOrder(forListID listID: Int64) -> ExcerptSortOrder {
        let sortOrdersByListID = userDefaults.dictionary(
            forKey: Self.excerptSortOrderByListIDKey
        ) ?? [:]
        guard let rawValue = sortOrdersByListID[String(listID)] as? String,
              let sortOrder = ExcerptSortOrder(rawValue: rawValue)
        else {
            return .earliestDateAdded
        }
        return sortOrder
    }

    /// The list the last successful `Save to Excerpt` went to. Kept across
    /// launches so the destination menu opens on it again.
    var recentExcerptSaveListID: Int64? {
        (userDefaults.object(forKey: Self.recentExcerptSaveListKey) as? Int)
            .map(Int64.init)
    }

    func setRecentExcerptSaveListID(_ listID: Int64?) {
        guard let listID else {
            userDefaults.removeObject(forKey: Self.recentExcerptSaveListKey)
            return
        }
        userDefaults.set(Int(listID), forKey: Self.recentExcerptSaveListKey)
    }

    /// The Export to Anki dialog's card layout (front and back items), as
    /// the reader last left them. Search and Excerpt share them.
    var ankiExportOptions: AnkiExportOptions {
        get {
            guard let frontRaw = userDefaults.stringArray(forKey: Self.ankiExportFrontItemsKey),
                  let backRaw = userDefaults.stringArray(forKey: Self.ankiExportBackItemsKey)
            else {
                return AnkiExportOptions()
            }
            return AnkiExportOptions(
                frontItems: frontRaw.compactMap(AnkiCardItem.init(rawValue:)),
                backItems: backRaw.compactMap(AnkiCardItem.init(rawValue:))
            )
        }
        set {
            userDefaults.set(
                newValue.frontItems.map(\.rawValue),
                forKey: Self.ankiExportFrontItemsKey
            )
            userDefaults.set(
                newValue.backItems.map(\.rawValue),
                forKey: Self.ankiExportBackItemsKey
            )
        }
    }

    /// The folder the Export to Anki dialog's Location was last set to.
    var ankiExportFolderPath: String? {
        get { userDefaults.string(forKey: Self.ankiExportFolderPathKey) }
        set { userDefaults.set(newValue, forKey: Self.ankiExportFolderPathKey) }
    }

    func setExcerptFacetFilter(
        _ filter: CueFacetFilter,
        forListID listID: Int64
    ) {
        var exclusionsByListID = userDefaults.dictionary(
            forKey: Self.excerptFacetExclusionsKey
        ) ?? [:]
        exclusionsByListID[String(listID)] = Self.facetExclusions(for: filter)
        userDefaults.set(
            exclusionsByListID,
            forKey: Self.excerptFacetExclusionsKey
        )
    }

    func setExcerptSortOrder(
        _ sortOrder: ExcerptSortOrder,
        forListID listID: Int64
    ) {
        var sortOrdersByListID = userDefaults.dictionary(
            forKey: Self.excerptSortOrderByListIDKey
        ) ?? [:]
        sortOrdersByListID[String(listID)] = sortOrder.rawValue
        userDefaults.set(
            sortOrdersByListID,
            forKey: Self.excerptSortOrderByListIDKey
        )
    }

    func removeExcerptListSettings(forListID listID: Int64) {
        let key = String(listID)
        if var exclusionsByListID = userDefaults.dictionary(
            forKey: Self.excerptFacetExclusionsKey
        ), exclusionsByListID.removeValue(forKey: key) != nil {
            userDefaults.set(
                exclusionsByListID,
                forKey: Self.excerptFacetExclusionsKey
            )
        }
        if var sortOrdersByListID = userDefaults.dictionary(
            forKey: Self.excerptSortOrderByListIDKey
        ), sortOrdersByListID.removeValue(forKey: key) != nil {
            userDefaults.set(
                sortOrdersByListID,
                forKey: Self.excerptSortOrderByListIDKey
            )
        }
    }

    func rewriteFacetFilterFolderPaths(_ steps: [LibraryRenameStep]) {
        guard !steps.isEmpty else {
            return
        }
        searchFacetFilter = searchFacetFilter.rewritingFolderPaths(steps)
        guard let exclusionsByListID = userDefaults.dictionary(
            forKey: Self.excerptFacetExclusionsKey
        ), !exclusionsByListID.isEmpty else {
            return
        }
        var updatedExclusionsByListID: [String: Any] = [:]
        for (listKey, value) in exclusionsByListID {
            guard let exclusions = value as? [String: Any] else {
                updatedExclusionsByListID[listKey] = value
                continue
            }
            let filter = Self.loadFacetFilter(exclusions: exclusions)
                .rewritingFolderPaths(steps)
            updatedExclusionsByListID[listKey] = Self.facetExclusions(for: filter)
        }
        userDefaults.set(
            updatedExclusionsByListID,
            forKey: Self.excerptFacetExclusionsKey
        )
    }

    private static func loadAppAppearanceMode(from userDefaults: UserDefaults) -> AppAppearanceMode {
        guard let rawValue = userDefaults.string(forKey: appAppearanceModeKey),
              let mode = AppAppearanceMode(rawValue: rawValue)
        else {
            return .auto
        }
        return mode
    }

    private static func loadAppLanguage(from userDefaults: UserDefaults) -> AppLanguage {
        guard let rawValue = userDefaults.string(forKey: appLanguageKey),
              let language = AppLanguage(rawValue: rawValue)
        else {
            return .followSystem
        }
        return language
    }

    private static func loadSearchFacetFilter(from userDefaults: UserDefaults) -> CueFacetFilter {
        guard let exclusions = userDefaults.dictionary(
            forKey: searchFacetExclusionsKey
        ) else {
            return CueFacetFilter()
        }
        return loadFacetFilter(exclusions: exclusions)
    }

    private static func loadSearchSortOrder(from userDefaults: UserDefaults) -> SearchSortOrder {
        guard let rawValue = userDefaults.string(forKey: searchSortOrderKey),
              let sortOrder = SearchSortOrder(rawValue: rawValue)
        else {
            return .default
        }
        return sortOrder
    }

    private static func loadFacetFilter(
        exclusions: [String: Any]
    ) -> CueFacetFilter {
        let durations = Set(CueDurationFacet.allCases).subtracting(
            rawValues(for: "duration", in: exclusions).compactMap(CueDurationFacet.init(rawValue:))
        )
        let characters = Set(CueCharacterFacet.allCases).subtracting(
            rawValues(for: "character", in: exclusions).compactMap(CueCharacterFacet.init(rawValue:))
        )
        let languages = Set(SubtitleLanguageCode.allCases).subtracting(
            rawValues(for: "language", in: exclusions).compactMap(SubtitleLanguageCode.init(rawValue:))
        )
        let allWatchStates: Set<LibraryWatchState> = [.finished, .watching, .unwatched]
        let watchStates = allWatchStates.subtracting(
            rawValues(for: "watchState", in: exclusions).compactMap(LibraryWatchState.init(rawValue:))
        )
        return CueFacetFilter(
            durations: durations,
            characters: characters,
            languages: languages,
            watchStates: watchStates,
            // Folders are listed by the library, so the group keeps its own
            // "no selection": no key at all.
            excludedFolders: (exclusions["folder"] as? [String]).map(Set.init)
        )
    }

    private static func saveSearchFacetFilter(
        _ filter: CueFacetFilter,
        to userDefaults: UserDefaults
    ) {
        userDefaults.set(
            facetExclusions(for: filter),
            forKey: searchFacetExclusionsKey
        )
    }

    private static func facetExclusions(
        for filter: CueFacetFilter
    ) -> [String: [String]] {
        let allWatchStates: Set<LibraryWatchState> = [.finished, .watching, .unwatched]
        var exclusions = [
            "duration": Set(CueDurationFacet.allCases)
                .subtracting(filter.durations)
                .map(\.rawValue)
                .sorted(),
            "character": Set(CueCharacterFacet.allCases)
                .subtracting(filter.characters)
                .map(\.rawValue)
                .sorted(),
            "language": Set(SubtitleLanguageCode.allCases)
                .subtracting(filter.languages)
                .map(\.rawValue)
                .sorted(),
            "watchState": allWatchStates
                .subtracting(filter.watchStates)
                .map(\.rawValue)
                .sorted(),
        ]
        if let excludedFolders = filter.excludedFolders {
            exclusions["folder"] = excludedFolders.sorted()
        }
        return exclusions
    }

    private static func rawValues(
        for key: String,
        in dictionary: [String: Any]
    ) -> [String] {
        dictionary[key] as? [String] ?? []
    }

    private static func loadPlaybackDecodeMode(from userDefaults: UserDefaults) -> PlaybackDecodeMode {
        guard let rawValue = userDefaults.string(forKey: playbackDecodeModeKey),
              let mode = PlaybackDecodeMode(rawValue: rawValue)
        else {
            return .hardware
        }
        return mode
    }

    private static func loadAutoSwitchCueSequenceGapMilliseconds(from userDefaults: UserDefaults) -> Int {
        clampedAutoSwitchCueSequenceGapMilliseconds(
            userDefaults.integer(forKey: autoPlayCueSequenceGapMillisecondsKey)
        )
    }

    static func clampedAutoSwitchCueSequenceGapMilliseconds(_ milliseconds: Int) -> Int {
        min(
            max(milliseconds, autoSwitchCueSequenceGapMinimumMilliseconds),
            autoSwitchCueSequenceGapMaximumMilliseconds
        )
    }

    private static func loadSeekIntervalSeconds(
        forKey key: String,
        from userDefaults: UserDefaults
    ) -> Int {
        clampedSeekIntervalSeconds(userDefaults.integer(forKey: key))
    }

    static func clampedSeekIntervalSeconds(_ seconds: Int) -> Int {
        min(
            max(seconds, seekIntervalMinimumSeconds),
            seekIntervalMaximumSeconds
        )
    }

    private static func loadPlaybackSpeedInterval(
        from userDefaults: UserDefaults
    ) -> Double {
        clampedPlaybackSpeedInterval(
            userDefaults.double(forKey: playbackSpeedIntervalKey)
        )
    }

    static func clampedPlaybackSpeedInterval(_ interval: Double) -> Double {
        guard interval.isFinite else {
            return playbackSpeedIntervalDefault
        }
        let rounded = (interval * 100).rounded() / 100
        return min(
            max(rounded, playbackSpeedIntervalMinimum),
            playbackSpeedIntervalMaximum
        )
    }

    private static func loadDefaultCurrentCuePreference(
        from userDefaults: UserDefaults
    ) -> SubtitleFocusDefaultCuePreference {
        guard let rawValue = userDefaults.string(forKey: defaultCurrentCuePreferenceKey),
              let preference = SubtitleFocusDefaultCuePreference(rawValue: rawValue)
        else {
            return .last
        }
        return preference
    }

    private static func applyAppAppearanceMode(_ mode: AppAppearanceMode) {
        NSApp?.appearance = mode.nsAppearance
    }

    var appShortVersion: String {
        let raw = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let raw, !raw.isEmpty {
            return raw
        }
        return "0.1.0"
    }

    var aboutAppIconImage: NSImage {
        if let cachedAboutAppIconImage {
            return cachedAboutAppIconImage
        }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url)
        {
            cachedAboutAppIconImage = image
            return image
        }
        if let image = Bundle.main.image(forResource: NSImage.Name("AppIcon")) {
            cachedAboutAppIconImage = image
            return image
        }
        if let url = Bundle.appResources.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url)
        {
            cachedAboutAppIconImage = image
            return image
        }
#if DEBUG
        let debugIconURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("packaging/macos/AppIcon.icns")
        if let image = NSImage(contentsOf: debugIconURL) {
            cachedAboutAppIconImage = image
            return image
        }
#endif
        if let fallback = NSApp?.applicationIconImage {
            cachedAboutAppIconImage = fallback
            return fallback
        }
        return NSImage()
    }

    func checkForUpdates() {
        guard releaseUpdateState != .checking else {
            return
        }
        releaseUpdateTask?.cancel()
        releaseUpdateState = .checking
        let currentVersion = appShortVersion
        releaseUpdateTask = Task { [weak self] in
            let result = await GitHubReleaseUpdateChecker.checkLatestRelease(
                currentVersion: currentVersion
            )
            guard let self, !Task.isCancelled else {
                return
            }
            switch result {
            case .upToDate:
                self.releaseUpdateState = .upToDate
            case .updateAvailable(let version, let releaseURL):
                self.releaseUpdateState = .available(version: version, releaseURL: releaseURL)
            case .failed:
                self.releaseUpdateState = .failed
            }
            self.releaseUpdateTask = nil
        }
    }

    func performAboutUpdateAction() {
        switch releaseUpdateState {
        case .available(_, let releaseURL):
            NSWorkspace.shared.open(releaseURL)
        case .idle, .upToDate, .failed:
            checkForUpdates()
        case .checking:
            break
        }
    }

    func openGitHubRepository() {
        NSWorkspace.shared.open(GitHubReleaseUpdateChecker.repositoryURL)
    }

    private func recordSettingsCategoryInHistory(_ category: SettingsCategory) {
        if settingsCategoryHistoryIndex + 1 < settingsCategoryHistory.count {
            settingsCategoryHistory.removeSubrange((settingsCategoryHistoryIndex + 1)...)
        }
        if settingsCategoryHistory.last != category {
            settingsCategoryHistory.append(category)
        }
        settingsCategoryHistoryIndex = max(0, settingsCategoryHistory.count - 1)
    }

    private func performSettingsCategorySwitchCleanup() {
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: .settings)
        shortcutRecorder.stop()
        activeSubtitleColorPopover = nil
        onCategorySwitchCleanup()
    }

    func resetSettingsCategoryHistory(to category: SettingsCategory) {
        performSettingsCategorySwitchCleanup()
        isMutatingSettingsCategoryFromHistoryNavigation = true
        defer { isMutatingSettingsCategoryFromHistoryNavigation = false }
        settingsCategoryHistory = [category]
        settingsCategoryHistoryIndex = 0
        selectedSettingsCategory = category
    }

    @discardableResult
    func navigateSettingsCategory(to category: SettingsCategory) -> Bool {
        TooltipCenter.shared.hideImmediately(for: .settings)
        guard selectedSettingsCategory != category else {
            return false
        }
        performSettingsCategorySwitchCleanup()
        selectedSettingsCategory = category
        return true
    }

    @discardableResult
    func goBackInSettings() -> Bool {
        TooltipCenter.shared.hideImmediately(for: .settings)
        guard canGoBackInSettings else {
            return false
        }
        performSettingsCategorySwitchCleanup()
        isMutatingSettingsCategoryFromHistoryNavigation = true
        defer { isMutatingSettingsCategoryFromHistoryNavigation = false }
        settingsCategoryHistoryIndex -= 1
        selectedSettingsCategory = settingsCategoryHistory[settingsCategoryHistoryIndex]
        return true
    }

    @discardableResult
    func goForwardInSettings() -> Bool {
        TooltipCenter.shared.hideImmediately(for: .settings)
        guard canGoForwardInSettings else {
            return false
        }
        performSettingsCategorySwitchCleanup()
        isMutatingSettingsCategoryFromHistoryNavigation = true
        defer { isMutatingSettingsCategoryFromHistoryNavigation = false }
        settingsCategoryHistoryIndex += 1
        selectedSettingsCategory = settingsCategoryHistory[settingsCategoryHistoryIndex]
        return true
    }

    func applySubtitlePresetColor(
        _ presetHex: String,
        for id: SettingsSubtitleCategory.ColorFieldID
    ) {
        guard let rgb = SettingsSubtitleColorField.parseRGB(fromHex: presetHex) else {
            return
        }
        let keyPath = id.styleKeyPath
        var updated = srtSubtitleStyle[keyPath: keyPath]
        updated.red = rgb.red
        updated.green = rgb.green
        updated.blue = rgb.blue
        srtSubtitleStyle[keyPath: keyPath] = updated
    }

    func restoreDefaultSubtitleStyle() {
        activeSubtitleColorPopover = nil
        srtSubtitleStyle = SRTSubtitleStyle()
    }

    @MainActor
    private static var cachedSystemFonts: [SettingsSubtitleFontOption]?

    @MainActor
    static func loadSystemFonts() -> [SettingsSubtitleFontOption] {
        if let cached = cachedSystemFonts {
            return cached
        }
        let families = NSFontManager.shared.availableFontFamilies
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let options = families.map { family in
            SettingsSubtitleFontOption(
                id: family,
                title: family,
                fontName: family
            )
        }
        cachedSystemFonts = options
        return options
    }

    static func resolvedFamilyName(for selectedFontName: String?) -> String? {
        guard let selectedFontName, !selectedFontName.isEmpty else {
            return nil
        }
        if let nsFont = NSFont(name: selectedFontName, size: 12) {
            return nsFont.familyName ?? nsFont.displayName ?? selectedFontName
        }
        return selectedFontName
    }

    static func resolvedFontName(for option: SettingsSubtitleFontOption) -> String? {
        guard let rawName = option.fontName, !rawName.isEmpty else {
            return nil
        }
        return NSFontManager.shared
            .font(withFamily: option.title, traits: [], weight: 5, size: 12)?
            .fontName
            ?? NSFont(name: rawName, size: 12)?.fontName
            ?? rawName
    }

    static func subtitleFontTitle(
        _ fontName: String?,
        availableFonts: [SettingsSubtitleFontOption]
    ) -> String {
        guard let fontName, !fontName.isEmpty else {
            return L("settings.subtitle.system_font")
        }
        if let match = availableFonts.first(where: {
            $0.fontName == fontName || $0.title == fontName
        }) {
            return match.title
        }
        return resolvedFamilyName(for: fontName) ?? fontName
    }

    // MARK: - Accessibility & Input Routing

    var hasBlockingOpenMenu: Bool {
        interfaceLayers.hasUncoveredOpenMenu && !interfaceLayers.menuGate.isOnlyUncoveredMenuColorPicker
    }

    var activeAccessibilityScope: AccessibilityScope? {
        if confirmation.session != nil { return .dialog(.settingsConfirmation) }
        if hasBlockingOpenMenu || isShortcutRecording { return nil }
        return activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
    }

    func reconcileAccessibilityFocus() {
        if confirmation.session != nil {
            if activeSubtitleColorPopover != nil { activeSubtitleColorPopover = nil }
            _ = accessibility?.reconcileScopedFocus(
                for: hasBlockingOpenMenu ? nil : .dialog(.settingsConfirmation),
                in: .settings
            )
            return
        }
        guard let scope = activeAccessibilityScope else {
            _ = accessibility?.clearSettingsFocus(keepTextInputFocus: false)
            if activeSubtitleColorPopover != nil { activeSubtitleColorPopover = nil }
            return
        }
        _ = accessibility?.reconcileScopedFocus(for: scope, in: .settings)
    }

    private func dismissInputStateOnSecondaryExit(in targetWindow: NSWindow? = nil) -> Bool {
        if activeSubtitleColorPopover != nil {
            accessibility?.unfocusAllTextInputs(
                in: .settings,
                inWindow: targetWindow ?? interfaceLayers.window
            )
            activeSubtitleColorPopover = nil
            return true
        }
        return false
    }

    @discardableResult
    func beginWindowSizeTransition(isFullscreen: Bool) -> Bool {
        if let active = activeWindowSizeTransition, !(isFullscreen && active != .fullscreen) {
            return false
        }
        activeWindowSizeTransition = isFullscreen ? .fullscreen : .zoom
        PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(true, for: .settings)
        return true
    }

    func endWindowSizeTransition() {
        guard activeWindowSizeTransition != nil else { return }
        activeWindowSizeTransition = nil
        PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(false, for: .settings)
    }

    var canHandleSettingsWindowNavigation: Bool {
        !isWindowSizeTransitionInProgress
            && !isShortcutRecording
            && !hasBlockingOpenMenu
            && !interfaceLayers.hasUncoveredOpenMenu
            && activeSubtitleColorPopover == nil
            && confirmation.session == nil
    }

    @discardableResult
    func navigateSettingsHistory(
        isForward: Bool,
        in window: NSWindow? = nil
    ) -> Bool {
        guard canHandleSettingsWindowNavigation else {
            return false
        }
        guard isForward ? canGoForwardInSettings : canGoBackInSettings else {
            return false
        }
        let targetWindow = window ?? interfaceLayers.window
        targetWindow?.makeFirstResponder(nil)
        _ = accessibility?.clearSettingsFocus(keepTextInputFocus: false)
        accessibility?.unfocusAllTextInputs(in: .settings, inWindow: targetWindow)
        TooltipCenter.shared.hideImmediately(for: .settings)
        return isForward ? goForwardInSettings() : goBackInSettings()
    }

    func handleSettingsShortcutKey(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isRepeat: Bool,
        isEditableFocused: Bool,
        window: NSWindow? = nil
    ) -> Bool {
        guard canHandleSettingsWindowNavigation else {
            return false
        }
        let key = PlaybackShortcutKey(keyCode: keyCode, modifierFlags: modifierFlags)
        if isEditableFocused, key.isReservedForFocusedTextInput {
            return false
        }
        if key.modifierFlags == .command,
           keyCode == UInt16(kVK_ANSI_C),
           CueSeekerWindow.canCopyTextSelection(in: window)
        {
            return false
        }
        guard let action = playbackShortcuts.keymap.action(for: key, in: .settingsWindow) else {
            return false
        }
        guard !isRepeat || action.allowsKeyRepeat else {
            return true
        }
        switch action {
        case .navigateBack:
            return navigateSettingsHistory(isForward: false, in: window)
        case .navigateForward:
            return navigateSettingsHistory(isForward: true, in: window)
        default:
            return false
        }
    }

    func handleWindowCommandKeyEquivalent(
        _ event: NSEvent,
        in window: NSWindow
    ) -> Bool {
        if shortcutRecorder.handleKey(event) {
            return true
        }
        let flags = PlaybackShortcutKey.normalizedModifiers(event.modifierFlags)
        guard flags.contains(.command),
              canHandleSettingsWindowNavigation,
              !CueSeekerWindow.hasMarkedTextInFocusedEditor(in: window)
        else {
            return false
        }
        let shortcutKey = PlaybackShortcutKey(keyCode: event.keyCode, modifierFlags: flags)
        guard !shortcutKey.isSystemOrWindowKey else {
            return false
        }
        guard (window as? CueSeekerWindow)?.keyboardActivationState.allows(
            keyCode: event.keyCode,
            modifierFlags: flags,
            isRepeat: event.isARepeat
        ) ?? true else {
            return false
        }
        return handleSettingsShortcutKey(
            keyCode: event.keyCode,
            modifierFlags: flags,
            isRepeat: event.isARepeat,
            isEditableFocused: CueSeekerWindow.isEditableTextInputFocused(in: window),
            window: window
        )
    }

    func handleWindowKeyDown(_ event: NSEvent) -> WindowKeyDownOutcome {
        let targetWindow = event.window ?? interfaceLayers.window
        if isWindowSizeTransitionInProgress {
            if CueSeekerWindow.isEditableTextInputFocused(in: targetWindow) {
                return .unhandled
            }
            return .consumed()
        }
        if shortcutRecorder.handleKey(event) { return .consumed() }
        let flags = PlaybackShortcutKey.normalizedModifiers(event.modifierFlags)
        if interfaceLayers.menuGate.handleKeyDown(
            keyCode: event.keyCode,
            modifierFlags: flags,
            isRepeat: event.isARepeat
        ) {
            return .consumed()
        }
        guard !hasBlockingOpenMenu else { return .unhandled }
        guard (event.keyCode == MenuGate.tabKeyCode && flags == .shift)
                || (targetWindow as? CueSeekerWindow)?.keyboardActivationState.allows(
                    keyCode: event.keyCode,
                    modifierFlags: flags,
                    isRepeat: event.isARepeat
                ) ?? true
        else {
            return .unhandled
        }

        if confirmation.session != nil {
            guard !interfaceLayers.hasUncoveredOpenMenu, let accessibility else { return .unhandled }
            let result = accessibility.handleScopedKeyDown(
                event,
                scope: .dialog(.settingsConfirmation),
                in: targetWindow,
                hasMarkedText: false,
                swallowsUnfocusedReturn: true,
                onSecondaryExit: { [weak self] in
                    self?.confirmation.session = nil
                    return true
                }
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event,
                handled: result.handled ?? false,
                wasAccessibilityActive: result.wasActive,
                isAccessibilityActiveNow: accessibility.isSettingsDialogActive
            )
        }

        guard let accessibility else { return .unhandled }
        let scope = activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
        let result = accessibility.handleScopedKeyDown(
            event,
            scope: scope,
            in: targetWindow,
            hasMarkedText: CueSeekerWindow.hasMarkedTextInFocusedEditor(in: targetWindow),
            includesWindowTextFocusCheck: true,
            onSecondaryExit: { [weak self] in
                self?.dismissInputStateOnSecondaryExit(in: targetWindow) ?? false
            }
        )
        if let handled = result.handled {
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event,
                handled: handled,
                wasAccessibilityActive: result.wasActive,
                isAccessibilityActiveNow: accessibility.isSettingsActive
            )
        }
        if activeSubtitleColorPopover != nil, !result.isFocusedTextInput,
           !flags.contains(.command)
        {
            return .consumed()
        }
        if !flags.contains(.command),
           handleSettingsShortcutKey(
               keyCode: event.keyCode,
               modifierFlags: flags,
               isRepeat: event.isARepeat,
               isEditableFocused: result.isFocusedTextInput,
               window: targetWindow
           )
        {
            return .consumed()
        }
        return .unhandled
    }

    @discardableResult
    func handleControllerInput(_ input: ControllerInput) -> Bool {
        guard !hasBlockingOpenMenu,
              let accessibility,
              case .button(let button, let isRepeat) = input
        else {
            return false
        }
        if confirmation.session != nil {
            guard !interfaceLayers.hasUncoveredOpenMenu else { return false }
            return accessibility.handleScopedControllerButton(
                button,
                isRepeat: isRepeat,
                scope: .dialog(.settingsConfirmation),
                window: interfaceLayers.window,
                onSecondaryExit: { [weak self] in
                    self?.confirmation.session = nil
                    return true
                }
            )
        }
        guard !isShortcutRecording else { return false }
        let scope = activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
        return accessibility.handleScopedControllerButton(
            button,
            isRepeat: isRepeat,
            scope: scope,
            window: interfaceLayers.window,
            onSecondaryExit: { [weak self] in
                self?.dismissInputStateOnSecondaryExit(in: self?.interfaceLayers.window) ?? false
            }
        )
    }
}
