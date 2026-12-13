import AppKit
import Foundation
import QuartzCore
import SwiftUI
import CueSeekerCore

@MainActor
enum WorkbenchPanelMode: String, CaseIterable {
    case excerpt
    case recentWatching
    case testLibrary
    case file
    case search

    var sidebarLabel: String {
        switch self {
        case .excerpt:
            return L("sidebar.excerpt")
        case .recentWatching:
            return L("sidebar.recent")
        case .testLibrary:
            return L("sidebar.library")
        case .file:
            return L("sidebar.file")
        case .search:
            return L("sidebar.search")
        }
    }

    var icon: AppIcon {
        switch self {
        case .excerpt:
            return .bookmarkSimple
        case .recentWatching:
            return .clock
        case .testLibrary:
            // Library shows a grid of folder cards; the folder glyph belongs
            // to File, which owns the indexed root folders.
            return .squaresFour
        case .file:
            return .folder
        case .search:
            return .magnifyingGlass
        }
    }
}

/// The two Tabs of the Recent page.
enum WorkbenchRecentSection: String, CaseIterable {
    case videos
    case excerpts

    var label: String {
        switch self {
        case .videos:
            L("sidebar.recent_videos")
        case .excerpts:
            L("sidebar.recent_excerpts")
        }
    }

    var shortLabel: String {
        switch self {
        case .videos:
            L("recent.segment.videos")
        case .excerpts:
            L("recent.segment.excerpts")
        }
    }
}

/// Level 1 Workbench surfaces that freeze in place when the last folder is
/// removed until a refresh action or page/tab switch occurs.
enum WorkbenchNoFolderHoldSurface: Equatable {
    case search
    case recent(WorkbenchRecentSection)
    case libraryRoot
    case excerptOverview
}

/// The two Tabs of the File page.
enum WorkbenchFileSection: String, CaseIterable {
    case index
    case edit

    var label: String {
        switch self {
        case .index:
            L("file.section.index")
        case .edit:
            L("file.section.edit")
        }
    }
}

/// One Workbench page, the way the history remembers it. The Recent and File
/// tabs, the Video / Metadata segments and the search text are not part of
/// the page.
@MainActor
enum WorkbenchRoute: Equatable {
    case search
    case recent
    case library
    case libraryFolder(folderPath: String)
    case file
    case fileFolder(rootPath: String)
    case fileFiles(rootPath: String, folderPath: String)
    case excerpt
    case excerptList(id: Int64)

    /// The first level of the section a Sidebar item opens.
    static func firstLevel(of mode: WorkbenchPanelMode) -> WorkbenchRoute {
        switch mode {
        case .search:
            .search
        case .recentWatching:
            .recent
        case .testLibrary:
            .library
        case .file:
            .file
        case .excerpt:
            .excerpt
        }
    }

    var panelMode: WorkbenchPanelMode {
        switch self {
        case .search:
            .search
        case .recent:
            .recentWatching
        case .library, .libraryFolder:
            .testLibrary
        case .file, .fileFolder, .fileFiles:
            .file
        case .excerpt, .excerptList:
            .excerpt
        }
    }

    func rewritingFolderPaths(_ steps: [LibraryRenameStep]) -> WorkbenchRoute {
        switch self {
        case .libraryFolder(let folderPath):
            return .libraryFolder(
                folderPath: LibraryRenamer.rewrittenPath(folderPath, steps: steps)
            )
        case .fileFolder(let rootPath):
            return .fileFolder(
                rootPath: LibraryRenamer.rewrittenPath(rootPath, steps: steps)
            )
        case .fileFiles(let rootPath, let folderPath):
            return .fileFiles(
                rootPath: LibraryRenamer.rewrittenPath(rootPath, steps: steps),
                folderPath: LibraryRenamer.rewrittenPath(folderPath, steps: steps)
            )
        case .search, .recent, .library, .file, .excerpt, .excerptList:
            return self
        }
    }

