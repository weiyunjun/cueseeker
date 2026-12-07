import Foundation

/// Shared surface/page preparation state machine that holds the previously
/// presented destination until the next destination's lightweight data is ready
/// and its first-screen visible covers either hit memory cache or finish within
/// the bounded micro-budget prewarm.
@MainActor
final class SurfacePresentationTransitionTracker<Destination: Equatable> {
    private var lastTarget: Destination?
    private var lastPresented: Destination?
    private var lastRecorded: Destination?
    private var asyncPrepared: Destination?
    private var preparationTask: Task<Void, Never>?
    private var activeDomain: String?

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
        if let activeDomain {
            LibraryCoverImagePipeline.shared.cancelPrewarm(domain: activeDomain)
        }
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
        preservesInFlightPrewarm: (Destination) -> Bool = { _ in false },
        consumePreparedMetrics: (Destination) -> (dataReadyAt: UInt64, coverStats: LibraryCoverPrewarmStats)? = { _ in nil },
        prepare: @escaping (Destination) async -> (dataReadyAt: UInt64, coverStats: LibraryCoverPrewarmStats),
        onImmediateReady: () -> Void = {},
        onPrepared: @escaping () -> Void,
        onPresentationCommitted: ((LibraryCoverPrewarmStats) -> Void)? = nil
    ) {
        activeDomain = domain
        let preparationStartedAt = DebugInteractionLatencyProbe.now()
        let previousLabel = diagnosticLabel(lastRecorded)
        let targetLabel = diagnosticLabel(destination)
        let didChange = lastRecorded != destination || DebugInteractionLatencyProbe.hasPendingNavigation(domain: domain)
        preparationTask?.cancel()
        preparationTask = nil
        guard let destination else { reset(); return }
        let preservesPrewarm = preservesInFlightPrewarm(destination)
        if didChange && !preservesPrewarm { LibraryCoverImagePipeline.shared.cancelPrewarm(domain: domain) }
        if asyncPrepared == destination || isReady(destination) {
            let needsRefresh = lastPresented != destination
            let preparedMetrics = consumePreparedMetrics(destination)
            let coverStats = preparedMetrics?.coverStats ?? cachedCoverStats(destination)
            lastPresented = destination
            lastRecorded = destination
            if needsRefresh { asyncPrepared = destination; onPrepared() }
            if didChange {
                if !preservesPrewarm { LibraryCoverDecodeEpoch.next() }
                let swapAt = DebugInteractionLatencyProbe.now()
                DebugInteractionLatencyProbe.recordNavigationPreparation(
                    domain: domain, from: previousLabel, to: targetLabel, fallbackTrigger: readyTrigger,
                    preparationStartedAt: preparationStartedAt, dataReadyAt: preparedMetrics?.dataReadyAt ?? swapAt,
                    coverStats: coverStats, containerSwapAt: swapAt
                )
            }
            onImmediateReady()
            onPresentationCommitted?(coverStats)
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
            onPresentationCommitted?(metrics.coverStats)
        }
    }
}
