#if DEBUG
import CueSeekerCore
import Foundation
import XCTest
@testable import CueSeekerApp

@MainActor
final class DebugGridScrollDiagnosticsAndFPSHUDTests: XCTestCase {
    override func setUp() {
        super.setUp()
        DebugInteractionLatencyProbe.reset()
    }

    override func tearDown() {
        DebugInteractionLatencyProbe.reset()
        super.tearDown()
    }

    func testLaunchConfigSwitchParsingBoundaries() {
        XCTAssertFalse(DebugFPSHUDLaunchConfig.isEnabled(arguments: ["CueSeeker"], environment: [:]))
        XCTAssertTrue(DebugFPSHUDLaunchConfig.isEnabled(arguments: ["CueSeeker", "--debug-fps-hud"], environment: [:]))
        XCTAssertTrue(DebugFPSHUDLaunchConfig.isEnabled(arguments: ["CueSeeker"], environment: ["CUESEEKER_DEBUG_FPS_HUD": "1"]))
        XCTAssertTrue(DebugFPSHUDLaunchConfig.isEnabled(arguments: ["CueSeeker"], environment: ["CUESEEKER_DEBUG_FPS_HUD": "  TrUe \n"]))
        for disabled in ["", "   ", "0", "false", "FALSE", "yes", "on", "2", "true1"] {
            XCTAssertFalse(DebugFPSHUDLaunchConfig.isEnabled(arguments: ["CueSeeker"], environment: ["CUESEEKER_DEBUG_FPS_HUD": disabled]))
        }
    }