    func diagnosticLabel(
        recentSection: WorkbenchRecentSection,
        fileSection: WorkbenchFileSection
    ) -> String {
        switch self {
        case .search:
            return "search"
        case .recent:
            return recentSection == .videos ? "recent_videos" : "recent_excerpts"
        case .library:
            return "library_overview"
        case .libraryFolder:
            return "library_directory"
        case .file:
            return "file_\(fileSection.rawValue)_roots"
        case .fileFolder:
            return "file_\(fileSection.rawValue)_subfolders"
        case .fileFiles:
            return "file_\(fileSection.rawValue)_files"
        case .excerpt:
            return "excerpt_overview"
        case .excerptList:
            return "excerpt_detail"
        }
    }
}

@MainActor
final class WorkbenchRouteState: ObservableObject {
    @Published fileprivate(set) var panelMode: WorkbenchPanelMode {
        didSet {
            if panelMode != oldValue {
                noteRoutePropertyChanged()
            }
        }
    }
    @Published fileprivate(set) var isSearchFocused = false
    @Published fileprivate(set) var selectedLibraryFolderPath: String? {
        didSet {
            if selectedLibraryFolderPath != oldValue {
                noteRoutePropertyChanged()
            }
        }
    }
    @Published fileprivate(set) var selectedExcerptListID: Int64? {
        didSet {
            if selectedExcerptListID != oldValue {
                noteRoutePropertyChanged()
            }
        }
    }
    /// Kept while the reader is on other pages, for as long as the App runs.
    @Published fileprivate(set) var selectedRecentSection: WorkbenchRecentSection = .videos {
        didSet {
            if selectedRecentSection != oldValue {
                noteRoutePropertyChanged()
            }
        }
    }
    /// Kept the same way as the Recent tab.
    @Published fileprivate(set) var selectedFileSection: WorkbenchFileSection = .index {
        didSet {
            if selectedFileSection != oldValue {
                noteRoutePropertyChanged()
            }
        }
    }
    @Published fileprivate(set) var selectedFileRootPath: String? {
        didSet {
            if selectedFileRootPath != oldValue {
                noteRoutePropertyChanged()
            }
        }
    }
    @Published fileprivate(set) var selectedFileFolderPath: String? {
        didSet {
            if selectedFileFolderPath != oldValue {
                noteRoutePropertyChanged()
            }
        }
    }
    /// Browser-style history of the pages shown since launch. It lives only
    /// as long as the App runs; the launch page is its first entry.
    @Published fileprivate(set) var history: [WorkbenchRoute]
    @Published fileprivate(set) var historyIndex: Int
    /// Holds a Level 1 Workbench surface after the last folder is removed so
    /// the active page stays frozen until a refresh action or page/tab switch.
    @Published private(set) var heldNoFolderSurface: WorkbenchNoFolderHoldSurface?
    /// Holds the active Workbench route during folder mutations so Level 2
    /// routes do not flip to unknown until the user navigates away.
    @Published var heldWorkbenchRoute: WorkbenchRoute?
    var onHeldNoFolderSurfaceInvalidated: (() -> Void)?
    var onRecentSectionChanged: (() -> Void)?

    private func noteRoutePropertyChanged() {
        PointerHoverScrollState.shared.refreshHoverAfterInterfaceChange(for: .main)
    }

    init(panelMode: WorkbenchPanelMode) {
        let route = WorkbenchRoute.firstLevel(of: panelMode)
        self.panelMode = route.panelMode
        history = [route]
        historyIndex = 0
    }

    var currentRoute: WorkbenchRoute {
        history[historyIndex]
    }

    var canGoBack: Bool {
        historyIndex > 0
    }

    var canGoForward: Bool {
        historyIndex < history.count - 1
    }

    fileprivate func resetInitialRoute(to target: WorkbenchRoute) {
        history = [target]
        historyIndex = 0
        show(target)
    }

    func holdNoFolderSurface(_ surface: WorkbenchNoFolderHoldSurface?) {
        heldNoFolderSurface = surface
    }

    func clearHeldNoFolderSurface() {
        if heldNoFolderSurface != nil {
            heldNoFolderSurface = nil
        }
    }

    fileprivate func currentNoFolderHoldSurface(for route: WorkbenchRoute) -> WorkbenchNoFolderHoldSurface? {
        switch route {
        case .search:
            return .search
        case .recent:
            return .recent(selectedRecentSection)
        case .library:
            return .libraryRoot
        case .excerpt:
            return .excerptOverview
        case .libraryFolder, .file, .fileFolder, .fileFiles, .excerptList:
            return nil
        }
    }

