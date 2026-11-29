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

    static let baseWarningThresholdMs: Double = 16.7
    static let criticalThresholdMs: Double = 33.3

    static func normalizedScreenHz(_ hz: Int) -> Int { max(1, hz) }
    static func vsyncPeriodMs(screenHz: Int) -> Double { 1_000.0 / Double(normalizedScreenHz(screenHz)) }
    static func warningThresholdMs(screenHz: Int = 120) -> Double { max(baseWarningThresholdMs, vsyncPeriodMs(screenHz: screenHz) * 1.25) }
    static func pauseGapThresholdNs(screenHz: Int) -> UInt64 { UInt64((max(40.0, vsyncPeriodMs(screenHz: screenHz) * 2.5) * 1_000_000.0).rounded()) }

    static func classify(frameTimeMs: Double?, screenHz: Int = 120) -> DebugFrameTimeTone {
        guard let frameTimeMs, frameTimeMs.isFinite else { return .neutral }
        if frameTimeMs > criticalThresholdMs { return .critical }
        return frameTimeMs > warningThresholdMs(screenHz: screenHz) ? .warning : .neutral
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

    static func compute(from intervalsMs: [Double], screenHz: Int = 120) -> DebugFrameIntervalMetrics {
        let valid = intervalsMs.filter { $0.isFinite && $0 > 0 }
        let count = valid.count
        guard count > 0 else { return .empty }
        let totalMs = valid.reduce(0, +)
        guard totalMs > 0 else { return .empty }
        let maxFPS = Double(DebugFrameTimeTone.normalizedScreenHz(screenHz))
        let dropThreshold = DebugFrameTimeTone.warningThresholdMs(screenHz: screenHz)
        let sorted = valid.sorted()
        let p95Idx = min(count - 1, max(0, Int(ceil(Double(count) * 0.95)) - 1))
        let worstCount = max(1, Int(ceil(Double(count) * 0.01)))
        let worstAvgMs = sorted[(count - worstCount)..<count].reduce(0, +) / Double(worstCount)
        return DebugFrameIntervalMetrics(
            effectiveFPS: min(maxFPS, (Double(count) * 1_000.0) / totalMs),
            low1PctFPS: worstAvgMs > 0 ? min(maxFPS, 1_000.0 / worstAvgMs) : 0,
            avgFrameMs: totalMs / Double(count),
            p95FrameMs: sorted[p95Idx],
            peakFrameMs: sorted[count - 1],
            droppedFrameCount: valid.reduce(into: 0) { if $1 > dropThreshold { $0 += 1 } }
        )
    }
}

/// Unified per-VSync-period frame pacing tracker shared by the HUD and scroll sessions.
/// Coalesces multi-event drag/scroll input within a single screen refresh cycle into 1
/// presented frame, sums main-thread build time per frame, separates healthy stepped-wheel
/// input pauses from real main-thread/VSync stalls, and caps effective FPS at `screenHz`.
struct DebugEffectiveFrameMeter: Sendable {
    static let fpsWindowNs: UInt64 = 500_000_000
    static let peakWindowNs: UInt64 = 1_000_000_000
    static let idleTimeoutNs: UInt64 = 350_000_000

    struct FrameDecision: Equatable, Sendable {
        let didCommitNewFrame: Bool
        let intervalMs: Double?
        let wasIdlePauseGap: Bool
    }

    private struct PresentedFrame: Sendable {
        let ts: UInt64
        var lastMutationAt: UInt64
        var buildNs: UInt64
        var intervalMs: Double?
    }

    private struct VSyncTick: Sendable {
        let ts: UInt64
        let deltaMs: Double
        let isOnTime: Bool
    }

    var screenHz: Int {
        didSet { screenHz = DebugFrameTimeTone.normalizedScreenHz(screenHz) }
    }
    private let requiresOnTimeVSyncForPauseCut: Bool

    private var frames: [PresentedFrame] = []
    private var vsyncTicks: [VSyncTick] = []
    private var busyTurns: [(startTs: UInt64, endTs: UInt64, durationMs: Double)] = []
    private var vsyncGeneration: UInt64 = 0
    private var lastVSyncWakeupAt: UInt64?
    private var lastExpectedVSyncMs: Double?
    private var lastPresentedVSyncGen: UInt64?
    private var slotAnchorTs: UInt64?
    private var lastPresentedSlot: UInt64 = 0
    private var totalIdleGapCount = 0

