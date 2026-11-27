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
    enum Kind: String, Equatable {
        case sidebarToggle = "sidebar_toggle"
        case windowZoom = "window_zoom"
        case windowTiling = "window_tiling"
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
    static let tilingSettleSilenceNanoseconds: UInt64 = 200_000_000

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
    let surface: TooltipSurface
    private(set) var isTransitioning = false
    private(set) var discreteTransition: DiscreteSizeTransition?
    private var completionTask: Task<Void, Never>?
    private var completionHandler: (@MainActor () -> Void)?

    init(surface: TooltipSurface) { self.surface = surface }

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
        PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(true, for: surface)
        return true
    }

    mutating func scheduleCompletion(after duration: TimeInterval, onComplete: @escaping @MainActor () -> Void) {
        let duration = max(0, duration)
        guard duration > 0 else { end(); return }
        completionTask?.cancel()
        completionTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run { onComplete() }
        }
    }

    mutating func end() {
        completionTask?.cancel()
        completionTask = nil
        discreteTransition = nil
        let onComplete = completionHandler
        completionHandler = nil
        guard isTransitioning else { return }
        isTransitioning = false
        PointerHoverScrollState.shared.setDiscreteSizeTransitionActive(false, for: surface)
        onComplete?()
    }
}

enum WindowTilingEndpointMatcher {
    struct TiledMetrics: Equatable {
        let leftMargin, rightMargin, bottomMargin, topMargin: CGFloat
        let fullWidth, leftHalfWidth, rightHalfWidth: CGFloat
        let fullHeight, topHalfHeight, bottomHalfHeight: CGFloat
    }

    static func tiledWindowMargin(
        windowManagerDefaults: UserDefaults? = UserDefaults(suiteName: "com.apple.WindowManager")
    ) -> CGFloat {
        ((windowManagerDefaults?.object(forKey: "EnableTiledWindowMargins") as? Bool) ?? true) ? 8 : 0
    }

    static func tiledMetrics(
        visibleFrame: CGRect, screenFrame: CGRect? = nil, minSize: CGSize, margin: CGFloat
    ) -> TiledMetrics {
        let m = max(0, margin), bare = max(0, m - 1), halfGap = m / 2
        let leftMargin = (screenFrame.map { abs(visibleFrame.minX - $0.minX) <= 0.5 } == true) ? bare : m
        let rightMargin = (screenFrame.map { abs($0.maxX - visibleFrame.maxX) <= 0.5 } == true) ? bare : m
        let bottomMargin = (screenFrame.map { abs(visibleFrame.minY - $0.minY) <= 0.5 } == true) ? bare : m
        let topMargin = (screenFrame.map { abs($0.maxY - visibleFrame.maxY) <= 0.5 } == true) ? bare : m
        return TiledMetrics(
            leftMargin: leftMargin, rightMargin: rightMargin, bottomMargin: bottomMargin, topMargin: topMargin,
            fullWidth: max(minSize.width, visibleFrame.width - leftMargin - rightMargin),
            leftHalfWidth: max(minSize.width, floor(visibleFrame.width / 2 - leftMargin - halfGap)),
            rightHalfWidth: max(minSize.width, floor(visibleFrame.width / 2 - rightMargin - halfGap)),
            fullHeight: max(minSize.height, visibleFrame.height - topMargin - bottomMargin),
            topHalfHeight: max(minSize.height, floor(visibleFrame.height / 2 - topMargin - halfGap)),
            bottomHalfHeight: max(minSize.height, floor(visibleFrame.height / 2 - bottomMargin - halfGap))
        )
    }

    static func tiledCandidateSizes(
        visibleFrame: CGRect, screenFrame: CGRect? = nil, minSize: CGSize, margin: CGFloat
    ) -> [CGSize] {
        let m = tiledMetrics(visibleFrame: visibleFrame, screenFrame: screenFrame, minSize: minSize, margin: margin)
        var result: [CGSize] = []
        for h in [m.fullHeight, m.topHalfHeight, m.bottomHalfHeight] {
            for w in [m.fullWidth, m.leftHalfWidth, m.rightHalfWidth] {
                let size = CGSize(width: w, height: h)
                if !result.contains(size) { result.append(size) }
            }
        }
        return result
    }