    fileprivate func show(_ route: WorkbenchRoute) {
        if let held = heldWorkbenchRoute, held != route {
            heldWorkbenchRoute = nil
        }
        let shouldInvalidateHeldSurface = heldNoFolderSurface != nil
            && heldNoFolderSurface != currentNoFolderHoldSurface(for: route)
        panelMode = route.panelMode
        if case .libraryFolder(let folderPath) = route {
            selectedLibraryFolderPath = folderPath
        } else {
            selectedLibraryFolderPath = nil
        }
        if case .excerptList(let id) = route {
            selectedExcerptListID = id
        } else {
            selectedExcerptListID = nil
        }
        switch route {
        case .file:
            selectedFileRootPath = nil
            selectedFileFolderPath = nil
        case .fileFolder(let rootPath):
            selectedFileRootPath = rootPath
            selectedFileFolderPath = nil
        case .fileFiles(let rootPath, let folderPath):
            selectedFileRootPath = rootPath
            selectedFileFolderPath = folderPath
        default:
            selectedFileRootPath = nil
            selectedFileFolderPath = nil
        }
        if shouldInvalidateHeldSurface {
            heldNoFolderSurface = nil
            onHeldNoFolderSurfaceInvalidated?()
        }
    }

    func isHeld(_ route: WorkbenchRoute) -> Bool {
        heldWorkbenchRoute == route
    }
}

struct DiscreteSizeTransition: Equatable {
    enum Kind: String, Equatable {
        case sidebarToggle = "sidebar_toggle"
        case windowZoom = "window_zoom"
        case fullscreen = "fullscreen"

        var isWindowGeometryDriven: Bool { self != .sidebarToggle }
    }

    enum Region: Equatable {
        case workbenchMediaCardGrid, playbackOverlayMediaCardGrid, commandPanelContent
    }

    struct RegionEndpoints: Equatable {
        let startWidth, endWidth: CGFloat
        let startMaxColumns, endMaxColumns: Int
        var hasEqualWidth: Bool { abs(endWidth - startWidth) <= 0.5 }
        var hasEqualEndpoints: Bool { hasEqualWidth && startMaxColumns == endMaxColumns }
    }

    static let sidebarToggleDuration: TimeInterval = WorkbenchControlMetrics.redesignSidebarMotionDuration
    static let fullscreenTimingFunctionName: CAMediaTimingFunctionName = .easeInEaseOut

    let kind: Kind
    let startWindowSize, endWindowSize: CGSize
    let startCompactWindow, endCompactWindow: Bool
    let startSidebarVisible, endSidebarVisible: Bool

    var startWindowWidth: CGFloat { startWindowSize.width }
    var endWindowWidth: CGFloat { endWindowSize.width }
    var startDockedSidebarVisible: Bool { !startCompactWindow && startSidebarVisible }
    var endDockedSidebarVisible: Bool { !endCompactWindow && endSidebarVisible }

    func regionEndpoints(for region: Region) -> RegionEndpoints {
        let start = Self.regionMetrics(windowWidth: startWindowWidth, dockedSidebar: startDockedSidebarVisible, region: region)
        let end = Self.regionMetrics(windowWidth: endWindowWidth, dockedSidebar: endDockedSidebarVisible, region: region)
        return RegionEndpoints(startWidth: start.width, endWidth: end.width, startMaxColumns: start.maxColumns, endMaxColumns: end.maxColumns)
    }

    private static func regionMetrics(windowWidth: CGFloat, dockedSidebar: Bool, region: Region) -> (width: CGFloat, maxColumns: Int) {
        let withoutSidebar = WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithoutSidebar
        let withSidebar = WorkbenchControlMetrics.redesignLibraryRecentGridMaxColumnsWithSidebar
        switch region {
        case .workbenchMediaCardGrid:
            return (LibraryMediaCardGridLayout.containerWidth(windowWidth: windowWidth, surface: .workbench, isWorkbenchDockedSidebarVisible: dockedSidebar), dockedSidebar ? withSidebar : withoutSidebar)
        case .playbackOverlayMediaCardGrid:
            return (LibraryMediaCardGridLayout.containerWidth(windowWidth: windowWidth, surface: .playbackOverlay, isWorkbenchDockedSidebarVisible: false), withoutSidebar)
        case .commandPanelContent:
            return (LibraryMediaCardGridLayout.containerWidth(windowWidth: windowWidth, surface: .commandPanel, isWorkbenchDockedSidebarVisible: false), withoutSidebar)
        }
    }

