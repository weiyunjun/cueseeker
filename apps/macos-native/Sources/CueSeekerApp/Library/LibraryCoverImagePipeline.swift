import CoreGraphics
import Foundation
import ImageIO
import CueSeekerCore
import CueSeekerPlayback

struct LibraryCoverImageKey: Hashable, Sendable {
    let path: String
    let revision: String
    let profileVersion: Int

    init(
        path: String,
        revision: String,
        profileVersion: Int = LibraryCoverDisplayProfileVersion.current
    ) {
        self.path = path
        self.revision = revision
        self.profileVersion = profileVersion
    }

    static func current(path: String?, revision: String?) -> LibraryCoverImageKey? {
        guard let path, !path.isEmpty,
              let revision, !revision.isEmpty
        else {
            return nil
        }
        return LibraryCoverImageKey(path: path, revision: revision)
    }

    fileprivate var deterministicSortKey: String {
        "\(path)\n\(revision)\n\(profileVersion)"
    }
}

struct LibraryDecodedCoverImage: @unchecked Sendable {
    let image: CGImage
    let cost: Int
}

struct LibraryCoverDecodePriority: Equatable, Sendable {
    enum Placement: Int, Equatable, Sendable {
        case coverSummary = 0
        case gridItem = 1
    }

    let epoch: UInt64
    let placement: Placement
    let order: Int

    static let `default` = LibraryCoverDecodePriority(
        epoch: 0,
        placement: .gridItem,
        order: .max
    )

    init(
        epoch: UInt64 = 0,
        placement: Placement = .gridItem,
        order: Int = 0
    ) {
        self.epoch = epoch
        self.placement = placement
        self.order = order
    }

    /// Returns `true` when `self` should be decoded ahead of `other`.
    func precedes(_ other: Self) -> Bool {
        if epoch != other.epoch {
            return epoch > other.epoch
        }
        if placement != other.placement {
            return placement.rawValue < other.placement.rawValue
        }
        return order < other.order
    }
}

enum LibraryCoverDecodeEpoch {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var value: UInt64 = 0
    }

    private static let state = State()

    static var current: UInt64 {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.value
    }

    @discardableResult
    static func next() -> UInt64 {
        state.lock.lock()
        defer { state.lock.unlock() }
        state.value &+= 1
        return state.value
    }
}

struct LibraryCoverDecodeBatch: Equatable, Sendable {
    let batchID: UUID?
    let epoch: UInt64
    let surfaceID: String
}

@MainActor
final class LibraryCoverDecodeEpochBox {
    var epoch: UInt64 = 0
    var lastDatasetToken: UInt64?
}

struct LibraryCoverImagePipelineConfiguration: Equatable, Sendable {
    static func defaultMaxConcurrentDecodes(
        activeProcessorCount: Int = ProcessInfo.processInfo.activeProcessorCount
    ) -> Int {
        min(max(4, activeProcessorCount), 8)
    }

    static let production = LibraryCoverImagePipelineConfiguration(
        costLimitBytes: 128 * 1_024 * 1_024,
        countLimit: nil,
        maxConcurrentDecodes: defaultMaxConcurrentDecodes()
    )

    let costLimitBytes: Int
    let countLimit: Int?
    let maxConcurrentDecodes: Int

    init(
        costLimitBytes: Int,
        countLimit: Int? = nil,
        maxConcurrentDecodes: Int
    ) {
        self.costLimitBytes = max(0, costLimitBytes)
        self.countLimit = countLimit.map { max(0, $0) }
        self.maxConcurrentDecodes = max(1, maxConcurrentDecodes)
    }
}

struct LibraryCoverImagePipelineDiagnostics: Equatable, Sendable {
    let totalCostBytes: Int
    let cachedKeys: Set<LibraryCoverImageKey>
    let inFlightRequestCount: Int
    let waiterCount: Int
    let activeDecodeCount: Int
    let queuedDecodeCount: Int
}

private final class LibraryCoverImageWaiterCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