    init(screenHz: Int = 60, requiresOnTimeVSyncForPauseCut: Bool = true) {
        self.screenHz = DebugFrameTimeTone.normalizedScreenHz(screenHz)
        self.requiresOnTimeVSyncForPauseCut = requiresOnTimeVSyncForPauseCut
    }

    var vsyncPeriodMs: Double { DebugFrameTimeTone.vsyncPeriodMs(screenHz: screenHz) }
    var vsyncPeriodNs: UInt64 { UInt64((vsyncPeriodMs * 1_000_000.0).rounded()) }
    var warningThresholdMs: Double { DebugFrameTimeTone.warningThresholdMs(screenHz: screenHz) }
    var pauseGapThresholdNs: UInt64 { DebugFrameTimeTone.pauseGapThresholdNs(screenHz: screenHz) }
    var idleGapCount: Int { totalIdleGapCount }

    mutating func clearVSyncTracking() { lastVSyncWakeupAt = nil; lastExpectedVSyncMs = nil }

    mutating func reset() {
        frames.removeAll(keepingCapacity: true)
        vsyncTicks.removeAll(keepingCapacity: true)
        busyTurns.removeAll(keepingCapacity: true)
        vsyncGeneration = 0
        lastVSyncWakeupAt = nil
        lastExpectedVSyncMs = nil
        lastPresentedVSyncGen = nil
        slotAnchorTs = nil
        lastPresentedSlot = 0
        totalIdleGapCount = 0
    }

    @discardableResult
    mutating func recordEffectiveFrame(
        at ts: UInt64, isContinuousTransition: Bool = false, currentTurnElapsedNs: UInt64 = 0, prunesWindow: Bool = true
    ) -> FrameDecision {
        defer { if prunesWindow { prune(nowNs: ts) } }
        let periodNs = vsyncPeriodNs
        guard let lastIdx = frames.indices.last else {
            beginSegment(at: ts)
            return FrameDecision(didCommitNewFrame: true, intervalMs: nil, wasIdlePauseGap: false)
        }
        let lastTs = frames[lastIdx].ts
        guard ts >= lastTs else { return FrameDecision(didCommitNewFrame: false, intervalMs: nil, wasIdlePauseGap: false) }
        let gapNs = ts - lastTs

        // 1. Coalesce multiple mutations within one screen VSync period into 1 presented frame.
        let hasLiveVSync = lastVSyncWakeupAt.map { ts >= $0 && (ts - $0) <= pauseGapThresholdNs } ?? false
        let anchor = slotAnchorTs ?? lastTs
        let slot = ts >= anchor ? ((ts - anchor) + periodNs / 6) / periodNs : 0
        let sameVSyncCycle = hasLiveVSync
            ? (lastPresentedVSyncGen == vsyncGeneration && gapNs < periodNs)
            : (slot <= lastPresentedSlot)
        if sameVSyncCycle {
            frames[lastIdx].lastMutationAt = ts
            return FrameDecision(didCommitNewFrame: false, intervalMs: nil, wasIdlePauseGap: false)
        }

        // 2. Hard idle timeout starts a fresh burst unless a real stall bridged the gap.
        let stalledAcrossGap = hasRealStallCovering(from: lastTs, to: ts, currentTurnElapsedNs: currentTurnElapsedNs)
        if gapNs >= Self.idleTimeoutNs && !stalledAcrossGap {
            if prunesWindow { frames.removeAll(keepingCapacity: true); vsyncTicks.removeAll(keepingCapacity: true); busyTurns.removeAll(keepingCapacity: true) }
            beginSegment(at: ts)
            return FrameDecision(didCommitNewFrame: true, intervalMs: nil, wasIdlePauseGap: false)
        }

        // 3. Cut healthy stepped-wheel input pause gaps; preserve real stalls and continuous transitions.
        if !isContinuousTransition, gapNs > pauseGapThresholdNs,
           !stalledAcrossGap,
           (!requiresOnTimeVSyncForPauseCut || vsyncTicks.contains { $0.ts > lastTs && $0.ts < ts && $0.isOnTime })
        {
            totalIdleGapCount += 1
            beginSegment(at: ts)
            return FrameDecision(didCommitNewFrame: true, intervalMs: nil, wasIdlePauseGap: true)
        }

        // 4. Genuine new presented frame.
        let rawGapMs = Double(gapNs) / 1_000_000.0
        let intervalMs = rawGapMs < vsyncPeriodMs * 0.5 ? vsyncPeriodMs : rawGapMs
        lastPresentedSlot = slot; lastPresentedVSyncGen = vsyncGeneration
        frames.append(PresentedFrame(ts: ts, lastMutationAt: ts, buildNs: 0, intervalMs: intervalMs))
        return FrameDecision(didCommitNewFrame: true, intervalMs: intervalMs, wasIdlePauseGap: false)
    }