    func progress(for windowSize: CGSize) -> CGFloat {
        let dw = endWindowSize.width - startWindowSize.width
        let dh = endWindowSize.height - startWindowSize.height
        if abs(dw) >= abs(dh) {
            guard abs(dw) > 0.5 else { return 1 }
            return min(max((windowSize.width - startWindowSize.width) / dw, 0), 1)
        }
        guard abs(dh) > 0.5 else { return 1 }
        return min(max((windowSize.height - startWindowSize.height) / dh, 0), 1)
    }

    private func fraction(from start: Bool, to end: Bool, for windowSize: CGSize) -> CGFloat {
        let s: CGFloat = start ? 1 : 0, e: CGFloat = end ? 1 : 0
        guard s != e else { return e }
        let dw = endWindowSize.width - startWindowSize.width
        let p = abs(dw) > 0.5 ? min(max((windowSize.width - startWindowSize.width) / dw, 0), 1) : progress(for: windowSize)
        return s + (e - s) * p
    }

    func sidebarOpenFraction(for windowSize: CGSize) -> CGFloat {
        fraction(from: startSidebarVisible, to: endSidebarVisible, for: windowSize)
    }

    func dockedSidebarFraction(for windowSize: CGSize) -> CGFloat {
        fraction(from: startDockedSidebarVisible, to: endDockedSidebarVisible, for: windowSize)
    }
}

@MainActor
struct WindowSizeTransitionState {
    private(set) var isTransitioning = false
    private(set) var discreteTransition: DiscreteSizeTransition?
    private var completionTask: Task<Void, Never>?
    private var completionHandler: (@MainActor () -> Void)?

    @discardableResult
    mutating func begin(
        _ transition: DiscreteSizeTransition,
        allowsReplaceFullscreen: Bool = false,
        onCompleted: (@MainActor () -> Void)? = nil
    ) -> Bool {
        if isTransitioning, !(allowsReplaceFullscreen && discreteTransition?.kind != .fullscreen) {
            return false
        }
        completionTask?.cancel()
        completionTask = nil
        completionHandler = onCompleted
        isTransitioning = true
        discreteTransition = transition
        return true
    }

    mutating func scheduleCompletion(after duration: TimeInterval, onComplete: @escaping @MainActor () -> Void) {
        let duration = max(0, duration)
        guard duration > 0 else { return }
        completionTask?.cancel()
        completionTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run { onComplete() }
        }
    }

    mutating func end() -> (didEnd: Bool, onComplete: (@MainActor () -> Void)?) {
        completionTask?.cancel()
        completionTask = nil
        let hadChange = isTransitioning || discreteTransition != nil
        discreteTransition = nil
        let onComplete = completionHandler
        completionHandler = nil
        guard hadChange else { return (false, nil) }
        isTransitioning = false
        return (true, onComplete)
    }
}

@MainActor
final class WorkbenchSidebarMotionState: NSObject, ObservableObject {
    @Published private(set) var openFraction: CGFloat
    @Published private(set) var dockedFraction: CGFloat
    private(set) var animationGeneration: UInt64 = 0

    private var startOpenFraction: CGFloat = 0
    private var startDockedFraction: CGFloat = 0
    private var targetOpenFraction: CGFloat = 0
    private var targetDockedFraction: CGFloat = 0
    private var duration: TimeInterval = 0
    private var startTimestamp: CFTimeInterval?
    private var displayLink: AnyObject?
    private var completion: (@MainActor () -> Void)?

    init(openFraction: CGFloat, dockedFraction: CGFloat) {
        self.openFraction = openFraction
        self.dockedFraction = dockedFraction
        self.targetOpenFraction = openFraction
        self.targetDockedFraction = dockedFraction
        super.init()
    }

