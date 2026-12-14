import AppKit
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
        case idle, checking, upToDate, failed
        case available(GitHubReleaseUpdateChecker.ReleaseUpdateManifest)
    }

    struct SoftwareUpdateDialogSession: Identifiable, Equatable {
        enum Phase: Equatable {
            case readOnlyLocation, readyToDownload, installing, installFailed
            case downloading(receivedBytes: Int64, totalBytes: Int64)
            case downloadFailed(receivedBytes: Int64, totalBytes: Int64)
            case downloaded(fileURL: URL)
        }
        let id = UUID()
        let manifest: GitHubReleaseUpdateChecker.ReleaseUpdateManifest
        var phase: Phase
    }

    /// Release check state lives only in memory for the current app run.
    @Published private(set) var releaseUpdateState: ReleaseUpdateState = .idle
    @Published private(set) var softwareUpdateDialogSession: SoftwareUpdateDialogSession?
    var isSoftwareUpdateInstalling: Bool { softwareUpdateDialogSession?.phase == .installing }
    var isBlockingAppQuitForSoftwareUpdate: Bool { isSoftwareUpdateInstalling && !isTerminatingForSoftwareUpdate }
    var isSettingsWindowCloseBlocked: Bool { confirmation.session != nil || isSoftwareUpdateInstalling }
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
    private var softwareUpdateDownloadDriver: SoftwareUpdateDownloadDriver?
    private var activeSoftwareUpdateDownloadID: UUID?
    private var cachedDownloadedUpdate: (manifest: GitHubReleaseUpdateChecker.ReleaseUpdateManifest, fileURL: URL)?
    private var softwareUpdateInstallTask: Task<Void, Never>?
    private var isTerminatingForSoftwareUpdate = false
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
        self.interfaceLayers = interfaceLayers ?? InterfaceLayerRegistry(fallbackSurface: .settings)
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
        self.playbackSpeedInterval = Self.clampedPlaybackSpeedInterval(
            userDefaults.double(forKey: Self.playbackSpeedIntervalKey)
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

    static func clampedPlaybackSpeedInterval(_ interval: Double) -> Double {
        guard interval.isFinite else { return playbackSpeedIntervalDefault }
        let rounded = WorkbenchNumberField.roundedValue(interval, allowsHundredths: true)
        return min(max(rounded, playbackSpeedIntervalMinimum), playbackSpeedIntervalMaximum)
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
        guard releaseUpdateState != .checking else { return }
        releaseUpdateTask?.cancel()
        releaseUpdateState = .checking
        let currentVersion = appShortVersion
        releaseUpdateTask = Task { [weak self] in
            let result = await GitHubReleaseUpdateChecker.checkLatestRelease(currentVersion: currentVersion)
            guard let self, !Task.isCancelled else { return }
            switch result {
            case .upToDate: self.releaseUpdateState = .upToDate
            case .failed: self.releaseUpdateState = .failed
            case .updateAvailable(let manifest):
                if let cached = self.cachedDownloadedUpdate, cached.manifest != manifest {
                    try? FileManager.default.removeItem(at: cached.fileURL)
                    self.cachedDownloadedUpdate = nil
                }
                self.releaseUpdateState = .available(manifest)
                if self.interfaceLayers.window?.isVisible != false { self.openSoftwareUpdateDialog() }
            }
            self.releaseUpdateTask = nil
        }
    }

    func openSoftwareUpdateDialog() {
        guard case .available(let manifest) = releaseUpdateState else { return }
        shortcutRecorder.stop()
        activeSubtitleColorPopover = nil
        interfaceLayers.menuGate.dismissAllOpenMenus()
        _ = accessibility?.clearSettingsFocus(keepTextInputFocus: false)
        accessibility?.unfocusAllTextInputs(in: .settings, inWindow: interfaceLayers.window)
        let phase: SoftwareUpdateDialogSession.Phase
        if !GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: Bundle.main.bundleURL) {
            phase = .readOnlyLocation
        } else if let cached = cachedDownloadedUpdate, cached.manifest == manifest,
                  FileManager.default.fileExists(atPath: cached.fileURL.path) {
            phase = .downloaded(fileURL: cached.fileURL)
        } else {
            cachedDownloadedUpdate = nil
            phase = .readyToDownload
        }
        softwareUpdateDialogSession = SoftwareUpdateDialogSession(manifest: manifest, phase: phase)
    }

    @discardableResult
    func closeSoftwareUpdateDialogIfAllowed() -> Bool {
        guard softwareUpdateDialogSession != nil, !isSoftwareUpdateInstalling else { return false }
        cancelIncompleteSoftwareUpdateDownload()
        softwareUpdateDialogSession = nil
        return true
    }

    func handleSettingsWindowWillClose() { _ = closeSoftwareUpdateDialogIfAllowed() }

    func handleAppWillTerminate() {
        releaseUpdateTask?.cancel(); releaseUpdateTask = nil
        cancelIncompleteSoftwareUpdateDownload()
        softwareUpdateInstallTask?.cancel(); softwareUpdateInstallTask = nil
        cachedDownloadedUpdate = nil
        GitHubReleaseUpdateChecker.clearUpdatesCacheDirectory()
    }

    func performSoftwareUpdatePrimaryAction() {
        guard let session = softwareUpdateDialogSession else { return }
        switch session.phase {
        case .readyToDownload, .downloadFailed, .installFailed: startSoftwareUpdateDownload(for: session.manifest)
        case .downloaded(let fileURL): beginSoftwareUpdateInstallation(manifest: session.manifest, downloadedDMGURL: fileURL)
        case .readOnlyLocation, .downloading, .installing: break
        }
    }

    private func cancelIncompleteSoftwareUpdateDownload() {
        activeSoftwareUpdateDownloadID = nil
        softwareUpdateDownloadDriver?.cancel()
        softwareUpdateDownloadDriver = nil
    }

    private func startSoftwareUpdateDownload(for manifest: GitHubReleaseUpdateChecker.ReleaseUpdateManifest) {
        cancelIncompleteSoftwareUpdateDownload()
        if let cached = cachedDownloadedUpdate {
            try? FileManager.default.removeItem(at: cached.fileURL)
            cachedDownloadedUpdate = nil
        }
        let cacheDir = GitHubReleaseUpdateChecker.updatesCacheDirectoryURL()
        guard (try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)) != nil else {
            softwareUpdateDialogSession?.phase = .downloadFailed(receivedBytes: 0, totalBytes: manifest.byteSize)
            return
        }
        let downloadID = UUID()
        let destURL = cacheDir.appendingPathComponent("CueSeeker-\(manifest.version.displayString)-\(downloadID.uuidString).dmg")
        activeSoftwareUpdateDownloadID = downloadID
        softwareUpdateDialogSession?.phase = .downloading(receivedBytes: 0, totalBytes: manifest.byteSize)
        _ = accessibility?.clearSettingsFocus(keepTextInputFocus: false)

        let driver = SoftwareUpdateDownloadDriver(
            url: manifest.downloadURL, destinationURL: destURL, expectedTotalBytes: manifest.byteSize,
            onProgress: { [weak self] received in
                guard let self, self.activeSoftwareUpdateDownloadID == downloadID,
                      var session = self.softwareUpdateDialogSession, case .downloading = session.phase else { return }
                session.phase = .downloading(receivedBytes: min(received, manifest.byteSize), totalBytes: manifest.byteSize)
                self.softwareUpdateDialogSession = session
            },
            onCompletion: { [weak self] succeeded, received in
                guard let self, self.activeSoftwareUpdateDownloadID == downloadID else {
                    try? FileManager.default.removeItem(at: destURL)
                    return
                }
                self.activeSoftwareUpdateDownloadID = nil
                self.softwareUpdateDownloadDriver = nil
                if succeeded {
                    self.cachedDownloadedUpdate = (manifest: manifest, fileURL: destURL)
                    if var s = self.softwareUpdateDialogSession, s.manifest == manifest {
                        s.phase = .downloaded(fileURL: destURL); self.softwareUpdateDialogSession = s
                    }
                } else {
                    try? FileManager.default.removeItem(at: destURL)
                    if var s = self.softwareUpdateDialogSession, s.manifest == manifest {
                        s.phase = .downloadFailed(receivedBytes: min(received, manifest.byteSize), totalBytes: manifest.byteSize)
                        self.softwareUpdateDialogSession = s
                    }
                }
            }
        )
        softwareUpdateDownloadDriver = driver
        driver.start()
    }

    private func beginSoftwareUpdateInstallation(
        manifest: GitHubReleaseUpdateChecker.ReleaseUpdateManifest, downloadedDMGURL: URL
    ) {
        let currentAppURL = Bundle.main.bundleURL.standardizedFileURL
        guard GitHubReleaseUpdateChecker.canReplaceBundleInPlace(bundleURL: currentAppURL) else {
            softwareUpdateDialogSession?.phase = .readOnlyLocation
            return
        }
        softwareUpdateDialogSession?.phase = .installing
        _ = accessibility?.clearSettingsFocus(keepTextInputFocus: false)
        let cacheDir = GitHubReleaseUpdateChecker.updatesCacheDirectoryURL()
        let pid = ProcessInfo.processInfo.processIdentifier

        softwareUpdateInstallTask?.cancel()
        softwareUpdateInstallTask = Task.detached(priority: .userInitiated) { [weak self] in
            let ok = Self.verifyStageAndLaunchReplacement(
                downloadedDMGURL: downloadedDMGURL, manifest: manifest,
                currentAppURL: currentAppURL, cacheDirectoryURL: cacheDir, currentPID: pid
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.softwareUpdateInstallTask = nil
                self.cachedDownloadedUpdate = nil
                if ok {
                    self.isTerminatingForSoftwareUpdate = true
                    NSApp.terminate(nil)
                } else if var s = self.softwareUpdateDialogSession, s.manifest == manifest {
                    s.phase = .installFailed; self.softwareUpdateDialogSession = s
                }
            }
        }
    }

    private nonisolated static func verifyStageAndLaunchReplacement(
        downloadedDMGURL: URL, manifest: GitHubReleaseUpdateChecker.ReleaseUpdateManifest,
        currentAppURL: URL, cacheDirectoryURL: URL, currentPID: Int32
    ) -> Bool {
        let fm = FileManager.default
        guard GitHubReleaseUpdateChecker.verifyDownloadedPackage(
            at: downloadedDMGURL, expectedByteSize: manifest.byteSize, expectedSHA256: manifest.sha256, fileManager: fm
        ) else {
            try? fm.removeItem(at: downloadedDMGURL)
            return false
        }
        let mountPoint = cacheDirectoryURL.appendingPathComponent("mount-\(UUID().uuidString)", isDirectory: true)
        let stagedApp = currentAppURL.deletingLastPathComponent()
            .appendingPathComponent(".CueSeeker-update-\(UUID().uuidString).app", isDirectory: true)
        var didMount = false, stagedReady = false
        func detachMount() {
            if didMount {
                if runUtility("/usr/bin/hdiutil", ["detach", mountPoint.path]).0 != 0 {
                    _ = runUtility("/usr/bin/hdiutil", ["detach", "-force", mountPoint.path])
                }
                didMount = false
            }
            try? fm.removeItem(at: mountPoint)
        }
        defer {
            detachMount()
            if !stagedReady {
                try? fm.removeItem(at: stagedApp)
                try? fm.removeItem(at: downloadedDMGURL)
            }
        }
        guard (try? fm.createDirectory(at: mountPoint, withIntermediateDirectories: true)) != nil,
              runUtility("/usr/bin/hdiutil", ["attach", downloadedDMGURL.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint.path]).0 == 0
        else { return false }
        didMount = true

        let mountedApps = ((try? fm.contentsOfDirectory(at: mountPoint, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.pathExtension.lowercased() == "app" && (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        let mountedApp = mountedApps.count == 1 ? mountedApps[0] : mountedApps.first { $0.lastPathComponent == "CueSeeker.app" }
        guard let mountedApp,
              runUtility("/usr/bin/codesign", ["--verify", "--deep", "--strict", mountedApp.path]).0 == 0,
              let curID = GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: runUtility("/usr/bin/codesign", ["-dv", currentAppURL.path]).1),
              let newID = GitHubReleaseUpdateChecker.parseCodeSignatureIdentity(from: runUtility("/usr/bin/codesign", ["-dv", mountedApp.path]).1),
              newID == curID, Bundle(url: mountedApp)?.bundleIdentifier == newID.bundleIdentifier,
              runUtility("/usr/bin/ditto", [mountedApp.path, stagedApp.path]).0 == 0
        else { return false }

        detachMount()
        try? fm.removeItem(at: downloadedDMGURL)

        let backupApp = currentAppURL.deletingLastPathComponent()
            .appendingPathComponent(".CueSeeker-backup-\(UUID().uuidString).app", isDirectory: true)
        let script = """
        trap '' HUP
        pid="$1"; target="$2"; staged="$3"; backup="$4"; i=0
        while kill -0 "$pid" 2>/dev/null; do i=$((i + 1)); [ "$i" -ge 300 ] && { /bin/rm -rf "$staged"; exit 1; }; /bin/sleep 0.1; done
        /bin/rm -rf "$backup"
        /bin/mv "$target" "$backup" || { /bin/rm -rf "$staged"; exit 1; }
        if ! /bin/mv "$staged" "$target"; then /bin/mv "$backup" "$target" 2>/dev/null || true; /bin/rm -rf "$staged"; exit 1; fi
        /bin/rm -rf "$backup"
        /usr/bin/open "$target"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "--", String(currentPID), currentAppURL.path, stagedApp.path, backupApp.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        stagedReady = true
        return true
    }

    private nonisolated static func runUtility(_ path: String, _ arguments: [String]) -> (Int32, String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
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
        PointerHoverScrollState.shared.refreshHoverAfterInterfaceChange(for: .settings)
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

    private var activeSettingsDialogScope: AccessibilityScope? {
        if confirmation.session != nil { return .dialog(.settingsConfirmation) }
        if softwareUpdateDialogSession != nil { return .dialog(.softwareUpdate) }
        return nil
    }

    var activeAccessibilityScope: AccessibilityScope? {
        if let dialogScope = activeSettingsDialogScope { return dialogScope }
        if hasBlockingOpenMenu || isShortcutRecording { return nil }
        return activeSubtitleColorPopover.map(AccessibilityScope.settingsColorPopover) ?? .settingsPage
    }

    func reconcileAccessibilityFocus() {
        if let dialogScope = activeSettingsDialogScope {
            if activeSubtitleColorPopover != nil { activeSubtitleColorPopover = nil }
            _ = accessibility?.reconcileScopedFocus(
                for: hasBlockingOpenMenu ? nil : dialogScope,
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
            && activeSettingsDialogScope == nil
    }

    @discardableResult
    func navigateSettingsHistory(isForward: Bool, in window: NSWindow? = nil) -> Bool {
        guard canHandleSettingsWindowNavigation,
              isForward ? canGoForwardInSettings : canGoBackInSettings
        else { return false }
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
        guard canHandleSettingsWindowNavigation else { return false }
        return playbackShortcuts.keymap.dispatchWindowShortcut(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            isRepeat: isRepeat,
            in: .settingsWindow,
            isEditableFocused: isEditableFocused,
            window: window
        ) { action in
            switch action {
            case .navigateBack: navigateSettingsHistory(isForward: false, in: window)
            case .navigateForward: navigateSettingsHistory(isForward: true, in: window)
            default: false
            }
        }
    }

    func handleWindowCommandKeyEquivalent(_ event: NSEvent, in window: NSWindow) -> Bool {
        if shortcutRecorder.handleKey(event) { return true }
        let flags = PlaybackShortcutKey.normalizedModifiers(event.modifierFlags)
        guard flags.contains(.command),
              !CueSeekerWindow.hasMarkedTextInFocusedEditor(in: window)
        else { return false }
        return handleSettingsShortcutKey(
            keyCode: event.keyCode,
            modifierFlags: flags,
            isRepeat: event.isARepeat,
            isEditableFocused: CueSeekerWindow.isEditableTextInputFocused(in: window),
            window: window
        )
    }

    private func dismissSettingsDialog(_ scope: AccessibilityScope) -> Bool {
        if scope == .dialog(.settingsConfirmation) {
            confirmation.session = nil
            return true
        }
        return closeSoftwareUpdateDialogIfAllowed()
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
                || (targetWindow as? CueSeekerWindow)?.allowsKeyboardActivation(for: event, flags: flags) ?? true
        else { return .unhandled }

        if let dialogScope = activeSettingsDialogScope {
            guard !interfaceLayers.hasUncoveredOpenMenu, let accessibility else { return .unhandled }
            let result = accessibility.handleScopedKeyDown(
                event, scope: dialogScope, in: targetWindow, hasMarkedText: false, swallowsUnfocusedReturn: true,
                onSecondaryExit: { [weak self] in self?.dismissSettingsDialog(dialogScope) ?? false }
            )
            return AccessibilityKeyDownTooltipDecision.outcome(
                for: event, handled: result.handled ?? false,
                wasAccessibilityActive: result.wasActive, isAccessibilityActiveNow: accessibility.isSettingsDialogActive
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
        if let dialogScope = activeSettingsDialogScope {
            guard !interfaceLayers.hasUncoveredOpenMenu else { return false }
            return accessibility.handleScopedControllerButton(
                button, isRepeat: isRepeat, scope: dialogScope, window: interfaceLayers.window,
                onSecondaryExit: { [weak self] in self?.dismissSettingsDialog(dialogScope) ?? false }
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

@MainActor
private final class SoftwareUpdateDownloadDriver: NSObject, URLSessionDownloadDelegate {
    private let url, destinationURL: URL
    private let expectedTotalBytes: Int64
    private let onProgress: (Int64) -> Void
    private let onCompletion: (Bool, Int64) -> Void
    private var session: URLSession?
    private var lastReceivedBytes: Int64 = 0
    private var lastReportedTimestamp: TimeInterval = 0
    private var isFinished = false

    init(
        url: URL, destinationURL: URL, expectedTotalBytes: Int64,
        onProgress: @escaping (Int64) -> Void, onCompletion: @escaping (Bool, Int64) -> Void
    ) {
        self.url = url; self.destinationURL = destinationURL; self.expectedTotalBytes = expectedTotalBytes
        self.onProgress = onProgress; self.onCompletion = onCompletion
    }

    func start() {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let created = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        session = created
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        created.downloadTask(with: request).resume()
    }

    func cancel() {
        isFinished = true
        session?.invalidateAndCancel()
        session = nil
        try? FileManager.default.removeItem(at: destinationURL)
    }

    private func finish(succeeded: Bool) {
        guard !isFinished else { return }
        isFinished = true
        session?.finishTasksAndInvalidate()
        session = nil
        onCompletion(succeeded, lastReceivedBytes)
    }

    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite _: Int64
    ) {
        MainActor.assumeIsolated {
            guard !isFinished else { return }
            lastReceivedBytes = max(0, totalBytesWritten)
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastReportedTimestamp >= 0.05 || lastReceivedBytes >= expectedTotalBytes {
                lastReportedTimestamp = now
                onProgress(lastReceivedBytes)
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        var moved = false
        if status == 200 {
            try? FileManager.default.removeItem(at: destinationURL)
            moved = (try? FileManager.default.moveItem(at: location, to: destinationURL)) != nil
        }
        MainActor.assumeIsolated { finish(succeeded: moved) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil else { return }
        MainActor.assumeIsolated { finish(succeeded: false) }
    }
}
