#if DEBUG
import AppKit
import CoreGraphics
import CueSeekerCore
import Foundation
import QuartzCore

// MARK: - Launch Switch & Frame Math

enum DebugFPSHUDLaunchConfig {
    static let cliFlag = "--debug-fps-hud"
    static let envKey = "CUESEEKER_DEBUG_FPS_HUD"

    static func isEnabled(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        if arguments.contains(cliFlag) { return true }
        guard let raw = environment[envKey] else { return false }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "1" || normalized == "true"
    }
}

enum DebugFrameTimeTone: Equatable, Sendable {
    case neutral, warning, critical

    static let warningThresholdMs: Double = 16.7
    static let criticalThresholdMs: Double = 33.3

    static func classify(frameTimeMs: Double?) -> DebugFrameTimeTone {
        guard let frameTimeMs, frameTimeMs.isFinite else { return .neutral }
        if frameTimeMs > criticalThresholdMs { return .critical }
        return frameTimeMs > warningThresholdMs ? .warning : .neutral
    }
}

struct DebugFPSHUDSnapshot: Equatable, Sendable {
    static let idle = DebugFPSHUDSnapshot(
        isActive: false, effectiveFPS: nil, peakFrameTimeMs: nil,
        fpsText: "--", frameTimeText: "--", tone: .neutral
    )
    let isActive: Bool
    let effectiveFPS: Double?
    let peakFrameTimeMs: Double?
    let fpsText: String
    let frameTimeText: String
    let tone: DebugFrameTimeTone
}

struct DebugFrameIntervalMetrics: Equatable, Sendable {
    static let empty = DebugFrameIntervalMetrics(
        effectiveFPS: 0, low1PctFPS: 0, avgFrameMs: 0, p95FrameMs: 0, peakFrameMs: 0, droppedFrameCount: 0
    )
    let effectiveFPS: Double
    let low1PctFPS: Double
    let avgFrameMs: Double
    let p95FrameMs: Double
    let peakFrameMs: Double
    let droppedFrameCount: Int

    static func compute(from intervalsMs: [Double]) -> DebugFrameIntervalMetrics {
        let valid = intervalsMs.filter { $0.isFinite && $0 > 0 }
        let count = valid.count
        guard count > 0 else { return .empty }
        let totalMs = valid.reduce(0, +)
        guard totalMs > 0 else { return .empty }
        let sorted = valid.sorted()
        let p95Idx = min(count - 1, max(0, Int(ceil(Double(count) * 0.95)) - 1))
        let worstCount = max(1, Int(ceil(Double(count) * 0.01)))
        let worstAvgMs = sorted[(count - worstCount)..<count].reduce(0, +) / Double(worstCount)
        return DebugFrameIntervalMetrics(
            effectiveFPS: (Double(count) * 1_000.0) / totalMs,
            low1PctFPS: worstAvgMs > 0 ? 1_000.0 / worstAvgMs : 0,
            avgFrameMs: totalMs / Double(count),
            p95FrameMs: sorted[p95Idx],
            peakFrameMs: sorted[count - 1],
            droppedFrameCount: valid.reduce(into: 0) { if $1 > DebugFrameTimeTone.warningThresholdMs { $0 += 1 } }
        )
    }
}

struct DebugEffectiveFrameMeter: Sendable {
    static let fpsWindowNs: UInt64 = 500_000_000
    static let peakWindowNs: UInt64 = 1_000_000_000
    static let idleTimeoutNs: UInt64 = 350_000_000
    static let minimumFrameIntervalNs: UInt64 = 2_000_000

    private var frameIntervals: [(ts: UInt64, ms: Double)] = []
    private var vsyncSpikes: [(ts: UInt64, ms: Double)] = []
    private var lastEffectiveFrameAt: UInt64?
    private var lastVSyncWakeupAt: UInt64?
    private var lastVSyncSpike: (ts: UInt64, ns: UInt64)?

    mutating func clearVSyncTracking() { lastVSyncWakeupAt = nil }

    mutating func recordEffectiveFrame(at ts: UInt64) {
        if let last = lastEffectiveFrameAt {
            guard ts >= last else { return }
            let gap = ts - last
            guard gap >= Self.minimumFrameIntervalNs else { return }
            let bridgesStall = lastVSyncSpike.map { $0.ts >= last && $0.ts <= ts && $0.ns >= (gap * 7) / 10 } ?? false
            if gap <= Self.idleTimeoutNs || bridgesStall {
                frameIntervals.append((ts, Double(gap) / 1_000_000.0))
            } else {
                frameIntervals.removeAll(keepingCapacity: true)
                vsyncSpikes.removeAll(keepingCapacity: true)
            }
        }
        lastEffectiveFrameAt = ts
        prune(nowNs: ts)
    }