    static func interpolatedFractions(
        startOpen: CGFloat,
        startDocked: CGFloat,
        targetOpen: CGFloat,
        targetDocked: CGFloat,
        elapsed: TimeInterval,
        duration: TimeInterval
    ) -> (open: CGFloat, docked: CGFloat, isFinished: Bool) {
        guard duration > 0.001 else { return (targetOpen, targetDocked, true) }
        let rawT = max(0, elapsed) / duration
        guard rawT < 1.0 else { return (targetOpen, targetDocked, true) }
        let progress = CGFloat(UnitBezier.easeInEaseOut.value(at: rawT))
        return (
            startOpen + (targetOpen - startOpen) * progress,
            startDocked + (targetDocked - startDocked) * progress,
            false
        )
    }

    func snap(open: CGFloat, docked: CGFloat) {
        animationGeneration &+= 1
        invalidateDriver()
        completion = nil
        startTimestamp = nil
        targetOpenFraction = open
        targetDockedFraction = docked
        applyFractions(open, docked)
    }

    @discardableResult
    func beginAnimation(
        toOpen: CGFloat,
        toDocked: CGFloat,
        duration: TimeInterval,
        completion: (@MainActor () -> Void)? = nil
    ) -> Bool {
        let clampedDuration = max(0, duration)
        guard clampedDuration > 0.001, abs(toOpen - openFraction) > 0.0001 || abs(toDocked - dockedFraction) > 0.0001 else {
            snap(open: toOpen, docked: toDocked)
            completion?()
            return false
        }
        animationGeneration &+= 1
        invalidateDriver()
        startOpenFraction = openFraction
        startDockedFraction = dockedFraction
        targetOpenFraction = toOpen
        targetDockedFraction = toDocked
        self.duration = clampedDuration
        startTimestamp = nil
        self.completion = completion
        return true
    }

    func animate(
        toOpen: CGFloat,
        toDocked: CGFloat,
        duration: TimeInterval,
        window: NSWindow?,
        completion: (@MainActor () -> Void)? = nil
    ) {
        guard let window, #available(macOS 14.0, *) else {
            snap(open: toOpen, docked: toDocked)
            completion?()
            return
        }
        guard beginAnimation(toOpen: toOpen, toDocked: toDocked, duration: duration, completion: completion) else { return }
        let link = window.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func advanceFrame(elapsed: TimeInterval) {
        let result = Self.interpolatedFractions(
            startOpen: startOpenFraction, startDocked: startDockedFraction,
            targetOpen: targetOpenFraction, targetDocked: targetDockedFraction,
            elapsed: elapsed, duration: duration
        )
        guard result.isFinished else { applyFractions(result.open, result.docked); return }
        let (generation, targetOpen, targetDocked, finish) = (animationGeneration, targetOpenFraction, targetDockedFraction, completion)
        invalidateDriver()
        startTimestamp = nil
        completion = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, self.animationGeneration == generation else { return }
            self.applyFractions(targetOpen, targetDocked)
            finish?()
        }
    }

    @available(macOS 14.0, *)
    @objc private func handleDisplayLink(_ sender: AnyObject) {
        guard displayLink != nil, let link = sender as? CADisplayLink else { invalidateDriver(); return }
        let base = startTimestamp ?? link.timestamp
        startTimestamp = base
        advanceFrame(elapsed: link.targetTimestamp - base)
    }

    private func applyFractions(_ open: CGFloat, _ docked: CGFloat) {
        if abs(openFraction - open) > 0.0001 { openFraction = open }
        if abs(dockedFraction - docked) > 0.0001 { dockedFraction = docked }
    }

    private func invalidateDriver() {
        if #available(macOS 14.0, *), let link = displayLink as? CADisplayLink { link.invalidate() }
        displayLink = nil
    }
}

@MainActor
final class WorkbenchLayoutState: ObservableObject {
    private static let panelModeKey = "workbenchPanelMode"
    private static let isSidebarVisibleKey = "workbenchSidebarVisible"