    func testAlertToneThresholdsInclude60HzJitterTolerance() {
        // 120Hz: standard 16.7ms / 33.3ms.
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: nil, screenHz: 120), .neutral)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 16.7, screenHz: 120), .neutral)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 16.71, screenHz: 120), .warning)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 33.3, screenHz: 120), .warning)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 33.31, screenHz: 120), .critical)

        // 60Hz: warning threshold = 16.6667 * 1.25 = 20.833ms so normal 17–20.8ms jitter stays neutral.
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 17.5, screenHz: 60), .neutral)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 20.8, screenHz: 60), .neutral)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 20.9, screenHz: 60), .warning)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 33.3, screenHz: 60), .warning)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 33.4, screenHz: 60), .critical)
    }

    func testSameVSyncDragCoalescesFramesCapsAtScreenHzAndSumsBuildTime() {
        var meter = DebugEffectiveFrameMeter(screenHz: 60)
        let t0: UInt64 = 1_000_000_000
        let periodNs: UInt64 = 16_666_667

        // Simulate 200Hz (every 5ms) scrollbar drag events across 6 VSync periods on a 60Hz display.
        var committed = 0
        for step in 0...20 {
            let ts = t0 + UInt64(step) * 5_000_000
            if step > 0, (step * 5_000_000) % Int(periodNs) < 5_000_000 {
                meter.recordVSyncWakeup(at: ts)
            }
            let decision = meter.recordEffectiveFrame(at: ts)
            if decision.didCommitNewFrame { committed += 1 }
            meter.recordMainThreadTurnBusy(durationNs: 1_500_000, finishedAt: ts + 1_500_000)
        }

        XCTAssertLessThanOrEqual(committed, 7)
        let snap = meter.snapshot(at: t0 + 105_000_000)
        XCTAssertTrue(snap.isActive)
        XCTAssertLessThanOrEqual(snap.effectiveFPS ?? 0, 60.0)
        XCTAssertEqual(snap.fpsText, "60")
        XCTAssertEqual(snap.tone, .neutral)

        // Multiple drag turns within 1 VSync cycle accumulate into that single frame's build time.
        let summary = meter.sessionSummary()
        XCTAssertGreaterThanOrEqual(summary.frameBuildMaxMs, 3.0)
    }

    func testSteppedWheelPauseWithHealthyVSyncCutsSegmentWithoutFalseRed() {
        var meter = DebugEffectiveFrameMeter(screenHz: 60)
        let t0: UInt64 = 1_000_000_000
        let periodNs: UInt64 = 16_666_667

        // Notch 1: smooth 2ms table frame.
        meter.recordEffectiveFrame(at: t0)
        meter.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 2_000_000)

        // Finger pauses 200ms while display refreshes cleanly every 16.67ms.
        for tick in 1...11 {
            meter.recordVSyncWakeup(at: t0 + UInt64(tick) * periodNs)
        }

        // Notch 2 at +200ms: must cut segment as idle gap instead of reporting 5 FPS / 200.0ms red.
        let decision = meter.recordEffectiveFrame(at: t0 + 200_000_000)
        XCTAssertTrue(decision.didCommitNewFrame)
        XCTAssertTrue(decision.wasIdlePauseGap)
        XCTAssertNil(decision.intervalMs)
        XCTAssertEqual(meter.idleGapCount, 1)

        meter.recordMainThreadTurnBusy(durationNs: 2_500_000, finishedAt: t0 + 202_500_000)
        let snap = meter.snapshot(at: t0 + 205_000_000)
        XCTAssertTrue(snap.isActive)
        XCTAssertEqual(snap.fpsText, "60")
        XCTAssertEqual(snap.frameTimeText, "16.7ms")
        XCTAssertEqual(snap.tone, .neutral)
    }

    func testRealStallAndContinuousTransitionPreserveLongIntervals() {
        let t0: UInt64 = 1_000_000_000

        // Case A: Long main-thread block covering a 150ms gap must NOT be cut as an idle pause.
        var stalledMeter = DebugEffectiveFrameMeter(screenHz: 60)
        stalledMeter.recordEffectiveFrame(at: t0)
        stalledMeter.recordMainThreadTurnBusy(durationNs: 140_000_000, finishedAt: t0 + 140_000_000)
        let stallDecision = stalledMeter.recordEffectiveFrame(at: t0 + 150_000_000)
        XCTAssertFalse(stallDecision.wasIdlePauseGap)
        XCTAssertEqual(stallDecision.intervalMs ?? 0, 150.0, accuracy: 0.1)
        let stallSnap = stalledMeter.snapshot(at: t0 + 155_000_000)
        XCTAssertEqual(stallSnap.tone, .critical)
        XCTAssertEqual(stallSnap.frameTimeText, "150.0ms")
        XCTAssertLessThan(stallSnap.effectiveFPS ?? 60, 10.0)

        // Case B: Missing on-time VSync ticks across an 80ms gap (blocked display link) must be preserved.
        var noVSyncMeter = DebugEffectiveFrameMeter(screenHz: 60)
        noVSyncMeter.recordEffectiveFrame(at: t0)
        let noVSyncDecision = noVSyncMeter.recordEffectiveFrame(at: t0 + 80_000_000)
        XCTAssertFalse(noVSyncDecision.wasIdlePauseGap)
        XCTAssertEqual(noVSyncDecision.intervalMs ?? 0, 80.0, accuracy: 0.1)

        // Case C: Continuous size transition never cuts long gaps even if VSync ticked.
        var resizeMeter = DebugEffectiveFrameMeter(screenHz: 60)
        resizeMeter.recordEffectiveFrame(at: t0, isContinuousTransition: true)
        resizeMeter.recordVSyncWakeup(at: t0 + 16_666_667)
        resizeMeter.recordVSyncWakeup(at: t0 + 33_333_334)
        let resizeDecision = resizeMeter.recordEffectiveFrame(at: t0 + 60_000_000, isContinuousTransition: true)
        XCTAssertFalse(resizeDecision.wasIdlePauseGap)
        XCTAssertEqual(resizeDecision.intervalMs ?? 0, 60.0, accuracy: 0.1)
    }

    func testSingleNotchBuildTimeFallbackAndIdleReset() {
        let t0: UInt64 = 1_000_000_000

        // Idle VSync ticks alone never report fake full FPS.
        var idleMeter = DebugEffectiveFrameMeter(screenHz: 120)
        for i in 0..<24 { idleMeter.recordVSyncWakeup(at: t0 + UInt64(i) * 8_333_333) }
        XCTAssertEqual(idleMeter.snapshot(at: t0 + 200_000_000), .idle)

        // Single discrete smooth frame (2ms build on 60Hz) resolves to 60 FPS / 16.7ms neutral.
        var smoothMeter = DebugEffectiveFrameMeter(screenHz: 60)
        smoothMeter.recordEffectiveFrame(at: t0)
        smoothMeter.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 2_000_000)
        let smoothSnap = smoothMeter.snapshot(at: t0 + 10_000_000)
        XCTAssertTrue(smoothSnap.isActive)
        XCTAssertEqual(smoothSnap.fpsText, "60")
        XCTAssertEqual(smoothSnap.frameTimeText, "16.7ms")
        XCTAssertEqual(smoothSnap.tone, .neutral)

        // After idle timeout passes, meter returns cleanly to "--".
        XCTAssertEqual(smoothMeter.snapshot(at: t0 + 400_000_000), .idle)

        // Single discrete sluggish frame (45ms build on 60Hz) immediately exposes 22 FPS / 45.0ms red.
        var laggyMeter = DebugEffectiveFrameMeter(screenHz: 60)
        laggyMeter.recordEffectiveFrame(at: t0)
        laggyMeter.recordMainThreadTurnBusy(durationNs: 45_000_000, finishedAt: t0 + 45_000_000)
        let laggySnap = laggyMeter.snapshot(at: t0 + 50_000_000)
        XCTAssertTrue(laggySnap.isActive)
        XCTAssertEqual(laggySnap.fpsText, "22")
        XCTAssertEqual(laggySnap.frameTimeText, "45.0ms")
        XCTAssertEqual(laggySnap.tone, .critical)
    }

    func testFrameIntervalMetricsRespects60HzDropThresholdAndCapsAtScreenHz() {
        // On 60Hz, 17.5ms is within 20.83ms tolerance (not dropped); 25ms and 50ms are dropped.
        let intervals = Array(repeating: 17.5, count: 98) + [25.0, 50.0]
        let metrics = DebugFrameIntervalMetrics.compute(from: intervals, screenHz: 60)
        XCTAssertLessThanOrEqual(metrics.effectiveFPS, 60.0)
        XCTAssertEqual(metrics.low1PctFPS, 20.0, accuracy: 0.01)
        XCTAssertEqual(metrics.p95FrameMs, 17.5, accuracy: 0.001)
        XCTAssertEqual(metrics.peakFrameMs, 50.0, accuracy: 0.001)
        XCTAssertEqual(metrics.droppedFrameCount, 2)
        XCTAssertLessThanOrEqual(metrics.low1PctFPS, metrics.effectiveFPS)
    }

    func testGridEvaluationTrackerDetectsNoopBranchFlipAndWindowChurn() {
        var tracker = DebugGridEvaluationTracker()
        XCTAssertNil(tracker.evaluate(activeRange: 0...23, allRowsDecodeActive: false, isWindowed: false))

        tracker.noteViewportBandChanged()
        XCTAssertEqual(
            tracker.evaluate(activeRange: 0...23, allRowsDecodeActive: false, isWindowed: false),
            DebugGridEvaluationDelta(isViewportNoop: true, didFlipBranch: false, windowAddedCount: 0, windowRemovedCount: 0)
        )

        tracker.noteViewportBandChanged()
        XCTAssertEqual(
            tracker.evaluate(activeRange: 0...39, allRowsDecodeActive: true, isWindowed: false),
            DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: true, windowAddedCount: 0, windowRemovedCount: 0)
        )

        tracker.reset()
        XCTAssertNil(tracker.evaluate(activeRange: 0...29, allRowsDecodeActive: false, isWindowed: true))
        tracker.noteViewportBandChanged()
        XCTAssertEqual(
            tracker.evaluate(activeRange: 10...44, allRowsDecodeActive: false, isWindowed: true),
            DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: false, windowAddedCount: 15, windowRemovedCount: 10)
        )
    }

    func testScrollSessionSummaryIncludesCalibratedMetricsAndAllSurfacesAndAftermath() async {
        final class EventBox: @unchecked Sendable {
            private let lock = NSLock()
            var items: [DebugInteractionLatencyProbe.LoggedEvent] = []
            func append(_ event: DebugInteractionLatencyProbe.LoggedEvent) { lock.lock(); items.append(event); lock.unlock() }
            func clear() { lock.lock(); items.removeAll(); lock.unlock() }
            var snapshot: [DebugInteractionLatencyProbe.LoggedEvent] { lock.lock(); defer { lock.unlock() }; return items }
        }
        let events = EventBox()
        DebugInteractionLatencyProbe.setEventObserver { events.append($0) }

        let t0 = DebugInteractionLatencyProbe.now()
        // Frame 1 with 2 rapid same-VSync drag callbacks coalesced on 60Hz (build 1.5 + 2.0 = 3.5ms).
        DebugGridScrollDiagnostics.recordGridScrollFrame(surface: "playback_overlay_episodes", screenHz: 60, itemCount: 48, isWindowed: false, at: t0)
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 1_500_000, finishedAt: t0 + 1_500_000)
        DebugGridScrollDiagnostics.recordGridScrollFrame(surface: "playback_overlay_episodes", screenHz: 60, itemCount: 48, isWindowed: false, at: t0 + 5_000_000)
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 7_000_000)

        // Frame 2 after 18ms (within 60Hz tolerance, not dropped).
        DebugGridScrollDiagnostics.recordGridScrollFrame(surface: "playback_overlay_episodes", screenHz: 60, itemCount: 48, isWindowed: false, at: t0 + 18_000_000)
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 2_500_000, finishedAt: t0 + 20_500_000)

        // Healthy 150ms wheel pause -> cut as idle_gaps = 1.
        DebugGridScrollDiagnostics.recordGridScrollFrame(surface: "playback_overlay_episodes", screenHz: 60, itemCount: 48, isWindowed: false, at: t0 + 168_000_000)
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 28_500_000, finishedAt: t0 + 196_500_000)

        // Real 35ms stall after long 28.5ms build -> dropped_frames = 1.
        DebugGridScrollDiagnostics.recordGridScrollFrame(surface: "playback_overlay_episodes", screenHz: 60, itemCount: 48, isWindowed: false, at: t0 + 203_000_000)
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 1_500_000, finishedAt: t0 + 204_500_000)

        DebugGridScrollDiagnostics.recordViewportBandChange()
        DebugGridScrollDiagnostics.recordGridBodyEvaluation(DebugGridEvaluationDelta(isViewportNoop: true, didFlipBranch: false, windowAddedCount: 0, windowRemovedCount: 0))
        DebugGridScrollDiagnostics.recordViewportBandChange()
        DebugGridScrollDiagnostics.recordGridBodyEvaluation(DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: true, windowAddedCount: 0, windowRemovedCount: 0))
        DebugGridScrollDiagnostics.recordCoverNativeViewMake()
        DebugGridScrollDiagnostics.recordCoverNativeViewUpdate()
        DebugGridScrollDiagnostics.recordCoverNativeViewDismantle()
        DebugGridScrollDiagnostics.recordProbeNativeViewMake()
        DebugGridScrollDiagnostics.recordProbeNativeViewUpdate()
        DebugGridScrollDiagnostics.recordProbeNativeViewDismantle()
        DebugGridScrollDiagnostics.recordCoverDecodeStart()
        DebugGridScrollDiagnostics.recordCoverCacheHit()
        DebugGridScrollDiagnostics.recordAnchorCapture()
        DebugGridScrollDiagnostics.recordProgrammaticScrollWrite()
        DebugGridScrollDiagnostics.recordMainHostLayout(durationNs: 6_250_000)

        DebugGridScrollDiagnostics.flushActiveScrollSessionIfNeeded()

        let scrollEvent = events.snapshot.first { $0.message == "Workbench grid scroll summary" }
        XCTAssertEqual(scrollEvent?.fields["surface"], "playback_overlay_episodes")
        XCTAssertEqual(scrollEvent?.fields["screen_hz"], "60")
        XCTAssertEqual(scrollEvent?.fields["item_count"], "48")
        XCTAssertEqual(scrollEvent?.fields["windowed"], "0")
        XCTAssertEqual(scrollEvent?.fields["effective_frames"], "4")
        XCTAssertEqual(scrollEvent?.fields["idle_gaps"], "1")
        XCTAssertEqual(scrollEvent?.fields["dropped_frames"], "1")
        XCTAssertEqual(scrollEvent?.fields["peak_frame_ms"], "35.00")
        XCTAssertEqual(scrollEvent?.fields["frame_build_max_ms"], "28.50")
        XCTAssertEqual(scrollEvent?.fields["frame_build_avg_ms"], "9.00")
        XCTAssertEqual(scrollEvent?.fields["rl_max_ms"], "28.50")
        XCTAssertEqual(scrollEvent?.fields["host_layouts"], "1")
        XCTAssertEqual(scrollEvent?.fields["host_layout_max_ms"], "6.25")
        XCTAssertEqual(scrollEvent?.fields["viewport_changes"], "2")
        XCTAssertEqual(scrollEvent?.fields["viewport_noops"], "1")
        XCTAssertEqual(scrollEvent?.fields["branch_flips"], "1")
        XCTAssertEqual(scrollEvent?.fields["cover_make"], "1")
        XCTAssertEqual(scrollEvent?.fields["probe_make"], "1")
        XCTAssertEqual(scrollEvent?.fields["programmatic_scroll"], "1")

        // Workbench navigation first-frame native view counts + 1s aftermath summary remain intact.
        events.clear()
        let navExpectation = expectation(description: "Workbench navigation completed")
        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
            if event.message == "Workbench navigation completed" { navExpectation.fulfill() }
        }
        let navStart = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginNavigation(domain: "workbench", from: "library_overview", to: "library_directory", trigger: "card_click", startedAt: navStart)
        DebugGridScrollDiagnostics.recordCoverNativeViewMake()
        DebugGridScrollDiagnostics.recordCoverNativeViewMake()
        DebugGridScrollDiagnostics.recordProbeNativeViewMake()
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: "workbench", from: "library_overview", to: "library_directory",
            fallbackTrigger: "card_click", preparationStartedAt: navStart + 1_000_000,
            dataReadyAt: navStart + 5_000_000, coverStats: .zero, containerSwapAt: navStart + 10_000_000
        )
        await fulfillment(of: [navExpectation], timeout: 1.0)

        let navEvent = events.snapshot.first { $0.message == "Workbench navigation completed" }
        XCTAssertEqual(navEvent?.fields["cover_make"], "2")
        XCTAssertEqual(navEvent?.fields["probe_make"], "1")

        DebugGridScrollDiagnostics.recordViewportBandChange()
        DebugGridScrollDiagnostics.recordGridBodyEvaluation(DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: true, windowAddedCount: 0, windowRemovedCount: 0))
        DebugGridScrollDiagnostics.recordCoverDecodeStart()
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 41_200_000, finishedAt: DebugInteractionLatencyProbe.now())
        DebugGridScrollDiagnostics.finishPostFirstFrameAftermath(finishedAt: DebugInteractionLatencyProbe.now() + 1_000_000_000)

        let aftermathEvent = events.snapshot.first { $0.message == "Workbench navigation aftermath" }
        XCTAssertEqual(aftermathEvent?.fields["surface"], "library_directory")
        XCTAssertEqual(aftermathEvent?.fields["branch_or_window_rebuild"], "1")
        XCTAssertEqual(aftermathEvent?.fields["cover_decoded"], "1")
        XCTAssertEqual(aftermathEvent?.fields["rl_max_ms"], "41.20")
    }

    func testMultiSecondIdleAfterSlowFrameNeverCountsMultiSecondGap() {
        let t0: UInt64 = 1_000_000_000

        // Even without explicit reset, a 24ms slow frame followed by 5s idle must hard-reset.
        var meter = DebugEffectiveFrameMeter(screenHz: 120)
        meter.recordEffectiveFrame(at: t0)
        meter.recordMainThreadTurnBusy(durationNs: 24_000_000, finishedAt: t0 + 24_000_000)

        let afterFiveSeconds = t0 + 5_000_000_000
        let decision = meter.recordEffectiveFrame(at: afterFiveSeconds)
        XCTAssertTrue(decision.didCommitNewFrame)
        XCTAssertNil(decision.intervalMs)
        XCTAssertFalse(decision.wasIdlePauseGap)
        meter.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: afterFiveSeconds + 2_000_000)
        let snap = meter.snapshot(at: afterFiveSeconds + 10_000_000)
        XCTAssertTrue(snap.isActive)
        XCTAssertEqual(snap.fpsText, "120")
        XCTAssertEqual(snap.frameTimeText, "8.3ms")
        XCTAssertEqual(snap.tone, .neutral)

        // Explicit teardown reset clears transient state while preserving screenHz.
        meter.reset()
        XCTAssertEqual(meter.screenHz, 120)
        XCTAssertEqual(meter.snapshot(at: afterFiveSeconds + 10_000_000), .idle)
    }

    func testReal35msStutterFollowedBy280msPauseCutsPauseAndPreserves35msPeak() {
        let t0: UInt64 = 1_000_000_000
        var meter = DebugEffectiveFrameMeter(screenHz: 120)

        // Frame 1 takes 35ms (real critical stutter), then user pauses finger until +280ms.
        meter.recordEffectiveFrame(at: t0)
        meter.recordMainThreadTurnBusy(durationNs: 35_000_000, finishedAt: t0 + 35_000_000)
        meter.recordVSyncWakeup(at: t0 + 35_000_000, expectedIntervalMs: 8.33) // delayed by the 35ms turn
        for step in 1...5 {
            meter.recordVSyncWakeup(at: t0 + 35_000_000 + UInt64(step) * 41_700_000, expectedIntervalMs: 41.7)
        }

        // Frame 2 at +280ms: 280ms pause must be cut into idle_gaps, while 35ms peak stays critical red.
        let decision = meter.recordEffectiveFrame(at: t0 + 280_000_000)
        XCTAssertTrue(decision.wasIdlePauseGap)
        XCTAssertNil(decision.intervalMs)
        XCTAssertEqual(meter.idleGapCount, 1)

        meter.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 282_000_000)
        let snap = meter.snapshot(at: t0 + 285_000_000)
        XCTAssertTrue(snap.isActive)
        XCTAssertEqual(snap.frameTimeText, "35.0ms")
        XCTAssertEqual(snap.tone, .critical)

        // Session summary preserves both idleGaps == 1 and the 35ms stutter even with surrounding smooth frames.
        var sessionMeter = DebugEffectiveFrameMeter(screenHz: 120, requiresOnTimeVSyncForPauseCut: false)
        sessionMeter.recordEffectiveFrame(at: t0, prunesWindow: false)
        sessionMeter.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 2_000_000, prunesWindow: false)
        sessionMeter.recordEffectiveFrame(at: t0 + 8_333_333, prunesWindow: false)
        sessionMeter.recordMainThreadTurnBusy(durationNs: 35_000_000, finishedAt: t0 + 43_333_333, prunesWindow: false)
        let pauseDecision = sessionMeter.recordEffectiveFrame(at: t0 + 288_333_333, prunesWindow: false)
        XCTAssertTrue(pauseDecision.wasIdlePauseGap)
        sessionMeter.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 290_333_333, prunesWindow: false)
        sessionMeter.recordEffectiveFrame(at: t0 + 296_666_666, prunesWindow: false)
        sessionMeter.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 298_666_666, prunesWindow: false)
        let summary = sessionMeter.sessionSummary()
        XCTAssertEqual(summary.idleGaps, 1)
        XCTAssertEqual(summary.frameBuildMaxMs, 35.0, accuracy: 0.01)
        XCTAssertEqual(summary.metrics.peakFrameMs, 35.0, accuracy: 0.01)
        XCTAssertEqual(summary.metrics.droppedFrameCount, 1)
    }

    func testProMotionAdaptiveRefreshDropDoesNotFalseAlertWhileReal180msStallIsCaught() {
        let t0: UInt64 = 1_000_000_000

        // A. 120Hz ProMotion steps down to 24Hz (41.7ms) during a 126ms pause: healthy & neutral.
        var meter24 = DebugEffectiveFrameMeter(screenHz: 120)
        meter24.recordEffectiveFrame(at: t0)
        meter24.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 2_000_000)
        meter24.recordVSyncWakeup(at: t0 + 41_700_000, expectedIntervalMs: 41.7)
        meter24.recordVSyncWakeup(at: t0 + 83_400_000, expectedIntervalMs: 41.7)
        meter24.recordVSyncWakeup(at: t0 + 125_100_000, expectedIntervalMs: 41.7)
        let cut24 = meter24.recordEffectiveFrame(at: t0 + 126_000_000)
        XCTAssertTrue(cut24.wasIdlePauseGap)
        meter24.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 128_000_000)
        let snap24 = meter24.snapshot(at: t0 + 130_000_000)
        XCTAssertEqual(snap24.fpsText, "120")
        XCTAssertEqual(snap24.frameTimeText, "8.3ms")
        XCTAssertEqual(snap24.tone, .neutral)

        // B. 120Hz ProMotion steps down to 10Hz (100ms) during a 126ms pause: healthy & neutral.
        var meter10 = DebugEffectiveFrameMeter(screenHz: 120)
        meter10.recordEffectiveFrame(at: t0)
        meter10.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 2_000_000)
        meter10.recordVSyncWakeup(at: t0 + 100_000_000, expectedIntervalMs: 100.0)
        let cut10 = meter10.recordEffectiveFrame(at: t0 + 126_000_000)
        XCTAssertTrue(cut10.wasIdlePauseGap)
        meter10.recordMainThreadTurnBusy(durationNs: 2_000_000, finishedAt: t0 + 128_000_000)
        let snap10 = meter10.snapshot(at: t0 + 130_000_000)
        XCTAssertEqual(snap10.fpsText, "120")
        XCTAssertEqual(snap10.frameTimeText, "8.3ms")
        XCTAssertEqual(snap10.tone, .neutral)

        // C. Real 180ms main-thread stall on 120Hz ProMotion must be captured and marked critical red.
        var busyStall = DebugEffectiveFrameMeter(screenHz: 120)
        busyStall.recordEffectiveFrame(at: t0)
        busyStall.recordMainThreadTurnBusy(durationNs: 180_000_000, finishedAt: t0 + 180_000_000)
        let busyDecision = busyStall.recordEffectiveFrame(at: t0 + 180_000_000)
        XCTAssertFalse(busyDecision.wasIdlePauseGap)
        XCTAssertEqual(busyDecision.intervalMs ?? 0, 180.0, accuracy: 0.1)
        let busySnap = busyStall.snapshot(at: t0 + 185_000_000)
        XCTAssertEqual(busySnap.frameTimeText, "180.0ms")
        XCTAssertEqual(busySnap.tone, .critical)

        // D. Real 180ms VSync stall far exceeding ProMotion's 41.7ms schedule must be captured & red.
        var vsyncStall = DebugEffectiveFrameMeter(screenHz: 120)
        vsyncStall.recordEffectiveFrame(at: t0)
        vsyncStall.recordVSyncWakeup(at: t0 + 180_000_000, expectedIntervalMs: 41.7)
        let vsyncDecision = vsyncStall.recordEffectiveFrame(at: t0 + 185_000_000)
        XCTAssertFalse(vsyncDecision.wasIdlePauseGap)
        XCTAssertEqual(vsyncDecision.intervalMs ?? 0, 185.0, accuracy: 0.1)
        let vsyncSnap = vsyncStall.snapshot(at: t0 + 190_000_000)
        XCTAssertEqual(vsyncSnap.frameTimeText, "185.0ms")
        XCTAssertEqual(vsyncSnap.tone, .critical)
    }
}
#endif