    /// Wall-clock main-thread VSync wakeup (never `targetTimestamp - timestamp` as frame time);
    /// `expectedIntervalMs` carries ProMotion's scheduled cadence so intentional power-saving
    /// refresh drops are treated as healthy responses instead of false stalls.
    mutating func recordVSyncWakeup(at ts: UInt64, expectedIntervalMs: Double? = nil, prunesWindow: Bool = true) {
        guard let lastTs = frames.last?.ts, ts >= lastTs else { clearVSyncTracking(); return }
        vsyncGeneration &+= 1
        let activeNow = (ts - lastTs) < Self.idleTimeoutNs
        let scheduledMs = expectedIntervalMs.flatMap { $0.isFinite && $0 > 0 ? max(vsyncPeriodMs, $0) : nil } ?? vsyncPeriodMs
        let effectiveExpectedMs = max(scheduledMs, lastExpectedVSyncMs ?? vsyncPeriodMs)
        let allowedMs = max(warningThresholdMs, effectiveExpectedMs * 1.35)
        if let prev = lastVSyncWakeupAt {
            guard ts >= prev else { return }
            let deltaMs = Double(ts - prev) / 1_000_000.0
            let activeBefore = prev >= lastTs && (prev - lastTs) < Self.idleTimeoutNs
            let isOnTime = deltaMs <= allowedMs
            if activeNow || (activeBefore && !isOnTime) {
                vsyncTicks.append(VSyncTick(ts: ts, deltaMs: deltaMs, isOnTime: isOnTime))
                lastVSyncWakeupAt = activeNow ? ts : nil
                lastExpectedVSyncMs = activeNow ? scheduledMs : nil
            } else { clearVSyncTracking() }
        } else if activeNow {
            let sinceMs = Double(ts - lastTs) / 1_000_000.0
            vsyncTicks.append(VSyncTick(ts: ts, deltaMs: sinceMs, isOnTime: sinceMs <= allowedMs))
            lastVSyncWakeupAt = ts
            lastExpectedVSyncMs = scheduledMs
        }
        if prunesWindow { prune(nowNs: ts) }
    }

    mutating func recordMainThreadTurnBusy(durationNs: UInt64, finishedAt ts: UInt64, prunesWindow: Bool = true) {
        guard durationNs > 0 else { return }
        let startTs = ts >= durationNs ? (ts - durationNs) : 0
        busyTurns.append((startTs, ts, Double(durationNs) / 1_000_000.0))
        if let lastIdx = frames.indices.last {
            let lastMut = frames[lastIdx].lastMutationAt
            let sameCycle = lastPresentedVSyncGen == nil || vsyncGeneration == lastPresentedVSyncGen
            if (startTs <= lastMut && ts >= lastMut) || (sameCycle && startTs >= lastMut && (startTs - lastMut) <= vsyncPeriodNs) {
                frames[lastIdx].buildNs &+= durationNs
            }
        }
        if prunesWindow { prune(nowNs: ts) }
    }

    func isIdle(at nowNs: UInt64) -> Bool {
        guard let last = frames.last?.ts, nowNs >= last else { return true }
        return (nowNs - last) >= Self.idleTimeoutNs
    }