    static func isTiledSize(
        _ size: CGSize, visibleFrame: CGRect, screenFrame: CGRect? = nil,
        minSize: CGSize, margin: CGFloat, tolerance: CGFloat = 6
    ) -> Bool {
        tiledCandidateSizes(visibleFrame: visibleFrame, screenFrame: screenFrame, minSize: minSize, margin: margin)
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
        startSize: CGSize, startFrame: CGRect? = nil, currentFrame: CGRect,
        visibleFrame: CGRect, screenFrame: CGRect? = nil,
        minSize: CGSize, margin: CGFloat,
        untiledSizes: [CGSize] = [], isTitlebarDragRestore: Bool = false
    ) -> CGSize? {
        let currentSize = currentFrame.size
        let stepDx = currentSize.width - startSize.width, stepDy = currentSize.height - startSize.height
        guard abs(stepDx) >= 1.5 || abs(stepDy) >= 1.5 else { return nil }

        let m = tiledMetrics(visibleFrame: visibleFrame, screenFrame: screenFrame, minSize: minSize, margin: margin)
        var untiled: [CGSize] = []
        for raw in untiledSizes where raw.width > 0 && raw.height > 0 {
            let clamped = CGSize(width: max(minSize.width, raw.width), height: max(minSize.height, raw.height))
            if !untiled.contains(where: { isAtTarget($0, target: clamped) }) { untiled.append(clamped) }
        }
        func validated(_ candidate: CGSize?) -> CGSize? {
            guard let candidate,
                  abs(candidate.width - startSize.width) > 4 || abs(candidate.height - startSize.height) > 4,
                  !isAtTarget(currentSize, start: startSize, target: candidate)
            else { return nil }
            return candidate
        }
        let matchesAxis: (CGFloat, CGFloat) -> Bool = { delta, step in
            abs(step) >= 1.5 && delta * step > 0 && abs(delta) > max(4, abs(step) + 1.5)
        }
        if isTitlebarDragRestore {
            return validated(untiled.first {
                matchesAxis($0.width - startSize.width, stepDx) || matchesAxis($0.height - startSize.height, stepDy)
            })
        }

        let leftEdge = visibleFrame.minX + m.leftMargin, rightEdge = visibleFrame.maxX - m.rightMargin
        let bottomEdge = visibleFrame.minY + m.bottomMargin, topEdge = visibleFrame.maxY - m.topMargin
        let isLeftPinned = abs(currentFrame.minX - leftEdge) <= 8
        let isRightPinned = abs(currentFrame.maxX - rightEdge) <= 8
        let ref = startFrame ?? CGRect(origin: currentFrame.origin, size: startSize)
        let nonTiledDirMatch = untiled.first { u in
            !isTiledSize(u, visibleFrame: visibleFrame, screenFrame: screenFrame, minSize: minSize, margin: margin)
                && (abs(stepDx) >= 1.5
                    ? matchesAxis(u.width - startSize.width, stepDx)
                    : (abs(u.width - startSize.width) <= 6 && matchesAxis(u.height - startSize.height, stepDy)))
        }
        let startedFill = abs(startSize.width - m.fullWidth) <= 6
            && (startFrame == nil || (abs(ref.minX - leftEdge) <= 12 && abs(ref.maxX - rightEdge) <= 12))
        let startedHalf = (abs(startSize.width - m.leftHalfWidth) <= 6 || abs(startSize.width - m.rightHalfWidth) <= 6)
            && (startFrame == nil || abs(ref.minX - leftEdge) <= 12 || abs(ref.maxX - rightEdge) <= 12)
        if (startedFill || startedHalf), !isLeftPinned, !isRightPinned, let nonTiledDirMatch {
            return validated(nonTiledDirMatch)
        }

        let isFullHeightPinned = abs(currentFrame.height - m.fullHeight) <= 1.5
            && abs(currentFrame.minY - bottomEdge) <= 4 && abs(currentFrame.maxY - topEdge) <= 4
        let xBands = [(leftEdge, m.fullWidth), (leftEdge, m.leftHalfWidth), (rightEdge - m.rightHalfWidth, m.rightHalfWidth)]
        let yBands = [(topEdge - m.fullHeight, m.fullHeight), (topEdge - m.topHalfHeight, m.topHalfHeight), (bottomEdge, m.bottomHalfHeight)]
        var best: (size: CGSize, residual: CGFloat)?
        for (minY, h) in yBands {
            if h < m.fullHeight - 4, isFullHeightPinned { continue }
            for (minX, w) in xBands {
                if abs(stepDx) >= 1.5 {
                    guard (w - startSize.width) * stepDx > 0, abs(w - startSize.width) > 4 else { continue }
                    if stepDx < 0 {
                        guard currentSize.width >= w - 2.5 else { continue }
                        if abs(w - m.fullWidth) <= 0.5 {
                            guard abs(currentFrame.minX - leftEdge) <= abs(ref.minX - leftEdge) + 1.5,
                                  abs(currentFrame.maxX - rightEdge) <= abs(ref.maxX - rightEdge) + 1.5
                            else { continue }
                        }
                    } else {
                        guard currentSize.width <= w + 2.5 else { continue }
                    }
                    if h < m.fullHeight - 4 {
                        let px = min(max((currentSize.width - startSize.width) / (w - startSize.width), 0), 1)
                        let expFullH = startSize.height + (m.fullHeight - startSize.height) * px
                        let expHalfH = startSize.height + (h - startSize.height) * px
                        guard abs(currentSize.height - expHalfH) + 0.5 < abs(currentSize.height - expFullH) else { continue }
                    }
                } else {
                    guard abs(w - startSize.width) <= 6, (h - startSize.height) * stepDy > 0, abs(h - startSize.height) > 4,
                          stepDy < 0 ? currentSize.height >= h - 2.5 : currentSize.height <= h + 2.5
                    else { continue }
                }
                let proj = frameProjectionResidual(from: ref, to: currentFrame, target: CGRect(x: minX, y: minY, width: w, height: h))
                guard proj.progress > 0 else { continue }
                if best == nil || proj.residual < best!.residual { best = (CGSize(width: w, height: h), proj.residual) }
            }
        }
        if let best { return validated(best.size) }
        return (!isLeftPinned && !isRightPinned) ? validated(nonTiledDirMatch) : nil
    }

