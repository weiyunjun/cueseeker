import Foundation

/// Shared surface/page preparation state machine that holds the previously
/// presented destination until the next destination's data and first-screen
/// covers are ready in memory, eliminating loading flashes across navigation.
@MainActor
final class SurfacePresentationTransitionTracker<Destination: Equatable> {
    private var lastTarget: Destination?
    private var lastPresented: Destination?
    private var lastRecorded: Destination?
    private var asyncPrepared: Destination?
    private var preparationTask: Task<Void, Never>?

    deinit {
        preparationTask?.cancel()
    }

    func resolvedDestination(
        for target: Destination?,
        isReady: (Destination) -> Bool
    ) -> Destination? {
        if lastTarget != target {
            lastTarget = target
            asyncPrepared = nil
        }
        guard let target else {
            lastPresented = nil
            return nil
        }
        if asyncPrepared == target || isReady(target) {
            lastPresented = target
            return target
        }
        return lastPresented
    }

    func cancelPreparation() {
        preparationTask?.cancel()
        preparationTask = nil
    }

    func reset() {
        cancelPreparation()
        lastTarget = nil
        lastPresented = nil
        lastRecorded = nil
        asyncPrepared = nil
    }

    func schedulePreparationIfNeeded(
        for destination: Destination?,
        domain: String,
        readyTrigger: String,
        asyncTrigger: String,
        diagnosticLabel: (Destination?) -> String,
        isReady: (Destination) -> Bool,
        cachedCoverStats: (Destination) -> LibraryCoverPrewarmStats,
        prepare: @escaping (Destination) async -> (
            dataReadyAt: UInt64,
            coverStats: LibraryCoverPrewarmStats
        ),
        onImmediateReady: () -> Void = {},
        onPrepared: @escaping () -> Void
    ) {
        let preparationStartedAt = DebugInteractionLatencyProbe.now()
        let previousLabel = diagnosticLabel(lastRecorded)
        let targetLabel = diagnosticLabel(destination)
        let didChange = lastRecorded != destination
            || DebugInteractionLatencyProbe.hasPendingNavigation(domain: domain)
        preparationTask?.cancel()
        preparationTask = nil
        guard let destination else {
            reset()
            return
        }
        if asyncPrepared == destination || isReady(destination) {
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
                    coverStats: cachedCoverStats(destination),
                    containerSwapAt: swapAt
                )
            }
            onImmediateReady()
            return
        }
        preparationTask = Task { @MainActor [weak self] in
            let metrics = await prepare(destination)
            guard let self, !Task.isCancelled else {
                return
            }
            let swapAt = DebugInteractionLatencyProbe.now()
            self.preparationTask = nil
            self.lastTarget = destination
            self.asyncPrepared = destination
            self.lastPresented = destination
            self.lastRecorded = destination
            onPrepared()
            DebugInteractionLatencyProbe.recordNavigationPreparation(
                domain: domain,
                from: previousLabel,
                to: targetLabel,
                fallbackTrigger: asyncTrigger,
                preparationStartedAt: preparationStartedAt,
                dataReadyAt: metrics.dataReadyAt,
                coverStats: metrics.coverStats,
                containerSwapAt: swapAt
            )
        }
    }
}