final class LibraryCoverImageMemoryCache: @unchecked Sendable {
    private struct CacheEntry {
        let decodedImage: LibraryDecodedCoverImage
        let cost: Int
        var lastAccess: UInt64
    }

    private let lock = NSLock()
    private let configuration: LibraryCoverImagePipelineConfiguration
    private var cache: [LibraryCoverImageKey: CacheEntry] = [:]
    private var failedKeys: Set<LibraryCoverImageKey> = []
    private var totalCostBytes = 0
    private var accessClock: UInt64 = 0

    init(configuration: LibraryCoverImagePipelineConfiguration) {
        self.configuration = configuration
    }

    func cachedImage(for key: LibraryCoverImageKey) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard var entry = cache[key] else {
            return nil
        }
        accessClock &+= 1
        entry.lastAccess = accessClock
        cache[key] = entry
        return entry.decodedImage.image
    }

    func hasFailedDecode(for key: LibraryCoverImageKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return failedKeys.contains(key)
    }

    func isCoverReady(for key: LibraryCoverImageKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cache[key] != nil || failedKeys.contains(key)
    }

    func recordFailedDecode(for key: LibraryCoverImageKey) {
        lock.lock()
        defer { lock.unlock() }
        guard cache[key] == nil else {
            return
        }
        failedKeys.insert(key)
    }

    func cachedDecodedImage(for key: LibraryCoverImageKey) -> LibraryDecodedCoverImage? {
        lock.lock()
        defer { lock.unlock() }
        guard var entry = cache[key] else {
            return nil
        }
        accessClock &+= 1
        entry.lastAccess = accessClock
        cache[key] = entry
        return entry.decodedImage
    }

    func insert(
        _ decodedImage: LibraryDecodedCoverImage,
        for key: LibraryCoverImageKey
    ) {
        let cost = max(1, decodedImage.cost)
        guard configuration.costLimitBytes > 0,
              configuration.countLimit.map({ $0 > 0 }) ?? true,
              cost <= configuration.costLimitBytes
        else {
            return
        }

        lock.lock()
        defer { lock.unlock() }

        failedKeys.remove(key)
        if let existing = cache.removeValue(forKey: key) {
            totalCostBytes = max(0, totalCostBytes - existing.cost)
        }
        accessClock &+= 1
        cache[key] = CacheEntry(
            decodedImage: decodedImage,
            cost: cost,
            lastAccess: accessClock
        )
        totalCostBytes += cost

        while totalCostBytes > configuration.costLimitBytes
                || (configuration.countLimit.map { cache.count > $0 } ?? false) {
            guard let victim = cache.min(by: { lhs, rhs in
                if lhs.value.lastAccess != rhs.value.lastAccess {
                    return lhs.value.lastAccess < rhs.value.lastAccess
                }
                return lhs.key.deterministicSortKey < rhs.key.deterministicSortKey
            }) else {
                break
            }
            cache.removeValue(forKey: victim.key)
            totalCostBytes = max(0, totalCostBytes - victim.value.cost)
        }
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll(keepingCapacity: false)
        failedKeys.removeAll(keepingCapacity: false)
        totalCostBytes = 0
    }

    func remove(path: String) {
        lock.lock()
        defer { lock.unlock() }
        let cachedKeys = cache.keys.filter { $0.path == path }
        for key in cachedKeys {
            if let entry = cache.removeValue(forKey: key) {
                totalCostBytes = max(0, totalCostBytes - entry.cost)
            }
        }
        failedKeys = failedKeys.filter { $0.path != path }
    }

    var diagnosticsData: (totalCostBytes: Int, cachedKeys: Set<LibraryCoverImageKey>) {
        lock.lock()
        defer { lock.unlock() }
        return (totalCostBytes, Set(cache.keys))
    }

    var usageSnapshot: (totalCostBytes: Int, count: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (totalCostBytes, cache.count)
    }

    func trim(retainingMostRecentCount maxCount: Int) {
        let clampedCount = max(0, maxCount)
        lock.lock()
        defer { lock.unlock() }
        guard clampedCount > 0 else {
            cache.removeAll(keepingCapacity: false)
            failedKeys.removeAll(keepingCapacity: false)
            totalCostBytes = 0
            return
        }
        while cache.count > clampedCount {
            guard let victim = cache.min(by: { lhs, rhs in
                if lhs.value.lastAccess != rhs.value.lastAccess {
                    return lhs.value.lastAccess < rhs.value.lastAccess
                }
                return lhs.key.deterministicSortKey < rhs.key.deterministicSortKey
            }) else {
                break
            }
            cache.removeValue(forKey: victim.key)
            totalCostBytes = max(0, totalCostBytes - victim.value.cost)
        }
    }
}