    @Published var isSidebarVisible: Bool {
        didSet {
            if isSidebarVisible != oldValue {
                TooltipCenter.shared.hideImmediately(for: .main)
                if !PointerHoverScrollState.shared.activeDiscreteTransitionSurfaces.contains(.main) {
                    PointerHoverScrollState.shared.recalculateHoverAfterInterfaceChange(for: .main)
                }
            }
        }
    }
    @Published var isCompactWindow = false
    private var transitionState = WindowSizeTransitionState()
    var isVideoSizeTransitionInProgress: Bool { transitionState.isTransitioning }
    var discreteSizeTransition: DiscreteSizeTransition? { transitionState.discreteTransition }
    @Published var isAppFullscreen = false
    /// Whether the Settings window is open, so the topbar's Settings button can
    /// stay lit for as long as it is. It follows the window's open and closed
    /// edges, not its visibility, so minimising to the Dock keeps the button lit.
    @Published var isSettingsWindowOpen = false
    let route: WorkbenchRouteState
    let sidebarMotion: WorkbenchSidebarMotionState

    private let userDefaults: UserDefaults
    private var lastWorkbenchCompactWindow: Bool?

    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
        userDefaults.register(defaults: [
            Self.isSidebarVisibleKey: true
        ])
        if let rawSavedMode = userDefaults.string(forKey: Self.panelModeKey) {
            // A mode this build no longer has, such as the retired `library`,
            // opens on Search.
            let savedMode = WorkbenchPanelMode(rawValue: rawSavedMode) ?? .search
            route = WorkbenchRouteState(panelMode: savedMode)
        } else {
            route = WorkbenchRouteState(panelMode: .file)
            userDefaults.set(WorkbenchPanelMode.file.rawValue, forKey: Self.panelModeKey)
        }
        let initialSidebarVisible = userDefaults.object(forKey: Self.isSidebarVisibleKey) as? Bool ?? true
        isSidebarVisible = initialSidebarVisible
        let initialFraction: CGFloat = initialSidebarVisible ? 1 : 0
        sidebarMotion = WorkbenchSidebarMotionState(openFraction: initialFraction, dockedFraction: initialFraction)
    }

    func resetInitialRouteToFile() {
        route.resetInitialRoute(to: .file)
        userDefaults.set(WorkbenchPanelMode.file.rawValue, forKey: Self.panelModeKey)
    }

    var panelMode: WorkbenchPanelMode {
        route.panelMode
    }

    var currentRoute: WorkbenchRoute {
        route.currentRoute
    }

    var isSearchFocused: Bool {
        get { route.isSearchFocused }
        set { route.isSearchFocused = newValue }
    }

    var selectedLibraryFolderPath: String? {
        route.selectedLibraryFolderPath
    }

    var selectedExcerptListID: Int64? {
        route.selectedExcerptListID
    }

    var selectedRecentSection: WorkbenchRecentSection {
        route.selectedRecentSection
    }

    var selectedFileSection: WorkbenchFileSection {
        route.selectedFileSection
    }

    var selectedFileRootPath: String? {
        route.selectedFileRootPath
    }

    var selectedFileFolderPath: String? {
        route.selectedFileFolderPath
    }

    /// Shows a page as one new step of the history, dropping whatever could
    /// have been reached with Forward. Showing the page already shown is not
    /// a step.
    func navigate(to target: WorkbenchRoute) {
        guard route.currentRoute != target else {
            return
        }

        route.show(target)
        route.history.removeSubrange((route.historyIndex + 1)...)
        route.history.append(target)
        route.historyIndex += 1
        userDefaults.set(target.panelMode.rawValue, forKey: Self.panelModeKey)
    }

    func rewriteFolderPaths(_ steps: [LibraryRenameStep]) {
        guard !steps.isEmpty else {
            return
        }
        let rewrittenHeld = route.heldWorkbenchRoute?.rewritingFolderPaths(steps)
        if rewrittenHeld != route.heldWorkbenchRoute {
            route.heldWorkbenchRoute = rewrittenHeld
        }
        let rewrittenHistory = route.history.map { $0.rewritingFolderPaths(steps) }
        guard rewrittenHistory != route.history else {
            return
        }
        route.history = rewrittenHistory
        route.show(route.currentRoute)
    }

    func goBack() {
        guard route.canGoBack else {
            return
        }

        route.historyIndex -= 1
        showCurrentHistoryEntry()
    }

    func goForward() {
        guard route.canGoForward else {
            return
        }

        route.historyIndex += 1
        showCurrentHistoryEntry()
    }

    private func showCurrentHistoryEntry() {
        let target = route.currentRoute
        route.show(target)
        userDefaults.set(target.panelMode.rawValue, forKey: Self.panelModeKey)
    }

    func toggleSidebarVisibility() {
        setSidebarVisible(!isSidebarVisible)
    }

    func setSidebarVisible(_ isVisible: Bool) {
        guard isSidebarVisible != isVisible else {
            return
        }

        isSidebarVisible = isVisible
        userDefaults.set(isVisible, forKey: Self.isSidebarVisibleKey)
        let steady = steadySidebarFractions
        sidebarMotion.snap(open: steady.open, docked: steady.docked)
    }

    private var steadySidebarFractions: (open: CGFloat, docked: CGFloat) {
        (isSidebarVisible ? 1 : 0, (!isCompactWindow && isSidebarVisible) ? 1 : 0)
    }

    @discardableResult
    func collapseSidebarForCompactWindowIfNeeded(
        isCompactWindow: Bool
    ) -> Bool {
        guard isCompactWindow, isSidebarVisible else {
            return false
        }

        setSidebarVisible(false)
        return true
    }

    func selectRecentSection(_ section: WorkbenchRecentSection) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let previousSection = route.selectedRecentSection
        if previousSection != section {
            DebugInteractionLatencyProbe.beginNavigation(
                domain: "workbench",
                from: previousSection == .videos ? "recent_videos" : "recent_excerpts",
                to: section == .videos ? "recent_videos" : "recent_excerpts",
                trigger: "recent_tab_select",
                startedAt: startedAt
            )
        }
        route.selectedRecentSection = section
        if previousSection != section {
            if route.heldNoFolderSurface != nil {
                route.clearHeldNoFolderSurface()
                route.onHeldNoFolderSurfaceInvalidated?()
            }
            route.onRecentSectionChanged?()
            DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "workbench")
        }
    }

    func selectFileSection(_ section: WorkbenchFileSection) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let previousSection = route.selectedFileSection
        let fromLabel = route.currentRoute.diagnosticLabel(
            recentSection: route.selectedRecentSection,
            fileSection: previousSection
        )
        route.selectedFileSection = section
        if previousSection != section {
            let toLabel = route.currentRoute.diagnosticLabel(
                recentSection: route.selectedRecentSection,
                fileSection: section
            )
            DebugInteractionLatencyProbe.completeImmediateNavigation(
                domain: "workbench",
                from: fromLabel,
                to: toLabel,
                trigger: "file_tab_select",
                startedAt: startedAt
            )
        }
    }

    @discardableResult
    func syncCompactWindow(
        width: CGFloat,
        collapsesSidebar: Bool,
        animatingSidebarIn window: NSWindow? = nil
    ) -> Bool {
        guard width > 0 else { return false }
        let nextCompact = AppShellLayout.isCompactWindow(width: width)
        let compactChanged = isCompactWindow != nextCompact
        if compactChanged { isCompactWindow = nextCompact }
        guard collapsesSidebar else {
            if compactChanged {
                let steady = steadySidebarFractions
                sidebarMotion.snap(open: steady.open, docked: steady.docked)
            }
            return false
        }
        let enteredCompact = (lastWorkbenchCompactWindow != true) && nextCompact
        lastWorkbenchCompactWindow = nextCompact
        let shouldCollapse = enteredCompact && isSidebarVisible
        if shouldCollapse {
            isSidebarVisible = false
            userDefaults.set(false, forKey: Self.isSidebarVisibleKey)
        }
        if shouldCollapse || compactChanged {
            let steady = steadySidebarFractions
            if let window {
                sidebarMotion.animate(
                    toOpen: steady.open,
                    toDocked: steady.docked,
                    duration: DiscreteSizeTransition.sidebarToggleDuration,
                    window: window
                )
            } else {
                sidebarMotion.snap(open: steady.open, docked: steady.docked)
            }
        }
        return shouldCollapse
    }

    @discardableResult
    func beginDiscreteZoomTransition(
        kind: DiscreteSizeTransition.Kind = .windowZoom,
        startWindowSize: CGSize,
        endWindowSize: CGSize,
        hidesWorkbenchChrome: Bool
    ) -> Bool {
        let startCompact = AppShellLayout.isCompactWindow(width: startWindowSize.width)
        let endCompact = AppShellLayout.isCompactWindow(width: endWindowSize.width)
        let endSidebarVisible = (!hidesWorkbenchChrome && !startCompact && endCompact && isSidebarVisible)
            ? false
            : isSidebarVisible
        let began = transitionState.begin(
            DiscreteSizeTransition(
                kind: kind,
                startWindowSize: startWindowSize,
                endWindowSize: endWindowSize,
                startCompactWindow: startCompact,
                endCompactWindow: endCompact,
                startSidebarVisible: isSidebarVisible,
                endSidebarVisible: endSidebarVisible
            ),
            allowsReplaceFullscreen: kind == .fullscreen
        )
        if began {
            PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(true, for: .main)
            objectWillChange.send()
            let steady = steadySidebarFractions
            sidebarMotion.snap(open: steady.open, docked: steady.docked)
        }
        return began
    }

    func endDiscreteZoomTransition(finalWindowWidth: CGFloat, hidesWorkbenchChrome: Bool) {
        var onComplete: (@MainActor () -> Void)?
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            onComplete = finishTransitionInCurrentTransaction()
            if !hidesWorkbenchChrome { _ = syncCompactWindow(width: finalWindowWidth, collapsesSidebar: true) }
        }
        onComplete?()
    }

    @discardableResult
    func beginDiscreteSidebarToggleTransition(
        windowSize: CGSize,
        duration: TimeInterval = DiscreteSizeTransition.sidebarToggleDuration,
        nsWindow: NSWindow? = nil,
        onCompleted: (@MainActor () -> Void)? = nil
    ) -> Bool {
        guard !transitionState.isTransitioning else { return false }
        let compact = windowSize.width > 0 ? AppShellLayout.isCompactWindow(width: windowSize.width) : isCompactWindow
        let previousSidebarVisible = isSidebarVisible
        let nextSidebarVisible = !previousSidebarVisible
        let transition = DiscreteSizeTransition(
            kind: .sidebarToggle,
            startWindowSize: windowSize,
            endWindowSize: windowSize,
            startCompactWindow: compact,
            endCompactWindow: compact,
            startSidebarVisible: previousSidebarVisible,
            endSidebarVisible: nextSidebarVisible
        )
        guard transitionState.begin(transition, onCompleted: onCompleted) else { return false }
        PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(true, for: .main)
        if isCompactWindow != compact { isCompactWindow = compact }
        lastWorkbenchCompactWindow = compact
        isSidebarVisible = nextSidebarVisible
        userDefaults.set(nextSidebarVisible, forKey: Self.isSidebarVisibleKey)
        let steady = steadySidebarFractions
        if let nsWindow {
            sidebarMotion.animate(
                toOpen: steady.open,
                toDocked: steady.docked,
                duration: duration,
                window: nsWindow
            ) { [weak self] in
                self?.endVideoSizeTransition()
            }
        } else {
            sidebarMotion.snap(open: steady.open, docked: steady.docked)
            if duration > 0 {
                transitionState.scheduleCompletion(after: duration) { [weak self] in
                    self?.endVideoSizeTransition()
                }
            } else {
                endVideoSizeTransition()
            }
        }
        return true
    }

    func cancelSidebarMotionIfNeeded() {
        if transitionState.discreteTransition?.kind == .sidebarToggle {
            endVideoSizeTransition()
            return
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            let steady = steadySidebarFractions
            sidebarMotion.snap(open: steady.open, docked: steady.docked)
        }
    }

    func endVideoSizeTransition() {
        var onComplete: (@MainActor () -> Void)?
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            onComplete = finishTransitionInCurrentTransaction()
        }
        onComplete?()
    }

    private func finishTransitionInCurrentTransaction() -> (@MainActor () -> Void)? {
        let result = transitionState.end()
        if result.didEnd {
            PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(false, for: .main)
            objectWillChange.send()
        }
        let steady = steadySidebarFractions
        sidebarMotion.snap(open: steady.open, docked: steady.docked)
        return result.onComplete
    }

    func clearSearchFocus() {
        if route.isSearchFocused { route.isSearchFocused = false }
    }
}