    private static func frameProjectionResidual(
        from ref: CGRect, to current: CGRect, target: CGRect
    ) -> (progress: CGFloat, residual: CGFloat) {
        let d1 = current.minX - ref.minX, d2 = current.maxX - ref.maxX
        let d3 = current.minY - ref.minY, d4 = current.maxY - ref.maxY
        let u1 = target.minX - ref.minX, u2 = target.maxX - ref.maxX
        let u3 = target.minY - ref.minY, u4 = target.maxY - ref.maxY
        let denom = u1 * u1 + u2 * u2 + u3 * u3 + u4 * u4
        guard denom > 1e-6 else { return (0, sqrt(d1 * d1 + d2 * d2 + d3 * d3 + d4 * d4)) }
        let rawT = (d1 * u1 + d2 * u2 + d3 * u3 + d4 * u4) / denom
        let t = min(max(rawT, denom > 10_000 ? 0.015 : 0), 1)
        let r1 = d1 - u1 * t, r2 = d2 - u2 * t, r3 = d3 - u3 * t, r4 = d4 - u4 * t
        return (rawT, sqrt(r1 * r1 + r2 * r2 + r3 * r3 + r4 * r4))
    }
}

@MainActor
final class WorkbenchSidebarMotionState: NSObject, ObservableObject {
    private static let easeInEaseOut = UnitBezier(x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)

    @Published private(set) var openFraction: CGFloat
    @Published private(set) var dockedFraction: CGFloat

