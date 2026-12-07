import Foundation

/// Shared surface/page preparation state machine that holds the previously
/// presented destination until the next destination's lightweight list/detail
/// data is ready, avoiding unready empty/spinner flashes while allowing covers
/// to stream in asynchronously after first-frame presentation.
@MainActor
final class SurfacePresentationTransitionTracker<Destination: Equatable> {
    private struct PendingAsyncNavigation {
        let domain: String
        let previousLabel: String
        let targetLabel: String
        let trigger: String
        let preparationStartedAt: UInt64
        let dataReadyAt: UInt64
        let containerSwapAt: UInt64
        let coverBatchID: UUID
    }

    private var lastTarget: Destination?
    private var lastPresented: Destination?
    private var lastRecorded: Destination?
    private var asyncPrepared: Destination?
    private var preparationTask: Task<Void, Never>?
    private var activeDomain: String?
    private var pendingAsyncNavigation: PendingAsyncNavigation?
    private(set) var currentCoverBatch: LibraryCoverDecodeBatch?

    deinit {
        preparationTask?.cancel()
    }

    func resolvedDestination(
        for target: Destination?,
        domain: String,
        isReady: (Destination) -> Bool
    ) -> Destination? {
        activeDomain = domain
        if lastTarget != target {
            lastTarget = target
            asyncPrepared = nil
        }
        guard let target else {
            lastPresented = nil
            currentCoverBatch = nil
            return nil
        }
        if asyncPrepared == target || isReady(target) {
            if lastPresented != target || currentCoverBatch == nil {
                currentCoverBatch = beginCoverBatch(domain: domain)
            }
            lastPresented = target
            return target
        }
        return lastPresented
    }

    func cancelPreparation() {
        preparationTask?.cancel()
        preparationTask = nil
        pendingAsyncNavigation = nil
        if let activeDomain {
            DebugInteractionLatencyProbe.cancelActiveNavigationCoverBatch(domain: activeDomain)
        }
    }

    func reset() {
        cancelPreparation()
        lastTarget = nil
        lastPresented = nil
        lastRecorded = nil
        asyncPrepared = nil
        currentCoverBatch = nil
    }

    func advanceDecodeEpochAfterUncover() {
        guard currentCoverBatch != nil else {
            return
        }
        currentCoverBatch = LibraryCoverDecodeBatch(
            batchID: nil,
            epoch: LibraryCoverDecodeEpoch.next()
        )
    }

    func commitPendingAsyncNavigation() {
        guard let pending = pendingAsyncNavigation else {
            return
        }
        pendingAsyncNavigation = nil
        DebugInteractionLatencyProbe.recordNavigationPreparation(
            domain: pending.domain,
            from: pending.previousLabel,
            to: pending.targetLabel,
            fallbackTrigger: pending.trigger,
            preparationStartedAt: pending.preparationStartedAt,
            dataReadyAt: pending.dataReadyAt,
            containerSwapAt: pending.containerSwapAt,
            coverBatchID: pending.coverBatchID
        )
    }

    func schedulePreparationIfNeeded(
        for destination: Destination?,
        domain: String,
        readyTrigger: String,
        asyncTrigger: String,
        diagnosticLabel: (Destination?) -> String,
        isReady: (Destination) -> Bool,
        prepare: @escaping (Destination) async -> UInt64,
        onImmediateReady: () -> Void = {},
        onPrepared: @escaping () -> Void
    ) {
        activeDomain = domain
        let preparationStartedAt = DebugInteractionLatencyProbe.now()
        let previousLabel = diagnosticLabel(lastRecorded)
        let targetLabel = diagnosticLabel(destination)
        let didChange = lastRecorded != destination
            || DebugInteractionLatencyProbe.hasPendingNavigation(domain: domain)
        preparationTask?.cancel()
        preparationTask = nil
        pendingAsyncNavigation = nil
        guard let destination else {
            reset()
            return
        }
        if asyncPrepared == destination || isReady(destination) {
            if lastPresented != destination || currentCoverBatch == nil {
                currentCoverBatch = beginCoverBatch(domain: domain)
            }
            lastPresented = destination
            lastRecorded = destination
            if didChange {
                let swapAt = DebugInteractionLatencyProbe.now()
                DebugInteractionLatencyProbe.recordNavigationPreparation(
                    domain: domain,
                    from: previousLabel,
                    to: targetLabel,
                    fallbackTrigger: readyTrigger,
                    preparationStartedAt: preparationStartedAt,
                    dataReadyAt: swapAt,
                    containerSwapAt: swapAt,
                    coverBatchID: currentCoverBatch?.batchID
                )
            }
            onImmediateReady()
            return
        }
        preparationTask = Task { @MainActor [weak self] in
            let dataReadyAt = await prepare(destination)
            guard let self, !Task.isCancelled else {
                return
            }
            let swapAt = DebugInteractionLatencyProbe.now()
            let batch = self.beginCoverBatch(domain: domain, at: swapAt)
            self.preparationTask = nil
            self.lastTarget = destination
            self.asyncPrepared = destination
            self.currentCoverBatch = batch
            self.lastPresented = destination
            self.lastRecorded = destination
            if let batchID = batch.batchID {
                self.pendingAsyncNavigation = PendingAsyncNavigation(
                    domain: domain,
                    previousLabel: previousLabel,
                    targetLabel: targetLabel,
                    trigger: asyncTrigger,
                    preparationStartedAt: preparationStartedAt,
                    dataReadyAt: dataReadyAt,
                    containerSwapAt: swapAt,
                    coverBatchID: batchID
                )
            }
            onPrepared()
        }
    }

    private func beginCoverBatch(
        domain: String,
        at timestamp: UInt64 = DebugInteractionLatencyProbe.now()
    ) -> LibraryCoverDecodeBatch {
        let batchID = UUID()
        DebugInteractionLatencyProbe.prepareNavigationCoverBatch(
            domain: domain,
            batchID: batchID,
            at: timestamp
        )
        return LibraryCoverDecodeBatch(
            batchID: batchID,
            epoch: LibraryCoverDecodeEpoch.next()
        )
    }
}