actor LibraryCoverImagePipeline {
    typealias Decoder = @Sendable (LibraryCoverImageKey) -> LibraryDecodedCoverImage?

    static let shared = LibraryCoverImagePipeline(installMemoryPressureMonitor: true)
    static let firstScreenPrewarmLimit = 20
    static let defaultPrewarmBudgetNanoseconds: UInt64 = 40_000_000

    private static let decodeQueue = DispatchQueue(
        label: "com.cueseeker.library-cover-decode",
        qos: .userInitiated,
        attributes: .concurrent
    )

    private struct InFlightRequest {
        enum WaiterDelivery {
            case image(CheckedContinuation<LibraryDecodedCoverImage?, Error>)
            case prewarmBatch(UUID)
        }

        struct Waiter {
            let delivery: WaiterDelivery
            let cancellation: LibraryCoverImageWaiterCancellation
            let priority: LibraryCoverDecodePriority
            let enqueueSequence: UInt64
        }

        var generation: UInt64
        var waiters: [UUID: Waiter]
        var decodeCancellation: LibraryCoverImageWaiterCancellation?
        var acceptsResult: Bool
        var detachedHandoffEpoch: UInt64?

        var highestLivePriority: (priority: LibraryCoverDecodePriority, sequence: UInt64)? {
            waiters.values.reduce(into: nil) { best, waiter in
                guard !waiter.cancellation.isCancelled else { return }
                let candidate = (waiter.priority, waiter.enqueueSequence)
                if let current = best {
                    if Self.isHigherRank(candidate, than: current) {
                        best = candidate
                    }
                } else {
                    best = candidate
                }
            }
        }

        static func isHigherRank(
            _ lhs: (priority: LibraryCoverDecodePriority, sequence: UInt64),
            than rhs: (priority: LibraryCoverDecodePriority, sequence: UInt64)
        ) -> Bool {
            lhs.priority.precedes(rhs.priority)
                || (lhs.priority == rhs.priority && lhs.sequence < rhs.sequence)
        }
    }

    private struct PrewarmBatch {
        let epoch: UInt64
        var remainingWaiterIDsByKey: [LibraryCoverImageKey: UUID]
        var continuation: CheckedContinuation<Void, Never>?
        var timeoutTask: Task<Void, Never>?
    }

    private let configuration: LibraryCoverImagePipelineConfiguration
    private let customDecoder: Decoder?
    private let memoryCache: LibraryCoverImageMemoryCache
    nonisolated(unsafe) private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var requestGeneration: UInt64 = 0
    private var waiterSequence: UInt64 = 0
    private var inFlight: [LibraryCoverImageKey: InFlightRequest] = [:]
    private var pendingKeys: [LibraryCoverImageKey] = []
    private var prewarmBatches: [UUID: PrewarmBatch] = [:]
    private var activeDecodeCount = 0

    init(
        configuration: LibraryCoverImagePipelineConfiguration = .production,
        decoder: Decoder? = nil,
        installMemoryPressureMonitor: Bool = false
    ) {
        self.configuration = configuration
        self.customDecoder = decoder
        let cache = LibraryCoverImageMemoryCache(configuration: configuration)
        self.memoryCache = cache
        if installMemoryPressureMonitor {
            let source = DispatchSource.makeMemoryPressureSource(
                eventMask: [.warning, .critical],
                queue: .global(qos: .utility)
            )
            source.setEventHandler { [weak cache] in
                let isCritical = source.data.contains(.critical)
                cache?.trim(
                    retainingMostRecentCount: isCritical ? 0 : Self.firstScreenPrewarmLimit
                )
            }
            source.resume()
            self.memoryPressureSource = source
        }
    }

    deinit {
        memoryPressureSource?.cancel()
    }

    nonisolated func handleMemoryPressure(isCritical: Bool = false) {
        memoryCache.trim(
            retainingMostRecentCount: isCritical ? 0 : Self.firstScreenPrewarmLimit
        )
    }

    nonisolated func cachedImage(for key: LibraryCoverImageKey) -> CGImage? {
        memoryCache.cachedImage(for: key)
    }

    nonisolated func hasFailedDecode(for key: LibraryCoverImageKey) -> Bool {
        memoryCache.hasFailedDecode(for: key)
    }

    nonisolated func areCoversReady(_ keys: [LibraryCoverImageKey]) -> Bool {
        keys.allSatisfy { memoryCache.isCoverReady(for: $0) }
    }

    nonisolated var memoryCacheUsageSnapshot: (totalCostBytes: Int, count: Int) {
        memoryCache.usageSnapshot
    }

    @discardableResult
    func prewarmVisibleCovers(
        coverSummaryKey: LibraryCoverImageKey? = nil,
        gridKeys: [LibraryCoverImageKey],
        epoch: UInt64 = LibraryCoverDecodeEpoch.next(),
        budgetNanoseconds: UInt64 = defaultPrewarmBudgetNanoseconds
    ) async -> Double {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        cancelStaleDetachedHandoffs(beforeEpoch: epoch)
        guard !Task.isCancelled, budgetNanoseconds > 0 else {
            return 0
        }

        var seen: Set<LibraryCoverImageKey> = []
        var targets: [(key: LibraryCoverImageKey, priority: LibraryCoverDecodePriority)] = []
        if let coverSummaryKey,
           seen.insert(coverSummaryKey).inserted,
           !memoryCache.isCoverReady(for: coverSummaryKey)
        {
            targets.append((
                coverSummaryKey,
                LibraryCoverDecodePriority(epoch: epoch, placement: .coverSummary, order: 0)
            ))
        }
        for (index, key) in gridKeys.enumerated()
        where seen.insert(key).inserted && !memoryCache.isCoverReady(for: key) {
            targets.append((
                key,
                LibraryCoverDecodePriority(epoch: epoch, placement: .gridItem, order: index)
            ))
        }
        guard !targets.isEmpty else {
            return 0
        }

        let batchID = UUID()
        let outerCancellation = LibraryCoverImageWaiterCancellation()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                startPrewarmBatch(
                    batchID: batchID,
                    epoch: epoch,
                    targets: targets,
                    budgetNanoseconds: budgetNanoseconds,
                    outerCancellation: outerCancellation,
                    continuation: continuation
                )
            }
        } onCancel: {
            outerCancellation.cancel()
            Task(priority: .userInitiated) {
                await self.cancelPrewarmBatch(batchID: batchID)
            }
        }

        let finishedAt = DispatchTime.now().uptimeNanoseconds
        guard finishedAt >= startedAt else { return 0 }
        return Double(finishedAt - startedAt) / 1_000_000
    }

    func image(
        for key: LibraryCoverImageKey,
        priority: LibraryCoverDecodePriority = .default
    ) async throws -> CGImage? {
        try Task.checkCancellation()
        if let decodedImage = cachedDecodedImage(for: key) {
            return decodedImage.image
        }
        if memoryCache.hasFailedDecode(for: key) {
            return nil
        }

        let waiterID = UUID()
        let cancellation = LibraryCoverImageWaiterCancellation()
        let decodedImage = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                registerWaiter(
                    continuation,
                    cancellation: cancellation,
                    waiterID: waiterID,
                    key: key,
                    priority: priority
                )
            }
        } onCancel: {
            cancellation.cancel()
            Task(priority: .userInitiated) {
                await self.cancelWaiter(waiterID: waiterID, key: key)
            }
        }
        try Task.checkCancellation()
        return decodedImage?.image
    }

    func diagnostics() -> LibraryCoverImagePipelineDiagnostics {
        let (totalCostBytes, cachedKeys) = memoryCache.diagnosticsData
        return LibraryCoverImagePipelineDiagnostics(
            totalCostBytes: totalCostBytes,
            cachedKeys: cachedKeys,
            inFlightRequestCount: inFlight.count,
            waiterCount: inFlight.values.reduce(0) { total, request in
                total + request.waiters.values.filter { !$0.cancellation.isCancelled }.count
            },
            activeDecodeCount: activeDecodeCount,
            queuedDecodeCount: pendingKeys.count
        )
    }

    func removeAll() {
        memoryCache.removeAll()
        pendingKeys.removeAll(keepingCapacity: false)
        for key in Array(inFlight.keys) {
            invalidateInFlightRequest(for: key)
        }
    }

    func remove(path: String) {
        memoryCache.remove(path: path)
        pendingKeys.removeAll { $0.path == path }
        for key in inFlight.keys where key.path == path {
            invalidateInFlightRequest(for: key)
        }
    }

    private func invalidateInFlightRequest(for key: LibraryCoverImageKey) {
        guard var request = inFlight[key] else {
            return
        }
        for waiter in request.waiters.values {
            if case .image = waiter.delivery {
                waiter.cancellation.cancel()
            }
            deliverCancelled(waiter, key: key)
        }
        request.waiters.removeAll(keepingCapacity: false)
        request.acceptsResult = false
        request.detachedHandoffEpoch = nil
        if let decodeCancellation = request.decodeCancellation {
            decodeCancellation.cancel()
            inFlight[key] = request
        } else {
            inFlight.removeValue(forKey: key)
        }
    }

    private func startPrewarmBatch(
        batchID: UUID,
        epoch: UInt64,
        targets: [(key: LibraryCoverImageKey, priority: LibraryCoverDecodePriority)],
        budgetNanoseconds: UInt64,
        outerCancellation: LibraryCoverImageWaiterCancellation,
        continuation: CheckedContinuation<Void, Never>
    ) {
        guard !outerCancellation.isCancelled else {
            continuation.resume()
            return
        }

        var remainingWaiterIDsByKey: [LibraryCoverImageKey: UUID] = [:]
        remainingWaiterIDsByKey.reserveCapacity(targets.count)
        for target in targets {
            guard !memoryCache.isCoverReady(for: target.key) else {
                continue
            }
            let waiterID = UUID()
            waiterSequence &+= 1
            let waiter = InFlightRequest.Waiter(
                delivery: .prewarmBatch(batchID),
                cancellation: outerCancellation,
                priority: target.priority,
                enqueueSequence: waiterSequence
            )
            if var request = inFlight[target.key] {
                request.waiters[waiterID] = waiter
                request.detachedHandoffEpoch = nil
                inFlight[target.key] = request
            } else {
                requestGeneration &+= 1
                inFlight[target.key] = InFlightRequest(
                    generation: requestGeneration,
                    waiters: [waiterID: waiter],
                    decodeCancellation: nil,
                    acceptsResult: true,
                    detachedHandoffEpoch: nil
                )
                pendingKeys.append(target.key)
            }
            remainingWaiterIDsByKey[target.key] = waiterID
        }

        guard !remainingWaiterIDsByKey.isEmpty else {
            continuation.resume()
            return
        }

        let timeoutTask = Task(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: budgetNanoseconds)
            guard !Task.isCancelled else { return }
            self.timeoutPrewarmBatch(batchID: batchID)
        }
        prewarmBatches[batchID] = PrewarmBatch(
            epoch: epoch,
            remainingWaiterIDsByKey: remainingWaiterIDsByKey,
            continuation: continuation,
            timeoutTask: timeoutTask
        )
        startPendingDecodesIfPossible()
    }

    private func notePrewarmKeyFinished(batchID: UUID, key: LibraryCoverImageKey) {
        guard var batch = prewarmBatches[batchID] else {
            return
        }
        batch.remainingWaiterIDsByKey.removeValue(forKey: key)
        if batch.remainingWaiterIDsByKey.isEmpty {
            prewarmBatches.removeValue(forKey: batchID)
            batch.timeoutTask?.cancel()
            batch.continuation?.resume()
        } else {
            prewarmBatches[batchID] = batch
        }
    }

    private func timeoutPrewarmBatch(batchID: UUID) {
        guard let batch = prewarmBatches.removeValue(forKey: batchID) else {
            return
        }
        batch.timeoutTask?.cancel()
        for (key, waiterID) in batch.remainingWaiterIDsByKey {
            guard var request = inFlight[key],
                  request.waiters.removeValue(forKey: waiterID) != nil
            else {
                continue
            }
            let hasLiveWaiters = request.waiters.values.contains { !$0.cancellation.isCancelled }
            if hasLiveWaiters {
                inFlight[key] = request
            } else if request.decodeCancellation != nil {
                // Keep active in-flight decode running so the mounting view coalesces seamlessly.
                request.waiters.removeAll(keepingCapacity: false)
                request.detachedHandoffEpoch = max(request.detachedHandoffEpoch ?? 0, batch.epoch)
                inFlight[key] = request
            } else {
                inFlight.removeValue(forKey: key)
                pendingKeys.removeAll { $0 == key }
            }
        }
        batch.continuation?.resume()
    }

    private func cancelPrewarmBatch(batchID: UUID) {
        guard let batch = prewarmBatches.removeValue(forKey: batchID) else {
            return
        }
        batch.timeoutTask?.cancel()
        for (key, waiterID) in batch.remainingWaiterIDsByKey {
            cancelWaiter(waiterID: waiterID, key: key)
        }
        batch.continuation?.resume()
    }

    private func cancelStaleDetachedHandoffs(beforeEpoch epoch: UInt64) {
        for key in Array(inFlight.keys) {
            guard var request = inFlight[key],
                  request.waiters.isEmpty,
                  let detachedEpoch = request.detachedHandoffEpoch,
                  detachedEpoch < epoch
            else {
                continue
            }
            request.acceptsResult = false
            request.detachedHandoffEpoch = nil
            if let decodeCancellation = request.decodeCancellation {
                decodeCancellation.cancel()
                inFlight[key] = request
            } else {
                inFlight.removeValue(forKey: key)
            }
        }
    }

    private func deliverResult(
        _ decodedImage: LibraryDecodedCoverImage?,
        to waiter: InFlightRequest.Waiter,
        key: LibraryCoverImageKey
    ) {
        switch waiter.delivery {
        case .image(let continuation):
            continuation.resume(returning: decodedImage)
        case .prewarmBatch(let batchID):
            notePrewarmKeyFinished(batchID: batchID, key: key)
        }
    }

    private func deliverCancelled(
        _ waiter: InFlightRequest.Waiter,
        key: LibraryCoverImageKey
    ) {
        switch waiter.delivery {
        case .image(let continuation):
            continuation.resume(throwing: CancellationError())
        case .prewarmBatch(let batchID):
            notePrewarmKeyFinished(batchID: batchID, key: key)
        }
    }

    private func registerWaiter(
        _ continuation: CheckedContinuation<LibraryDecodedCoverImage?, Error>,
        cancellation: LibraryCoverImageWaiterCancellation,
        waiterID: UUID,
        key: LibraryCoverImageKey,
        priority: LibraryCoverDecodePriority
    ) {
        guard !cancellation.isCancelled else {
            continuation.resume(throwing: CancellationError())
            return
        }
        if let decodedImage = cachedDecodedImage(for: key) {
            continuation.resume(returning: decodedImage)
            return
        }
        if memoryCache.hasFailedDecode(for: key) {
            continuation.resume(returning: nil)
            return
        }

        waiterSequence &+= 1
        let waiter = InFlightRequest.Waiter(
            delivery: .image(continuation),
            cancellation: cancellation,
            priority: priority,
            enqueueSequence: waiterSequence
        )

        if var request = inFlight[key] {
            request.waiters[waiterID] = waiter
            request.detachedHandoffEpoch = nil
            inFlight[key] = request
            return
        }

        requestGeneration &+= 1
        inFlight[key] = InFlightRequest(
            generation: requestGeneration,
            waiters: [waiterID: waiter],
            decodeCancellation: nil,
            acceptsResult: true,
            detachedHandoffEpoch: nil
        )
        pendingKeys.append(key)
        startPendingDecodesIfPossible()
    }

    private func cancelWaiter(waiterID: UUID, key: LibraryCoverImageKey) {
        guard var request = inFlight[key],
              let waiter = request.waiters.removeValue(forKey: waiterID)
        else {
            return
        }

        deliverCancelled(waiter, key: key)
        let hasLiveWaiters = request.waiters.values.contains { !$0.cancellation.isCancelled }
        guard !hasLiveWaiters else {
            inFlight[key] = request
            return
        }

        for remainingWaiter in request.waiters.values {
            deliverCancelled(remainingWaiter, key: key)
        }
        request.waiters.removeAll(keepingCapacity: false)
        request.detachedHandoffEpoch = nil

        if let decodeCancellation = request.decodeCancellation {
            request.acceptsResult = false
            decodeCancellation.cancel()
            inFlight[key] = request
        } else {
            inFlight.removeValue(forKey: key)
            pendingKeys.removeAll { $0 == key }
        }
    }

    private func dequeueNextPendingKey() -> LibraryCoverImageKey? {
        var bestIndex: Int?
        var bestRank: (priority: LibraryCoverDecodePriority, sequence: UInt64)?
        var index = 0

        while index < pendingKeys.count {
            let key = pendingKeys[index]
            guard var request = inFlight[key], request.decodeCancellation == nil else {
                pendingKeys.remove(at: index)
                continue
            }

            let cancelledIDs = request.waiters.compactMap { id, waiter in
                waiter.cancellation.isCancelled ? id : nil
            }
            if !cancelledIDs.isEmpty {
                for cancelledID in cancelledIDs {
                    if let cancelled = request.waiters.removeValue(forKey: cancelledID) {
                        deliverCancelled(cancelled, key: key)
                    }
                }
                if request.waiters.isEmpty {
                    inFlight.removeValue(forKey: key)
                    pendingKeys.remove(at: index)
                    continue
                }
                inFlight[key] = request
            }

            guard let rank = request.highestLivePriority else {
                inFlight.removeValue(forKey: key)
                pendingKeys.remove(at: index)
                continue
            }

            if let currentBest = bestRank {
                if InFlightRequest.isHigherRank(rank, than: currentBest) {
                    bestRank = rank
                    bestIndex = index
                }
            } else {
                bestRank = rank
                bestIndex = index
            }
            index += 1
        }

        guard let bestIndex else {
            return nil
        }
        return pendingKeys.remove(at: bestIndex)
    }

    private func startPendingDecodesIfPossible() {
        while activeDecodeCount < configuration.maxConcurrentDecodes,
              let key = dequeueNextPendingKey() {
            guard var request = inFlight[key],
                  request.decodeCancellation == nil,
                  !request.waiters.isEmpty
            else {
                continue
            }

            let generation = request.generation
            let customDecoder = self.customDecoder
            let decodeCancellation = LibraryCoverImageWaiterCancellation()
            activeDecodeCount += 1
            request.decodeCancellation = decodeCancellation
            inFlight[key] = request

            Self.decodeQueue.async {
                let decodedImage: LibraryDecodedCoverImage?
                if decodeCancellation.isCancelled {
                    decodedImage = nil
                } else if let customDecoder {
                    decodedImage = customDecoder(key)
                } else {
                    decodedImage = LibraryCoverImageDecoder.decode(
                        key: key,
                        cancellation: decodeCancellation
                    )
                }
                let wasCancelled = decodeCancellation.isCancelled
                Task(priority: .userInitiated) {
                    await self.finishDecode(
                        decodedImage,
                        wasCancelled: wasCancelled,
                        key: key,
                        generation: generation
                    )
                }
            }
        }
    }

    private func finishDecode(
        _ decodedImage: LibraryDecodedCoverImage?,
        wasCancelled: Bool,
        key: LibraryCoverImageKey,
        generation: UInt64
    ) {
        guard var request = inFlight[key],
              request.generation == generation,
              request.decodeCancellation != nil
        else {
            return
        }

        activeDecodeCount = max(0, activeDecodeCount - 1)
        request.decodeCancellation = nil
        let liveWaiters = request.waiters.filter { !$0.value.cancellation.isCancelled }
        let cancelledWaiters = request.waiters.filter { $0.value.cancellation.isCancelled }
        if request.acceptsResult && !wasCancelled {
            inFlight.removeValue(forKey: key)
            if !liveWaiters.isEmpty || request.detachedHandoffEpoch != nil {
                if let decodedImage {
                    insert(decodedImage, for: key)
                } else {
                    memoryCache.recordFailedDecode(for: key)
                }
            }
            for waiter in liveWaiters.values {
                deliverResult(decodedImage, to: waiter, key: key)
            }
            for waiter in cancelledWaiters.values {
                deliverCancelled(waiter, key: key)
            }
        } else if liveWaiters.isEmpty {
            inFlight.removeValue(forKey: key)
            for waiter in cancelledWaiters.values {
                deliverCancelled(waiter, key: key)
            }
        } else {
            requestGeneration &+= 1
            request.generation = requestGeneration
            request.waiters = liveWaiters
            request.acceptsResult = true
            request.detachedHandoffEpoch = nil
            inFlight[key] = request
            pendingKeys.append(key)
            for waiter in cancelledWaiters.values {
                deliverCancelled(waiter, key: key)
            }
        }

        startPendingDecodesIfPossible()
    }

    private func cachedDecodedImage(
        for key: LibraryCoverImageKey
    ) -> LibraryDecodedCoverImage? {
        memoryCache.cachedDecodedImage(for: key)
    }

    private func insert(
        _ decodedImage: LibraryDecodedCoverImage,
        for key: LibraryCoverImageKey
    ) {
        memoryCache.insert(decodedImage, for: key)
    }
}

