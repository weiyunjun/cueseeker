import AppKit
import Foundation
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
    private(set) var transitionRevision: UInt64 = 0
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
        transitionRevision = PointerHoverScrollState.shared.beginWorkbenchTransitionSuppression()
        AppPointerShape.reevaluateAfterInterfaceChange()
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
    enum Kind: Equatable { case windowZoom, sidebarToggle }
    let kind: Kind
    let startWindowSize, endWindowSize: CGSize
    let startCompactWindow, endCompactWindow: Bool
    let startSidebarVisible, endSidebarVisible: Bool

    var startWindowWidth: CGFloat { startWindowSize.width }
    var endWindowWidth: CGFloat { endWindowSize.width }
    var startDockedSidebarVisible: Bool { !startCompactWindow && startSidebarVisible }
    var endDockedSidebarVisible: Bool { !endCompactWindow && endSidebarVisible }

    var workbenchPageEndContentWidth: CGFloat {
        let viewport = max(0, endWindowWidth - (endDockedSidebarVisible ? AppShellLayout.sidebarWidth : 0))
        let pageWidth = max(viewport, AppShellLayout.pageContentMinimumWidth)
        return max(0, pageWidth - WorkbenchControlMetrics.redesignWorkbenchPageHorizontalPadding - WorkbenchControlMetrics.redesignWorkbenchPageTrailingPadding)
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

    func sidebarOpenFraction(for windowSize: CGSize) -> CGFloat {
        let s: CGFloat = startSidebarVisible ? 1 : 0, e: CGFloat = endSidebarVisible ? 1 : 0
        return s + (e - s) * progress(for: windowSize)
    }

    func dockedSidebarFraction(for windowSize: CGSize) -> CGFloat {
        let s: CGFloat = startDockedSidebarVisible ? 1 : 0, e: CGFloat = endDockedSidebarVisible ? 1 : 0
        return s + (e - s) * progress(for: windowSize)
    }
}

enum WindowTilingEndpointMatcher {
    static func tiledWindowMargin(
        windowManagerDefaults: UserDefaults? = UserDefaults(suiteName: "com.apple.WindowManager")
    ) -> CGFloat {
        ((windowManagerDefaults?.object(forKey: "EnableTiledWindowMargins") as? Bool) ?? true) ? 8 : 0
    }

    static func tiledCandidateSizes(visibleFrame: CGRect, minSize: CGSize, margin: CGFloat) -> [CGSize] {
        let fullW = max(minSize.width, visibleFrame.width - margin * 2)
        let halfW = max(minSize.width, floor((visibleFrame.width - margin * 3) / 2))
        let fullH = max(minSize.height, visibleFrame.height - margin * 2)
        let halfH = max(minSize.height, floor((visibleFrame.height - margin * 3) / 2))
        return [
            CGSize(width: fullW, height: fullH), CGSize(width: halfW, height: fullH),
            CGSize(width: fullW, height: halfH), CGSize(width: halfW, height: halfH),
        ]
    }

    static func isTiledSize(_ size: CGSize, visibleFrame: CGRect, minSize: CGSize, margin: CGFloat, tolerance: CGFloat = 6) -> Bool {
        tiledCandidateSizes(visibleFrame: visibleFrame, minSize: minSize, margin: margin)
            .contains { abs($0.width - size.width) <= tolerance && abs($0.height - size.height) <= tolerance }
    }

    static func isAtTarget(_ current: CGSize, start: CGSize? = nil, target: CGSize, tolerance: CGFloat = 2.5) -> Bool {
        guard let start else {
            return abs(current.width - target.width) <= tolerance && abs(current.height - target.height) <= tolerance
        }
        let dw = abs(target.width - start.width), dh = abs(target.height - start.height)
        if dw >= dh, dw > 0.5 { return abs(current.width - target.width) <= tolerance }
        if dh > 0.5 { return abs(current.height - target.height) <= tolerance }
        return abs(current.width - target.width) <= tolerance && abs(current.height - target.height) <= tolerance
    }

