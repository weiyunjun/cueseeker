import AppKit
import Combine
import CoreGraphics
import CueSeekerCore
import CueSeekerPlayback
import Foundation
import SwiftUI

enum PlaybackCommandPanelPage: Equatable {
    case root
    case searchResults
    case recentVideos
    case recentExcerpts

    /// The pages laid out as a card grid. They are walked with all four arrow
    /// keys and report where their cards sit; the other pages are lists.
    var showsRecentCardGrid: Bool {
        self == .recentVideos || self == .recentExcerpts
    }

    var diagnosticLabel: String {
        switch self {
        case .root:
            return "command_panel_root"
        case .searchResults:
            return "command_panel_search_results"
        case .recentVideos:
            return "command_panel_recent_videos"
        case .recentExcerpts:
            return "command_panel_recent_excerpts"
        }
    }
}

enum PlaybackCommandPanelRootOption: Equatable {
    case search
    case pasteCurrentCue
    case recentVideos
    case recentExcerpts
    case returnToWorkbench
    case exitCueSeeker
}

struct PlaybackCommandPanelPresentation: Equatable {
    var page: PlaybackCommandPanelPage
    var query: String
    var selectedOrdinal: Int?
    var currentCueText: String? = nil

    var hasSearchQuery: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasCurrentCue: Bool {
        currentCueText.map {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } ?? false
    }

    var rootOptions: [PlaybackCommandPanelRootOption] {
        var options: [PlaybackCommandPanelRootOption] = []
        if hasSearchQuery {
            options.append(.search)
        }
        if hasCurrentCue {
            options.append(.pasteCurrentCue)
        }
        options.append(.recentVideos)
        options.append(.recentExcerpts)
        options.append(.returnToWorkbench)
        options.append(.exitCueSeeker)
        return options
    }

    var selectedRootOption: PlaybackCommandPanelRootOption? {
        guard page == .root,
              let selectedOrdinal,
              rootOptions.indices.contains(selectedOrdinal)
        else {
            return nil
        }
        return rootOptions[selectedOrdinal]
    }
}

/// What the open Command Panel page listed when the database changed under
/// it. The page keeps it until it is left: back to the root, or closed.
enum PlaybackCommandPanelHeldPage: Equatable {
    case recentVideos([RecentLibraryWatchingPresentation])
    case recentExcerpts([ExcerptListSummary])
    /// The search result source retains its cue IDs while the page stays open.
    case searchResults(totalCount: Int)
}

/// Exact total count carried over from the Command Panel root page while the
/// matching full search is still loading its complete result set.
struct PlaybackCommandPanelInheritedSearchTotalCount: Equatable {
    let totalCount: Int
    let resultListGeneration: UInt64
}

struct PlaybackChromeSnapshot: Equatable {
    let displayTitle: String
    let displayTitleBaseName: String
    let displayTitlePreservedSuffix: String
    let canGoPrevious: Bool
    let canGoNext: Bool
    let hasPlaybackSelection: Bool
    var isCueQueuePlayback: Bool = false
    var isVideoPlaylist: Bool = false
    var cueQueueCurrentPosition: Int? = nil
    var cueQueueTotalCount: Int = 0
    var cueQueueSource: PlaybackCueQueueSource? = nil

    init(
        displayTitle: String,
        displayTitleBaseName: String? = nil,
        displayTitlePreservedSuffix: String = "",
        canGoPrevious: Bool,
        canGoNext: Bool,
        hasPlaybackSelection: Bool,
        isCueQueuePlayback: Bool = false,
        isVideoPlaylist: Bool = false,
        cueQueueCurrentPosition: Int? = nil,
        cueQueueTotalCount: Int = 0,
        cueQueueSource: PlaybackCueQueueSource? = nil
    ) {
        self.displayTitle = displayTitle
        self.displayTitleBaseName = displayTitleBaseName ?? displayTitle
        self.displayTitlePreservedSuffix = displayTitlePreservedSuffix
        self.canGoPrevious = canGoPrevious
        self.canGoNext = canGoNext
        self.hasPlaybackSelection = hasPlaybackSelection
        self.isCueQueuePlayback = isCueQueuePlayback
        self.isVideoPlaylist = isVideoPlaylist
        self.cueQueueCurrentPosition = cueQueueCurrentPosition
        self.cueQueueTotalCount = cueQueueTotalCount
        self.cueQueueSource = cueQueueSource
    }

    var cueQueueProgress: (numerator: String, denominator: String) {
        if let cueQueueCurrentPosition,
           cueQueueCurrentPosition > 0,
           cueQueueTotalCount >= cueQueueCurrentPosition {
            return (String(cueQueueCurrentPosition), String(cueQueueTotalCount))
        }
        return ("-", String(max(0, cueQueueTotalCount)))
    }

    var formattedCueQueueProgress: String {
        let parts = cueQueueProgress
        return "\(parts.numerator)/\(parts.denominator)"
    }