    mutating func snapshot(at nowNs: UInt64) -> DebugFPSHUDSnapshot {
        prune(nowNs: nowNs)
        guard !isIdle(at: nowNs) else { return .idle }
        let fpsCutoff = nowNs >= Self.fpsWindowNs ? (nowNs - Self.fpsWindowNs) : 0
        let periodMs = vsyncPeriodMs, maxFPS = Double(screenHz)
        var ivSum = 0.0, ivCount = 0, discSum = 0.0, discCount = 0, peakMs = 0.0
        for f in frames {
            let buildMs = Double(f.buildNs) / 1_000_000.0
            if let iv = f.intervalMs {
                peakMs = max(peakMs, max(iv, buildMs))
                if f.ts >= fpsCutoff { ivSum += iv; ivCount += 1 }
            } else if f.buildNs > 0 {
                let eff = max(periodMs, buildMs)
                peakMs = max(peakMs, eff)
                if f.ts >= fpsCutoff { discSum += eff; discCount += 1 }
            }
        }
        let rawFPS: Double
        if ivCount > 0, ivSum > 0 { rawFPS = (Double(ivCount) * 1_000.0) / ivSum }
        else if discCount > 0, discSum > 0 { rawFPS = (Double(discCount) * 1_000.0) / discSum }
        else { return .idle }
        for tick in vsyncTicks where !tick.isOnTime { peakMs = max(peakMs, tick.deltaMs) }
        for turn in busyTurns where turn.durationMs > warningThresholdMs { peakMs = max(peakMs, turn.durationMs) }
        let fps = min(maxFPS, rawFPS)
        return DebugFPSHUDSnapshot(
            isActive: true, effectiveFPS: fps, peakFrameTimeMs: peakMs,
            fpsText: "\(max(1, Int(fps.rounded())))",
            frameTimeText: String(format: "%.1fms", peakMs),
            tone: DebugFrameTimeTone.classify(frameTimeMs: peakMs, screenHz: screenHz)
        )
    }

    func sessionSummary() -> (effectiveFrames: Int, metrics: DebugFrameIntervalMetrics, idleGaps: Int, frameBuildAvgMs: Double, frameBuildMaxMs: Double) {
        let buildsMs = frames.compactMap { $0.buildNs > 0 ? Double($0.buildNs) / 1_000_000.0 : nil }
        let buildAvg = buildsMs.isEmpty ? 0 : buildsMs.reduce(0, +) / Double(buildsMs.count)
        let buildMax = buildsMs.max() ?? 0
        var samples = frames.compactMap(\.intervalMs)
        if samples.isEmpty, !buildsMs.isEmpty {
            samples = buildsMs.map { max(vsyncPeriodMs, $0) }
        } else {
            for idx in frames.indices where frames[idx].buildNs > 0 {
                let followedByInterval = (idx + 1 < frames.count) && frames[idx + 1].intervalMs != nil
                if !followedByInterval {
                    let buildMs = Double(frames[idx].buildNs) / 1_000_000.0
                    if buildMs > warningThresholdMs { samples.append(buildMs) }
                }
            }
        }
        return (frames.count, DebugFrameIntervalMetrics.compute(from: samples, screenHz: screenHz), totalIdleGapCount, buildAvg, buildMax)
    }

    private mutating func beginSegment(at ts: UInt64) {
        slotAnchorTs = ts; lastPresentedSlot = 0; lastPresentedVSyncGen = vsyncGeneration
        frames.append(PresentedFrame(ts: ts, lastMutationAt: ts, buildNs: 0, intervalMs: nil))
    }

    private func hasRealStallCovering(from startTs: UInt64, to endTs: UInt64, currentTurnElapsedNs: UInt64) -> Bool {
        guard endTs > startTs else { return false }
        let gapNs = endTs - startTs
        let requiredMs = max(warningThresholdMs, (Double(gapNs) / 1_000_000.0) * 0.6)
        if Double(min(currentTurnElapsedNs, gapNs)) / 1_000_000.0 >= requiredMs { return true }
        for turn in busyTurns where turn.endTs > startTs && turn.startTs < endTs {
            let overlapNs = min(turn.endTs, endTs) - max(turn.startTs, startTs)
            if Double(overlapNs) / 1_000_000.0 >= requiredMs { return true }
        }
        for tick in vsyncTicks where !tick.isOnTime && tick.ts > startTs && tick.ts <= endTs {
            let deltaNs = UInt64((tick.deltaMs * 1_000_000.0).rounded())
            let tickStart = tick.ts >= deltaNs ? (tick.ts - deltaNs) : 0
            let overlapNs = min(tick.ts, endTs) - max(tickStart, startTs)
            if Double(overlapNs) / 1_000_000.0 >= requiredMs { return true }
        }
        return false
    }

    private mutating func prune(nowNs: UInt64) {
        let cutoff = nowNs >= Self.peakWindowNs ? (nowNs - Self.peakWindowNs) : 0
        Self.dropPrefix(&frames) { $0.ts >= cutoff }
        Self.dropPrefix(&vsyncTicks) { $0.ts >= cutoff }
        Self.dropPrefix(&busyTurns) { $0.endTs >= cutoff }
    }