    static func matchEndpoint(
        startSize: CGSize,
        startFrame: CGRect? = nil,
        currentFrame: CGRect,
        visibleFrame: CGRect,
        minSize: CGSize,
        margin: CGFloat,
        untiledSizes: [CGSize] = [],
        isTitlebarDragRestore: Bool = false
    ) -> CGSize? {
        let currentSize = currentFrame.size
        let stepDx = currentSize.width - startSize.width, stepDy = currentSize.height - startSize.height
        guard abs(stepDx) >= 1.5 || abs(stepDy) >= 1.5 else { return nil }

        let tiled = tiledCandidateSizes(visibleFrame: visibleFrame, minSize: minSize, margin: margin)
        let fullW = tiled[0].width, halfW = tiled[1].width, fullH = tiled[0].height, halfH = tiled[2].height
        var untiled: [CGSize] = []
        for raw in untiledSizes where raw.width > 0 && raw.height > 0 {
            let clamped = CGSize(width: max(minSize.width, raw.width), height: max(minSize.height, raw.height))
            if !untiled.contains(where: { isAtTarget($0, target: clamped) }) { untiled.append(clamped) }
        }
        guard !(tiled + untiled).contains(where: {
            (abs($0.width - startSize.width) > 4 || abs($0.height - startSize.height) > 4) && isAtTarget(currentSize, target: $0)
        }) else { return nil }

        if isTitlebarDragRestore {
            return untiled.first { u in
                guard abs(u.width - startSize.width) > 4 || abs(u.height - startSize.height) > 4 else { return false }
                return abs(stepDx) >= 1.5
                    ? (u.width - startSize.width) * stepDx > 0 && abs(u.width - startSize.width) > abs(stepDx) + 1.5
                    : (u.height - startSize.height) * stepDy > 0 && abs(u.height - startSize.height) > abs(stepDy) + 1.5
            }
        }

        let leftEdge = visibleFrame.minX + margin, rightEdge = visibleFrame.maxX - margin
        let isLeftPinned = abs(currentFrame.minX - leftEdge) <= 8
        let isRightPinned = abs(currentFrame.maxX - rightEdge) <= 8
        let ref = startFrame ?? CGRect(origin: currentFrame.origin, size: startSize)
        let minDeltaX = max(4, abs(stepDx) + 1.5)

        if abs(stepDx) >= 1.5 {
            let untiledInDir = untiled.first { u in
                !isTiledSize(u, visibleFrame: visibleFrame, minSize: minSize, margin: margin)
                    && (u.width - startSize.width) * stepDx > 0 && abs(u.width - startSize.width) > minDeltaX
            }
            if stepDx < 0 {
                let startedFillPinned = startFrame == nil
                    ? abs(startSize.width - fullW) <= 6
                    : (abs(ref.minX - leftEdge) <= 12 && abs(ref.maxX - rightEdge) <= 12)
                if startedFillPinned, !isLeftPinned, !isRightPinned, let untiledInDir { return untiledInDir }
                if halfW < startSize.width - minDeltaX {
                    let useHalfH = halfH < fullH - 4 && stepDy < -1.5 && startSize.height > halfH + 4
                        && abs(currentFrame.minY - (visibleFrame.minY + margin)) > 12
                        && abs(currentFrame.maxY - (visibleFrame.maxY - margin)) > 12
                    return CGSize(width: halfW, height: useHalfH ? halfH : fullH)
                }
                return (!isLeftPinned && !isRightPinned) ? untiledInDir : nil
            } else {
                let startedHalfPinned = abs(startSize.width - halfW) <= 6
                    && (startFrame == nil || abs(ref.minX - leftEdge) <= 12 || abs(ref.maxX - rightEdge) <= 12)
                if startedHalfPinned, !isLeftPinned, !isRightPinned, let untiledInDir { return untiledInDir }
                if halfW > startSize.width + minDeltaX {
                    let dMinX = currentFrame.minX - ref.minX, dMaxX = currentFrame.maxX - ref.maxX
                    let expandsBothSides = (dMinX < -0.5 || isLeftPinned) && (dMaxX > 0.5 || isRightPinned)
                    let snapsFull = expandsBothSides
                        && (abs(ref.minX - leftEdge) <= 12 || dMaxX > max(12, abs(dMinX) * 3))
                    if !snapsFull { return CGSize(width: halfW, height: fullH) }
                }
                return fullW > startSize.width + minDeltaX ? CGSize(width: fullW, height: fullH) : untiledInDir
            }
        }

        let minDeltaY = max(4, abs(stepDy) + 1.5)
        let matchesHeight: (CGSize) -> Bool = {
            abs($0.width - startSize.width) <= 6
                && ($0.height - startSize.height) * stepDy > 0
                && abs($0.height - startSize.height) > minDeltaY
        }
        let primary = (isLeftPinned || isRightPinned) ? tiled : untiled
        let secondary = (isLeftPinned || isRightPinned) ? untiled : tiled
        return primary.first(where: matchesHeight) ?? secondary.first(where: matchesHeight)
    }
}

@MainActor
final class WorkbenchLayoutState: ObservableObject {
    private static let panelModeKey = "workbenchPanelMode"
    private static let isSidebarVisibleKey = "workbenchSidebarVisible"

    @Published var isSidebarVisible: Bool {
        didSet {
            if isSidebarVisible != oldValue {
                PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()
            }
        }
    }
    @Published var isCompactWindow = false
    @Published fileprivate(set) var isVideoSizeTransitionInProgress = false
    @Published fileprivate(set) var discreteSizeTransition: DiscreteSizeTransition?
    @Published var isAppFullscreen = false
    /// Whether the Settings window is open, so the topbar's Settings button can
    /// stay lit for as long as it is. It follows the window's open and closed
    /// edges, not its visibility, so minimising to the Dock keeps the button lit.
    @Published var isSettingsWindowOpen = false
    let route: WorkbenchRouteState