    /// Wall-clock main-thread VSync wakeup interval (never `targetTimestamp - timestamp`),
    /// ignored while idle so background display links never fabricate full FPS.
    mutating func recordVSyncWakeup(at ts: UInt64) {
        guard let lastEff = lastEffectiveFrameAt, ts >= lastEff else { lastVSyncWakeupAt = nil; return }
        guard let prev = lastVSyncWakeupAt else {
            if ts - lastEff < Self.idleTimeoutNs { lastVSyncWakeupAt = ts }
            return
        }
        guard ts >= prev else { return }
        let deltaNs = ts - prev
        let deltaMs = Double(deltaNs) / 1_000_000.0
        let activeBefore = prev >= lastEff && (prev - lastEff) < Self.idleTimeoutNs
        let activeNow = (ts - lastEff) < Self.idleTimeoutNs
        if activeNow || (activeBefore && deltaMs > DebugFrameTimeTone.warningThresholdMs) {
            vsyncSpikes.append((ts, deltaMs))
            if deltaMs > DebugFrameTimeTone.warningThresholdMs { lastVSyncSpike = (ts, deltaNs) }
            lastVSyncWakeupAt = activeNow ? ts : nil
        } else {
            lastVSyncWakeupAt = nil
        }
        prune(nowNs: ts)
    }

    func isIdle(at nowNs: UInt64) -> Bool {
        guard let last = lastEffectiveFrameAt, nowNs >= last else { return true }
        return (nowNs - last) >= Self.idleTimeoutNs
    }

    mutating func snapshot(at nowNs: UInt64) -> DebugFPSHUDSnapshot {
        prune(nowNs: nowNs)
        guard !isIdle(at: nowNs) else { return .idle }
        let fpsCutoff = nowNs >= Self.fpsWindowNs ? (nowNs - Self.fpsWindowNs) : 0
        var sumMs = 0.0, count = 0, peakMs = 0.0
        for s in frameIntervals {
            if s.ms > peakMs { peakMs = s.ms }
            if s.ts >= fpsCutoff { sumMs += s.ms; count += 1 }
        }
        guard count > 0, sumMs > 0 else { return .idle }
        for s in vsyncSpikes where s.ms > peakMs { peakMs = s.ms }
        let fps = (Double(count) * 1_000.0) / sumMs
        return DebugFPSHUDSnapshot(
            isActive: true, effectiveFPS: fps, peakFrameTimeMs: peakMs,
            fpsText: "\(max(1, Int(fps.rounded())))",
            frameTimeText: String(format: "%.1fms", peakMs),
            tone: DebugFrameTimeTone.classify(frameTimeMs: peakMs)
        )
    }

    private mutating func prune(nowNs: UInt64) {
        let cutoff = nowNs >= Self.peakWindowNs ? (nowNs - Self.peakWindowNs) : 0
        if let idx = frameIntervals.firstIndex(where: { $0.ts >= cutoff }) {
            if idx > 0 { frameIntervals.removeFirst(idx) }
        } else { frameIntervals.removeAll(keepingCapacity: true) }
        if let idx = vsyncSpikes.firstIndex(where: { $0.ts >= cutoff }) {
            if idx > 0 { vsyncSpikes.removeFirst(idx) }
        } else { vsyncSpikes.removeAll(keepingCapacity: true) }
    }
}

// MARK: - Grid Scroll & Aftermath Attribution

struct DebugGridEvaluationDelta: Equatable, Sendable {
    let isViewportNoop: Bool
    let didFlipBranch: Bool
    let windowAddedCount: Int
    let windowRemovedCount: Int
}

struct DebugGridEvaluationTracker: Sendable {
    private var hasBaseline = false
    private var lastActiveRange: ClosedRange<Int>?
    private var lastAllRowsDecodeActive = false
    private var lastIsWindowed = false
    private var pendingViewportBandChange = false

    mutating func reset() {
        hasBaseline = false; lastActiveRange = nil; lastAllRowsDecodeActive = false
        lastIsWindowed = false; pendingViewportBandChange = false
    }

    mutating func noteViewportBandChanged() { pendingViewportBandChange = true }