    static var empty: PlaybackChromeSnapshot {
        let title = L("playback.no_video_selected")
        return PlaybackChromeSnapshot(
            displayTitle: title,
            displayTitleBaseName: title,
            displayTitlePreservedSuffix: "",
            canGoPrevious: false,
            canGoNext: false,
            hasPlaybackSelection: false,
            isCueQueuePlayback: false,
            isVideoPlaylist: false,
            cueQueueCurrentPosition: nil,
            cueQueueTotalCount: 0,
            cueQueueSource: nil
        )
    }
}

@MainActor
final class PlaybackTimelineScrubTimeStore: ObservableObject {
    @Published var scrubTime: Double?
}

@MainActor
final class PlaybackTimelineInteractionStore: ObservableObject {
    let scrubTimeStore = PlaybackTimelineScrubTimeStore()

    @Published var isScrubbing = false
    /// The volume slider is being dragged. Like scrubbing, it holds the Player
    /// UI's idle hide.
    @Published var isDraggingVolume = false

    var scrubTime: Double? {
        get { scrubTimeStore.scrubTime }
        set { scrubTimeStore.scrubTime = newValue }
    }
}

@MainActor
final class PlaybackPointerVisibilityStore: ObservableObject {
    @Published private(set) var isVisible = false

    func setVisible(_ isVisible: Bool) {
        guard self.isVisible != isVisible else {
            return
        }
        self.isVisible = isVisible
    }
}

@MainActor
final class PlaybackRouteVisibilityStore: ObservableObject {
    @Published private(set) var isPlaybackSurfaceExpanded = false
    @Published private(set) var hasPlaybackSelection = false
    @Published private(set) var isCommandPanelPresented = false
    @Published private(set) var isSubtitleFocusOverlayPresented = false
    @Published private(set) var playbackViewModel: PlaybackViewModel?

    var isPlaybackPageVisible: Bool {
        hasPlaybackSelection && isPlaybackSurfaceExpanded
    }

    func updateIsPlaybackSurfaceExpanded(_ isExpanded: Bool) {
        if isPlaybackSurfaceExpanded != isExpanded {
            isPlaybackSurfaceExpanded = isExpanded
        }
    }

    func updateHasPlaybackSelection(_ hasSelection: Bool) {
        if hasPlaybackSelection != hasSelection {
            hasPlaybackSelection = hasSelection
        }
    }

    func updateIsCommandPanelPresented(_ isPresented: Bool) {
        if isCommandPanelPresented != isPresented {
            isCommandPanelPresented = isPresented
        }
    }

    func updateIsSubtitleFocusOverlayPresented(_ isPresented: Bool) {
        if isSubtitleFocusOverlayPresented != isPresented {
            isSubtitleFocusOverlayPresented = isPresented
        }
    }

    func updatePlaybackViewModel(_ viewModel: PlaybackViewModel?) {
        if playbackViewModel !== viewModel {
            playbackViewModel = viewModel
        }
    }
}

typealias CueAutoPauseState = PlaybackCueAutoPauseState
typealias CueAutoSwitchGapState = PlaybackAutoSwitchGapState

typealias PlaybackSubtitleFocusInitialSnapshotLoader = @MainActor @Sendable (
    _ subtitleFileID: Int64,
    _ timestampMilliseconds: Int
) async throws -> SubtitleFocusSnapshot?

@MainActor
final class PlaybackStore: ObservableObject {
    static let playbackVolumeKey = "playbackVolume"
    static let playbackLastNonzeroVolumeKey = "playbackLastNonzeroVolume"
    static let playbackSpeedKey = "playbackSpeed"
    static let playbackLastNonUnitSpeedKey = "playbackLastNonUnitSpeed"
    static let playbackSubtitlesVisibleKey = "playbackSubtitlesVisible"
    static let assSubtitlePreparationCueLimit = 8
    nonisolated static let playbackSubtitleWindowRadius = 80

    struct CachedVideoPlaybackMetadata {
        var codec: String?
        var defaultAudioTrackIndex: Int
        var expectedVideoSize: CGSize?
        var hasLoadedCodecAndAudioTrack = false
    }

    struct PrecheckedPlaybackMediaAvailability: Sendable {
        var videoMediaPath: String?
        var videoExists: Bool?
        var subtitleMediaPath: String?
        var isSubtitleReadable: Bool?

        func videoExistence(forMediaPath mediaPath: String) -> Bool? {
            guard videoMediaPath == mediaPath else {
                return nil
            }
            return videoExists
        }

        func subtitleReadability(forMediaPath mediaPath: String) -> Bool? {
            guard subtitleMediaPath == mediaPath else {
                return nil
            }
            return isSubtitleReadable
        }
    }

    let timeline = PlaybackTimelineInteractionStore()
    let pointerVisibility = PlaybackPointerVisibilityStore()
    let chromeVisibility = PlaybackChromeVisibilityModel()
    let routeVisibility = PlaybackRouteVisibilityStore()