    private(set) var isAnimating = false
    private var startOpenFraction: CGFloat = 0
    private var startDockedFraction: CGFloat = 0
    private(set) var targetOpenFraction: CGFloat = 0
    private(set) var targetDockedFraction: CGFloat = 0
    private var duration: TimeInterval = 0
    private var startTimestamp: CFTimeInterval?
    private var displayLink: AnyObject?
    private var fallbackTimer: Timer?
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
        guard duration > 0.001 else {
            return (targetOpen, targetDocked, true)
        }
        let rawT = max(0, elapsed) / duration
        if rawT >= 1.0 {
            return (targetOpen, targetDocked, true)
        }
        let progress = CGFloat(easeInEaseOut.value(at: rawT))
        return (
            startOpen + (targetOpen - startOpen) * progress,
            startDocked + (targetDocked - startDocked) * progress,
            false
        )
    }

    func snap(open: CGFloat, docked: CGFloat) {
        invalidateDriver()
        completion = nil
        isAnimating = false
        startTimestamp = nil
        targetOpenFraction = open
        targetDockedFraction = docked
        applyFractions(open, docked)
    }

    func animate(
        toOpen: CGFloat,
        toDocked: CGFloat,
        duration: TimeInterval,
        window: NSWindow?,
        completion: (@MainActor () -> Void)? = nil
    ) {
        invalidateDriver()
        self.completion = nil
        startOpenFraction = openFraction
        startDockedFraction = dockedFraction
        targetOpenFraction = toOpen
        targetDockedFraction = toDocked
        self.duration = max(0, duration)
        startTimestamp = nil

        let hasDelta = abs(toOpen - openFraction) > 0.0001 || abs(toDocked - dockedFraction) > 0.0001
        guard hasDelta, self.duration > 0.001, let window else {
            snap(open: toOpen, docked: toDocked)
            completion?()
            return
        }

        isAnimating = true
        self.completion = completion
        if #available(macOS 14.0, *) {
            let link = window.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    let now = CACurrentMediaTime()
                    self?.step(timestamp: now, targetTimestamp: now + 1.0 / 60.0)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
    }

    @available(macOS 14.0, *)
    @objc private func handleDisplayLink(_ sender: AnyObject) {
        guard let link = sender as? CADisplayLink else { return }
        step(timestamp: link.timestamp, targetTimestamp: link.targetTimestamp)
    }

    private func step(timestamp: CFTimeInterval, targetTimestamp: CFTimeInterval) {
        guard isAnimating else {
            invalidateDriver()
            return
        }
        let base = startTimestamp ?? timestamp
        startTimestamp = base
        let result = Self.interpolatedFractions(
            startOpen: startOpenFraction,
            startDocked: startDockedFraction,
            targetOpen: targetOpenFraction,
            targetDocked: targetDockedFraction,
            elapsed: targetTimestamp - base,
            duration: duration
        )
        if result.isFinished {
            let finish = completion
            snap(open: targetOpenFraction, docked: targetDockedFraction)
            finish?()
            return
        }
        applyFractions(result.open, result.docked)
    }

    private func applyFractions(_ open: CGFloat, _ docked: CGFloat) {
        if abs(openFraction - open) > 0.0001 {
            openFraction = open
        }
        if abs(dockedFraction - docked) > 0.0001 {
            dockedFraction = docked
        }
    }

    private func invalidateDriver() {
        if #available(macOS 14.0, *), let link = displayLink as? CADisplayLink {
            link.invalidate()
        }
        displayLink = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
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
    @Published private var transitionState = WindowSizeTransitionState(surface: .main)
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
        syncSidebarMotionIfIdle()
    }

    private var steadySidebarFractions: (open: CGFloat, docked: CGFloat) {
        (isSidebarVisible ? 1 : 0, (!isCompactWindow && isSidebarVisible) ? 1 : 0)
    }

    private func syncSidebarMotionIfIdle() {
        let steady = steadySidebarFractions
        if sidebarMotion.isAnimating {
            if sidebarMotion.targetOpenFraction != steady.open || sidebarMotion.targetDockedFraction != steady.docked {
                sidebarMotion.snap(open: steady.open, docked: steady.docked)
            }
        } else {
            sidebarMotion.snap(open: steady.open, docked: steady.docked)
        }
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
        if isCompactWindow != nextCompact { isCompactWindow = nextCompact }
        guard collapsesSidebar else {
            syncSidebarMotionIfIdle()
            return false
        }
        let enteredCompact = (lastWorkbenchCompactWindow != true) && nextCompact
        lastWorkbenchCompactWindow = nextCompact
        let shouldCollapse = enteredCompact && isSidebarVisible
        if shouldCollapse, let window {
            sidebarMotion.animate(
                toOpen: 0,
                toDocked: 0,
                duration: DiscreteSizeTransition.sidebarToggleDuration,
                window: window
            )
        }
        let collapsed = shouldCollapse ? collapseSidebarForCompactWindowIfNeeded(isCompactWindow: true) : false
        syncSidebarMotionIfIdle()
        return collapsed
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
            let steady = steadySidebarFractions
            sidebarMotion.snap(open: steady.open, docked: steady.docked)
        }
        return began
    }

    func endDiscreteZoomTransition(finalWindowWidth: CGFloat, hidesWorkbenchChrome: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            endVideoSizeTransition()
            if !hidesWorkbenchChrome { _ = syncCompactWindow(width: finalWindowWidth, collapsesSidebar: true) }
        }
    }

    @discardableResult
    func beginDiscreteSidebarToggleTransition(
        windowSize: CGSize,
        duration: TimeInterval = DiscreteSizeTransition.sidebarToggleDuration,
        nsWindow: NSWindow? = nil,
        onCompleted: (@MainActor () -> Void)? = nil
    ) -> Bool {
        let compact = windowSize.width > 0 ? AppShellLayout.isCompactWindow(width: windowSize.width) : isCompactWindow
        let targetSidebarVisible = !isSidebarVisible
        let transition = DiscreteSizeTransition(
            kind: .sidebarToggle,
            startWindowSize: windowSize,
            endWindowSize: windowSize,
            startCompactWindow: compact,
            endCompactWindow: compact,
            startSidebarVisible: isSidebarVisible,
            endSidebarVisible: targetSidebarVisible
        )
        guard transitionState.begin(transition, onCompleted: onCompleted) else { return false }
        if isCompactWindow != compact { isCompactWindow = compact }
        lastWorkbenchCompactWindow = compact
        if let nsWindow {
            sidebarMotion.animate(
                toOpen: targetSidebarVisible ? 1 : 0,
                toDocked: (!compact && targetSidebarVisible) ? 1 : 0,
                duration: duration,
                window: nsWindow
            ) { [weak self] in
                self?.endVideoSizeTransition()
            }
        } else {
            transitionState.scheduleCompletion(after: duration) { [weak self] in
                self?.endVideoSizeTransition()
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
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            transitionState.end()
            let steady = steadySidebarFractions
            sidebarMotion.snap(open: steady.open, docked: steady.docked)
        }
    }

    func clearSearchFocus() {
        if route.isSearchFocused { route.isSearchFocused = false }
    }
}