    mutating func evaluate(
        activeRange: ClosedRange<Int>?, allRowsDecodeActive: Bool, isWindowed: Bool
    ) -> DebugGridEvaluationDelta? {
        let fromViewport = pendingViewportBandChange
        pendingViewportBandChange = false
        guard hasBaseline else {
            hasBaseline = true; lastActiveRange = activeRange
            lastAllRowsDecodeActive = allRowsDecodeActive; lastIsWindowed = isWindowed
            return nil
        }
        let isNoop = fromViewport && activeRange == lastActiveRange && isWindowed == lastIsWindowed
        let flipped = !isWindowed && !lastIsWindowed && allRowsDecodeActive != lastAllRowsDecodeActive
        var added = 0, removed = 0
        if isWindowed && lastIsWindowed, lastActiveRange != activeRange {
            switch (lastActiveRange, activeRange) {
            case (let old?, let new?):
                let overlap = max(0, min(old.upperBound, new.upperBound) - max(old.lowerBound, new.lowerBound) + 1)
                added = max(0, new.count - overlap); removed = max(0, old.count - overlap)
            case (nil, let new?): added = new.count
            case (let old?, nil): removed = old.count
            case (nil, nil): break
            }
        }
        lastActiveRange = activeRange; lastAllRowsDecodeActive = allRowsDecodeActive; lastIsWindowed = isWindowed
        return DebugGridEvaluationDelta(isViewportNoop: isNoop, didFlipBranch: flipped, windowAddedCount: added, windowRemovedCount: removed)
    }
}

enum DebugGridScrollDiagnostics {
    static let scrollSettleDelayNs: UInt64 = 300_000_000
    static let aftermathWindowDelayMs: Int = 1_000
    private static let coverGridSurfaces: Set<String> = [
        "recent_videos", "recent_excerpts", "library_overview", "library_directory", "excerpt_overview"
    ]

    private struct ScrollSession {
        var surface: String, itemCount: Int, isWindowed: Bool, lastFrameAt: UInt64
        var effectiveFrames = 1
        var intervalsMs: [Double] = []
        var rlMaxNs: UInt64 = 0, hostLayouts = 0, hostLayoutMaxNs: UInt64 = 0
        var viewportChanges = 0, viewportNoops = 0, gridBodyEvals = 0, branchFlips = 0
        var windowAdds = 0, windowRemoves = 0
        var coverMake = 0, coverDismantle = 0, coverUpdate = 0
        var probeMake = 0, probeDismantle = 0, probeUpdate = 0
        var coverDecoded = 0, coverCacheHits = 0, anchorCaptures = 0, programmaticWrites = 0

        init(surface: String, itemCount: Int, isWindowed: Bool, startedAt: UInt64) {
            self.surface = surface; self.itemCount = itemCount; self.isWindowed = isWindowed; self.lastFrameAt = startedAt
            self.intervalsMs.reserveCapacity(128)
        }

        mutating func recordFrame(at ts: UInt64, itemCount: Int, isWindowed: Bool) {
            self.itemCount = itemCount; self.isWindowed = isWindowed
            guard ts >= lastFrameAt else { return }
            let delta = ts - lastFrameAt
            guard delta >= DebugEffectiveFrameMeter.minimumFrameIntervalNs else { return }
            effectiveFrames += 1; intervalsMs.append(Double(delta) / 1_000_000.0); lastFrameAt = ts
        }

        func logFields() -> [(String, String)] {
            let m = DebugFrameIntervalMetrics.compute(from: intervalsMs)
            let ms: (Double) -> String = DebugInteractionLatencyProbe.formatMilliseconds
            return [
                ("surface", surface), ("item_count", "\(itemCount)"), ("windowed", isWindowed ? "1" : "0"),
                ("effective_frames", "\(effectiveFrames)"),
                ("effective_fps", String(format: "%.1f", m.effectiveFPS)),
                ("low_1pct_fps", String(format: "%.1f", m.low1PctFPS)),
                ("avg_frame_ms", ms(m.avgFrameMs)), ("p95_frame_ms", ms(m.p95FrameMs)),
                ("peak_frame_ms", ms(m.peakFrameMs)), ("dropped_frames", "\(m.droppedFrameCount)"),
                ("rl_max_ms", ms(Double(rlMaxNs) / 1_000_000.0)),
                ("host_layouts", "\(hostLayouts)"), ("host_layout_max_ms", ms(Double(hostLayoutMaxNs) / 1_000_000.0)),
                ("viewport_changes", "\(viewportChanges)"), ("viewport_noops", "\(viewportNoops)"),
                ("grid_body_evals", "\(gridBodyEvals)"), ("branch_flips", "\(branchFlips)"),
                ("window_adds", "\(windowAdds)"), ("window_removes", "\(windowRemoves)"),
                ("cover_make", "\(coverMake)"), ("cover_dismantle", "\(coverDismantle)"), ("cover_update", "\(coverUpdate)"),
                ("probe_make", "\(probeMake)"), ("probe_dismantle", "\(probeDismantle)"), ("probe_update", "\(probeUpdate)"),
                ("cover_decoded", "\(coverDecoded)"), ("cover_cache_hits", "\(coverCacheHits)"),
                ("anchor_captures", "\(anchorCaptures)"),
                ("programmatic_scroll", programmaticWrites > 0 ? "1" : "0"),
                ("programmatic_scroll_writes", "\(programmaticWrites)")
            ]
        }
    }

