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
        XCTAssertTrue(DebugFPSHUDLaunchConfig.isEnabled(arguments: ["CueSeeker"], environment: ["CUESEEKER_DEBUG_FPS_HUD": "\t1 "]))

        for disabledValue in ["", "   ", "0", "false", "FALSE", "yes", "on", "2", "true1"] {
            XCTAssertFalse(
                DebugFPSHUDLaunchConfig.isEnabled(
                    arguments: ["CueSeeker"],
                    environment: ["CUESEEKER_DEBUG_FPS_HUD": disabledValue]
                ),
                "Expected '\(disabledValue)' to keep HUD disabled"
            )
        }
    }

    func testFrameTimeAlertToneThresholdBoundaries() {
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: nil), .neutral)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 8.3), .neutral)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 16.7), .neutral)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 16.71), .warning)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 33.3), .warning)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 33.31), .critical)
        XCTAssertEqual(DebugFrameTimeTone.classify(frameTimeMs: 85.0), .critical)
    }

    func testEffectiveFrameMeterStaysIdleWithoutEffectiveFramesAndNeverFakesFullFPS() {
        var meter = DebugEffectiveFrameMeter()
        let t0: UInt64 = 1_000_000_000

        // Idle VSync ticks alone must never produce fake 120 FPS.
        for i in 0..<24 {
            meter.recordVSyncWakeup(at: t0 + UInt64(i) * 8_333_333)
        }
        XCTAssertEqual(meter.snapshot(at: t0 + 200_000_000), .idle)

        // Single effective frame with no interval stays idle rather than fabricating FPS.
        meter.recordEffectiveFrame(at: t0 + 500_000_000)
        XCTAssertEqual(meter.snapshot(at: t0 + 500_000_000), .idle)

        // 120Hz effective frames produce real 120 FPS and ~8.3ms neutral tone.
        let burstStart = t0 + 1_000_000_000
        for i in 0...12 {
            meter.recordEffectiveFrame(at: burstStart + UInt64(i) * 8_333_333)
        }
        let smoothSnap = meter.snapshot(at: burstStart + 100_000_000)
        XCTAssertTrue(smoothSnap.isActive)
        XCTAssertEqual(smoothSnap.fpsText, "120")
        XCTAssertEqual(smoothSnap.frameTimeText, "8.3ms")
        XCTAssertEqual(smoothSnap.tone, .neutral)

        // Real VSync stall spike while active lifts peak frame time and switches tone.
        meter.recordVSyncWakeup(at: burstStart + 100_000_000)
        meter.recordVSyncWakeup(at: burstStart + 142_000_000)
        let hitchSnap = meter.snapshot(at: burstStart + 145_000_000)
        XCTAssertTrue(hitchSnap.isActive)
        XCTAssertEqual(hitchSnap.frameTimeText, "42.0ms")
        XCTAssertEqual(hitchSnap.tone, .critical)

        // After idle timeout passes without new effective frames, meter returns to "--".
        let settledSnap = meter.snapshot(at: burstStart + 500_000_000)
        XCTAssertEqual(settledSnap, .idle)

        // New gesture after an idle pause must not treat the pause as a giant frame gap.
        let nextBurst = burstStart + 3_000_000_000
        meter.recordEffectiveFrame(at: nextBurst)
        meter.recordEffectiveFrame(at: nextBurst + 16_666_667)
        let resumedSnap = meter.snapshot(at: nextBurst + 16_666_667)
        XCTAssertTrue(resumedSnap.isActive)
        XCTAssertEqual(resumedSnap.fpsText, "60")
        XCTAssertEqual(resumedSnap.frameTimeText, "16.7ms")
        XCTAssertEqual(resumedSnap.tone, .neutral)
    }

    func testFrameIntervalMetricsComputesEffectiveFPSLow1PctAvgP95PeakAndDrops() {
        // 98 frames at 10ms, 1 frame at 25ms, 1 frame at 50ms -> total 1055ms across 100 intervals.
        var intervals = Array(repeating: 10.0, count: 98)
        intervals.append(25.0)
        intervals.append(50.0)

        let metrics = DebugFrameIntervalMetrics.compute(from: intervals)
        XCTAssertEqual(metrics.effectiveFPS, 100_000.0 / 1055.0, accuracy: 0.01)
        XCTAssertEqual(metrics.low1PctFPS, 20.0, accuracy: 0.01) // worst 1% = 1 frame @ 50ms -> 20 FPS
        XCTAssertEqual(metrics.avgFrameMs, 10.55, accuracy: 0.001)
        XCTAssertEqual(metrics.p95FrameMs, 10.0, accuracy: 0.001)
        XCTAssertEqual(metrics.peakFrameMs, 50.0, accuracy: 0.001)
        XCTAssertEqual(metrics.droppedFrameCount, 2)
        XCTAssertLessThanOrEqual(metrics.low1PctFPS, metrics.effectiveFPS)
    }

    func testGridEvaluationTrackerDetectsNoopBranchFlipAndWindowChurn() {
        var tracker = DebugGridEvaluationTracker()

        // Initial baseline evaluation never reports churn.
        XCTAssertNil(tracker.evaluate(activeRange: 0...23, allRowsDecodeActive: false, isWindowed: false))

        // Viewport change with identical active range is a viewport no-op.
        tracker.noteViewportBandChanged()
        let noopDelta = tracker.evaluate(activeRange: 0...23, allRowsDecodeActive: false, isWindowed: false)
        XCTAssertEqual(
            noopDelta,
            DebugGridEvaluationDelta(isViewportNoop: true, didFlipBranch: false, windowAddedCount: 0, windowRemovedCount: 0)
        )

        // Non-windowed allRowsDecodeActive transition false -> true is a branch flip.
        tracker.noteViewportBandChanged()
        let flipDelta = tracker.evaluate(activeRange: 0...39, allRowsDecodeActive: true, isWindowed: false)
        XCTAssertEqual(
            flipDelta,
            DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: true, windowAddedCount: 0, windowRemovedCount: 0)
        )

        // Windowed mode tracks exact added/removed range deltas after dataset reset.
        tracker.reset()
        XCTAssertNil(tracker.evaluate(activeRange: 0...29, allRowsDecodeActive: false, isWindowed: true))
        tracker.noteViewportBandChanged()
        let windowDelta = tracker.evaluate(activeRange: 10...44, allRowsDecodeActive: false, isWindowed: true)
        XCTAssertEqual(
            windowDelta,
            DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: false, windowAddedCount: 15, windowRemovedCount: 10)
        )
    }

    func testScrollSessionAttributionSummaryAndAftermathEmitStructuredLogs() async {
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []
        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
        }

        // 1. Scroll session attribution summary.
        let t0 = DebugInteractionLatencyProbe.now()
        DebugGridScrollDiagnostics.recordGridScrollFrame(
            surface: "library_directory",
            itemCount: 48,
            isWindowed: false,
            at: t0
        )
        DebugGridScrollDiagnostics.recordGridScrollFrame(
            surface: "library_directory",
            itemCount: 48,
            isWindowed: false,
            at: t0 + 10_000_000
        )
        DebugGridScrollDiagnostics.recordGridScrollFrame(
            surface: "library_directory",
            itemCount: 48,
            isWindowed: false,
            at: t0 + 35_000_000
        )
        DebugGridScrollDiagnostics.recordViewportBandChange()
        DebugGridScrollDiagnostics.recordGridBodyEvaluation(
            DebugGridEvaluationDelta(isViewportNoop: true, didFlipBranch: false, windowAddedCount: 0, windowRemovedCount: 0)
        )
        DebugGridScrollDiagnostics.recordViewportBandChange()
        DebugGridScrollDiagnostics.recordGridBodyEvaluation(
            DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: true, windowAddedCount: 0, windowRemovedCount: 0)
        )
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
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 28_500_000)
        DebugGridScrollDiagnostics.recordMainHostLayout(durationNs: 6_250_000)

        DebugGridScrollDiagnostics.flushActiveScrollSessionIfNeeded()

        let scrollEvent = events.first { $0.message == "Workbench grid scroll summary" }
        XCTAssertEqual(scrollEvent?.fields["surface"], "library_directory")
        XCTAssertEqual(scrollEvent?.fields["item_count"], "48")
        XCTAssertEqual(scrollEvent?.fields["windowed"], "0")
        XCTAssertEqual(scrollEvent?.fields["effective_frames"], "3")
        XCTAssertEqual(scrollEvent?.fields["dropped_frames"], "1")
        XCTAssertEqual(scrollEvent?.fields["peak_frame_ms"], "25.00")
        XCTAssertEqual(scrollEvent?.fields["rl_max_ms"], "28.50")
        XCTAssertEqual(scrollEvent?.fields["host_layouts"], "1")
        XCTAssertEqual(scrollEvent?.fields["host_layout_max_ms"], "6.25")
        XCTAssertEqual(scrollEvent?.fields["viewport_changes"], "2")
        XCTAssertEqual(scrollEvent?.fields["viewport_noops"], "1")
        XCTAssertEqual(scrollEvent?.fields["grid_body_evals"], "2")
        XCTAssertEqual(scrollEvent?.fields["branch_flips"], "1")
        XCTAssertEqual(scrollEvent?.fields["cover_make"], "1")
        XCTAssertEqual(scrollEvent?.fields["cover_dismantle"], "1")
        XCTAssertEqual(scrollEvent?.fields["cover_update"], "1")
        XCTAssertEqual(scrollEvent?.fields["probe_make"], "1")
        XCTAssertEqual(scrollEvent?.fields["probe_dismantle"], "1")
        XCTAssertEqual(scrollEvent?.fields["probe_update"], "1")
        XCTAssertEqual(scrollEvent?.fields["cover_decoded"], "1")
        XCTAssertEqual(scrollEvent?.fields["cover_cache_hits"], "1")
        XCTAssertEqual(scrollEvent?.fields["anchor_captures"], "1")
        XCTAssertEqual(scrollEvent?.fields["programmatic_scroll"], "1")
        XCTAssertEqual(scrollEvent?.fields["programmatic_scroll_writes"], "1")

        // 2. Navigation first-frame native view counts + post-first-frame aftermath summary.
        events.removeAll()
        let navExpectation = expectation(description: "Workbench navigation completed")
        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
            if event.message == "Workbench navigation completed" {
                navExpectation.fulfill()
            }
        }

        let navStart = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "workbench",
            from: "library_overview",
            to: "library_directory",
            trigger: "card_click",
            startedAt: navStart
        )
        DebugGridScrollDiagnostics.recordCoverNativeViewMake()
        DebugGridScrollDiagnostics.recordCoverNativeViewMake()
        DebugGridScrollDiagnostics.recordProbeNativeViewMake()
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: "workbench",
            from: "library_overview",
            to: "library_directory",
            fallbackTrigger: "card_click",
            preparationStartedAt: navStart + 1_000_000,
            dataReadyAt: navStart + 5_000_000,
            coverStats: .zero,
            containerSwapAt: navStart + 10_000_000
        )
        await fulfillment(of: [navExpectation], timeout: 1.0)

        let navEvent = events.first { $0.message == "Workbench navigation completed" }
        XCTAssertEqual(navEvent?.fields["cover_make"], "2")
        XCTAssertEqual(navEvent?.fields["probe_make"], "1")

        // Aftermath window is now armed for "library_directory"; record post-first-frame churn and finish deterministically.
        DebugGridScrollDiagnostics.recordViewportBandChange()
        DebugGridScrollDiagnostics.recordGridBodyEvaluation(
            DebugGridEvaluationDelta(isViewportNoop: false, didFlipBranch: true, windowAddedCount: 0, windowRemovedCount: 0)
        )
        DebugGridScrollDiagnostics.recordCoverDecodeStart()
        DebugGridScrollDiagnostics.recordCoverDecodeStart()
        DebugGridScrollDiagnostics.recordMainThreadTurnBusy(durationNs: 41_200_000)
        DebugGridScrollDiagnostics.finishPostFirstFrameAftermath(finishedAt: DebugInteractionLatencyProbe.now() + 1_000_000_000)

        let aftermathEvent = events.first { $0.message == "Workbench navigation aftermath" }
        XCTAssertEqual(aftermathEvent?.fields["surface"], "library_directory")
        XCTAssertEqual(aftermathEvent?.fields["viewport_recalcs"], "1")
        XCTAssertEqual(aftermathEvent?.fields["branch_flips"], "1")
        XCTAssertEqual(aftermathEvent?.fields["branch_or_window_rebuild"], "1")
        XCTAssertEqual(aftermathEvent?.fields["cover_decoded"], "2")
        XCTAssertEqual(aftermathEvent?.fields["rl_max_ms"], "41.20")
    }
}
#endif