    /// The layer registry answers every "is this layer covered" question, so
    /// the store reports its layers — Playback Overlay, Command Panel — and
    /// the speed menu there instead of keeping coverage flags of its own.
    let interfaceLayers: InterfaceLayerRegistry
    let toast: ToastCenter
    let userDefaults: UserDefaults
    let playbackFullscreenManager = PlaybackFullscreenManager()
    let playbackSubtitleRenderCacheReader: PlaybackSubtitleRenderCacheReader?
    var databaseURL: URL?

    weak var coordinator: AppCoordinator?
    var libraryDatabase: LibraryDatabase? { coordinator?.library.libraryDatabase }
    private var _playbackSubtitleDatabase: PlaybackSubtitleDatabase?
    var playbackSubtitleDatabase: PlaybackSubtitleDatabase? {
        if _playbackSubtitleDatabase == nil, let databaseURL {
            _playbackSubtitleDatabase = try? PlaybackSubtitleDatabase(path: databaseURL)
        }
        return _playbackSubtitleDatabase
    }
    weak var settings: SettingsStore?
    weak var workbenchLayout: WorkbenchLayoutState?
    weak var workbenchAccessibility: WorkbenchAccessibilityCoordinator?

    var player: PlaybackPlayer?
    var playbackSubtitle: VideoSubtitle?
    var playbackSubtitleFocusInitialLoadTask: Task<Void, Never>?
    var playbackSubtitleFocusCompleteLoadTask: Task<Void, Never>?
    var playbackOpenTask: Task<Void, Never>?
    var playbackOpenGeneration: UInt = 0
    var precheckedPlaybackMediaAvailability: PrecheckedPlaybackMediaAvailability?
    var cachedVideoPlaybackMetadataByMediaPath: [String: CachedVideoPlaybackMetadata] = [:]
    var cachedVideoPlaybackMetadataRevision: UInt64 = 0
    var cuePlaybackGeneration = 0
    var activePlaylistCuePosition: PlaybackPlaylistPosition?
    var autoSwitchCueSequenceTask: Task<Void, Never>?
    var autoSwitchCueSequenceGeneration = 0

    @Published private(set) var controlState = PlaybackControlState()

    @discardableResult
    func dispatchControlEvent(_ event: PlaybackControlEvent) -> [PlaybackControlEffect] {
        var nextState = controlState
        let effects = nextState.handle(event)
        if nextState != controlState {
            let viewModelNeedsNotify =
                nextState.displayedIsPlaying != controlState.displayedIsPlaying
                || nextState.isOpeningNewVideo != controlState.isOpeningNewVideo
                || nextState.isPlayerEmpty != controlState.isPlayerEmpty
            controlState = nextState
            if viewModelNeedsNotify {
                playbackViewModel?.notifyControlStateDidChange()
            }
        }
        return effects
    }

    var playbackStatus: PlaybackStatus {
        switch controlState.mediaPhase {
        case .idle:
            return .idle
        case .openingNewVideo:
            return .opening
        case .seekingInVideo, .ready:
            return controlState.displayedIsPlaying ? .playing : .paused
        case .atEnd:
            return .paused
        case .loadFailed:
            return .loadFailed
        }
    }

    var activeCueAutoPauseBoundary: PlaybackAutoStopBoundary? {
        controlState.cueAutoPauseBoundary
    }

    var cueAutoPauseState: CueAutoPauseState {
        controlState.cueAutoPauseState
    }

    var autoSwitchGapState: CueAutoSwitchGapState {
        controlState.autoSwitchGapState
    }

    var isHoldFreezeActive: Bool {
        controlState.isHoldFreezeActive
    }

    var pausesOpeningAfterFirstFrame: Bool {
        controlState.shouldPauseAfterFirstFrame
    }

    var resumesPlaybackOnDismiss: Bool {
        controlState.resumesPlaybackOnCommandPanelDismiss
    }

    var resumesPlaybackOnOverlayDismiss: Bool {
        controlState.resumesPlaybackOnOverlayDismiss
    }

    func markHoldFreezeSwitchedItem() {
        _ = performControlEvent(.holdFreezeSwitchedItem)
    }

    func cancelHoldFreezeSession() {
        _ = performControlEvent(.cancelHoldFreeze)
    }

    @Published private(set) var subtitleFocusSession: PlaybackSubtitleFocusSessionStore? {
        didSet {
            guard (subtitleFocusSession != nil) != (oldValue != nil) else {
                return
            }
            routeVisibility.updateIsSubtitleFocusOverlayPresented(
                subtitleFocusSession != nil
            )
            interfaceLayers.setOpen(
                .playbackOverlay,
                subtitleFocusSession != nil
            )
        }
    }