    private struct AftermathSession {
        let id: UUID, surface: String, startedAt: UInt64
        var viewportRecalcs = 0, viewportNoops = 0, gridBodyEvals = 0, branchFlips = 0
        var windowRebuilds = 0, coverDecoded = 0, coverMake = 0, probeMake = 0
        var rlMaxNs: UInt64 = 0

        func logFields(finishedAt: UInt64) -> [(String, String)] {
            let ms: (Double) -> String = DebugInteractionLatencyProbe.formatMilliseconds
            let windowMs = DebugInteractionLatencyProbe.elapsedMilliseconds(since: startedAt, now: finishedAt)
            return [
                ("surface", surface), ("window_ms", ms(windowMs)),
                ("viewport_recalcs", "\(viewportRecalcs)"), ("viewport_noops", "\(viewportNoops)"),
                ("grid_body_evals", "\(gridBodyEvals)"), ("branch_flips", "\(branchFlips)"),
                ("window_rebuilds", "\(windowRebuilds)"),
                ("branch_or_window_rebuild", (branchFlips > 0 || windowRebuilds > 0) ? "1" : "0"),
                ("cover_decoded", "\(coverDecoded)"), ("cover_make", "\(coverMake)"),
                ("probe_make", "\(probeMake)"), ("rl_max_ms", ms(Double(rlMaxNs) / 1_000_000.0))
            ]
        }
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var activeScroll: ScrollSession?
        var scrollSettleScheduled = false
        var activeAftermath: AftermathSession?
        var trackingNavFirstFrame = false
        var navCoverMakes = 0, navProbeMakes = 0
        var hudFrameCallback: (@Sendable (UInt64) -> Void)?
    }

    private static let state = State()

    private static func withLock<T>(_ body: (State) -> T) -> T {
        state.lock.lock(); defer { state.lock.unlock() }
        return body(state)
    }

    static var needsMainThreadTelemetry: Bool { withLock { $0.activeScroll != nil || $0.activeAftermath != nil } }
    static var needsHostingLayoutMeasurement: Bool { withLock { $0.activeScroll != nil } }

    static func reset() {
        withLock { s in
            s.activeScroll = nil; s.scrollSettleScheduled = false; s.activeAftermath = nil
            s.trackingNavFirstFrame = false; s.navCoverMakes = 0; s.navProbeMakes = 0
        }
        DebugInteractionLatencyProbe.syncDebugTelemetryObservers()
    }

    static func setHUDFrameCallback(_ callback: (@Sendable (UInt64) -> Void)?) { withLock { $0.hudFrameCallback = callback } }

    static func notifyEffectiveHUDFrame(at ts: UInt64 = DebugInteractionLatencyProbe.now()) {
        withLock { $0.hudFrameCallback }?(ts)
    }

    static func beginWorkbenchNavigation() {
        guard DebugInteractionLatencyProbe.isEnabled else { return }
        let hadAftermath = withLock { s -> Bool in
            let had = s.activeAftermath != nil
            s.activeAftermath = nil; s.trackingNavFirstFrame = true; s.navCoverMakes = 0; s.navProbeMakes = 0
            return had
        }
        if hadAftermath { DebugInteractionLatencyProbe.syncDebugTelemetryObservers() }
    }

    static func ensureWorkbenchNavigationTracking() {
        guard DebugInteractionLatencyProbe.isEnabled else { return }
        withLock { s in
            if !s.trackingNavFirstFrame { s.trackingNavFirstFrame = true; s.navCoverMakes = 0; s.navProbeMakes = 0 }
        }
    }