    private let userDefaults: UserDefaults
    private var videoSizeTransitionTask: Task<Void, Never>?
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
        isSidebarVisible = userDefaults.object(forKey: Self.isSidebarVisibleKey) as? Bool ?? true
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
        isSidebarVisible.toggle()
        userDefaults.set(isSidebarVisible, forKey: Self.isSidebarVisibleKey)
    }

    func setSidebarVisible(_ isVisible: Bool) {
        guard isSidebarVisible != isVisible else {
            return
        }

        isSidebarVisible = isVisible
        userDefaults.set(isVisible, forKey: Self.isSidebarVisibleKey)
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
    func syncCompactWindow(width: CGFloat, collapsesSidebar: Bool) -> Bool {
        guard width > 0 else { return false }
        let nextCompact = AppShellLayout.isCompactWindow(width: width)
        if isCompactWindow != nextCompact { isCompactWindow = nextCompact }
        guard collapsesSidebar else { return false }
        let enteredCompact = (lastWorkbenchCompactWindow != true) && nextCompact
        lastWorkbenchCompactWindow = nextCompact
        return enteredCompact ? collapseSidebarForCompactWindowIfNeeded(isCompactWindow: true) : false
    }

    @discardableResult
    func beginDiscreteZoomTransition(
        startWindowSize: CGSize, endWindowSize: CGSize, hidesWorkbenchChrome: Bool
    ) -> Bool {
        let startCompact = AppShellLayout.isCompactWindow(width: startWindowSize.width)
        let endCompact = AppShellLayout.isCompactWindow(width: endWindowSize.width)
        let collapsesSidebarAtEnd = !hidesWorkbenchChrome && !startCompact && endCompact && isSidebarVisible
        let endSidebarVisible = collapsesSidebarAtEnd ? false : isSidebarVisible
        guard beginVideoSizeTransition() else { return false }
        discreteSizeTransition = DiscreteSizeTransition(
            kind: .windowZoom,
            startWindowSize: startWindowSize,
            endWindowSize: endWindowSize,
            startCompactWindow: startCompact,
            endCompactWindow: endCompact,
            startSidebarVisible: isSidebarVisible,
            endSidebarVisible: endSidebarVisible
        )
        return true
    }

    func endDiscreteZoomTransition(finalWindowWidth: CGFloat, hidesWorkbenchChrome: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            endVideoSizeTransition()
            if !hidesWorkbenchChrome {
                _ = syncCompactWindow(width: finalWindowWidth, collapsesSidebar: true)
            }
        }
    }

    @discardableResult
    func beginDiscreteSidebarToggleTransition(
        windowSize: CGSize,
        duration: TimeInterval = AppShellLayout.sidePanelAnimationDuration
    ) -> Bool {
        let compact = windowSize.width > 0 ? AppShellLayout.isCompactWindow(width: windowSize.width) : isCompactWindow
        guard beginVideoSizeTransition() else { return false }
        if isCompactWindow != compact { isCompactWindow = compact }
        lastWorkbenchCompactWindow = compact
        discreteSizeTransition = DiscreteSizeTransition(
            kind: .sidebarToggle,
            startWindowSize: windowSize,
            endWindowSize: windowSize,
            startCompactWindow: compact,
            endCompactWindow: compact,
            startSidebarVisible: isSidebarVisible,
            endSidebarVisible: !isSidebarVisible
        )
        completeVideoSizeTransition(after: duration)
        return true
    }

    func beginVideoSizeTransition() -> Bool {
        guard !isVideoSizeTransitionInProgress else {
            return false
        }

        videoSizeTransitionTask?.cancel()
        videoSizeTransitionTask = nil
        isVideoSizeTransitionInProgress = true
        PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(true, for: .main)
        return true
    }

    func completeVideoSizeTransition(after duration: TimeInterval?) {
        let duration = max(0, duration ?? 0)
        guard duration > 0 else {
            endVideoSizeTransition()
            return
        }

        videoSizeTransitionTask?.cancel()
        videoSizeTransitionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else {
                return
            }

            await MainActor.run {
                self?.endVideoSizeTransition()
            }
        }
    }

    func endVideoSizeTransition() {
        videoSizeTransitionTask?.cancel()
        videoSizeTransitionTask = nil
        discreteSizeTransition = nil
        isVideoSizeTransitionInProgress = false
        PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(false, for: .main)
    }

    func clearSearchFocus() {
        guard route.isSearchFocused else {
            return
        }

        route.isSearchFocused = false
    }
}