    /// Settings / Subtitle's SRT style, handed to the open session's collage
    /// preview.
    var srtSubtitleStyle = SRTSubtitleStyle() {
        didSet {
            subtitleFocusSession?.srtSubtitleStyle = srtSubtitleStyle
        }
    }
    @Published private(set) var commandPanelPresentation:
        PlaybackCommandPanelPresentation? {
        didSet {
            if let page = commandPanelPresentation?.page,
               let previousPage = oldValue?.page,
               page != previousPage {
                if page == .root {
                    PointerHoverScrollState.shared.suppressHoverUntilMouseMoves(for: .main)
                } else {
                    PointerHoverScrollState.shared.refreshHoverAfterInterfaceChange(for: .main)
                }
            }
            guard (commandPanelPresentation != nil) != (oldValue != nil) else {
                return
            }
            routeVisibility.updateIsCommandPanelPresented(
                commandPanelPresentation != nil
            )
            interfaceLayers.setOpen(
                .commandPanel,
                commandPanelPresentation != nil
            )
        }
    }
    @Published private(set) var commandPanelHeldPage: PlaybackCommandPanelHeldPage?
    @Published private(set) var commandPanelInheritedSearchTotalCount:
        PlaybackCommandPanelInheritedSearchTotalCount?
    @Published private(set) var commandPanelSearchWindow:
        PlaybackCueResultSessionWindowStore?
    @Published private(set) var commandPanelSearchKeyboardNavigationRequest:
        PlaybackSubtitleFocusKeyboardNavigationRequest?
    private var commandPanelSearchKeyboardSequence = 0
    private var commandPanelSearchSource: PlaybackCueResultSource?
    private var commandPanelSearchSyncedResultRevision: UInt64?
    let commandPanelRecentCardSelection = PlaybackMediaSelectionStore()
    @Published private(set) var playlistSource: PlaybackPlaylistSource?
    private(set) var playbackSearchPlaylistOrdinal: Int?
    private(set) var playlistPosition: PlaybackPlaylistPosition?
    @Published var isPlaybackSurfaceExpanded = false {
        didSet {
            routeVisibility.updateIsPlaybackSurfaceExpanded(isPlaybackSurfaceExpanded)
        }
    }
    @Published var isPlaybackSidePanelVisible = false
    @Published var playbackViewModel: PlaybackViewModel? {
        didSet {
            playbackViewModel?.controlStateOwner = self
            routeVisibility.updatePlaybackViewModel(playbackViewModel)
        }
    }
    @Published private(set) var chromeSnapshot = PlaybackChromeSnapshot.empty {
        didSet {
            routeVisibility.updateHasPlaybackSelection(chromeSnapshot.hasPlaybackSelection)
        }
    }
    /// The player's error banner, one line for the video and one for the
    /// subtitle. See `docs/human/requirements/20260921-Bug-Missing Files
    /// Treated As Missing Database Records.md`.
    @Published private(set) var errorMessages: [PlaybackErrorLine: String] = [:]
    private var errorMessageProviders: [PlaybackErrorLine: () -> String] = [:]
    private var errorExpiryTasks: [PlaybackErrorLine: Task<Void, Never>] = [:]
    private var languageChangeCancellable: AnyCancellable?

    /// The player speed menu lives here rather than in the chrome view because
    /// The menu's keys arrive two ways: from the menu gate's monitor, which
    /// runs before the App-wide playback monitor (a local monitor installed
    /// Closed by MenuGate on an outside press, or by the button itself.
    @Published private(set) var isSpeedMenuOpen = false {
        didSet {
            updateChromeMenuOpenState()
        }
    }

    func openSpeedMenu() {
        closeSubtitleMenu()
        closeMoreMenu()
        isSpeedMenuOpen = true
    }

    func closeSpeedMenu() {
        guard isSpeedMenuOpen else {
            return
        }
        isSpeedMenuOpen = false
    }

    /// The open `Save to Excerpt` destination menu, and which footer it hangs off.
    @Published private(set) var excerptDestinationMenu: PlaybackExcerptDestinationMenu?
    let overlayExcerptMenuAnchor = MenuAnchorHandle()
    let commandPanelExcerptMenuAnchor = MenuAnchorHandle()

    func excerptDestinationAnchor(for surface: PlaybackCueFooterSurface) -> MenuAnchorHandle {
        switch surface {
        case .playbackOverlay: overlayExcerptMenuAnchor
        case .commandPanel: commandPanelExcerptMenuAnchor
        }
    }

    func openExcerptDestinationMenu(_ menu: PlaybackExcerptDestinationMenu) {
        if footerMoreMenu?.surface == menu.surface {
            footerMoreMenu = nil
        }
        excerptDestinationMenu = menu
    }

    func closeExcerptDestinationMenu() {
        guard excerptDestinationMenu != nil else {
            return
        }
        excerptDestinationMenu = nil
    }

    /// The open footer `More` menu, and which footer it hangs off.
    @Published private(set) var footerMoreMenu: PlaybackFooterMoreMenu?
    let overlayFooterMoreMenuAnchor = MenuAnchorHandle()
    let commandPanelFooterMoreMenuAnchor = MenuAnchorHandle()