    static func consumeWorkbenchNavigationFirstFrameViewCounts() -> (coverMake: Int, probeMake: Int) {
        withLock { s in
            let counts = (s.navCoverMakes, s.navProbeMakes)
            s.trackingNavFirstFrame = false; s.navCoverMakes = 0; s.navProbeMakes = 0
            return counts
        }
    }

    static func cancelWorkbenchNavigationTracking() {
        let hadAftermath = withLock { s -> Bool in
            let had = s.activeAftermath != nil
            s.activeAftermath = nil; s.trackingNavFirstFrame = false; s.navCoverMakes = 0; s.navProbeMakes = 0
            return had
        }
        if hadAftermath { DebugInteractionLatencyProbe.syncDebugTelemetryObservers() }
    }

    static func startPostFirstFrameAftermathIfNeeded(surface: String, startedAt: UInt64 = DebugInteractionLatencyProbe.now()) {
        guard DebugInteractionLatencyProbe.isEnabled, coverGridSurfaces.contains(surface) else { return }
        let id = UUID()
        withLock { $0.activeAftermath = AftermathSession(id: id, surface: surface, startedAt: startedAt) }
        DebugInteractionLatencyProbe.syncDebugTelemetryObservers()
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(aftermathWindowDelayMs)) {
            finishPostFirstFrameAftermath(id: id)
        }
    }

    static func finishPostFirstFrameAftermath(id: UUID? = nil, finishedAt: UInt64 = DebugInteractionLatencyProbe.now()) {
        guard let aftermath = withLock({ s -> AftermathSession? in
            guard let active = s.activeAftermath, id == nil || active.id == id else { return nil }
            s.activeAftermath = nil; return active
        }) else { return }
        DebugInteractionLatencyProbe.syncDebugTelemetryObservers()
        DebugInteractionLatencyProbe.emitDebugEvent(
            domain: .system, message: "Workbench navigation aftermath", fields: aftermath.logFields(finishedAt: finishedAt)
        )
    }

    static func recordGridScrollFrame(surface: String, itemCount: Int, isWindowed: Bool, at ts: UInt64 = DebugInteractionLatencyProbe.now()) {
        notifyEffectiveHUDFrame(at: ts)
        guard DebugInteractionLatencyProbe.isEnabled else { return }
        let result = withLock { s -> (prevFields: [(String, String)]?, syncObservers: Bool, scheduleSettle: Bool) in
            var prev: [(String, String)]?
            var sync = false
            if var existing = s.activeScroll {
                if existing.surface != surface {
                    prev = existing.logFields()
                    s.activeScroll = ScrollSession(surface: surface, itemCount: itemCount, isWindowed: isWindowed, startedAt: ts)
                } else {
                    existing.recordFrame(at: ts, itemCount: itemCount, isWindowed: isWindowed)
                    s.activeScroll = existing
                }
            } else {
                s.activeScroll = ScrollSession(surface: surface, itemCount: itemCount, isWindowed: isWindowed, startedAt: ts)
                sync = true
            }
            let schedule = !s.scrollSettleScheduled
            if schedule { s.scrollSettleScheduled = true }
            return (prev, sync, schedule)
        }
        if let prevFields = result.prevFields {
            DebugInteractionLatencyProbe.emitDebugEvent(domain: .system, message: "Workbench grid scroll summary", fields: prevFields)
        }
        if result.syncObservers { DebugInteractionLatencyProbe.syncDebugTelemetryObservers() }
        if result.scheduleSettle { scheduleScrollSettleCheck(delayMs: 300) }
    }

    static func flushActiveScrollSessionIfNeeded() {
        guard let fields = withLock({ s -> [(String, String)]? in
            let f = s.activeScroll?.logFields()
            s.activeScroll = nil; s.scrollSettleScheduled = false
            return f
        }) else { return }
        DebugInteractionLatencyProbe.syncDebugTelemetryObservers()
        DebugInteractionLatencyProbe.emitDebugEvent(domain: .system, message: "Workbench grid scroll summary", fields: fields)
    }

    private static func scheduleScrollSettleCheck(delayMs: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(max(10, delayMs))) {
            let nowNs = DebugInteractionLatencyProbe.now()
            let outcome = withLock { s -> (fields: [(String, String)]?, remainingMs: Int?) in
                guard let session = s.activeScroll else { s.scrollSettleScheduled = false; return (nil, nil) }
                let elapsed = nowNs >= session.lastFrameAt ? (nowNs - session.lastFrameAt) : 0
                if elapsed >= scrollSettleDelayNs {
                    let fields = session.logFields()
                    s.activeScroll = nil; s.scrollSettleScheduled = false
                    return (fields, nil)
                }
                return (nil, max(10, Int((scrollSettleDelayNs - elapsed + 999_999) / 1_000_000)))
            }
            if let fields = outcome.fields {
                DebugInteractionLatencyProbe.syncDebugTelemetryObservers()
                DebugInteractionLatencyProbe.emitDebugEvent(domain: .system, message: "Workbench grid scroll summary", fields: fields)
            } else if let remainingMs = outcome.remainingMs {
                scheduleScrollSettleCheck(delayMs: remainingMs)
            }
        }
    }

    static func recordViewportBandChange() { withLock { $0.activeScroll?.viewportChanges += 1; $0.activeAftermath?.viewportRecalcs += 1 } }
    static func recordCoverNativeViewMake() { withLock { if $0.trackingNavFirstFrame { $0.navCoverMakes += 1 }; $0.activeScroll?.coverMake += 1; $0.activeAftermath?.coverMake += 1 } }
    static func recordCoverNativeViewUpdate() { withLock { $0.activeScroll?.coverUpdate += 1 } }
    static func recordCoverNativeViewDismantle() { withLock { $0.activeScroll?.coverDismantle += 1 } }
    static func recordProbeNativeViewMake() { withLock { if $0.trackingNavFirstFrame { $0.navProbeMakes += 1 }; $0.activeScroll?.probeMake += 1; $0.activeAftermath?.probeMake += 1 } }
    static func recordProbeNativeViewUpdate() { withLock { $0.activeScroll?.probeUpdate += 1 } }
    static func recordProbeNativeViewDismantle() { withLock { $0.activeScroll?.probeDismantle += 1 } }
    static func recordCoverDecodeStart() { withLock { $0.activeScroll?.coverDecoded += 1; $0.activeAftermath?.coverDecoded += 1 } }
    static func recordCoverCacheHit() { withLock { $0.activeScroll?.coverCacheHits += 1 } }
    static func recordAnchorCapture() { withLock { $0.activeScroll?.anchorCaptures += 1 } }
    static func recordProgrammaticScrollWrite() { withLock { $0.activeScroll?.programmaticWrites += 1 } }

    static func recordGridBodyEvaluation(_ delta: DebugGridEvaluationDelta?) {
        withLock { s in
            s.activeScroll?.gridBodyEvals += 1; s.activeAftermath?.gridBodyEvals += 1
            guard let delta else { return }
            if delta.isViewportNoop { s.activeScroll?.viewportNoops += 1; s.activeAftermath?.viewportNoops += 1 }
            if delta.didFlipBranch { s.activeScroll?.branchFlips += 1; s.activeAftermath?.branchFlips += 1 }
            if delta.windowAddedCount > 0 || delta.windowRemovedCount > 0 {
                s.activeScroll?.windowAdds += delta.windowAddedCount
                s.activeScroll?.windowRemoves += delta.windowRemovedCount
                s.activeAftermath?.windowRebuilds += 1
            }
        }
    }

    static func recordMainThreadTurnBusy(durationNs: UInt64) {
        guard durationNs > 0 else { return }
        withLock { s in
            if let cur = s.activeScroll?.rlMaxNs, durationNs > cur { s.activeScroll?.rlMaxNs = durationNs }
            if let cur = s.activeAftermath?.rlMaxNs, durationNs > cur { s.activeAftermath?.rlMaxNs = durationNs }
        }
    }

    static func recordMainHostLayout(durationNs: UInt64) {
        withLock { s in
            guard var scroll = s.activeScroll else { return }
            scroll.hostLayouts += 1
            scroll.hostLayoutMaxNs = max(scroll.hostLayoutMaxNs, durationNs)
            s.activeScroll = scroll
        }
    }
}

