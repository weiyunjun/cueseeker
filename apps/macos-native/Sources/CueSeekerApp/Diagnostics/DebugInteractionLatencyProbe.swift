import AppKit
import CueSeekerCore
import Darwin
import Foundation
import QuartzCore

struct LibraryCoverPrewarmStats: Equatable, Sendable {
    static let zero = LibraryCoverPrewarmStats(
        totalCount: 0,
        cacheHitCount: 0,
        decodedCount: 0,
        elapsedMilliseconds: 0
    )

    let totalCount: Int
    let cacheHitCount: Int
    let decodedCount: Int
    let elapsedMilliseconds: Double
}

enum DebugInteractionLatencyProbe {
    static let slowMenuThresholdMilliseconds: Double = 100
    static let mainThreadStallThresholdMilliseconds: Double = 200

    struct LoggedEvent: Equatable, Sendable {
        let level: AppLogLevel
        let domain: AppLogCategory
        let message: String
        let fields: [String: String]

        init(
            level: AppLogLevel = .debug,
            domain: AppLogCategory,
            message: String,
            fields: [String: String]
        ) {
            self.level = level
            self.domain = domain
            self.message = message
            self.fields = fields
        }
    }

    private struct PendingNavigationSession {
        let id: UUID
        let fromSurface: String
        var toSurface: String
        let trigger: String
        let startedAt: UInt64
        let startFootprintBytes: UInt64
        var syncPrepMilliseconds: Double?
        var dataReadyMilliseconds: Double?
        var coverStats: LibraryCoverPrewarmStats = .zero
        var containerWaitMilliseconds: Double?
    }

    private struct PendingMenuOpenSession {
        let id: UUID
        var menuID: String
        var owner: String
        var kind: String
        var trigger: String
        let startedAt: UInt64
        var measureStartedAt: UInt64?
        var measureAccumulatedNanoseconds: UInt64 = 0
        var measurePasses: Int = 0
        var prepAndMeasureMilliseconds: Double?
    }

    private struct PendingDialogOpenSession {
        let dialogID: String
        let trigger: String
        let startedAt: UInt64
        let startFootprintBytes: UInt64
        var syncPrepMilliseconds: Double
        var firstFrameMilliseconds: Double?
        var animationStartedAt: UInt64?
        var lastFrameTimestamp: UInt64?
        var animationFrameCount: Int = 0
        var maxFrameGapMilliseconds: Double = 0
        var didComplete: Bool = false
    }

    private struct PendingDialogTransitionSession {
        let id: UUID
        let dialogID: String
        let transition: String
        let trigger: String
        let startedAt: UInt64
        var syncPrepMilliseconds: Double = 0
        var asyncLoadMilliseconds: Double = 0
    }

    private struct PendingSizeTransitionSession {
        var trigger: String
        var surface: String
        let startSize: CGSize
        let startedAt: UInt64
        var lastFrameTimestamp: UInt64?
        var frameCount: Int = 0
        var maxFrameGapMilliseconds: Double = 0

        var firstVSyncTimestamp: CFTimeInterval?
        var lastVSyncTimestamp: CFTimeInterval?
        var vSyncPeriodSeconds: CFTimeInterval = 0
        var vSyncTicks: Int = 0
        var vSyncMissedFrames: Int = 0
        var vSyncMaxGapMilliseconds: Double = 0

        var runLoopTurns: Int = 0
        var runLoopBusyNs: UInt64 = 0
        var runLoopMaxNs: UInt64 = 0

        var caCommitNs: UInt64 = 0
        var caCommitMaxNs: UInt64 = 0

        var hostLayoutPasses: Int = 0
        var hostLayoutNs: UInt64 = 0
        var hostLayoutMaxNs: UInt64 = 0

        var windowDisplayPasses: Int = 0
        var windowDisplayNs: UInt64 = 0
        var windowDisplayMaxNs: UInt64 = 0

        var cardSubviewCount: Int = 0
        var gridMeasures: Int = 0
        var gridPlaces: Int = 0
        var gridNs: UInt64 = 0

        var tableReflowPasses: Int = 0
        var tableRowMeasures: Int = 0
        var tableReflowNs: UInt64 = 0
        var tableReflowMaxNs: UInt64 = 0

        var tableDraws: Int = 0
        var tableRowsDrawn: Int = 0
        var tableDrawNs: UInt64 = 0
        var tableDrawMaxNs: UInt64 = 0

        var tableChromePasses: Int = 0
        var tableChromeNs: UInt64 = 0
        var tableChromeMaxNs: UInt64 = 0

        var reelLayoutPasses: Int = 0
        var reelTextMeasures: Int = 0
        var reelLayoutNs: UInt64 = 0
        var reelLayoutMaxNs: UInt64 = 0

        var reelDraws: Int = 0
        var reelCuesDrawn: Int = 0
        var reelDrawNs: UInt64 = 0
        var reelDrawMaxNs: UInt64 = 0

        var coveredCardSubviewCount: Int = 0
        var coveredGridMeasures: Int = 0
        var coveredGridPlaces: Int = 0
        var coveredGridNs: UInt64 = 0

        struct PlaybackTransitionSummary: Sendable {
            var isPlaying: Bool
            var videoFrames: Int
            var maxInterFrameGapMs: Double
            var displayLayerLayouts: Int
            var displayLayerFlushes: Int
        }
        var playbackSummary: PlaybackTransitionSummary?
    }

    @MainActor
    private final class SizeTransitionDisplayLinkDriver: NSObject {
        let windowLabel: String
        var displayLink: AnyObject?

        init(windowLabel: String) {
            self.windowLabel = windowLabel
        }

        func start(on window: NSWindow) {
            stop()
            if #available(macOS 14.0, *) {
                let link = window.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                link.isPaused = false
                displayLink = link
            }
        }