    func footerMoreMenuAnchor(for surface: PlaybackCueFooterSurface) -> MenuAnchorHandle {
        switch surface {
        case .playbackOverlay: overlayFooterMoreMenuAnchor
        case .commandPanel: commandPanelFooterMoreMenuAnchor
        }
    }

    func openFooterMoreMenu(_ menu: PlaybackFooterMoreMenu) {
        if excerptDestinationMenu?.surface == menu.surface {
            excerptDestinationMenu = nil
        }
        footerMoreMenu = menu
    }

    func closeFooterMoreMenu() {
        guard footerMoreMenu != nil else {
            return
        }
        footerMoreMenu = nil
    }

    func closeFooterMenus(on surface: PlaybackCueFooterSurface) {
        if excerptDestinationMenu?.surface == surface {
            excerptDestinationMenu = nil
        }
        if footerMoreMenu?.surface == surface {
            footerMoreMenu = nil
        }
    }

    /// The open Player Subtitle Menu and what it lists; nil while closed.
    @Published private(set) var subtitleMenu: PlaybackSubtitleMenu? {
        didSet {
            updateChromeMenuOpenState()
        }
    }

    func openSubtitleMenu(_ menu: PlaybackSubtitleMenu) {
        closeSpeedMenu()
        closeMoreMenu()
        subtitleMenu = menu
    }

    func closeSubtitleMenu() {
        guard subtitleMenu != nil else {
            return
        }
        subtitleMenu = nil
    }

    /// The open More menu and what it lists; nil while closed.
    @Published private(set) var moreMenu: PlaybackMoreMenu? {
        didSet {
            updateChromeMenuOpenState()
        }
    }

    private func updateChromeMenuOpenState() {
        chromeVisibility.setMenuOpen(
            isSpeedMenuOpen || subtitleMenu != nil || moreMenu != nil
        )
    }

    func openMoreMenu(_ menu: PlaybackMoreMenu) {
        closeSpeedMenu()
        closeSubtitleMenu()
        moreMenu = menu
    }

    func closeMoreMenu() {
        guard moreMenu != nil else {
            return
        }
        moreMenu = nil
    }

    private var subtitleFocusSessionGeneration = 0