// MARK: - Main Window Top-Right Pure AppKit 40x45 Pass-Through HUD

@MainActor
final class DebugFPSHUDView: NSView {
    private static weak var attachedView: DebugFPSHUDView?
    private static let refreshIntervalSeconds: TimeInterval = 0.2
    private static let disabledLayerActions: [String: CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
        "string": NSNull(), "foregroundColor": NSNull(), "contentsScale": NSNull(), "hidden": NSNull()
    ]

    static func attachIfRequested(to mainWindow: NSWindow) {
        guard DebugFPSHUDLaunchConfig.isEnabled(),
              let themeFrame = mainWindow.contentView?.superview
        else { return }
        attachedView?.removeFromSuperview()
        let hudView = DebugFPSHUDView(hostWindow: mainWindow)
        themeFrame.addSubview(hudView, positioned: .above, relativeTo: nil)
        hudView.syncFrameToTopRight()
        attachedView = hudView
    }

    private weak var hostWindow: NSWindow?
    private let fpsLayer = DebugFPSHUDView.makeTextLayer(font: .monospacedDigitSystemFont(ofSize: 10, weight: .semibold))
    private let frameTimeLayer = DebugFPSHUDView.makeTextLayer(font: .monospacedDigitSystemFont(ofSize: 8.5, weight: .medium))
    private var meter = DebugEffectiveFrameMeter()
    private var lastRendered: (fps: String, ms: String, tone: DebugFrameTimeTone)?
    private var lastRenderAtNs: UInt64 = 0
    private var refreshTimer: Timer?
    private var displayLink: AnyObject?
    private var lastClipOrigins: [ObjectIdentifier: CGPoint] = [:]

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    private static func makeTextLayer(font: NSFont) -> CATextLayer {
        let textLayer = CATextLayer()
        textLayer.font = font
        textLayer.fontSize = font.pointSize
        textLayer.alignmentMode = .center
        textLayer.truncationMode = .none
        textLayer.isWrapped = false
        textLayer.actions = disabledLayerActions
        return textLayer
    }