    private static func dropPrefix<T>(_ array: inout [T], keeping predicate: (T) -> Bool) {
        if let idx = array.firstIndex(where: predicate) { if idx > 0 { array.removeFirst(idx) } }
        else { array.removeAll(keepingCapacity: true) }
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
    private static let workbenchCoverGridSurfaces: Set<String> = [
        "recent_videos", "recent_excerpts", "library_overview", "library_directory", "excerpt_overview"
    ]

    private struct ScrollSession {
        var surface: String, itemCount: Int, isWindowed: Bool, lastFrameAt: UInt64
        var pacing: DebugEffectiveFrameMeter
        var rlMaxNs: UInt64 = 0, hostLayouts = 0, hostLayoutMaxNs: UInt64 = 0
        var viewportChanges = 0, viewportNoops = 0, gridBodyEvals = 0, branchFlips = 0
        var windowAdds = 0, windowRemoves = 0
        var coverMake = 0, coverDismantle = 0, coverUpdate = 0
        var probeMake = 0, probeDismantle = 0, probeUpdate = 0
        var coverDecoded = 0, coverCacheHits = 0, anchorCaptures = 0, programmaticWrites = 0

        init(surface: String, screenHz: Int, itemCount: Int, isWindowed: Bool, startedAt: UInt64, currentTurnElapsedNs: UInt64) {
            self.surface = surface; self.itemCount = itemCount; self.isWindowed = isWindowed; self.lastFrameAt = startedAt
            var meter = DebugEffectiveFrameMeter(screenHz: screenHz, requiresOnTimeVSyncForPauseCut: false)
            meter.recordEffectiveFrame(at: startedAt, isContinuousTransition: false, currentTurnElapsedNs: currentTurnElapsedNs, prunesWindow: false)
            self.pacing = meter
        }

        mutating func recordFrame(at ts: UInt64, screenHz: Int, itemCount: Int, isWindowed: Bool, currentTurnElapsedNs: UInt64) {
            self.itemCount = itemCount; self.isWindowed = isWindowed; self.lastFrameAt = max(self.lastFrameAt, ts)
            pacing.screenHz = screenHz
            pacing.recordEffectiveFrame(at: ts, isContinuousTransition: false, currentTurnElapsedNs: currentTurnElapsedNs, prunesWindow: false)
        }

        func logFields() -> [(String, String)] {
            let s = pacing.sessionSummary()
            let m = s.metrics
            let ms: (Double) -> String = DebugInteractionLatencyProbe.formatMilliseconds
            return [
                ("surface", surface), ("screen_hz", "\(pacing.screenHz)"),
                ("item_count", "\(itemCount)"), ("windowed", isWindowed ? "1" : "0"),
                ("effective_frames", "\(s.effectiveFrames)"),
                ("effective_fps", String(format: "%.1f", m.effectiveFPS)),
                ("low_1pct_fps", String(format: "%.1f", m.low1PctFPS)),
                ("avg_frame_ms", ms(m.avgFrameMs)), ("p95_frame_ms", ms(m.p95FrameMs)),
                ("peak_frame_ms", ms(m.peakFrameMs)), ("dropped_frames", "\(m.droppedFrameCount)"),
                ("idle_gaps", "\(s.idleGaps)"),
                ("frame_build_avg_ms", ms(s.frameBuildAvgMs)), ("frame_build_max_ms", ms(s.frameBuildMaxMs)),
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
        var isHUDActive = false
        var hudFrameCallback: (@Sendable (UInt64, Bool) -> Void)?
        var hudTurnBusyCallback: (@Sendable (UInt64, UInt64) -> Void)?
    }

    private static let state = State()

    private static func withLock<T>(_ body: (State) -> T) -> T {
        state.lock.lock(); defer { state.lock.unlock() }
        return body(state)
    }

    static var needsMainThreadTelemetry: Bool {
        withLock { $0.activeScroll != nil || $0.activeAftermath != nil || $0.isHUDActive }
    }
    static var needsHostingLayoutMeasurement: Bool { withLock { $0.activeScroll != nil } }

    static func reset() {
        withLock { s in
            s.activeScroll = nil; s.scrollSettleScheduled = false; s.activeAftermath = nil
            s.trackingNavFirstFrame = false; s.navCoverMakes = 0; s.navProbeMakes = 0
            s.isHUDActive = false
        }
        DebugInteractionLatencyProbe.syncDebugTelemetryObservers()
    }

    static func setHUDCallbacks(
        onFrame: (@Sendable (UInt64, Bool) -> Void)?,
        onTurnBusy: (@Sendable (UInt64, UInt64) -> Void)?
    ) {
        withLock { $0.hudFrameCallback = onFrame; $0.hudTurnBusyCallback = onTurnBusy }
    }

    static func setHUDActive(_ active: Bool) {
        let changed = withLock { s -> Bool in
            guard s.isHUDActive != active else { return false }
            s.isHUDActive = active
            return true
        }
        if changed { DebugInteractionLatencyProbe.syncDebugTelemetryObservers() }
    }

    static func notifyEffectiveHUDFrame(
        at ts: UInt64 = DebugInteractionLatencyProbe.now(),
        isContinuousTransition: Bool = false
    ) {
        withLock { $0.hudFrameCallback }?(ts, isContinuousTransition)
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
        guard DebugInteractionLatencyProbe.isEnabled, workbenchCoverGridSurfaces.contains(surface) else { return }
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

    static func recordGridScrollFrame(
        surface: String,
        screenHz: Int = 60,
        itemCount: Int,
        isWindowed: Bool,
        at ts: UInt64 = DebugInteractionLatencyProbe.now()
    ) {
        notifyEffectiveHUDFrame(at: ts, isContinuousTransition: false)
        guard DebugInteractionLatencyProbe.isEnabled else { return }
        let turnElapsedNs = DebugInteractionLatencyProbe.currentRunLoopTurnElapsedNs(at: ts)
        let result = withLock { s -> (prevFields: [(String, String)]?, syncObservers: Bool, scheduleSettle: Bool) in
            var prev: [(String, String)]?
            var sync = false
            if var existing = s.activeScroll {
                if existing.surface != surface {
                    prev = existing.logFields()
                    s.activeScroll = ScrollSession(surface: surface, screenHz: screenHz, itemCount: itemCount, isWindowed: isWindowed, startedAt: ts, currentTurnElapsedNs: turnElapsedNs)
                } else {
                    existing.recordFrame(at: ts, screenHz: screenHz, itemCount: itemCount, isWindowed: isWindowed, currentTurnElapsedNs: turnElapsedNs)
                    s.activeScroll = existing
                }
            } else {
                s.activeScroll = ScrollSession(surface: surface, screenHz: screenHz, itemCount: itemCount, isWindowed: isWindowed, startedAt: ts, currentTurnElapsedNs: turnElapsedNs)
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

    static func recordHUDVSyncWakeup(at ts: UInt64, expectedIntervalMs: Double? = nil) {
        withLock { s in
            guard var scroll = s.activeScroll else { return }
            scroll.pacing.recordVSyncWakeup(at: ts, expectedIntervalMs: expectedIntervalMs, prunesWindow: false)
            s.activeScroll = scroll
        }
    }

    static func recordMainThreadTurnBusy(durationNs: UInt64, finishedAt ts: UInt64 = DebugInteractionLatencyProbe.now()) {
        guard durationNs > 0 else { return }
        let hudCallback = withLock { s -> (@Sendable (UInt64, UInt64) -> Void)? in
            if var scroll = s.activeScroll {
                scroll.rlMaxNs = max(scroll.rlMaxNs, durationNs)
                scroll.pacing.recordMainThreadTurnBusy(durationNs: durationNs, finishedAt: ts, prunesWindow: false)
                s.activeScroll = scroll
            }
            if let cur = s.activeAftermath?.rlMaxNs, durationNs > cur { s.activeAftermath?.rlMaxNs = durationNs }
            return s.isHUDActive ? s.hudTurnBusyCallback : nil
        }
        hudCallback?(durationNs, ts)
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
    private var meter: DebugEffectiveFrameMeter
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

    private static func resolvedScreenHz(for window: NSWindow?) -> Int {
        DebugFrameTimeTone.normalizedScreenHz(
            window?.screen?.maximumFramesPerSecond ?? NSScreen.main?.maximumFramesPerSecond ?? 60
        )
    }

    private init(hostWindow: NSWindow) {
        self.hostWindow = hostWindow
        self.meter = DebugEffectiveFrameMeter(screenHz: Self.resolvedScreenHz(for: hostWindow))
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
        center.addObserver(self, selector: #selector(handleScreenChanged(_:)), name: NSWindow.didChangeScreenNotification, object: hostWindow)
        center.addObserver(self, selector: #selector(handleScreenChanged(_:)), name: NSWindow.didChangeScreenProfileNotification, object: hostWindow)
        center.addObserver(self, selector: #selector(handleWindowWillClose(_:)), name: NSWindow.willCloseNotification, object: hostWindow)
        center.addObserver(self, selector: #selector(handleClipBoundsChanged(_:)), name: NSView.boundsDidChangeNotification, object: nil)
        DebugGridScrollDiagnostics.setHUDCallbacks(
            onFrame: { [weak self] ts, isContinuous in
                if Thread.isMainThread { MainActor.assumeIsolated { self?.handleEffectiveFrame(at: ts, isContinuousTransition: isContinuous) } }
                else { DispatchQueue.main.async { self?.handleEffectiveFrame(at: ts, isContinuousTransition: isContinuous) } }
            },
            onTurnBusy: { [weak self] durationNs, ts in
                if Thread.isMainThread { MainActor.assumeIsolated { self?.handleMainThreadTurnBusy(durationNs: durationNs, finishedAt: ts) } }
                else { DispatchQueue.main.async { self?.handleMainThreadTurnBusy(durationNs: durationNs, finishedAt: ts) } }
            }
        )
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
            DebugGridScrollDiagnostics.setHUDCallbacks(onFrame: nil, onTurnBusy: nil)
            NotificationCenter.default.removeObserver(self)
        } else {
            syncBackingScale()
            syncScreenRefreshRate()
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

    private func syncScreenRefreshRate() {
        meter.screenHz = Self.resolvedScreenHz(for: window ?? hostWindow)
    }

    @objc private func handleScreenChanged(_ _: Notification) { syncScreenRefreshRate() }

    @objc private func handleFullscreenChanged(_ _: Notification) {
        if let superview, superview.subviews.last !== self { superview.addSubview(self, positioned: .above, relativeTo: nil) }
        syncScreenRefreshRate()
        syncFrameToTopRight()
    }

    @objc private func handleWindowWillClose(_ _: Notification) {
        teardownDrivers()
        DebugGridScrollDiagnostics.setHUDCallbacks(onFrame: nil, onTurnBusy: nil)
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
        let isContinuous = hostWindow.inLiveResize || (hostWindow as? CueSeekerWindow)?.isSizeTransitionFrozen() == true
        handleEffectiveFrame(at: DebugInteractionLatencyProbe.now(), isContinuousTransition: isContinuous)
    }

    private func handleEffectiveFrame(at ts: UInt64, isContinuousTransition: Bool) {
        let turnElapsed = DebugInteractionLatencyProbe.currentRunLoopTurnElapsedNs(at: ts)
        meter.recordEffectiveFrame(at: ts, isContinuousTransition: isContinuousTransition, currentTurnElapsedNs: turnElapsed)
        DebugGridScrollDiagnostics.setHUDActive(true)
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
        renderIfThrottledWindowReady(at: ts)
    }

    private func handleMainThreadTurnBusy(durationNs: UInt64, finishedAt ts: UInt64) {
        meter.recordMainThreadTurnBusy(durationNs: durationNs, finishedAt: ts)
        renderIfThrottledWindowReady(at: ts)
    }

    private func renderIfThrottledWindowReady(at ts: UInt64) {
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

    private func teardownDrivers() {
        stopDisplayLink()
        refreshTimer?.invalidate()
        refreshTimer = nil
        meter.reset()
        DebugGridScrollDiagnostics.setHUDActive(false)
    }

    @available(macOS 14.0, *)
    @objc private func handleDisplayLink(_ sender: AnyObject) {
        guard displayLink != nil else { return }
        let nowNs = DebugInteractionLatencyProbe.now()
        let rawScheduledMs = (sender as? CADisplayLink).map { ($0.targetTimestamp - $0.timestamp) * 1_000.0 }
        let expectedMs = rawScheduledMs.flatMap { $0.isFinite && $0 > 0 ? max(meter.vsyncPeriodMs, $0) : nil } ?? meter.vsyncPeriodMs
        meter.recordVSyncWakeup(at: nowNs, expectedIntervalMs: expectedMs)
        DebugGridScrollDiagnostics.recordHUDVSyncWakeup(at: nowNs, expectedIntervalMs: expectedMs)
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