    @MainActor
    init(
        userDefaults: UserDefaults,
        databaseURL: URL? = nil,
        interfaceLayers: InterfaceLayerRegistry? = nil,
        toast: ToastCenter? = nil
    ) {
        self.userDefaults = userDefaults
        self.databaseURL = databaseURL
        self.playbackSubtitleRenderCacheReader = databaseURL.map {
            PlaybackSubtitleRenderCacheReader(databaseURL: $0)
        }
        self.interfaceLayers = interfaceLayers ?? InterfaceLayerRegistry()
        self.toast = toast ?? ToastCenter()
        userDefaults.register(defaults: [
            Self.playbackVolumeKey: 100.0,
            Self.playbackLastNonzeroVolumeKey: 100.0,
            Self.playbackSpeedKey: 1.0,
            Self.playbackSubtitlesVisibleKey: true
        ])
        languageChangeCancellable = NotificationCenter.default
            .publisher(for: .cueSeekerAppLanguageChanged)
            .sink { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.refreshLocalizedState()
                    }
                } else {
                    Task { @MainActor [weak self] in
                        self?.refreshLocalizedState()
                    }
                }
            }
    }

    func refreshLocalizedState() {
        if !chromeSnapshot.hasPlaybackSelection {
            chromeSnapshot = .empty
        }
        for (line, provider) in errorMessageProviders where errorMessages[line] != nil {
            errorMessages[line] = provider()
        }
    }

    var isTimelineScrubbing: Bool {
        get { timeline.isScrubbing }
        set { timeline.isScrubbing = newValue }
    }

    var timelineScrubTime: Double? {
        get { timeline.scrubTime }
        set { timeline.scrubTime = newValue }
    }

    func beginSubtitleFocusSession(
        openSnapshot: PlaybackSubtitleFocusOpenSnapshot,
        availableModules: [PlaybackOverlayModule]? = nil,
        libraryStore: PlaybackLibrarySessionStore? = nil
    ) -> PlaybackSubtitleFocusSessionStore? {
        guard subtitleFocusSession == nil else {
            return nil
        }

        subtitleFocusSessionGeneration += 1
        let session = PlaybackSubtitleFocusSessionStore(
            openSnapshot: openSnapshot,
            sessionGeneration: subtitleFocusSessionGeneration,
            availableModules: availableModules
                ?? PlaybackOverlayModule.modules(
                    // A playlist that kept nothing the library still holds
                    // still opens, to say so.
                    hasPlaylist: playlistSource != nil
                        || libraryStore != nil
                ),
            playlistSource: playlistSource,
            playlistPosition: playlistPosition,
            libraryStore: libraryStore,
            interfaceLayers: interfaceLayers
        )
        if libraryStore == nil,
           playlistSource?.hasItems == true {
            _ = session.presentModule(.playlist)
        }
        session.srtSubtitleStyle = srtSubtitleStyle
        session.presentCollageFeedback = { [weak self] event in
            self?.toast.show(PlaybackToastRequest.collage(event))
        }
        subtitleFocusSession = session
        clearError(on: .notInLibrary)
        return session
    }

    func releaseSubtitleFocusSession(
        _ session: PlaybackSubtitleFocusSessionStore
    ) {
        guard subtitleFocusSession === session else {
            return
        }

        closeFooterMenus(on: .playbackOverlay)
        session.invalidateForSourceReplacement()
        subtitleFocusSession = nil
    }

    func presentCommandPanel(_ presentation: PlaybackCommandPanelPresentation) {
        if presentation.page != commandPanelPresentation?.page {
            closeFooterMenus(on: .commandPanel)
            commandPanelHeldPage = nil
            commandPanelRecentCardSelection.reset()
        } else if !presentation.page.showsRecentCardGrid {
            commandPanelRecentCardSelection.reset()
        }
        if presentation.page != .searchResults {
            releaseCommandPanelSearchSource()
        }
        commandPanelPresentation = presentation
    }

    var commandPanelSearchResultListGeneration: UInt64? {
        guard case .search(let generation) = commandPanelSearchSource?.origin
        else {
            return nil
        }
        return generation
    }

    var retainedCommandPanelSearchCueIDs: [Int64] {
        commandPanelSearchSource?.activeSearchCueIDs ?? []
    }

    func setCommandPanelInheritedSearchTotalCount(
        _ inherited: PlaybackCommandPanelInheritedSearchTotalCount?
    ) {
        if commandPanelInheritedSearchTotalCount != inherited {
            commandPanelInheritedSearchTotalCount = inherited
        }
    }

    static func resolveCommandPanelSearchResultTotalCount(
        matchingQuery query: String,
        searchStore: SearchStore,
        heldPage: PlaybackCommandPanelHeldPage?,
        inheritedTotalCount: PlaybackCommandPanelInheritedSearchTotalCount?
    ) -> Int? {
        if case .searchResults(let totalCount) = heldPage {
            return totalCount
        }
        if let exactTotalCount = searchStore.exactSearchResultTotalCount(
            matchingQuery: query
        ) {
            return exactTotalCount
        }
        guard let inheritedTotalCount,
              inheritedTotalCount.resultListGeneration
                  == searchStore.resultListGeneration,
              searchStore.isSearching,
              !searchStore.hasMutatedSinceSearchSnapshot,
              searchStore.resultFacetFilter == searchStore.searchFacetFilter,
              searchStore.resultSortOrder == searchStore.searchSortOrder
        else {
            return nil
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSearchQuery = searchStore.searchQuery.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmedQuery.isEmpty, trimmedQuery == trimmedSearchQuery else {
            return nil
        }
        return inheritedTotalCount.totalCount
    }

    func synchronizeCommandPanelSearchResults(
        cueIDs: [Int64],
        isComplete: Bool,
        selectedOrdinal: Int?,
        resultListGeneration: UInt64 = 0,
        resultRevision: UInt64 = 0,
        itemProvider: @escaping PlaybackPlaylistSharedItemProvider
    ) {
        guard commandPanelPresentation?.page == .searchResults else {
            releaseCommandPanelSearchSource()
            return
        }
        if let inherited = commandPanelInheritedSearchTotalCount,
           isComplete || inherited.resultListGeneration != resultListGeneration {
            setCommandPanelInheritedSearchTotalCount(nil)
        }

        let origin = PlaybackPlaylistSourceOrigin.search(
            resultListGeneration: resultListGeneration
        )
        if let commandPanelSearchSource,
           commandPanelSearchSource.origin == origin {
            let needsUpdate = commandPanelSearchSyncedResultRevision != resultRevision
                || commandPanelSearchSource.boundary.totalCount != cueIDs.count
                || commandPanelSearchSource.boundary.isComplete != isComplete
            if needsUpdate {
                let previousGeneration = commandPanelSearchSource.boundary.generation
                commandPanelSearchSyncedResultRevision = resultRevision
                _ = commandPanelSearchSource.replaceResidentItems(
                    totalCount: cueIDs.count,
                    residentCueIDs: cueIDs,
                    isComplete: isComplete,
                    itemProvider: itemProvider
                )
                if commandPanelSearchSource.boundary.generation != previousGeneration {
                    commandPanelSearchKeyboardNavigationRequest = nil
                }
            }
        } else {
            commandPanelSearchKeyboardNavigationRequest = nil
            commandPanelSearchSyncedResultRevision = resultRevision
            commandPanelSearchWindow?.invalidate()
            commandPanelSearchSource?.invalidate()
            let source = PlaybackCueResultSource(
                origin: origin,
                totalCount: cueIDs.count,
                residentCueIDs: cueIDs,
                isComplete: isComplete,
                itemProvider: itemProvider
            )
            commandPanelSearchSource = source
            commandPanelSearchWindow = source.makeSessionWindowStore(
                includingEmpty: true
            )
        }

        guard let selectedOrdinal,
              cueIDs.indices.contains(selectedOrdinal)
        else {
            return
        }
        let expectedIdentity = PlaybackCueResultItemIdentity.search(cueIDs[selectedOrdinal])
        if commandPanelSearchWindow?.selectedOrdinal != selectedOrdinal
            || commandPanelSearchWindow?.selectedItemIdentity != expectedIdentity {
            _ = commandPanelSearchWindow?.restoreSelection(
                itemIdentity: expectedIdentity,
                at: selectedOrdinal
            )
        }
    }

    @discardableResult
    func restoreCommandPanelSearchSelection(
        at ordinal: Int,
        direction: SubtitleFocusNavigationDirection? = nil,
        allowSameOrdinalStep: Bool = false
    ) -> Bool {
        let previousOrdinal = commandPanelSearchWindow?.selectedOrdinal
        let datasetID = commandPanelSearchWindow?.reelDatasetID
        let generation = commandPanelSearchWindow?.snapshot.generation
        guard let itemIdentity = commandPanelSearchWindow?
            .knownItemIdentity(at: ordinal)
        else {
            return false
        }
        let didRestore = commandPanelSearchWindow?.restoreSelection(
            itemIdentity: itemIdentity,
            at: ordinal
        ) == true
        if didRestore,
           let previousOrdinal,
           allowSameOrdinalStep || previousOrdinal != ordinal,
           let datasetID,
           let generation {
            commandPanelSearchKeyboardSequence += 1
            commandPanelSearchKeyboardNavigationRequest =
                PlaybackSubtitleFocusKeyboardNavigationRequest(
                    sequence: commandPanelSearchKeyboardSequence,
                    direction: direction ?? (ordinal < previousOrdinal ? .backward : .forward),
                    targetOrdinal: ordinal,
                    contentDatasetID: datasetID,
                    contentGeneration: generation
                )
        }
        return didRestore
    }

    @discardableResult
    func commitCommandPanelSearchSelection(
        _ commit: PlaybackVirtualReelSelectionCommit
    ) -> Bool {
        let didCommit = commandPanelSearchWindow?.commitSelection(commit) == true
        if didCommit {
            commandPanelSearchKeyboardNavigationRequest = nil
        }
        return didCommit
    }

    func holdCommandPanelPage(_ page: PlaybackCommandPanelHeldPage) {
        guard commandPanelPresentation != nil, commandPanelHeldPage == nil else {
            return
        }
        setCommandPanelInheritedSearchTotalCount(nil)
        commandPanelHeldPage = page
        if case .searchResults = page,
           let source = commandPanelSearchSource,
           !source.boundary.isComplete {
            _ = source.updateBoundary(
                totalCount: source.boundary.totalCount,
                isComplete: true
            )
        }
    }

    func clearCommandPanelHeldSearchResults() {
        setCommandPanelInheritedSearchTotalCount(nil)
        if case .searchResults = commandPanelHeldPage {
            commandPanelHeldPage = nil
        }
    }

    func clearCommandPanelHeldEmptyRecentPage() {
        switch commandPanelHeldPage {
        case .recentVideos(let items) where items.isEmpty:
            commandPanelHeldPage = nil
        case .recentExcerpts(let summaries) where summaries.isEmpty:
            commandPanelHeldPage = nil
        default:
            break
        }
    }

    func removeHeldCommandPanelExcerptList(id: Int64) {
        if case .recentExcerpts(let summaries) = commandPanelHeldPage {
            let remaining = summaries.filter { $0.id != id }
            commandPanelHeldPage = remaining.isEmpty ? nil : .recentExcerpts(remaining)
        }
    }

    @discardableResult
    func dismissCommandPanel() -> PlaybackCommandPanelPresentation? {
        defer {
            closeFooterMenus(on: .commandPanel)
            commandPanelHeldPage = nil
            commandPanelPresentation = nil
            commandPanelRecentCardSelection.reset()
            releaseCommandPanelSearchSource()
        }
        return commandPanelPresentation
    }

    private func releaseCommandPanelSearchSource() {
        let hadSource = commandPanelSearchSource != nil
        setCommandPanelInheritedSearchTotalCount(nil)
        commandPanelSearchKeyboardNavigationRequest = nil
        commandPanelSearchSyncedResultRevision = nil
        commandPanelSearchWindow?.invalidate()
        commandPanelSearchSource?.invalidate()
        commandPanelSearchWindow = nil
        commandPanelSearchSource = nil
        if hadSource {
            coordinator?.search.reclaimUnusedCueContent()
        }
    }

    func setPlaylistSource(
        _ source: PlaybackPlaylistSource,
        playbackSearchSelectedOrdinal: Int? = nil
    ) {
        guard playlistSource !== source else {
            if case .search = source.origin {
                playbackSearchPlaylistOrdinal = playbackSearchSelectedOrdinal
                if let playbackSearchSelectedOrdinal {
                    _ = setPlaylistPosition(at: playbackSearchSelectedOrdinal)
                } else {
                    playlistPosition = nil
                }
            }
            return
        }
        playlistSource?.invalidate()
        playlistPosition = nil
        if case .search = source.origin {
            playbackSearchPlaylistOrdinal = playbackSearchSelectedOrdinal
        } else {
            playbackSearchPlaylistOrdinal = nil
        }
        playlistSource = source
        if let playbackSearchSelectedOrdinal {
            _ = setPlaylistPosition(at: playbackSearchSelectedOrdinal)
        }
        coordinator?.search.reclaimUnusedCueContent()
    }

    @discardableResult
    func setPlaylistPosition(
        itemIdentity: PlaybackPlaylistItemIdentity,
        ordinal: Int
    ) -> Bool {
        guard let source = playlistSource,
              source.itemIdentity(at: ordinal) == itemIdentity
        else {
            clearPlaylistPosition()
            return false
        }
        playlistPosition = PlaybackPlaylistPosition(
            datasetID: source.boundary.datasetID,
            itemIdentity: itemIdentity,
            ordinal: ordinal
        )
        if case .search = source.origin {
            playbackSearchPlaylistOrdinal = ordinal
        }
        return true
    }

    @discardableResult
    func setPlaylistPosition(at ordinal: Int) -> Bool {
        guard let itemIdentity = playlistSource?.itemIdentity(at: ordinal) else {
            clearPlaylistPosition()
            return false
        }
        return setPlaylistPosition(itemIdentity: itemIdentity, ordinal: ordinal)
    }

    @discardableResult
    func validatePlaylistPosition() -> Bool {
        guard let source = playlistSource,
              let playlistPosition,
              playlistPosition.datasetID == source.boundary.datasetID,
              source.itemIdentity(at: playlistPosition.ordinal)
                == playlistPosition.itemIdentity
        else {
            clearPlaylistPosition()
            return false
        }
        return true
    }

    func clearPlaylistPosition() {
        playlistPosition = nil
        playbackSearchPlaylistOrdinal = nil
    }

    /// Makes the playlist hold `items` and puts the position on `current`
    /// there, or on nothing when it is not among them. The position moves
    /// first, so the boundary change that follows finds it in place.
    func holdPlaylistItems(
        _ items: [PlaybackPlaylistItem],
        current: PlaybackPlaylistItemIdentity?
    ) {
        guard let source = playlistSource else {
            return
        }
        let ordinal = current.flatMap { current in
            items.firstIndex { $0.identity == current }
        }
        playlistPosition = ordinal.map {
            PlaybackPlaylistPosition(
                datasetID: source.boundary.datasetID,
                itemIdentity: items[$0].identity,
                ordinal: $0
            )
        }
        if case .search = source.origin {
            playbackSearchPlaylistOrdinal = ordinal
        }
        source.holdItems(items)
    }

    func clearPlaylistSource() {
        let hadSource = playlistSource != nil
        playbackSearchPlaylistOrdinal = nil
        playlistPosition = nil
        playlistSource?.invalidate()
        playlistSource = nil
        if hadSource {
            coordinator?.search.reclaimUnusedCueContent()
        }
    }

    func setChromeSnapshot(_ snapshot: PlaybackChromeSnapshot) {
        guard chromeSnapshot != snapshot else {
            return
        }
        chromeSnapshot = snapshot
    }

    func clearChromeSnapshot() {
        setChromeSnapshot(.empty)
    }

    /// Shows `message` on `line`, replacing what was there, for the banner's
    /// duration measured on the wall clock; nothing the user does holds it.
    func showError(_ message: @autoclosure @escaping () -> String, on line: PlaybackErrorLine) {
        errorExpiryTasks[line]?.cancel()
        errorMessageProviders[line] = message
        errorMessages[line] = message()
        errorExpiryTasks[line] = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(PlaybackChromeMetrics.errorDuration * 1_000_000_000)
            )
            guard !Task.isCancelled else {
                return
            }
            self?.clearError(on: line)
        }
    }

    /// Takes `line` away early, when what it names is replaced.
    func clearError(on line: PlaybackErrorLine) {
        errorExpiryTasks[line]?.cancel()
        errorExpiryTasks[line] = nil
        errorMessageProviders[line] = nil
        guard errorMessages[line] != nil else {
            return
        }
        errorMessages[line] = nil
    }

    /// Takes all error lines away immediately.
    func clearAllErrors() {
        for line in PlaybackErrorLine.allCases {
            clearError(on: line)
        }
    }
}