    private init(hostWindow: NSWindow) {
        self.hostWindow = hostWindow
        super.init(frame: NSRect(
            x: 0, y: 0,
            width: WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding,
            height: WorkbenchControlMetrics.redesignWorkbenchTopbarHeight
        ))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        autoresizingMask = [.minXMargin, .minYMargin]
        if let root = layer {
            root.actions = Self.disabledLayerActions
            root.masksToBounds = false
            root.addSublayer(fpsLayer)
            root.addSublayer(frameTimeLayer)
        }
        let width = WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding
        let height = WorkbenchControlMetrics.redesignWorkbenchTopbarHeight
        let blockBottom = floor((height - 25) * 0.5)
        frameTimeLayer.frame = CGRect(x: 0, y: blockBottom, width: width, height: 11)
        fpsLayer.frame = CGRect(x: 0, y: blockBottom + 12, width: width, height: 13)
        syncBackingScale()
        render(fps: "--", ms: "--", tone: .neutral, forceColorSync: true)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(handleFullscreenChanged(_:)), name: NSWindow.didEnterFullScreenNotification, object: hostWindow)
        center.addObserver(self, selector: #selector(handleFullscreenChanged(_:)), name: NSWindow.didExitFullScreenNotification, object: hostWindow)
        center.addObserver(self, selector: #selector(handleWindowWillClose(_:)), name: NSWindow.willCloseNotification, object: hostWindow)
        center.addObserver(self, selector: #selector(handleClipBoundsChanged(_:)), name: NSView.boundsDidChangeNotification, object: nil)
        DebugGridScrollDiagnostics.setHUDFrameCallback { [weak self] ts in
            if Thread.isMainThread { MainActor.assumeIsolated { self?.handleEffectiveFrame(at: ts) } }
            else { DispatchQueue.main.async { self?.handleEffectiveFrame(at: ts) } }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
    deinit { NotificationCenter.default.removeObserver(self) }

    func syncFrameToTopRight() {
        guard let superview, let contentView = (window ?? hostWindow)?.contentView else { return }
        let rect = superview.convert(contentView.bounds, from: contentView)
        let w = WorkbenchControlMetrics.redesignAppTopbarContentTrailingPadding
        let h = WorkbenchControlMetrics.redesignWorkbenchTopbarHeight
        let target = NSRect(x: rect.maxX - w, y: superview.isFlipped ? rect.minY : rect.maxY - h, width: w, height: h)
        let mask: NSView.AutoresizingMask = superview.isFlipped ? [.minXMargin, .maxYMargin] : [.minXMargin, .minYMargin]
        if autoresizingMask != mask { autoresizingMask = mask }
        if frame != target { frame = target }
    }

    override func resize(withOldSuperviewSize oldSize: NSSize) { super.resize(withOldSuperviewSize: oldSize); syncFrameToTopRight() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); syncBackingScale() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            teardownDrivers()
            DebugGridScrollDiagnostics.setHUDFrameCallback(nil)
            NotificationCenter.default.removeObserver(self)
        } else {
            syncBackingScale()
            syncFrameToTopRight()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let cur = lastRendered ?? ("--", "--", .neutral)
        render(fps: cur.0, ms: cur.1, tone: cur.2, forceColorSync: true)
    }

    private func syncBackingScale() {
        let scale = window?.backingScaleFactor ?? hostWindow?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer?.contentsScale = scale; fpsLayer.contentsScale = scale; frameTimeLayer.contentsScale = scale
        CATransaction.commit()
    }

    @objc private func handleFullscreenChanged(_ _: Notification) {
        if let superview, superview.subviews.last !== self { superview.addSubview(self, positioned: .above, relativeTo: nil) }
        syncFrameToTopRight()
    }

    @objc private func handleWindowWillClose(_ _: Notification) {
        teardownDrivers()
        DebugGridScrollDiagnostics.setHUDFrameCallback(nil)
    }

    @objc private func handleClipBoundsChanged(_ notification: Notification) {
        guard let hostWindow = window ?? hostWindow,
              let clip = notification.object as? NSClipView,
              clip.window === hostWindow,
              clip.enclosingScrollView != nil,
              (clip.documentView as? NSTextView)?.isFieldEditor != true
        else { return }
        let origin = clip.bounds.origin, id = ObjectIdentifier(clip)
        guard let prev = lastClipOrigins[id] else {
            if lastClipOrigins.count >= 32 { lastClipOrigins.removeAll(keepingCapacity: true) }
            lastClipOrigins[id] = origin
            return
        }
        guard abs(origin.x - prev.x) > 0.01 || abs(origin.y - prev.y) > 0.01 else { return }
        lastClipOrigins[id] = origin
        handleEffectiveFrame(at: DebugInteractionLatencyProbe.now())
    }

    private func handleEffectiveFrame(at ts: UInt64) {
        meter.recordEffectiveFrame(at: ts)
        if refreshTimer == nil {
            let timer = Timer(timeInterval: Self.refreshIntervalSeconds, target: self, selector: #selector(handleRefreshTimer), userInfo: nil, repeats: true)
            timer.tolerance = 0.02
            RunLoop.main.add(timer, forMode: .common)
            refreshTimer = timer
        }
        if displayLink == nil, #available(macOS 14.0, *), let hostWindow = window ?? hostWindow {
            let link = hostWindow.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        if ts >= lastRenderAtNs, (ts - lastRenderAtNs) >= UInt64(Self.refreshIntervalSeconds * 1_000_000_000) {
            let snap = meter.snapshot(at: ts)
            if snap.isActive {
                lastRenderAtNs = ts
                render(fps: snap.fpsText, ms: snap.frameTimeText, tone: snap.tone, forceColorSync: false)
            }
        }
    }

    private func stopDisplayLink() {
        if #available(macOS 14.0, *), let link = displayLink as? CADisplayLink { link.invalidate() }
        displayLink = nil; meter.clearVSyncTracking()
    }

    private func teardownDrivers() { stopDisplayLink(); refreshTimer?.invalidate(); refreshTimer = nil }

    @available(macOS 14.0, *)
    @objc private func handleDisplayLink(_ _: AnyObject) {
        guard displayLink != nil else { return }
        let nowNs = DebugInteractionLatencyProbe.now()
        meter.recordVSyncWakeup(at: nowNs)
        if meter.isIdle(at: nowNs) { stopDisplayLink() }
    }

    @objc private func handleRefreshTimer() {
        let nowNs = DebugInteractionLatencyProbe.now()
        let snap = meter.snapshot(at: nowNs)
        lastRenderAtNs = nowNs
        render(fps: snap.fpsText, ms: snap.frameTimeText, tone: snap.tone, forceColorSync: false)
        if !snap.isActive { teardownDrivers() }
    }

    private func render(fps: String, ms: String, tone: DebugFrameTimeTone, forceColorSync: Bool) {
        if !forceColorSync, let cur = lastRendered, cur.fps == fps, cur.ms == ms, cur.tone == tone { return }
        lastRendered = (fps, ms, tone)
        let color: NSColor = switch tone {
        case .neutral: WorkbenchRedesignColors.NS.textMuted
        case .warning: WorkbenchRedesignColors.NS.warningText
        case .critical: WorkbenchRedesignColors.NS.dangerText
        }
        var cgColor: CGColor?
        effectiveAppearance.performAsCurrentDrawingAppearance { cgColor = color.cgColor }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if fpsLayer.string as? String != fps { fpsLayer.string = fps }
        if frameTimeLayer.string as? String != ms { frameTimeLayer.string = ms }
        if let cgColor { fpsLayer.foregroundColor = cgColor; frameTimeLayer.foregroundColor = cgColor }
        CATransaction.commit()
    }
}
#endif