        func stop() {
            if #available(macOS 14.0, *), let link = displayLink as? CADisplayLink {
                link.invalidate()
            }
            displayLink = nil
        }

        @objc private func handleDisplayLink(_ sender: AnyObject) {
            if #available(macOS 14.0, *), let link = sender as? CADisplayLink {
                DebugInteractionLatencyProbe.recordSizeTransitionVSync(
                    window: windowLabel,
                    timestamp: link.timestamp,
                    targetTimestamp: link.targetTimestamp
                )
            }
        }
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var pendingNavigationsByDomain: [String: PendingNavigationSession] = [:]
        var activeMenuContext: (
            menuID: String,
            trigger: String,
            kind: String,
            startedAt: UInt64,
            measureMilliseconds: Double
        )?
        var pendingMenuSessionsByOwner: [String: PendingMenuOpenSession] = [:]
        var inFlightMenuOpenOwners: Set<String> = []
        var lastOpenedMenuIDByOwner: [String: String] = [:]
        var pendingDialogOpens: [String: PendingDialogOpenSession] = [:]
        var pendingDialogTransitions: [UUID: PendingDialogTransitionSession] = [:]
        var pendingSizeTransitionsByWindow: [String: PendingSizeTransitionSession] = [:]
        var displayLinkDriversByWindow: [String: AnyObject] = [:]
        var activeHostLayoutWindows: Set<String> = []
        var activeWindowDisplayWindows: Set<String> = []
        var activeTableReflowWindows: Set<String> = []
        var activeTableDrawWindows: Set<String> = []
        var activeTableChromeWindows: Set<String> = []
        var activeReelLayoutWindows: Set<String> = []
        var activeReelDrawWindows: Set<String> = []
        var peakFootprintBytes: UInt64 = 0
        var runLoopObserver: CFRunLoopObserver?
        var postCommitRunLoopObserver: CFRunLoopObserver?
        var runLoopTurnWakeAt: UInt64?
        var runLoopPreCommitAt: UInt64?
        var lastActionName = "none"
        var lastActionStartedAt: UInt64?
        var lastRunLoopActivity = "none"
        var lastRunLoopActivityAt: UInt64?
        var buildConfigurationOverride: AppBuildConfiguration?
        var eventObserver: (@Sendable (LoggedEvent) -> Void)?
    }

    private static let state = State()

    private static var effectiveBuildConfiguration: AppBuildConfiguration {
        state.lock.lock()
        let override = state.buildConfigurationOverride
        state.lock.unlock()
        return override ?? AppBuildConfiguration.current
    }

    static var isEnabled: Bool {
        AppLogger.isDiagnosticTelemetryEnabled(
            for: effectiveBuildConfiguration,
            mode: AppDiagnosticTelemetryCollectionMode.current
        )
    }

    static func normalizedDialogID(_ rawDialogID: String) -> String {
        let trimmed = rawDialogID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colonIndex = trimmed.firstIndex(of: ":") {
            let prefix = String(trimmed[..<colonIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty {
                return prefix
            }
        }
        if UUID(uuidString: trimmed) != nil {
            return "dialog"
        }
        return trimmed.isEmpty ? "dialog" : trimmed
    }

    static func now() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds
    }

    static func elapsedMilliseconds(since start: UInt64, now end: UInt64 = now()) -> Double {
        guard end >= start else { return 0 }
        return Double(end - start) / 1_000_000
    }

    static func formatMilliseconds(_ value: Double) -> String {
        String(format: "%.2f", max(0, value))
    }

    static func formatMegabytes(_ value: Double) -> String {
        String(format: "%.2f", max(0, value))
    }

    static func formatSignedMegabytes(_ value: Double) -> String {
        let normalized = abs(value) < 0.005 ? 0 : value
        return String(format: "%+.2f", normalized)
    }

    private static func currentPhysicalFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return 0
        }
        return UInt64(info.phys_footprint)
    }

    private static func sampleMemoryFootprintBytes() -> UInt64 {
        let footprint = currentPhysicalFootprintBytes()
        state.lock.lock()
        if footprint > state.peakFootprintBytes {
            state.peakFootprintBytes = footprint
        }
        state.lock.unlock()
        return footprint
    }

    private static func memoryTelemetryFields(
        startFootprintBytes: UInt64
    ) -> [(String, String)] {
        let currentFootprintBytes = currentPhysicalFootprintBytes()
        state.lock.lock()
        let peakFootprintBytes = max(
            state.peakFootprintBytes,
            max(startFootprintBytes, currentFootprintBytes)
        )
        state.peakFootprintBytes = peakFootprintBytes
        state.lock.unlock()

        let (coverCostBytes, coverCount) = LibraryCoverImagePipeline.shared.memoryCacheUsageSnapshot
        let bytesPerMegabyte = Double(1_024 * 1_024)
        let memoryMB = Double(currentFootprintBytes) / bytesPerMegabyte
        let deltaBytes = Int64(bitPattern: currentFootprintBytes) - Int64(bitPattern: startFootprintBytes)
        let deltaMB = Double(deltaBytes) / bytesPerMegabyte
        let peakMB = Double(peakFootprintBytes) / bytesPerMegabyte
        let coverCacheMB = Double(max(0, coverCostBytes)) / bytesPerMegabyte

        return [
            ("memory_mb", formatMegabytes(memoryMB)),
            ("memory_delta_mb", formatSignedMegabytes(deltaMB)),
            ("peak_memory_mb", formatMegabytes(peakMB)),
            ("cover_cache_mb", formatMegabytes(coverCacheMB)),
            ("cover_cache_count", "\(max(0, coverCount))")
        ]
    }

    static func setEventObserver(_ observer: (@Sendable (LoggedEvent) -> Void)?) {
        state.lock.lock()
        state.eventObserver = observer
        state.lock.unlock()
    }

    static func setBuildConfigurationOverride(_ configuration: AppBuildConfiguration?) {
        state.lock.lock()
        state.buildConfigurationOverride = configuration
        state.lock.unlock()
    }

    static func reset() {
        state.lock.lock()
        state.pendingNavigationsByDomain.removeAll()
        state.activeMenuContext = nil
        state.pendingMenuSessionsByOwner.removeAll()
        state.inFlightMenuOpenOwners.removeAll()
        state.lastOpenedMenuIDByOwner.removeAll()
        state.pendingDialogOpens.removeAll()
        state.pendingDialogTransitions.removeAll()
        state.pendingSizeTransitionsByWindow.removeAll()
        state.peakFootprintBytes = 0
        state.lastActionName = "none"
        state.lastActionStartedAt = nil
        state.lastRunLoopActivity = "none"
        state.lastRunLoopActivityAt = nil
        state.buildConfigurationOverride = nil
        state.eventObserver = nil
        state.lock.unlock()
        syncPostCommitObserverRegistration()
    }

    static func breadcrumb(_ name: String) {
        let startedAt = now()
        state.lock.lock()
        state.lastActionName = name
        state.lastActionStartedAt = startedAt
        state.lock.unlock()
    }

    static func startMainRunLoopObserver() {
        guard AppLogger.shared.isEnabled || isEnabled else {
            return
        }
        state.lock.lock()
        let alreadyInstalled = state.runLoopObserver != nil
        state.lock.unlock()
        guard !alreadyInstalled else {
            return
        }

        let activities: CFRunLoopActivity = [
            .entry,
            .beforeTimers,
            .beforeSources,
            .beforeWaiting,
            .afterWaiting,
            .exit
        ]
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            activities.rawValue,
            true,
            0
        ) { _, activity in
            let timestamp = now()
            let activityName = runLoopActivityName(activity)
            let previous: (name: String, start: UInt64)?
            let lastActionDetails: (name: String, ageMilliseconds: Double?)

            state.lock.lock()
            let prevName = state.lastRunLoopActivity
            let prevStart = state.lastRunLoopActivityAt
            state.lastRunLoopActivity = activityName
            state.lastRunLoopActivityAt = timestamp
            if activity == .entry || activity == .afterWaiting || (state.runLoopTurnWakeAt == nil && activity != .beforeWaiting && activity != .exit) {
                if state.runLoopTurnWakeAt == nil {
                    state.runLoopTurnWakeAt = timestamp
                }
            }
            if activity == .beforeWaiting, !state.pendingSizeTransitionsByWindow.isEmpty {
                state.runLoopPreCommitAt = timestamp
            } else if (activity == .beforeWaiting || activity == .exit), state.pendingSizeTransitionsByWindow.isEmpty {
                state.runLoopTurnWakeAt = nil
                state.runLoopPreCommitAt = nil
            }
            if let prevStart {
                previous = (prevName, prevStart)
                let actionName = state.lastActionName
                let actionAge = state.lastActionStartedAt.flatMap { startedAt in
                    timestamp >= startedAt ? Double(timestamp - startedAt) / 1_000_000 : nil
                }
                lastActionDetails = (actionName, actionAge)
            } else {
                previous = nil
                lastActionDetails = ("none", nil)
            }
            state.lock.unlock()

            guard let previous else {
                return
            }

            let elapsedMilliseconds = Double(timestamp - previous.start) / 1_000_000
            guard elapsedMilliseconds >= mainThreadStallThresholdMilliseconds,
                  previous.name != "beforeWaiting",
                  !(previous.name == "exit" && activityName == "entry")
            else {
                return
            }

            recordMainThreadStall(
                stalledMilliseconds: elapsedMilliseconds,
                phase: "\(previous.name)->\(activityName)",
                lastAction: lastActionDetails.name,
                lastActionAgeMilliseconds: lastActionDetails.ageMilliseconds
            )
        }

        guard let observer else {
            return
        }

        let postCommitObserver = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true,
            2_100_000
        ) { _, _ in
            let finishedAt = now()
            state.lock.lock()
            let wakeAt = state.runLoopTurnWakeAt
            let preCommitAt = state.runLoopPreCommitAt
            state.runLoopTurnWakeAt = nil
            state.runLoopPreCommitAt = nil
            if !state.pendingSizeTransitionsByWindow.isEmpty {
                let busyNs = wakeAt.flatMap { finishedAt >= $0 ? finishedAt - $0 : nil } ?? 0
                let caNs = preCommitAt.flatMap { finishedAt >= $0 ? finishedAt - $0 : nil } ?? 0
                for key in Array(state.pendingSizeTransitionsByWindow.keys) {
                    guard var session = state.pendingSizeTransitionsByWindow[key] else { continue }
                    if busyNs > 0 {
                        session.runLoopTurns += 1
                        session.runLoopBusyNs &+= busyNs
                        session.runLoopMaxNs = max(session.runLoopMaxNs, busyNs)
                    }
                    if caNs > 0 {
                        session.caCommitNs &+= caNs
                        session.caCommitMaxNs = max(session.caCommitMaxNs, caNs)
                    }
                    state.pendingSizeTransitionsByWindow[key] = session
                }
            }
            state.lock.unlock()
        }

        state.lock.lock()
        let shouldAdd = state.runLoopObserver == nil
        if shouldAdd {
            state.runLoopObserver = observer
            state.postCommitRunLoopObserver = postCommitObserver
        }
        state.lock.unlock()

        if shouldAdd {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            syncPostCommitObserverRegistration()
        }
    }

    private static func syncPostCommitObserverRegistration() {
        state.lock.lock()
        let observer = state.postCommitRunLoopObserver
        let shouldAttach = !state.pendingSizeTransitionsByWindow.isEmpty
        if !shouldAttach {
            state.runLoopTurnWakeAt = nil
            state.runLoopPreCommitAt = nil
        }
        state.lock.unlock()
        guard let observer else { return }
        let mainLoop = CFRunLoopGetMain()
        let isAttached = CFRunLoopContainsObserver(mainLoop, observer, .commonModes)
        if shouldAttach && !isAttached {
            CFRunLoopAddObserver(mainLoop, observer, .commonModes)
        } else if !shouldAttach && isAttached {
            CFRunLoopRemoveObserver(mainLoop, observer, .commonModes)
        }
    }

    private static func runLoopActivityName(_ activity: CFRunLoopActivity) -> String {
        switch activity {
        case .entry:
            return "entry"
        case .beforeTimers:
            return "beforeTimers"
        case .beforeSources:
            return "beforeSources"
        case .beforeWaiting:
            return "beforeWaiting"
        case .afterWaiting:
            return "afterWaiting"
        case .exit:
            return "exit"
        default:
            return "activity=\(activity.rawValue)"
        }
    }

    // MARK: - Category 1: Page / View Navigation & Transitions

    static func beginNavigation(
        domain: String = "workbench",
        from fromSurface: String,
        to toSurface: String,
        trigger: String,
        startedAt: UInt64 = now()
    ) {
        guard isEnabled else { return }
        breadcrumb("nav:\(domain):\(trigger):\(fromSurface)->\(toSurface)")
        let startFootprintBytes = sampleMemoryFootprintBytes()
        let session = PendingNavigationSession(
            id: UUID(),
            fromSurface: fromSurface,
            toSurface: toSurface,
            trigger: trigger,
            startedAt: startedAt,
            startFootprintBytes: startFootprintBytes
        )
        state.lock.lock()
        state.pendingNavigationsByDomain[domain] = session
        state.lock.unlock()
    }

    static func markNavigationSyncPrepFinished(
        domain: String = "workbench",
        to toSurface: String? = nil,
        at timestamp: UInt64 = now()
    ) {
        guard isEnabled else { return }
        state.lock.lock()
        if var session = state.pendingNavigationsByDomain[domain] {
            if let toSurface {
                session.toSurface = toSurface
            }
            if session.syncPrepMilliseconds == nil {
                session.syncPrepMilliseconds = elapsedMilliseconds(since: session.startedAt, now: timestamp)
            }
            state.pendingNavigationsByDomain[domain] = session
        }
        state.lock.unlock()
    }

    static func hasPendingNavigation(domain: String = "workbench") -> Bool {
        guard isEnabled else { return false }
        state.lock.lock()
        let hasPending = state.pendingNavigationsByDomain[domain] != nil
        state.lock.unlock()
        return hasPending
    }

    static func cancelPendingNavigation(domain: String = "workbench") {
        guard isEnabled else { return }
        state.lock.lock()
        state.pendingNavigationsByDomain.removeValue(forKey: domain)
        state.lock.unlock()
    }

    static func recordNavigationPreparation(
        domain: String = "workbench",
        from fallbackFromSurface: String,
        to toSurface: String,
        fallbackTrigger: String = "state_change",
        preparationStartedAt: UInt64,
        dataReadyAt: UInt64,
        coverStats: LibraryCoverPrewarmStats,
        containerSwapAt: UInt64 = now()
    ) {
        guard isEnabled else { return }
        let fallbackFootprintBytes = sampleMemoryFootprintBytes()
        state.lock.lock()
        var session = state.pendingNavigationsByDomain[domain]
        if session == nil {
            session = PendingNavigationSession(
                id: UUID(),
                fromSurface: fallbackFromSurface,
                toSurface: toSurface,
                trigger: fallbackTrigger,
                startedAt: preparationStartedAt,
                startFootprintBytes: fallbackFootprintBytes
            )
        }
        guard var activeSession = session else {
            state.lock.unlock()
            return
        }
        activeSession.toSurface = toSurface
        if activeSession.syncPrepMilliseconds == nil {
            activeSession.syncPrepMilliseconds = elapsedMilliseconds(
                since: activeSession.startedAt,
                now: preparationStartedAt
            )
        }
        activeSession.dataReadyMilliseconds = elapsedMilliseconds(
            since: activeSession.startedAt,
            now: dataReadyAt
        )
        activeSession.coverStats = coverStats
        activeSession.containerWaitMilliseconds = elapsedMilliseconds(
            since: activeSession.startedAt,
            now: containerSwapAt
        )
        let sessionID = activeSession.id
        state.pendingNavigationsByDomain[domain] = activeSession
        state.lock.unlock()

        DispatchQueue.main.async {
            completeNavigationOnNextFrame(domain: domain, sessionID: sessionID)
        }
    }

    static func completeImmediateNavigation(
        domain: String = "workbench",
        from fromSurface: String,
        to toSurface: String,
        trigger: String,
        startedAt: UInt64? = nil,
        syncPrepFinishedAt: UInt64 = now(),
        dataReadyAt: UInt64? = nil,
        coverStats: LibraryCoverPrewarmStats = .zero
    ) {
        guard isEnabled else { return }
        state.lock.lock()
        let existing = state.pendingNavigationsByDomain.removeValue(forKey: domain)
        state.lock.unlock()

        let matchingExisting = existing?.toSurface == toSurface ? existing : nil
        let effectiveStart = startedAt ?? matchingExisting?.startedAt ?? syncPrepFinishedAt
        let startFootprintBytes = matchingExisting?.startFootprintBytes ?? sampleMemoryFootprintBytes()
        let effectiveFrom = matchingExisting?.fromSurface ?? fromSurface
        let effectiveTrigger = matchingExisting?.trigger ?? trigger
        let syncPrepMs = matchingExisting?.syncPrepMilliseconds
            ?? elapsedMilliseconds(since: effectiveStart, now: syncPrepFinishedAt)
        let effectiveDataReadyAt = dataReadyAt ?? syncPrepFinishedAt
        let dataReadyMs = elapsedMilliseconds(since: effectiveStart, now: effectiveDataReadyAt)
        let containerWaitMs = elapsedMilliseconds(since: effectiveStart, now: syncPrepFinishedAt)

        breadcrumb("nav:\(domain):\(effectiveTrigger):\(effectiveFrom)->\(toSurface)")

        DispatchQueue.main.async {
            let finishTime = now()
            let firstFrameMs = elapsedMilliseconds(since: effectiveStart, now: finishTime)
            var fields: [(String, String)] = [
                ("domain", domain),
                ("from", effectiveFrom),
                ("to", toSurface),
                ("trigger", effectiveTrigger),
                ("sync_prep_ms", formatMilliseconds(syncPrepMs)),
                ("data_ready_ms", formatMilliseconds(dataReadyMs)),
                ("cover_prewarm_ms", formatMilliseconds(coverStats.elapsedMilliseconds)),
                ("cover_total", "\(coverStats.totalCount)"),
                ("cover_hit", "\(coverStats.cacheHitCount)"),
                ("cover_decoded", "\(coverStats.decodedCount)"),
                ("container_wait_ms", formatMilliseconds(containerWaitMs)),
                ("first_frame_ms", formatMilliseconds(firstFrameMs)),
                ("total_ms", formatMilliseconds(firstFrameMs))
            ]
            fields.append(contentsOf: memoryTelemetryFields(startFootprintBytes: startFootprintBytes))
            emit(
                domain: logDomain(forNavigationDomain: domain),
                message: navigationMessage(forNavigationDomain: domain),
                fields: fields
            )
        }
    }

    private static func completeNavigationOnNextFrame(domain: String, sessionID: UUID) {
        state.lock.lock()
        guard let session = state.pendingNavigationsByDomain[domain],
              session.id == sessionID
        else {
            state.lock.unlock()
            return
        }
        state.pendingNavigationsByDomain.removeValue(forKey: domain)
        state.lock.unlock()

        let finishTime = now()
        let firstFrameMs = elapsedMilliseconds(since: session.startedAt, now: finishTime)
        let syncPrepMs = session.syncPrepMilliseconds ?? 0
        let dataReadyMs = session.dataReadyMilliseconds ?? syncPrepMs
        let containerWaitMs = session.containerWaitMilliseconds ?? dataReadyMs
        let coverStats = session.coverStats

        var fields: [(String, String)] = [
            ("domain", domain),
            ("from", session.fromSurface),
            ("to", session.toSurface),
            ("trigger", session.trigger),
            ("sync_prep_ms", formatMilliseconds(syncPrepMs)),
            ("data_ready_ms", formatMilliseconds(dataReadyMs)),
            ("cover_prewarm_ms", formatMilliseconds(coverStats.elapsedMilliseconds)),
            ("cover_total", "\(coverStats.totalCount)"),
            ("cover_hit", "\(coverStats.cacheHitCount)"),
            ("cover_decoded", "\(coverStats.decodedCount)"),
            ("container_wait_ms", formatMilliseconds(containerWaitMs)),
            ("first_frame_ms", formatMilliseconds(firstFrameMs)),
            ("total_ms", formatMilliseconds(firstFrameMs))
        ]
        fields.append(contentsOf: memoryTelemetryFields(startFootprintBytes: session.startFootprintBytes))
        emit(
            domain: logDomain(forNavigationDomain: domain),
            message: navigationMessage(forNavigationDomain: domain),
            fields: fields
        )
    }

    private static func logDomain(forNavigationDomain domain: String) -> AppLogCategory {
        switch domain {
        case "playback", "playback_overlay", "command_panel":
            return .playback
        default:
            return .system
        }
    }

    private static func navigationMessage(forNavigationDomain domain: String) -> String {
        switch domain {
        case "playback":
            return "Playback transition completed"
        case "playback_overlay":
            return "Overlay module transition completed"
        case "command_panel":
            return "Command panel page transition completed"
        case "settings":
            return "Settings navigation completed"
        default:
            return "Workbench navigation completed"
        }
    }

    // MARK: - Category 2: Popup Menus, Submenus & Popovers

    static func markMenuTriggerContext(
        menuID: String,
        trigger: String,
        kind: String = "floating_menu",
        startedAt: UInt64 = now(),
        measureMilliseconds: Double = 0
    ) {
        breadcrumb("menu:\(menuID):\(trigger)")
        state.lock.lock()
        if let existing = state.activeMenuContext, existing.menuID == menuID {
            state.activeMenuContext = (
                menuID: menuID,
                trigger: existing.trigger,
                kind: kind,
                startedAt: min(existing.startedAt, startedAt),
                measureMilliseconds: max(existing.measureMilliseconds, measureMilliseconds)
            )
        } else {
            state.activeMenuContext = (
                menuID: menuID,
                trigger: trigger,
                kind: kind,
                startedAt: startedAt,
                measureMilliseconds: measureMilliseconds
            )
        }
        state.lock.unlock()
    }

    static func clearActiveMenuContext(menuID: String? = nil) {
        state.lock.lock()
        if let menuID {
            if state.activeMenuContext?.menuID == menuID {
                state.activeMenuContext = nil
            }
        } else {
            state.activeMenuContext = nil
        }
        state.lock.unlock()
    }

    static func markMenuTriggerContext(
        menuID: String,
        trigger: String,
        kind: String = "floating_menu",
        startedAt: TimeInterval,
        measureMs: Double
    ) {
        let elapsedSeconds = max(0, ProcessInfo.processInfo.systemUptime - startedAt)
        let currentNanoseconds = now()
        let elapsedNanoseconds = UInt64(elapsedSeconds * 1_000_000_000)
        let startNanoseconds = currentNanoseconds >= elapsedNanoseconds
            ? currentNanoseconds - elapsedNanoseconds
            : 0
        markMenuTriggerContext(
            menuID: menuID,
            trigger: trigger,
            kind: kind,
            startedAt: startNanoseconds,
            measureMilliseconds: measureMs
        )
    }

    static func recordLayoutMeasurementPass(durationNanoseconds: UInt64) {
        state.lock.lock()
        defer { state.lock.unlock() }
        for key in state.pendingMenuSessionsByOwner.keys {
            if var session = state.pendingMenuSessionsByOwner[key] {
                session.measureAccumulatedNanoseconds &+= durationNanoseconds
                session.measurePasses += 1
                state.pendingMenuSessionsByOwner[key] = session
            }
        }
    }

    static func recordMenuGateOpen(
        kind: String,
        owner: String
    ) {
        recordMenuGateOpen(
            owner: owner,
            fallbackMenuID: kind,
            fallbackKind: kind,
            fallbackTrigger: "open"
        )
    }

    static func recordMenuGateOpen(
        owner: String,
        fallbackMenuID: String? = nil,
        fallbackKind: String = "floating_menu",
        fallbackTrigger: String = "open",
        measureMilliseconds: Double = 0,
        measurePasses: Int = 1,
        openedAt: UInt64 = now()
    ) {
        let inFlightKey = "\(owner):\(fallbackMenuID ?? owner)"
        state.lock.lock()
        if state.inFlightMenuOpenOwners.contains(inFlightKey) {
            state.lock.unlock()
            return
        }
        state.inFlightMenuOpenOwners.insert(inFlightKey)
        let context = state.activeMenuContext
        state.activeMenuContext = nil
        let existing = state.pendingMenuSessionsByOwner.removeValue(forKey: owner)

        let startedAt = existing?.startedAt ?? context?.startedAt ?? openedAt
        let menuID = existing?.menuID ?? context?.menuID ?? fallbackMenuID ?? owner
        let kind = existing?.kind ?? context?.kind ?? fallbackKind
        let trigger = existing?.trigger ?? context?.trigger ?? fallbackTrigger
        let prepAndMeasureMs = max(
            max(measureMilliseconds, context?.measureMilliseconds ?? 0),
            elapsedMilliseconds(since: startedAt, now: openedAt)
        )
        let totalPasses = max(measurePasses, existing?.measurePasses ?? 1)
        state.lastOpenedMenuIDByOwner[owner] = menuID
        state.lock.unlock()

        breadcrumb("menu:\(menuID):\(trigger)")

        DispatchQueue.main.async {
            state.lock.lock()
            state.inFlightMenuOpenOwners.remove(inFlightKey)
            state.lock.unlock()

            let firstFrameAt = now()
            let firstFrameMs = elapsedMilliseconds(since: startedAt, now: firstFrameAt)
            let isSlowMenu = firstFrameMs >= slowMenuThresholdMilliseconds
            guard isSlowMenu || effectiveBuildConfiguration == .debug else {
                return
            }
            var fields: [(String, String)] = [
                ("menu_id", menuID),
                ("owner", owner),
                ("kind", kind),
                ("trigger", trigger),
                ("prep_and_measure_ms", formatMilliseconds(prepAndMeasureMs)),
                ("measure_passes", "\(totalPasses)"),
                ("first_frame_ms", formatMilliseconds(firstFrameMs)),
                ("total_ms", formatMilliseconds(firstFrameMs))
            ]
            if isSlowMenu {
                fields.append(("slow_menu", "true"))
            }
            emit(
                level: isSlowMenu ? .warn : .debug,
                domain: .system,
                message: "Menu open completed",
                fields: fields
            )
        }
    }

    static func recordPopoverOpen(
        menuID: String,
        owner: String = "popover",
        trigger: String = "button_click",
        startedAt: UInt64,
        prepFinishedAt: UInt64 = now()
    ) {
        breadcrumb("popover:\(menuID):\(trigger)")
        let prepMs = elapsedMilliseconds(since: startedAt, now: prepFinishedAt)
        DispatchQueue.main.async {
            let firstFrameAt = now()
            let firstFrameMs = elapsedMilliseconds(since: startedAt, now: firstFrameAt)
            let isSlowMenu = firstFrameMs >= slowMenuThresholdMilliseconds
            guard isSlowMenu || effectiveBuildConfiguration == .debug else {
                return
            }
            var fields: [(String, String)] = [
                ("menu_id", menuID),
                ("owner", owner),
                ("kind", "popover"),
                ("trigger", trigger),
                ("prep_and_measure_ms", formatMilliseconds(prepMs)),
                ("measure_passes", "1"),
                ("first_frame_ms", formatMilliseconds(firstFrameMs)),
                ("total_ms", formatMilliseconds(firstFrameMs))
            ]
            if isSlowMenu {
                fields.append(("slow_menu", "true"))
            }
            emit(
                level: isSlowMenu ? .warn : .debug,
                domain: .system,
                message: "Menu open completed",
                fields: fields
            )
        }
    }

    static func recordPopoverOpen(
        menuID: String,
        owner: String = "popover",
        trigger: String = "button_click",
        startedAt: TimeInterval
    ) {
        let elapsedSeconds = max(0, ProcessInfo.processInfo.systemUptime - startedAt)
        let currentNanoseconds = now()
        let elapsedNanoseconds = UInt64(elapsedSeconds * 1_000_000_000)
        let startNanoseconds = currentNanoseconds >= elapsedNanoseconds
            ? currentNanoseconds - elapsedNanoseconds
            : 0
        recordPopoverOpen(
            menuID: menuID,
            owner: owner,
            trigger: trigger,
            startedAt: startNanoseconds,
            prepFinishedAt: currentNanoseconds
        )
    }

    static func recordMenuItemAction(
        menuID: String,
        item: String,
        startedAt: UInt64,
        finishedAt: UInt64 = now()
    ) {
        breadcrumb("menu_action:\(menuID):\(item)")
        let elapsedMs = elapsedMilliseconds(since: startedAt, now: finishedAt)
        let isSlowMenu = elapsedMs >= slowMenuThresholdMilliseconds
        guard isSlowMenu || effectiveBuildConfiguration == .debug else {
            return
        }
        var fields: [(String, String)] = [
            ("menu_id", menuID),
            ("item", item),
            ("elapsed_ms", formatMilliseconds(elapsedMs))
        ]
        if isSlowMenu {
            fields.append(("slow_menu", "true"))
        }
        emit(
            level: isSlowMenu ? .warn : .debug,
            domain: .system,
            message: "Menu item action executed",
            fields: fields
        )
    }

    static func measureMenuItemAction<T>(
        menuID: String,
        item: String,
        _ action: () throws -> T
    ) rethrows -> T {
        let start = now()
        defer {
            recordMenuItemAction(menuID: menuID, item: item, startedAt: start, finishedAt: now())
        }
        return try action()
    }

    // MARK: - Category 3: In-Window Dialogs, Internal Transitions & System File Panels

    static func beginDialogOpen(
        dialogID: String,
        trigger: String,
        startedAt: UInt64 = now(),
        syncPrepFinishedAt: UInt64? = nil,
        hasEntranceAnimation: Bool = true
    ) {
        guard isEnabled else { return }
        let normalizedID = normalizedDialogID(dialogID)
        breadcrumb("dialog:\(normalizedID):\(trigger)")
        let startFootprintBytes = sampleMemoryFootprintBytes()
        let prepEnd = syncPrepFinishedAt ?? now()
        let syncPrepMs = elapsedMilliseconds(since: startedAt, now: prepEnd)
        let session = PendingDialogOpenSession(
            dialogID: normalizedID,
            trigger: trigger,
            startedAt: startedAt,
            startFootprintBytes: startFootprintBytes,
            syncPrepMilliseconds: syncPrepMs
        )
        state.lock.lock()
        state.pendingDialogOpens[normalizedID] = session
        state.lock.unlock()

        DispatchQueue.main.async {
            markDialogFirstFrame(dialogID: normalizedID, hasEntranceAnimation: hasEntranceAnimation)
        }
    }

    static func beginDialogOpenIfNeeded(
        dialogID: String,
        trigger: String = "dialog_layer"
    ) {
        guard isEnabled else { return }
        state.lock.lock()
        let hasPending = !state.pendingDialogOpens.isEmpty
        state.lock.unlock()
        guard !hasPending else { return }
        beginDialogOpen(dialogID: normalizedDialogID(dialogID), trigger: trigger)
    }

    static func recordDialogAnimationFrame(
        dialogID: String? = nil,
        progress: CGFloat,
        isEntering: Bool = true
    ) {
        guard isEnabled, isEntering else { return }
        let timestamp = now()
        var completedIDs: [String] = []
        state.lock.lock()
        let targetKeys: [String]
        if let dialogID {
            targetKeys = [normalizedDialogID(dialogID)]
        } else {
            targetKeys = Array(state.pendingDialogOpens.keys)
        }
        for key in targetKeys {
            if var session = state.pendingDialogOpens[key], !session.didComplete {
                if session.firstFrameMilliseconds == nil {
                    session.firstFrameMilliseconds = elapsedMilliseconds(since: session.startedAt, now: timestamp)
                    session.animationStartedAt = timestamp
                }
                if let lastFrame = session.lastFrameTimestamp {
                    let gapMs = elapsedMilliseconds(since: lastFrame, now: timestamp)
                    if gapMs > session.maxFrameGapMilliseconds {
                        session.maxFrameGapMilliseconds = gapMs
                    }
                }
                session.lastFrameTimestamp = timestamp
                session.animationFrameCount += 1
                if progress >= 0.999 {
                    session.didComplete = true
                    completedIDs.append(key)
                }
                state.pendingDialogOpens[key] = session
            }
        }
        state.lock.unlock()

        for id in completedIDs {
            completeDialogOpenIfNeeded(dialogID: id, animationDurationMilliseconds: 270)
        }
    }

    private static func markDialogFirstFrame(dialogID: String, hasEntranceAnimation: Bool) {
        let timestamp = now()
        state.lock.lock()
        guard var session = state.pendingDialogOpens[dialogID] else {
            state.lock.unlock()
            return
        }
        if session.firstFrameMilliseconds == nil {
            session.firstFrameMilliseconds = elapsedMilliseconds(since: session.startedAt, now: timestamp)
            session.animationStartedAt = timestamp
            session.lastFrameTimestamp = timestamp
        }
        state.pendingDialogOpens[dialogID] = session
        state.lock.unlock()

        if !hasEntranceAnimation {
            completeDialogOpenIfNeeded(dialogID: dialogID, animationDurationMilliseconds: 0)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(310)) {
                completeDialogOpenIfNeeded(dialogID: dialogID, animationDurationMilliseconds: 270)
            }
        }
    }

    private static func completeDialogOpenIfNeeded(
        dialogID: String,
        animationDurationMilliseconds: Double
    ) {
        state.lock.lock()
        guard let session = state.pendingDialogOpens.removeValue(forKey: dialogID) else {
            state.lock.unlock()
            return
        }
        state.lock.unlock()

        let finishAt = now()
        let firstFrameMs = session.firstFrameMilliseconds
            ?? elapsedMilliseconds(since: session.startedAt, now: finishAt)
        let totalMs = elapsedMilliseconds(since: session.startedAt, now: finishAt)
        var fields: [(String, String)] = [
            ("dialog_id", session.dialogID),
            ("trigger", session.trigger),
            ("sync_prep_ms", formatMilliseconds(session.syncPrepMilliseconds)),
            ("first_frame_ms", formatMilliseconds(firstFrameMs)),
            ("anim_duration_ms", formatMilliseconds(animationDurationMilliseconds)),
            ("anim_frames", "\(session.animationFrameCount)"),
            ("max_frame_gap_ms", formatMilliseconds(session.maxFrameGapMilliseconds)),
            ("total_ms", formatMilliseconds(totalMs))
        ]
        fields.append(contentsOf: memoryTelemetryFields(startFootprintBytes: session.startFootprintBytes))
        emit(
            domain: .system,
            message: "Dialog open completed",
            fields: fields
        )
    }

    static func recordDialogInternalTransition(
        dialogID: String,
        transition: String,
        trigger: String,
        startedAt: UInt64,
        syncPrepFinishedAt: UInt64? = nil,
        asyncLoadFinishedAt: UInt64? = nil
    ) {
        guard isEnabled else { return }
        let normalizedID = normalizedDialogID(dialogID)
        breadcrumb("dialog_step:\(normalizedID):\(transition)")
        let startFootprintBytes = sampleMemoryFootprintBytes()
        let syncEnd = syncPrepFinishedAt ?? asyncLoadFinishedAt ?? now()
        let asyncEnd = asyncLoadFinishedAt ?? syncEnd
        let syncPrepMs = elapsedMilliseconds(since: startedAt, now: syncEnd)
        let asyncLoadMs = elapsedMilliseconds(since: syncEnd, now: asyncEnd)

        DispatchQueue.main.async {
            let firstFrameAt = now()
            let firstFrameMs = elapsedMilliseconds(since: startedAt, now: firstFrameAt)
            var fields: [(String, String)] = [
                ("dialog_id", normalizedID),
                ("transition", transition),
                ("trigger", trigger),
                ("sync_prep_ms", formatMilliseconds(syncPrepMs)),
                ("async_load_ms", formatMilliseconds(asyncLoadMs)),
                ("first_frame_ms", formatMilliseconds(firstFrameMs)),
                ("total_ms", formatMilliseconds(firstFrameMs))
            ]
            fields.append(contentsOf: memoryTelemetryFields(startFootprintBytes: startFootprintBytes))
            emit(
                domain: .system,
                message: "Dialog internal transition completed",
                fields: fields
            )
        }
    }

    static func recordDialogInternalTransition(
        dialogID: String,
        action: String,
        startedAt: TimeInterval,
        itemCount: Int? = nil
    ) {
        let elapsedSeconds = max(0, ProcessInfo.processInfo.systemUptime - startedAt)
        let currentNanoseconds = now()
        let elapsedNanoseconds = UInt64(elapsedSeconds * 1_000_000_000)
        let startNanoseconds = currentNanoseconds >= elapsedNanoseconds
            ? currentNanoseconds - elapsedNanoseconds
            : 0
        let trigger = itemCount.map { "items_\($0)" } ?? "user_action"
        recordDialogInternalTransition(
            dialogID: dialogID,
            transition: action,
            trigger: trigger,
            startedAt: startNanoseconds,
            syncPrepFinishedAt: currentNanoseconds
        )
    }

    static func recordSystemFilePanel(
        panelType: String,
        trigger: String,
        mode: String,
        startedAt: UInt64,
        panelPresentedAt: UInt64,
        completedAt: UInt64 = now(),
        didSelect: Bool
    ) {
        guard isEnabled else { return }
        breadcrumb("file_panel:\(panelType):\(trigger)")
        let panelOpenMs = elapsedMilliseconds(since: startedAt, now: panelPresentedAt)
        let userSelectionMs = elapsedMilliseconds(since: panelPresentedAt, now: completedAt)
        emit(
            domain: .system,
            message: "System file panel completed",
            fields: [
                ("panel_type", panelType),
                ("trigger", trigger),
                ("mode", mode),
                ("panel_open_ms", formatMilliseconds(panelOpenMs)),
                ("user_selection_ms", formatMilliseconds(userSelectionMs)),
                ("result", didSelect ? "selected" : "cancelled")
            ]
        )
    }

    // MARK: - Category 4: Main Thread Stall Monitoring (>= 200ms)

    static func recordMainThreadStall(
        stalledMilliseconds: Double,
        phase: String,
        lastAction: String,
        lastActionAgeMilliseconds: Double?
    ) {
        guard stalledMilliseconds >= mainThreadStallThresholdMilliseconds,
              !phase.hasPrefix("beforeWaiting->"),
              phase != "exit->entry"
        else {
            return
        }
        let ageText = lastActionAgeMilliseconds.map { formatMilliseconds($0) } ?? "none"
        emit(
            level: .warn,
            domain: .system,
            message: "Main thread stall detected",
            fields: [
                ("stalled_ms", formatMilliseconds(stalledMilliseconds)),
                ("phase", phase),
                ("last_action", lastAction),
                ("last_action_age_ms", ageText)
            ]
        )
    }

    private static func formatWindowSize(_ size: CGSize) -> String {
        "\(Int(round(max(0, size.width))))x\(Int(round(max(0, size.height))))"
    }

    static func hasActiveSizeTransition(window: String, expectedTrigger: String? = nil) -> Bool {
        state.lock.lock()
        defer { state.lock.unlock() }
        guard let session = state.pendingSizeTransitionsByWindow[window] else { return false }
        if let expectedTrigger, session.trigger != expectedTrigger {
            return false
        }
        return true
    }

    static func beginSizeTransition(
        window: String,
        trigger: String,
        surface: String,
        startSize: CGSize,
        nsWindow: NSWindow? = nil,
        startedAt: UInt64 = now()
    ) {
        guard effectiveBuildConfiguration == .debug, isEnabled else { return }
        breadcrumb("size_transition:\(window):\(trigger)")
        let session = PendingSizeTransitionSession(trigger: trigger, surface: surface, startSize: startSize, startedAt: startedAt)
        state.lock.lock()
        if state.pendingSizeTransitionsByWindow.isEmpty {
            state.runLoopTurnWakeAt = startedAt
            state.runLoopPreCommitAt = nil
        }
        state.pendingSizeTransitionsByWindow[window] = session
        let existingBox = state.displayLinkDriversByWindow[window]
        state.lock.unlock()
        syncPostCommitObserverRegistration()
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                if let nsWindow {
                    let driver = (existingBox as? SizeTransitionDisplayLinkDriver)
                        ?? SizeTransitionDisplayLinkDriver(windowLabel: window)
                    state.lock.lock()
                    state.displayLinkDriversByWindow[window] = driver
                    state.lock.unlock()
                    driver.start(on: nsWindow)
                } else {
                    (existingBox as? SizeTransitionDisplayLinkDriver)?.stop()
                }
            }
        }
    }

    static func recordSizeTransitionVSync(
        window: String,
        timestamp: CFTimeInterval,
        targetTimestamp: CFTimeInterval
    ) {
        guard effectiveBuildConfiguration == .debug, isEnabled else { return }
        state.lock.lock()
        defer { state.lock.unlock() }
        guard var session = state.pendingSizeTransitionsByWindow[window] else { return }
        if let prev = session.lastVSyncTimestamp, timestamp <= prev + 0.0005 {
            return
        }
        let period = max(0.004, targetTimestamp - timestamp)
        if session.vSyncPeriodSeconds <= 0 || period < session.vSyncPeriodSeconds {
            session.vSyncPeriodSeconds = period
        }
        if session.firstVSyncTimestamp == nil {
            session.firstVSyncTimestamp = timestamp
        }
        if let prev = session.lastVSyncTimestamp, timestamp > prev {
            let delta = timestamp - prev
            let gapMs = delta * 1_000
            session.vSyncMaxGapMilliseconds = max(session.vSyncMaxGapMilliseconds, gapMs)
            let refPeriod = session.vSyncPeriodSeconds > 0 ? session.vSyncPeriodSeconds : period
            let missed = max(0, Int((delta / refPeriod).rounded()) - 1)
            session.vSyncMissedFrames += missed
        }
        session.lastVSyncTimestamp = timestamp
        session.vSyncTicks += 1
        state.pendingSizeTransitionsByWindow[window] = session
    }

    static func measureHostingLayout<T>(window: String, _ body: () -> T) -> T {
        state.lock.lock()
        let shouldMeasure = state.pendingSizeTransitionsByWindow[window] != nil
            && state.activeHostLayoutWindows.insert(window).inserted
        state.lock.unlock()
        guard shouldMeasure else { return body() }
        let start = now()
        defer {
            let elapsed = now() &- start
            state.lock.lock()
            state.activeHostLayoutWindows.remove(window)
            if var session = state.pendingSizeTransitionsByWindow[window] {
                session.hostLayoutPasses += 1
                session.hostLayoutNs &+= elapsed
                session.hostLayoutMaxNs = max(session.hostLayoutMaxNs, elapsed)
                state.pendingSizeTransitionsByWindow[window] = session
            }
            state.lock.unlock()
        }
        return body()
    }

    static func measureWindowDisplay<T>(window: String, _ body: () -> T) -> T {
        state.lock.lock()
        let shouldMeasure = state.pendingSizeTransitionsByWindow[window] != nil
            && state.activeWindowDisplayWindows.insert(window).inserted
        state.lock.unlock()
        guard shouldMeasure else { return body() }
        let start = now()
        defer {
            let elapsed = now() &- start
            state.lock.lock()
            state.activeWindowDisplayWindows.remove(window)
            if var session = state.pendingSizeTransitionsByWindow[window] {
                session.windowDisplayPasses += 1
                session.windowDisplayNs &+= elapsed
                session.windowDisplayMaxNs = max(session.windowDisplayMaxNs, elapsed)
                state.pendingSizeTransitionsByWindow[window] = session
            }
            state.lock.unlock()
        }
        return body()
    }

    static func recordCoveredCardGridPass(
        window: String = "main",
        subviewCount: Int,
        isMeasure: Bool,
        durationNs: UInt64
    ) {
        guard effectiveBuildConfiguration == .debug, isEnabled else { return }
        state.lock.lock()
        defer { state.lock.unlock() }
        guard var session = state.pendingSizeTransitionsByWindow[window] else { return }
        session.coveredCardSubviewCount = max(session.coveredCardSubviewCount, subviewCount)
        if isMeasure {
            session.coveredGridMeasures += 1
        } else {
            session.coveredGridPlaces += 1
        }
        session.coveredGridNs &+= durationNs
        state.pendingSizeTransitionsByWindow[window] = session
    }

    static func recordPlaybackSizeTransition(
        window: String = "main",
        isPlaying: Bool,
        videoFrames: Int,
        maxInterFrameGapMs: Double,
        displayLayerLayouts: Int,
        displayLayerFlushes: Int
    ) {
        guard effectiveBuildConfiguration == .debug, isEnabled else { return }
        state.lock.lock()
        defer { state.lock.unlock() }
        guard var session = state.pendingSizeTransitionsByWindow[window] else { return }
        session.playbackSummary = PendingSizeTransitionSession.PlaybackTransitionSummary(
            isPlaying: isPlaying,
            videoFrames: videoFrames,
            maxInterFrameGapMs: maxInterFrameGapMs,
            displayLayerLayouts: displayLayerLayouts,
            displayLayerFlushes: displayLayerFlushes
        )
        state.pendingSizeTransitionsByWindow[window] = session
    }

    static func recordCardGridPass(
        window: String = "main",
        subviewCount: Int,
        isMeasure: Bool,
        durationNs: UInt64
    ) {
        state.lock.lock()
        defer { state.lock.unlock() }
        guard var session = state.pendingSizeTransitionsByWindow[window] else { return }
        session.cardSubviewCount = max(session.cardSubviewCount, subviewCount)
        if isMeasure {
            session.gridMeasures += 1
        } else {
            session.gridPlaces += 1
        }
        session.gridNs &+= durationNs
        state.pendingSizeTransitionsByWindow[window] = session
    }

    static func measureTableReflow<T>(window: String = "main", _ body: () -> T) -> T {
        state.lock.lock()
        let shouldMeasure = state.pendingSizeTransitionsByWindow[window] != nil
            && state.activeTableReflowWindows.insert(window).inserted
        state.lock.unlock()
        guard shouldMeasure else { return body() }
        let start = now()
        defer {
            let elapsed = now() &- start
            state.lock.lock()
            state.activeTableReflowWindows.remove(window)
            if var session = state.pendingSizeTransitionsByWindow[window] {
                session.tableReflowPasses += 1
                session.tableReflowNs &+= elapsed
                session.tableReflowMaxNs = max(session.tableReflowMaxNs, elapsed)
                state.pendingSizeTransitionsByWindow[window] = session
            }
            state.lock.unlock()
        }
        return body()
    }

    static func recordTableRowMeasurement(window: String = "main") {
        state.lock.lock()
        if var session = state.pendingSizeTransitionsByWindow[window] {
            session.tableRowMeasures += 1
            state.pendingSizeTransitionsByWindow[window] = session
        }
        state.lock.unlock()
    }

    static func measureTableDraw<T>(window: String = "main", isBodyPass: Bool, _ body: () -> T) -> T {
        state.lock.lock()
        let shouldMeasure = state.pendingSizeTransitionsByWindow[window] != nil
            && state.activeTableDrawWindows.insert(window).inserted
        state.lock.unlock()
        guard shouldMeasure else { return body() }
        let start = now()
        defer {
            let elapsed = now() &- start
            state.lock.lock()
            state.activeTableDrawWindows.remove(window)
            if var session = state.pendingSizeTransitionsByWindow[window] {
                if isBodyPass {
                    session.tableDraws += 1
                    session.tableDrawMaxNs = max(session.tableDrawMaxNs, elapsed)
                }
                session.tableDrawNs &+= elapsed
                state.pendingSizeTransitionsByWindow[window] = session
            }
            state.lock.unlock()
        }
        return body()
    }

    static func recordTableRowsDrawn(window: String = "main", count: Int) {
        guard count > 0 else { return }
        state.lock.lock()
        if var session = state.pendingSizeTransitionsByWindow[window] {
            session.tableRowsDrawn += count
            state.pendingSizeTransitionsByWindow[window] = session
        }
        state.lock.unlock()
    }

    static func measureTableChrome<T>(window: String = "main", _ body: () -> T) -> T {
        state.lock.lock()
        let shouldMeasure = state.pendingSizeTransitionsByWindow[window] != nil
            && state.activeTableChromeWindows.insert(window).inserted
        state.lock.unlock()
        guard shouldMeasure else { return body() }
        let start = now()
        defer {
            let elapsed = now() &- start
            state.lock.lock()
            state.activeTableChromeWindows.remove(window)
            if var session = state.pendingSizeTransitionsByWindow[window] {
                session.tableChromePasses += 1
                session.tableChromeNs &+= elapsed
                session.tableChromeMaxNs = max(session.tableChromeMaxNs, elapsed)
                state.pendingSizeTransitionsByWindow[window] = session
            }
            state.lock.unlock()
        }
        return body()
    }

    static func measureReelLayout<T>(window: String = "main", _ body: () -> T) -> T {
        state.lock.lock()
        let shouldMeasure = state.pendingSizeTransitionsByWindow[window] != nil
            && state.activeReelLayoutWindows.insert(window).inserted
        state.lock.unlock()
        guard shouldMeasure else { return body() }
        let start = now()
        defer {
            let elapsed = now() &- start
            state.lock.lock()
            state.activeReelLayoutWindows.remove(window)
            if var session = state.pendingSizeTransitionsByWindow[window] {
                session.reelLayoutPasses += 1
                session.reelLayoutNs &+= elapsed
                session.reelLayoutMaxNs = max(session.reelLayoutMaxNs, elapsed)
                state.pendingSizeTransitionsByWindow[window] = session
            }
            state.lock.unlock()
        }
        return body()
    }

    static func recordReelTextMeasurement(window: String = "main") {
        state.lock.lock()
        if (state.activeReelLayoutWindows.contains(window) || state.activeReelDrawWindows.contains(window)),
           var session = state.pendingSizeTransitionsByWindow[window]
        {
            session.reelTextMeasures += 1
            state.pendingSizeTransitionsByWindow[window] = session
        }
        state.lock.unlock()
    }

    static func measureReelDraw(window: String = "main", _ body: () -> Int) {
        state.lock.lock()
        let shouldMeasure = state.pendingSizeTransitionsByWindow[window] != nil
            && state.activeReelDrawWindows.insert(window).inserted
        state.lock.unlock()
        guard shouldMeasure else {
            _ = body()
            return
        }
        let start = now()
        var drawnCount = 0
        defer {
            let elapsed = now() &- start
            state.lock.lock()
            state.activeReelDrawWindows.remove(window)
            if var session = state.pendingSizeTransitionsByWindow[window] {
                session.reelDraws += 1
                session.reelCuesDrawn += max(0, drawnCount)
                session.reelDrawNs &+= elapsed
                session.reelDrawMaxNs = max(session.reelDrawMaxNs, elapsed)
                state.pendingSizeTransitionsByWindow[window] = session
            }
            state.lock.unlock()
        }
        drawnCount = body()
    }

    static func recordSizeTransitionFrame(window: String, at timestamp: UInt64 = now()) {
        guard effectiveBuildConfiguration == .debug, isEnabled else { return }
        state.lock.lock()
        defer { state.lock.unlock() }
        guard var session = state.pendingSizeTransitionsByWindow[window] else { return }
        if let lastFrame = session.lastFrameTimestamp {
            session.maxFrameGapMilliseconds = max(session.maxFrameGapMilliseconds, elapsedMilliseconds(since: lastFrame, now: timestamp))
        }
        session.lastFrameTimestamp = timestamp
        session.frameCount += 1
        state.pendingSizeTransitionsByWindow[window] = session
    }

    static func endSizeTransition(
        window: String, endSize: CGSize, expectedTrigger: String? = nil, at finishedAt: UInt64 = now()
    ) {
        guard effectiveBuildConfiguration == .debug, isEnabled else { return }
        state.lock.lock()
        guard let session = state.pendingSizeTransitionsByWindow[window],
              expectedTrigger == nil || session.trigger == expectedTrigger
        else { state.lock.unlock(); return }
        state.pendingSizeTransitionsByWindow.removeValue(forKey: window)
        let driverBox = state.displayLinkDriversByWindow[window]
        state.lock.unlock()
        syncPostCommitObserverRegistration()

        if Thread.isMainThread {
            MainActor.assumeIsolated {
                (driverBox as? SizeTransitionDisplayLinkDriver)?.stop()
            }
        }

        if session.trigger == "live_resize", session.frameCount == 0,
           abs(endSize.width - session.startSize.width) <= 0.5,
           abs(endSize.height - session.startSize.height) <= 0.5 {
            return
        }
        let nsToMs: (UInt64) -> String = { formatMilliseconds(Double($0) / 1_000_000) }
        var fields: [(String, String)] = [
            ("trigger", session.trigger), ("window", window), ("surface", session.surface),
            ("from", formatWindowSize(session.startSize)), ("to", formatWindowSize(endSize)),
            ("frames", "\(session.frameCount)"),
            ("max_frame_gap_ms", formatMilliseconds(session.maxFrameGapMilliseconds)),
            ("total_ms", formatMilliseconds(elapsedMilliseconds(since: session.startedAt, now: finishedAt)))
        ]
        if session.vSyncTicks > 0 {
            let hz = session.vSyncPeriodSeconds > 0 ? Int((1.0 / session.vSyncPeriodSeconds).rounded()) : 0
            fields.append(("vsync_hz", "\(hz)"))
            fields.append(("vsync_ticks", "\(session.vSyncTicks)"))
            fields.append(("vsync_missed", "\(session.vSyncMissedFrames)"))
            if let first = session.firstVSyncTimestamp, let last = session.lastVSyncTimestamp, last > first, session.vSyncTicks > 1 {
                let fps = Double(session.vSyncTicks - 1) / (last - first)
                fields.append(("vsync_fps", String(format: "%.1f", fps)))
            }
            fields.append(("vsync_max_gap_ms", formatMilliseconds(session.vSyncMaxGapMilliseconds)))
        }
        if session.runLoopTurns > 0 {
            fields.append(("rl_turns", "\(session.runLoopTurns)"))
            fields.append(("rl_busy_ms", nsToMs(session.runLoopBusyNs)))
            fields.append(("rl_max_ms", nsToMs(session.runLoopMaxNs)))
            fields.append(("ca_commit_ms", nsToMs(session.caCommitNs)))
            fields.append(("ca_commit_max_ms", nsToMs(session.caCommitMaxNs)))
        }
        if session.hostLayoutPasses > 0 {
            fields.append(("host_layouts", "\(session.hostLayoutPasses)"))
            fields.append(("host_layout_ms", nsToMs(session.hostLayoutNs)))
            fields.append(("host_layout_max_ms", nsToMs(session.hostLayoutMaxNs)))
        }
        if session.windowDisplayPasses > 0 {
            fields.append(("win_displays", "\(session.windowDisplayPasses)"))
            fields.append(("win_display_ms", nsToMs(session.windowDisplayNs)))
            fields.append(("win_display_max_ms", nsToMs(session.windowDisplayMaxNs)))
        }
        if session.cardSubviewCount > 0 {
            fields.append(("cards", "\(session.cardSubviewCount)"))
            fields.append(("grid_measures", "\(session.gridMeasures)"))
            fields.append(("grid_places", "\(session.gridPlaces)"))
            fields.append(("grid_ms", nsToMs(session.gridNs)))
        }
        if session.tableReflowPasses > 0 || session.tableRowMeasures > 0 {
            fields.append(("table_reflows", "\(session.tableReflowPasses)"))
            fields.append(("table_row_measures", "\(session.tableRowMeasures)"))
            fields.append(("table_reflow_ms", nsToMs(session.tableReflowNs)))
            fields.append(("table_reflow_max_ms", nsToMs(session.tableReflowMaxNs)))
        }
        if session.tableDraws > 0 || session.tableDrawNs > 0 {
            fields.append(("table_draws", "\(session.tableDraws)"))
            fields.append(("table_rows_drawn", "\(session.tableRowsDrawn)"))
            fields.append(("table_draw_ms", nsToMs(session.tableDrawNs)))
            fields.append(("table_draw_max_ms", nsToMs(session.tableDrawMaxNs)))
        }
        if session.tableChromePasses > 0 {
            fields.append(("table_chrome_passes", "\(session.tableChromePasses)"))
            fields.append(("table_chrome_ms", nsToMs(session.tableChromeNs)))
            fields.append(("table_chrome_max_ms", nsToMs(session.tableChromeMaxNs)))
        }
        if session.reelLayoutPasses > 0 || session.reelTextMeasures > 0 {
            fields.append(("reel_layouts", "\(session.reelLayoutPasses)"))
            fields.append(("reel_text_measures", "\(session.reelTextMeasures)"))
            fields.append(("reel_layout_ms", nsToMs(session.reelLayoutNs)))
            fields.append(("reel_layout_max_ms", nsToMs(session.reelLayoutMaxNs)))
        }
        if session.reelDraws > 0 || session.reelDrawNs > 0 {
            fields.append(("reel_draws", "\(session.reelDraws)"))
            fields.append(("reel_cues_drawn", "\(session.reelCuesDrawn)"))
            fields.append(("reel_draw_ms", nsToMs(session.reelDrawNs)))
            fields.append(("reel_draw_max_ms", nsToMs(session.reelDrawMaxNs)))
        }
        if session.playbackSummary != nil || session.coveredCardSubviewCount > 0
            || session.coveredGridMeasures > 0 || session.coveredGridPlaces > 0
        {
            fields.append(("covered_cards", "\(session.coveredCardSubviewCount)"))
            fields.append(("covered_grid_measures", "\(session.coveredGridMeasures)"))
            fields.append(("covered_grid_places", "\(session.coveredGridPlaces)"))
            fields.append(("covered_grid_ms", nsToMs(session.coveredGridNs)))
        }
        if let pb = session.playbackSummary {
            fields.append(("video_playing", pb.isPlaying ? "1" : "0"))
            fields.append(("video_frames", "\(pb.videoFrames)"))
            fields.append(("video_max_gap_ms", formatMilliseconds(pb.maxInterFrameGapMs)))
            fields.append(("dl_layouts", "\(pb.displayLayerLayouts)"))
            fields.append(("dl_flushes", "\(pb.displayLayerFlushes)"))
        }
        emit(
            level: .debug,
            domain: .system,
            message: "Window size transition completed",
            fields: fields
        )
    }

    private static func emit(
        level: AppLogLevel = .debug,
        domain: AppLogCategory,
        message: String,
        fields: [(String, String)]
    ) {
        AppLogger.shared.log(
            level: level,
            category: domain,
            message: message,
            details: AppLogger.formatFields(fields.map { ($0.0, Optional($0.1)) })
        )
        state.lock.lock()
        let observer = state.eventObserver
        state.lock.unlock()
        if let observer {
            var dictionary: [String: String] = [:]
            for (key, value) in fields {
                dictionary[key] = value
            }
            observer(LoggedEvent(level: level, domain: domain, message: message, fields: dictionary))
        }
    }
}
