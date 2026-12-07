import CueSeekerCore
import Foundation
import XCTest
@testable import CueSeekerApp

@MainActor
final class DebugInteractionLatencyProbeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        DebugInteractionLatencyProbe.reset()
    }

    override func tearDown() {
        DebugInteractionLatencyProbe.reset()
        super.tearDown()
    }

    func testNavigationTwoPhaseTelemetryTracksFirstFrameAndAsyncCoverSettle() async {
        let firstFrameExpectation = expectation(description: "First frame navigation log emitted")
        let coversSettledExpectation = expectation(description: "Visible covers settled log emitted")
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []

        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
            if event.message == "Workbench navigation completed" {
                firstFrameExpectation.fulfill()
            } else if event.message == "Workbench visible covers settled" {
                coversSettledExpectation.fulfill()
            }
        }

        let start = DebugInteractionLatencyProbe.now()
        let batchID = UUID()

        DebugInteractionLatencyProbe.beginNavigation(
            domain: "workbench",
            from: "library_overview",
            to: "library_directory",
            trigger: "card_click",
            startedAt: start
        )
        DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(
            domain: "workbench",
            to: "library_directory",
            at: start + 2_000_000
        )
        DebugInteractionLatencyProbe.prepareNavigationCoverBatch(domain: "workbench", batchID: batchID)
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: "workbench",
            from: "library_overview",
            to: "library_directory",
            fallbackTrigger: "card_click",
            preparationStartedAt: start + 2_000_000,
            dataReadyAt: start + 5_000_000,
            coverStats: LibraryCoverPrewarmStats(
                totalCount: 3,
                syncHitCount: 1,
                asyncPendingCount: 2,
                elapsedMilliseconds: 40.25,
                batchID: batchID
            ),
            containerSwapAt: start + 6_000_000
        )

        await fulfillment(of: [firstFrameExpectation], timeout: 1.0)
        XCTAssertEqual(events.count, 1)
        let firstFrame = events[0]
        XCTAssertEqual(firstFrame.domain, .system)
        XCTAssertEqual(firstFrame.fields["domain"], "workbench")
        XCTAssertEqual(firstFrame.fields["phase"], "first_frame")
        XCTAssertEqual(firstFrame.fields["from"], "library_overview")
        XCTAssertEqual(firstFrame.fields["to"], "library_directory")
        XCTAssertEqual(firstFrame.fields["trigger"], "card_click")
        XCTAssertEqual(firstFrame.fields["cover_total"], "3")
        XCTAssertEqual(firstFrame.fields["cover_sync_hit"], "1")
        XCTAssertEqual(firstFrame.fields["cover_async_pending"], "2")
        XCTAssertEqual(firstFrame.fields["cover_prewarm_ms"], "40.25")
        assertMemoryAndCoverCacheTelemetryFields(in: firstFrame.fields)

        DebugInteractionLatencyProbe.completeNavigationCoverBatch(
            batchID: batchID,
            decoded: 2,
            failed: 0,
            cancelled: 0,
            at: DebugInteractionLatencyProbe.now() + 12_000_000
        )
        await fulfillment(of: [coversSettledExpectation], timeout: 1.0)
        XCTAssertEqual(events.count, 2)
        let settled = events[1]
        XCTAssertEqual(settled.domain, .system)
        XCTAssertEqual(settled.fields["phase"], "visible_covers")
        XCTAssertEqual(settled.fields["outcome"], "completed")
        XCTAssertEqual(settled.fields["cover_total"], "3")
        XCTAssertEqual(settled.fields["cover_sync_hit"], "1")
        XCTAssertEqual(settled.fields["cover_async_pending"], "2")
        XCTAssertEqual(settled.fields["cover_decoded"], "2")
        XCTAssertEqual(settled.fields["cover_failed"], "0")
        XCTAssertEqual(settled.fields["cover_cancelled"], "0")
        XCTAssertNotNil(settled.fields["covers_settle_ms"])
        XCTAssertNotNil(settled.fields["covers_after_first_frame_ms"])
        assertMemoryAndCoverCacheTelemetryFields(in: settled.fields)
    }

    func testNavigationTwoPhaseTelemetryCancelsOnDepartureSkipsWhenCachedAndOrdersEarlySettle() async {
        let firstPageReady = expectation(description: "First page first-frame emitted")
        let firstPageCancelled = expectation(description: "First page covers cancelled on departure")
        let cachedReturnReady = expectation(description: "Cached return first-frame emitted")
        let earlySettleFirstFrame = expectation(description: "Early-settle first-frame emitted")
        let earlySettleCovers = expectation(description: "Early-settle covers emitted after first-frame")
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []

        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
            switch (event.message, event.fields["to"]) {
            case ("Workbench navigation completed", "library_directory"):
                firstPageReady.fulfill()
            case ("Workbench visible covers settled", "library_directory"):
                firstPageCancelled.fulfill()
            case ("Workbench navigation completed", "library_overview"):
                cachedReturnReady.fulfill()
            case ("Command panel page transition completed", "command_panel_recent_videos"):
                earlySettleFirstFrame.fulfill()
            case ("Command panel visible covers settled", "command_panel_recent_videos"):
                earlySettleCovers.fulfill()
            default:
                break
            }
        }

        // Scenario 1: Cancelled post-timeout batch emits outcome=cancelled with decoded + cancelled counts.
        let t0 = DebugInteractionLatencyProbe.now()
        let batch1 = UUID()
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "workbench",
            from: "library_overview",
            to: "library_directory",
            trigger: "card_click",
            startedAt: t0
        )
        DebugInteractionLatencyProbe.prepareNavigationCoverBatch(domain: "workbench", batchID: batch1)
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: "workbench",
            from: "library_overview",
            to: "library_directory",
            fallbackTrigger: "card_click",
            preparationStartedAt: t0,
            dataReadyAt: t0 + 1_000_000,
            coverStats: LibraryCoverPrewarmStats(
                totalCount: 4,
                syncHitCount: 1,
                asyncPendingCount: 3,
                elapsedMilliseconds: 40.0,
                batchID: batch1
            ),
            containerSwapAt: t0 + 1_000_000
        )
        await fulfillment(of: [firstPageReady], timeout: 1.0)
        DebugInteractionLatencyProbe.completeNavigationCoverBatch(
            batchID: batch1,
            decoded: 1,
            failed: 0,
            cancelled: 2
        )

        // Scenario 2: Cached / in-budget return (asyncPendingCount == 0, batchID == nil) skips Phase 2.
        let t1 = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "workbench",
            from: "library_directory",
            to: "library_overview",
            trigger: "history_back",
            startedAt: t1
        )
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: "workbench",
            from: "library_directory",
            to: "library_overview",
            fallbackTrigger: "history_back",
            preparationStartedAt: t1,
            dataReadyAt: t1,
            coverStats: LibraryCoverPrewarmStats(
                totalCount: 2,
                syncHitCount: 2,
                asyncPendingCount: 0,
                elapsedMilliseconds: 0
            ),
            containerSwapAt: t1
        )
        await fulfillment(of: [firstPageCancelled, cachedReturnReady], timeout: 1.0)

        let cancelledEvent = try? XCTUnwrap(events.first { $0.message == "Workbench visible covers settled" })
        XCTAssertEqual(cancelledEvent?.fields["outcome"], "cancelled")
        XCTAssertEqual(cancelledEvent?.fields["cover_total"], "4")
        XCTAssertEqual(cancelledEvent?.fields["cover_sync_hit"], "1")
        XCTAssertEqual(cancelledEvent?.fields["cover_async_pending"], "3")
        XCTAssertEqual(cancelledEvent?.fields["cover_decoded"], "1")
        XCTAssertEqual(cancelledEvent?.fields["cover_cancelled"], "2")

        let cachedReturnEvent = try? XCTUnwrap(events.first {
            $0.message == "Workbench navigation completed" && $0.fields["to"] == "library_overview"
        })
        XCTAssertEqual(cachedReturnEvent?.fields["cover_total"], "2")
        XCTAssertEqual(cachedReturnEvent?.fields["cover_sync_hit"], "2")
        XCTAssertEqual(cachedReturnEvent?.fields["cover_async_pending"], "0")
        XCTAssertFalse(events.contains {
            $0.message == "Workbench visible covers settled" && $0.fields["to"] == "library_overview"
        })

        // Scenario 3: Settlement arriving BEFORE first-frame callback emits Phase 1 then Phase 2 in strict order.
        let t2 = DebugInteractionLatencyProbe.now()
        let batch3 = UUID()
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "command_panel",
            from: "command_panel_root",
            to: "command_panel_recent_videos",
            trigger: "command_panel_page_select",
            startedAt: t2
        )
        DebugInteractionLatencyProbe.prepareNavigationCoverBatch(domain: "command_panel", batchID: batch3)
        DebugInteractionLatencyProbe.completeNavigationCoverBatch(
            batchID: batch3,
            decoded: 1,
            failed: 0,
            cancelled: 0,
            at: t2 + 1_000_000
        )
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: "command_panel",
            from: "command_panel_root",
            to: "command_panel_recent_videos",
            fallbackTrigger: "command_panel_page_select",
            preparationStartedAt: t2,
            dataReadyAt: t2 + 500_000,
            coverStats: LibraryCoverPrewarmStats(
                totalCount: 1,
                syncHitCount: 0,
                asyncPendingCount: 1,
                elapsedMilliseconds: 40.0,
                batchID: batch3
            ),
            containerSwapAt: t2 + 500_000
        )
        await fulfillment(of: [earlySettleFirstFrame, earlySettleCovers], timeout: 1.0)
        let cmdEvents = events.filter { $0.fields["domain"] == "command_panel" }
        XCTAssertEqual(cmdEvents.count, 2)
        XCTAssertEqual(cmdEvents[0].fields["phase"], "first_frame")
        XCTAssertEqual(cmdEvents[0].fields["cover_async_pending"], "1")
        XCTAssertEqual(cmdEvents[1].fields["phase"], "visible_covers")
        XCTAssertEqual(cmdEvents[1].fields["outcome"], "completed")
        XCTAssertEqual(cmdEvents[1].fields["cover_decoded"], "1")
    }

    func testColdStartNavigationMeasuresFromProcessLaunchStartAndNotifiesCoverBatchSettleInRelease() async {
        let firstFrameExpectation = expectation(description: "Cold-start first-frame log emitted")
        let coversSettledExpectation = expectation(description: "Cold-start visible covers settled log emitted")
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []

        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
            if event.message == "Workbench navigation completed" {
                firstFrameExpectation.fulfill()
            } else if event.message == "Workbench visible covers settled" {
                coversSettledExpectation.fulfill()
            }
        }

        let now = DebugInteractionLatencyProbe.now()
        let processStart = now > 120_000_000 ? now - 120_000_000 : 0
        DebugInteractionLatencyProbe.recordProcessLaunchStart(at: processStart)
        DebugInteractionLatencyProbe.recordProcessLaunchStart(at: processStart + 999_000_000)
        XCTAssertEqual(DebugInteractionLatencyProbe.processLaunchStartedAt, processStart)

        let batchID = UUID()
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "workbench",
            from: "launch",
            to: "library_overview",
            trigger: "app_launch",
            startedAt: processStart
        )
        DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(
            domain: "workbench",
            to: "library_overview",
            at: processStart + 20_000_000
        )
        DebugInteractionLatencyProbe.prepareNavigationCoverBatch(domain: "workbench", batchID: batchID)
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: "workbench",
            from: "none",
            to: "library_overview",
            fallbackTrigger: "surface_ready",
            preparationStartedAt: processStart + 50_000_000,
            dataReadyAt: processStart + 35_000_000,
            coverStats: LibraryCoverPrewarmStats(
                totalCount: 4,
                syncHitCount: 2,
                asyncPendingCount: 2,
                elapsedMilliseconds: 40.0,
                batchID: batchID
            ),
            containerSwapAt: processStart + 75_000_000
        )

        await fulfillment(of: [firstFrameExpectation], timeout: 1.0)
        let firstFrame = try? XCTUnwrap(events.first { $0.message == "Workbench navigation completed" })
        XCTAssertEqual(firstFrame?.fields["from"], "launch")
        XCTAssertEqual(firstFrame?.fields["to"], "library_overview")
        XCTAssertEqual(firstFrame?.fields["trigger"], "app_launch")
        XCTAssertEqual(firstFrame?.fields["sync_prep_ms"], "20.00")
        XCTAssertEqual(firstFrame?.fields["data_ready_ms"], "35.00")
        XCTAssertEqual(firstFrame?.fields["cover_prewarm_ms"], "40.00")
        XCTAssertEqual(firstFrame?.fields["container_wait_ms"], "75.00")
        XCTAssertGreaterThanOrEqual(Double(firstFrame?.fields["first_frame_ms"] ?? "0") ?? 0, 120.0)

        DebugInteractionLatencyProbe.completeNavigationCoverBatch(
            batchID: batchID,
            decoded: 2,
            failed: 0,
            cancelled: 0,
            at: DebugInteractionLatencyProbe.now() + 10_000_000
        )
        await fulfillment(of: [coversSettledExpectation], timeout: 1.0)
        let settled = try? XCTUnwrap(events.first { $0.message == "Workbench visible covers settled" })
        XCTAssertEqual(settled?.fields["from"], "launch")
        XCTAssertEqual(settled?.fields["trigger"], "app_launch")
        XCTAssertGreaterThanOrEqual(Double(settled?.fields["covers_settle_ms"] ?? "0") ?? 0, 120.0)

        // Release builds (isEnabled == false) must still notify cover-batch settlement waiters.
        DebugInteractionLatencyProbe.setBuildConfigurationOverride(.release)
        XCTAssertFalse(DebugInteractionLatencyProbe.isEnabled)
        let preRegisteredBatch = UUID()
        let preRegisteredExpectation = expectation(description: "Release pre-registered cover batch waiter fires")
        DebugInteractionLatencyProbe.whenNavigationCoverBatchSettles(batchID: preRegisteredBatch) {
            preRegisteredExpectation.fulfill()
        }
        DebugInteractionLatencyProbe.completeNavigationCoverBatch(
            batchID: preRegisteredBatch,
            decoded: 1,
            failed: 0,
            cancelled: 0
        )
        await fulfillment(of: [preRegisteredExpectation], timeout: 1.0)

        let alreadySettledBatch = UUID()
        let alreadySettledExpectation = expectation(description: "Release post-settled cover batch waiter fires")
        DebugInteractionLatencyProbe.completeNavigationCoverBatch(
            batchID: alreadySettledBatch,
            decoded: 1,
            failed: 0,
            cancelled: 0
        )
        DebugInteractionLatencyProbe.whenNavigationCoverBatchSettles(batchID: alreadySettledBatch) {
            alreadySettledExpectation.fulfill()
        }
        await fulfillment(of: [alreadySettledExpectation], timeout: 1.0)
    }

    func testMenuOpenAndItemActionEmitStructuredDebugLogs() async {
        let openExpectation = expectation(description: "Menu open log emitted")
        let actionExpectation = expectation(description: "Menu action log emitted")
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []

        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
            if event.message == "Menu open completed" {
                openExpectation.fulfill()
            } else if event.message == "Menu item action executed" {
                actionExpectation.fulfill()
            }
        }

        let startedAt = ProcessInfo.processInfo.systemUptime
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "card_button_menu",
            trigger: "button_anchor",
            startedAt: startedAt,
            measureMs: 4.25
        )
        DebugInteractionLatencyProbe.recordMenuGateOpen(
            kind: "cardMenu",
            owner: "workbenchPage"
        )
        DebugInteractionLatencyProbe.measureMenuItemAction(
            menuID: "card_button_menu",
            item: "Edit Cover"
        ) {}

        await fulfillment(of: [openExpectation, actionExpectation], timeout: 1.0)
        let openEvent = events.first { $0.message == "Menu open completed" }
        XCTAssertEqual(openEvent?.fields["menu_id"], "card_button_menu")
        XCTAssertEqual(openEvent?.fields["owner"], "workbenchPage")
        XCTAssertEqual(openEvent?.fields["trigger"], "button_anchor")

        let actionEvent = events.first { $0.message == "Menu item action executed" }
        XCTAssertEqual(actionEvent?.fields["menu_id"], "card_button_menu")
        XCTAssertEqual(actionEvent?.fields["item"], "Edit Cover")
    }

    func testDialogOpenInternalTransitionAndFilePanelEmitStructuredDebugLogs() async {
        let dialogOpenExpectation = expectation(description: "Dialog open log emitted")
        let internalTransitionExpectation = expectation(description: "Dialog internal transition log emitted")
        let filePanelExpectation = expectation(description: "File panel log emitted")
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []

        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
            switch event.message {
            case "Dialog open completed":
                dialogOpenExpectation.fulfill()
            case "Dialog internal transition completed":
                internalTransitionExpectation.fulfill()
            case "System file panel completed":
                filePanelExpectation.fulfill()
            default:
                break
            }
        }

        let start = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginDialogOpen(
            dialogID: "file_detail_video",
            trigger: "get_info",
            startedAt: start,
            syncPrepFinishedAt: start + 3_000_000,
            hasEntranceAnimation: true
        )
        DebugInteractionLatencyProbe.recordDialogAnimationFrame(
            dialogID: "file_detail_video",
            progress: 0.5,
            isEntering: true
        )
        DebugInteractionLatencyProbe.recordDialogAnimationFrame(
            dialogID: "file_detail_video",
            progress: 1.0,
            isEntering: true
        )

        DebugInteractionLatencyProbe.recordDialogInternalTransition(
            dialogID: "file_detail",
            action: "switch_paired_item",
            startedAt: ProcessInfo.processInfo.systemUptime,
            itemCount: 3
        )

        DebugInteractionLatencyProbe.recordSystemFilePanel(
            panelType: "NSOpenPanel",
            trigger: "library_choose_cover",
            mode: "sheet_or_modal",
            startedAt: start,
            panelPresentedAt: start + 12_000_000,
            completedAt: start + 500_000_000,
            didSelect: true
        )

        await fulfillment(
            of: [dialogOpenExpectation, internalTransitionExpectation, filePanelExpectation],
            timeout: 1.0
        )

        let openEvent = events.first { $0.message == "Dialog open completed" }
        XCTAssertEqual(openEvent?.fields["dialog_id"], "file_detail_video")
        XCTAssertEqual(openEvent?.fields["trigger"], "get_info")
        XCTAssertEqual(openEvent?.fields["anim_frames"], "2")
        assertMemoryAndCoverCacheTelemetryFields(in: openEvent?.fields)

        let stepEvent = events.first { $0.message == "Dialog internal transition completed" }
        XCTAssertEqual(stepEvent?.fields["dialog_id"], "file_detail")
        XCTAssertEqual(stepEvent?.fields["transition"], "switch_paired_item")
        XCTAssertEqual(stepEvent?.fields["trigger"], "items_3")
        assertMemoryAndCoverCacheTelemetryFields(in: stepEvent?.fields)

        let panelEvent = events.first { $0.message == "System file panel completed" }
        XCTAssertEqual(panelEvent?.fields["panel_type"], "NSOpenPanel")
        XCTAssertEqual(panelEvent?.fields["trigger"], "library_choose_cover")
        XCTAssertEqual(panelEvent?.fields["result"], "selected")
    }

    func testMainThreadStallThresholdFiltering() {
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []
        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
        }

        DebugInteractionLatencyProbe.recordMainThreadStall(
            stalledMilliseconds: 185.0,
            phase: "afterWaiting->beforeWaiting",
            lastAction: "nav:workbench:card_click",
            lastActionAgeMilliseconds: 10.0
        )
        XCTAssertTrue(events.isEmpty)

        DebugInteractionLatencyProbe.recordMainThreadStall(
            stalledMilliseconds: 45_499.1,
            phase: "beforeWaiting->entry",
            lastAction: "nav:command_panel:open_command_panel",
            lastActionAgeMilliseconds: 45_500.0
        )
        XCTAssertTrue(events.isEmpty)

        DebugInteractionLatencyProbe.recordMainThreadStall(
            stalledMilliseconds: 16_139.8,
            phase: "beforeWaiting->afterWaiting",
            lastAction: "nav:command_panel:open_command_panel",
            lastActionAgeMilliseconds: 16_140.0
        )
        XCTAssertTrue(events.isEmpty)

        DebugInteractionLatencyProbe.recordMainThreadStall(
            stalledMilliseconds: 12_340.0,
            phase: "exit->entry",
            lastAction: "menu:coverSummaryDescriptionPopover:open",
            lastActionAgeMilliseconds: 12_350.0
        )
        XCTAssertTrue(events.isEmpty)

        DebugInteractionLatencyProbe.recordMainThreadStall(
            stalledMilliseconds: 248.2,
            phase: "afterWaiting->beforeWaiting",
            lastAction: "nav:workbench:card_click",
            lastActionAgeMilliseconds: 18.4
        )
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.level, .warn)
        XCTAssertEqual(events.first?.message, "Main thread stall detected")
        XCTAssertEqual(events.first?.fields["stalled_ms"], "248.20")
        XCTAssertEqual(events.first?.fields["phase"], "afterWaiting->beforeWaiting")
        XCTAssertEqual(events.first?.fields["last_action"], "nav:workbench:card_click")
        XCTAssertEqual(events.first?.fields["last_action_age_ms"], "18.40")
    }

    func testReleaseMenuDenoisingAndDuplicatePopoverDeduplication() async {
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []
        DebugInteractionLatencyProbe.setBuildConfigurationOverride(.release)
        DebugInteractionLatencyProbe.setEventObserver { event in
            events.append(event)
        }

        // Fast menu open (< 100ms) and fast menu item action (< 100ms) in Release are suppressed.
        let now = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.recordMenuItemAction(
            menuID: "card_button_menu",
            item: "Play",
            startedAt: now,
            finishedAt: now + 5_000_000
        )
        XCTAssertTrue(events.isEmpty)

        // Slow menu item action (>= 100ms) in Release emits a warning with slow_menu=true.
        DebugInteractionLatencyProbe.recordMenuItemAction(
            menuID: "card_button_menu",
            item: "Slow Action",
            startedAt: now,
            finishedAt: now + 125_000_000
        )
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.level, .warn)
        XCTAssertEqual(events.first?.fields["slow_menu"], "true")

        // Switch back to Debug and verify duplicate in-flight menu open for same owner/kind only logs once.
        events.removeAll()
        DebugInteractionLatencyProbe.setBuildConfigurationOverride(.debug)
        let openExpectation = expectation(description: "Single deduplicated popover open emitted")
        DebugInteractionLatencyProbe.setEventObserver { event in
            if event.message == "Menu open completed" {
                events.append(event)
                openExpectation.fulfill()
            }
        }

        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "cover_summary_description_popover",
            trigger: "description_click",
            kind: "popover",
            startedAt: DebugInteractionLatencyProbe.now(),
            measureMilliseconds: 0
        )
        DebugInteractionLatencyProbe.recordMenuGateOpen(
            kind: "popover",
            owner: "coverSummaryDescriptionPopover"
        )
        // Second synchronous call within the same frame should be deduplicated.
        DebugInteractionLatencyProbe.recordMenuGateOpen(
            kind: "popover",
            owner: "coverSummaryDescriptionPopover"
        )

        await fulfillment(of: [openExpectation], timeout: 1.0)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.fields["menu_id"], "cover_summary_description_popover")
        XCTAssertEqual(events.first?.fields["trigger"], "description_click")

        // Verify normalizedDialogID strips UUID suffixes and replaces bare UUIDs.
        let randomUUID = UUID().uuidString
        XCTAssertEqual(
            DebugInteractionLatencyProbe.normalizedDialogID("confirmation:\(randomUUID)"),
            "confirmation"
        )
        XCTAssertEqual(
            DebugInteractionLatencyProbe.normalizedDialogID(randomUUID),
            "dialog"
        )
    }

    func testImmediateNavigationDoesNotInheritMismatchedPendingFromSurface() async {
        let expectation = expectation(description: "Overlay close log emitted")
        var captured: DebugInteractionLatencyProbe.LoggedEvent?

        DebugInteractionLatencyProbe.setEventObserver { event in
            if event.message == "Overlay module transition completed" {
                captured = event
                expectation.fulfill()
            }
        }

        let openStart = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginNavigation(
            domain: "playback_overlay",
            from: "closed",
            to: "playback_overlay_current",
            trigger: "open_playback_overlay",
            startedAt: openStart
        )
        XCTAssertTrue(DebugInteractionLatencyProbe.hasPendingNavigation(domain: "playback_overlay"))

        let closeStart = openStart + 10_000_000
        DebugInteractionLatencyProbe.completeImmediateNavigation(
            domain: "playback_overlay",
            from: "playback_overlay",
            to: "closed",
            trigger: "dismiss_playback_overlay",
            startedAt: closeStart,
            syncPrepFinishedAt: closeStart + 1_000_000
        )
        XCTAssertFalse(DebugInteractionLatencyProbe.hasPendingNavigation(domain: "playback_overlay"))

        await fulfillment(of: [expectation], timeout: 1.0)
        XCTAssertEqual(captured?.fields["from"], "playback_overlay")
        XCTAssertEqual(captured?.fields["to"], "closed")
        XCTAssertEqual(captured?.fields["trigger"], "dismiss_playback_overlay")
        assertMemoryAndCoverCacheTelemetryFields(in: captured?.fields)
    }

    func testMenuContextPreservesInitialClickTimestampAndClearsOnClose() async {
        let expectation = expectation(description: "Two menu opens logged")
        expectation.expectedFulfillmentCount = 2
        var events: [DebugInteractionLatencyProbe.LoggedEvent] = []

        DebugInteractionLatencyProbe.setEventObserver { event in
            if event.message == "Menu open completed" {
                events.append(event)
                expectation.fulfill()
            }
        }

        let clickStart = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "player_more_menu",
            trigger: "chrome_more_button",
            startedAt: clickStart,
            measureMilliseconds: 0
        )
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "player_more_menu",
            trigger: "layout_measure",
            startedAt: clickStart + 2_000_000,
            measureMilliseconds: 5.5
        )
        DebugInteractionLatencyProbe.recordMenuGateOpen(
            owner: "playbackPage",
            fallbackMenuID: "playerMoreMenu",
            openedAt: clickStart + 8_000_000
        )

        // Simulate a stale context cleared on menu close before opening the next menu.
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "player_more_menu",
            trigger: "stale_recalculate",
            startedAt: clickStart,
            measureMilliseconds: 5.5
        )
        DebugInteractionLatencyProbe.clearActiveMenuContext()

        let secondOpenAt = clickStart + 5_000_000_000
        DebugInteractionLatencyProbe.markMenuTriggerContext(
            menuID: "player_subtitle_menu",
            trigger: "chrome_subtitle_button",
            startedAt: secondOpenAt,
            measureMilliseconds: 3.2
        )
        DebugInteractionLatencyProbe.recordMenuGateOpen(
            owner: "playbackPage",
            fallbackMenuID: "playerSubtitleMenu",
            openedAt: secondOpenAt + 4_000_000
        )

        await fulfillment(of: [expectation], timeout: 1.0)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events[0].fields["menu_id"], "player_more_menu")
        XCTAssertEqual(events[0].fields["trigger"], "chrome_more_button")
        XCTAssertEqual(events[0].fields["prep_and_measure_ms"], "8.00")

        XCTAssertEqual(events[1].fields["menu_id"], "player_subtitle_menu")
        XCTAssertEqual(events[1].fields["trigger"], "chrome_subtitle_button")
        XCTAssertEqual(events[1].fields["prep_and_measure_ms"], "4.00")
    }

    func testWindowSizeTransitionSummaryRecordsFramesMaxGapPromotionAndReleaseSuppression() {
        final class EventBox: @unchecked Sendable {
            private let lock = NSLock()
            var items: [DebugInteractionLatencyProbe.LoggedEvent] = []
            func append(_ event: DebugInteractionLatencyProbe.LoggedEvent) {
                lock.lock(); items.append(event); lock.unlock()
            }
            func clear() {
                lock.lock(); items.removeAll(); lock.unlock()
            }
            var snapshot: [DebugInteractionLatencyProbe.LoggedEvent] {
                lock.lock(); defer { lock.unlock() }; return items
            }
        }
        let captured = EventBox()
        DebugInteractionLatencyProbe.setEventObserver { event in
            if event.message == "Window size transition completed" {
                captured.append(event)
            }
        }

        let t0 = DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginSizeTransition(
            window: "main",
            trigger: "fullscreen",
            surface: "playback_overlay_current",
            startSize: CGSize(width: 1000, height: 640),
            startedAt: t0
        )
        XCTAssertTrue(DebugInteractionLatencyProbe.hasActiveSizeTransition(window: "main"))

        DebugInteractionLatencyProbe.recordSizeTransitionFrame(window: "main", at: t0 + 4_000_000)
        DebugInteractionLatencyProbe.recordSizeTransitionFrame(window: "main", at: t0 + 20_000_000)
        DebugInteractionLatencyProbe.recordSizeTransitionFrame(window: "main", at: t0 + 28_000_000)
        DebugInteractionLatencyProbe.recordCardGridPass(window: "main", subviewCount: 40, isMeasure: true, durationNs: 500_000)
        DebugInteractionLatencyProbe.recordCardGridPass(window: "main", subviewCount: 40, isMeasure: false, durationNs: 300_000)
        DebugInteractionLatencyProbe.measureTableReflow(window: "main") {
            DebugInteractionLatencyProbe.recordTableRowMeasurement(window: "main")
            DebugInteractionLatencyProbe.recordTableRowMeasurement(window: "main")
        }
        DebugInteractionLatencyProbe.measureTableDraw(window: "main", isBodyPass: true) {
            DebugInteractionLatencyProbe.recordTableRowsDrawn(window: "main", count: 12)
        }
        // Outside an active reel layout/draw pass (e.g. an occluded reel), text measurements are ignored.
        DebugInteractionLatencyProbe.recordReelTextMeasurement(window: "main")
        DebugInteractionLatencyProbe.measureReelLayout(window: "main") {
            DebugInteractionLatencyProbe.recordReelTextMeasurement(window: "main")
        }
        DebugInteractionLatencyProbe.measureReelDraw(window: "main") { 7 }
        DebugInteractionLatencyProbe.recordCoveredCardGridPass(window: "main", subviewCount: 30, isMeasure: false, durationNs: 250_000)
        DebugInteractionLatencyProbe.recordPlaybackSizeTransition(
            window: "main",
            isPlaying: true,
            videoFrames: 18,
            maxInterFrameGapMs: 34.12,
            displayLayerLayouts: 18,
            displayLayerFlushes: 0
        )
        XCTAssertTrue(captured.snapshot.isEmpty)

        DebugInteractionLatencyProbe.endSizeTransition(
            window: "main",
            endSize: CGSize(width: 1440, height: 900),
            at: t0 + 50_000_000
        )
        XCTAssertFalse(DebugInteractionLatencyProbe.hasActiveSizeTransition(window: "main"))
        let events = captured.snapshot
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].level, .debug)
        XCTAssertEqual(events[0].domain, .system)
        XCTAssertEqual(events[0].fields["trigger"], "fullscreen")
        XCTAssertEqual(events[0].fields["window"], "main")
        XCTAssertEqual(events[0].fields["surface"], "playback_overlay_current")
        XCTAssertEqual(events[0].fields["from"], "1000x640")
        XCTAssertEqual(events[0].fields["to"], "1440x900")
        XCTAssertEqual(events[0].fields["frames"], "3")
        XCTAssertEqual(events[0].fields["max_frame_gap_ms"], "16.00")
        XCTAssertEqual(events[0].fields["total_ms"], "50.00")
        XCTAssertEqual(events[0].fields["cards"], "40")
        XCTAssertEqual(events[0].fields["grid_measures"], "1")
        XCTAssertEqual(events[0].fields["grid_places"], "1")
        XCTAssertEqual(events[0].fields["table_reflows"], "1")
        XCTAssertEqual(events[0].fields["table_row_measures"], "2")
        XCTAssertEqual(events[0].fields["table_draws"], "1")
        XCTAssertEqual(events[0].fields["table_rows_drawn"], "12")
        XCTAssertEqual(events[0].fields["reel_layouts"], "1")
        XCTAssertEqual(events[0].fields["reel_text_measures"], "1")
        XCTAssertEqual(events[0].fields["reel_draws"], "1")
        XCTAssertEqual(events[0].fields["reel_cues_drawn"], "7")
        XCTAssertEqual(events[0].fields["covered_cards"], "30")
        XCTAssertEqual(events[0].fields["covered_grid_measures"], "0")
        XCTAssertEqual(events[0].fields["covered_grid_places"], "1")
        XCTAssertEqual(events[0].fields["video_playing"], "1")
        XCTAssertEqual(events[0].fields["video_frames"], "18")
        XCTAssertEqual(events[0].fields["video_max_gap_ms"], "34.12")
        XCTAssertEqual(events[0].fields["dl_layouts"], "18")
        XCTAssertEqual(events[0].fields["dl_flushes"], "0")
        XCTAssertNil(events[0].fields["table_chrome_passes"])
        XCTAssertNil(events[0].fields["nsviews"])

        // Mismatched expectedTrigger does not close promoted transition.
        captured.clear()
        DebugInteractionLatencyProbe.beginSizeTransition(
            window: "main",
            trigger: "window_zoom",
            surface: "library",
            startSize: CGSize(width: 1000, height: 640),
            startedAt: t0 + 100_000_000
        )
        DebugInteractionLatencyProbe.endSizeTransition(
            window: "main",
            endSize: CGSize(width: 720, height: 900),
            expectedTrigger: "live_resize",
            at: t0 + 120_000_000
        )
        XCTAssertTrue(DebugInteractionLatencyProbe.hasActiveSizeTransition(window: "main"))
        XCTAssertTrue(captured.snapshot.isEmpty)

        DebugInteractionLatencyProbe.reset()
        XCTAssertFalse(DebugInteractionLatencyProbe.hasActiveSizeTransition(window: "main"))

        // Release configuration suppresses window size transition logs.
        DebugInteractionLatencyProbe.setBuildConfigurationOverride(.release)
        DebugInteractionLatencyProbe.setEventObserver { event in
            if event.message == "Window size transition completed" {
                captured.append(event)
            }
        }
        DebugInteractionLatencyProbe.beginSizeTransition(
            window: "settings",
            trigger: "window_zoom",
            surface: "settings_general",
            startSize: CGSize(width: 880, height: 640),
            startedAt: t0
        )
        XCTAssertFalse(DebugInteractionLatencyProbe.hasActiveSizeTransition(window: "settings"))
        DebugInteractionLatencyProbe.endSizeTransition(
            window: "settings",
            endSize: CGSize(width: 1100, height: 800),
            at: t0 + 40_000_000
        )
        XCTAssertTrue(captured.snapshot.isEmpty)
    }

    private func assertMemoryAndCoverCacheTelemetryFields(
        in fields: [String: String]?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let fields else {
            XCTFail("Expected non-nil telemetry fields", file: file, line: line)
            return
        }
        guard let memoryMBText = fields["memory_mb"],
              let memoryMB = Double(memoryMBText),
              let deltaMBText = fields["memory_delta_mb"],
              Double(deltaMBText) != nil,
              let peakMBText = fields["peak_memory_mb"],
              let peakMB = Double(peakMBText),
              let coverCacheMBText = fields["cover_cache_mb"],
              let coverCacheMB = Double(coverCacheMBText),
              let coverCacheCountText = fields["cover_cache_count"],
              let coverCacheCount = Int(coverCacheCountText)
        else {
            XCTFail("Missing or malformed memory telemetry fields: \(fields)", file: file, line: line)
            return
        }
        XCTAssertGreaterThan(memoryMB, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(peakMB, memoryMB, file: file, line: line)
        XCTAssertTrue(
            deltaMBText.hasPrefix("+") || deltaMBText.hasPrefix("-"),
            "Expected signed memory_delta_mb, got \(deltaMBText)",
            file: file,
            line: line
        )
        XCTAssertGreaterThanOrEqual(coverCacheMB, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(coverCacheCount, 0, file: file, line: line)
    }
}