private enum LibraryCoverImageDecoder {
    static func decode(
        key: LibraryCoverImageKey,
        cancellation: LibraryCoverImageWaiterCancellation
    ) -> LibraryDecodedCoverImage? {
        autoreleasepool {
            guard key.profileVersion == LibraryCoverDisplayProfileVersion.current else {
                return nil
            }
            let sourceOptions: [CFString: Any] = [
                kCGImageSourceShouldCache: false
            ]
            guard let imageSource = CGImageSourceCreateWithURL(
                URL(fileURLWithPath: key.path) as CFURL,
                sourceOptions as CFDictionary
            ) else {
                return nil
            }
            guard !cancellation.isCancelled else {
                return nil
            }
            let decodeOptions: [CFString: Any] = [
                kCGImageSourceShouldCache: true,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let image = CGImageSourceCreateImageAtIndex(
                imageSource,
                0,
                decodeOptions as CFDictionary
            ),
                  image.width > 0,
                  image.height > 0,
                  image.width <= LibraryCoverDisplayProfile.current.maximumPixelWidth,
                  image.height <= LibraryCoverDisplayProfile.current.maximumPixelHeight
            else {
                return nil
            }
            guard !cancellation.isCancelled else {
                return nil
            }

            let (cost, overflow) = image.bytesPerRow.multipliedReportingOverflow(by: image.height)
            guard !overflow else {
                return nil
            }
            return LibraryDecodedCoverImage(image: image, cost: max(1, cost))
        }
    }
}
