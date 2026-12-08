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

enum LibraryCoverDecodeEpoch {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var value: UInt64 = 0

    static var current: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    @discardableResult
    static func next() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        value &+= 1
        return value
    }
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
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
}

private final class LibraryCoverOneShotLatch: @unchecked Sendable {
    private let lock = NSLock()
    private var signaled = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait(_ continuation: CheckedContinuation<Void, Never>) {
        lock.lock()
        if signaled { lock.unlock(); continuation.resume(); return }
        self.continuation = continuation
        lock.unlock()
    }
    func signal() {
        lock.lock()
        guard !signaled else { lock.unlock(); return }
        signaled = true
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume()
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

    func isReadyForPresentation(for key: LibraryCoverImageKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if var entry = cache[key] {
            accessClock &+= 1
            entry.lastAccess = accessClock
            cache[key] = entry
            return true
        }
        return failedKeys.contains(key)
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
        struct Waiter {
            let continuation: CheckedContinuation<LibraryDecodedCoverImage?, Error>
            let cancellation: LibraryCoverImageWaiterCancellation
            let epoch: UInt64
            let enqueueSequence: UInt64
        }

        var generation: UInt64
        var waiters: [UUID: Waiter]
        var decodeCancellation: LibraryCoverImageWaiterCancellation?
        var acceptsResult: Bool

        var highestLiveRank: (epoch: UInt64, sequence: UInt64)? {
            waiters.values.reduce(into: nil) { best, waiter in
                guard !waiter.cancellation.isCancelled else { return }
                let candidate = (waiter.epoch, waiter.enqueueSequence)
                if best.map({ Self.isHigherRank(candidate, than: $0) }) ?? true {
                    best = candidate
                }
            }
        }

        static func isHigherRank(
            _ lhs: (epoch: UInt64, sequence: UInt64),
            than rhs: (epoch: UInt64, sequence: UInt64)
        ) -> Bool {
            lhs.epoch > rhs.epoch || (lhs.epoch == rhs.epoch && lhs.sequence < rhs.sequence)
        }
    }

    private let configuration: LibraryCoverImagePipelineConfiguration
    private let customDecoder: Decoder?
    private let memoryCache: LibraryCoverImageMemoryCache
    private let prewarmLock = NSLock()
    private nonisolated(unsafe) var activePrewarmsByDomain: [String: (id: UUID, task: Task<Void, Never>)] = [:]
    nonisolated(unsafe) private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var requestGeneration: UInt64 = 0
    private var waiterSequence: UInt64 = 0
    private var inFlight: [LibraryCoverImageKey: InFlightRequest] = [:]
    private var pendingKeys: [LibraryCoverImageKey] = []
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
        prewarmLock.lock()
        let tasks = activePrewarmsByDomain.values.map(\.task)
        activePrewarmsByDomain.removeAll(keepingCapacity: false)
        prewarmLock.unlock()
        tasks.forEach { $0.cancel() }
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

    nonisolated var memoryCacheUsageSnapshot: (totalCostBytes: Int, count: Int) {
        memoryCache.usageSnapshot
    }

    nonisolated func areCoversReady(_ keys: [LibraryCoverImageKey]) -> Bool {
        keys.allSatisfy { memoryCache.isReadyForPresentation(for: $0) }
    }

    nonisolated func cachedPrewarmStats(for keys: [LibraryCoverImageKey]) -> LibraryCoverPrewarmStats {
        let uniqueKeys = Self.uniqueKeys(from: keys)
        let hits = uniqueKeys.filter { memoryCache.isReadyForPresentation(for: $0) }.count
        return LibraryCoverPrewarmStats(
            totalCount: uniqueKeys.count,
            syncHitCount: hits,
            asyncPendingCount: max(0, uniqueKeys.count - hits),
            elapsedMilliseconds: 0
        )
    }

    nonisolated func cancelPrewarm(domain: String, matchingID: UUID? = nil) {
        prewarmLock.lock()
        let removed = (activePrewarmsByDomain[domain].flatMap { matchingID == nil || $0.id == matchingID ? activePrewarmsByDomain.removeValue(forKey: domain) : nil })
        prewarmLock.unlock()
        removed?.task.cancel()
    }

    nonisolated func waitForActivePrewarm(domain: String) async {
        let task = prewarmLock.withLock { activePrewarmsByDomain[domain]?.task }
        await task?.value
    }

    @discardableResult
    nonisolated func prewarmVisibleCovers(
        keys: [LibraryCoverImageKey],
        domain: String? = nil,
        epoch: UInt64 = LibraryCoverDecodeEpoch.next(),
        budgetNanoseconds: UInt64 = defaultPrewarmBudgetNanoseconds
    ) async -> LibraryCoverPrewarmStats {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        if let domain { cancelPrewarm(domain: domain) }
        let uniqueKeys = Self.uniqueKeys(from: keys)
        let missingKeys = uniqueKeys.filter { !memoryCache.isReadyForPresentation(for: $0) }
        guard !missingKeys.isEmpty else {
            return LibraryCoverPrewarmStats(totalCount: uniqueKeys.count, syncHitCount: uniqueKeys.count, asyncPendingCount: 0, elapsedMilliseconds: 0)
        }
        guard !Task.isCancelled, budgetNanoseconds > 0 else {
            return LibraryCoverPrewarmStats(totalCount: uniqueKeys.count, syncHitCount: uniqueKeys.count - missingKeys.count, asyncPendingCount: missingKeys.count, elapsedMilliseconds: 0)
        }

        let batchID = UUID()
        let latch = LibraryCoverOneShotLatch()
        let workerCount = min(configuration.maxConcurrentDecodes, missingKeys.count)
        let backgroundTask = Task(priority: .userInitiated) { [weak self] in
            defer { latch.signal() }
            guard let self else { return }
            var nextIndex = 0
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<workerCount {
                    let key = missingKeys[nextIndex]
                    nextIndex += 1
                    group.addTask(priority: .userInitiated) { _ = try? await self.image(for: key, epoch: epoch) }
                }
                while await group.next() != nil, nextIndex < missingKeys.count, !Task.isCancelled {
                    let key = missingKeys[nextIndex]
                    nextIndex += 1
                    group.addTask(priority: .userInitiated) { _ = try? await self.image(for: key, epoch: epoch) }
                }
            }
            if let domain {
                self.prewarmLock.lock()
                if self.activePrewarmsByDomain[domain]?.id == batchID { self.activePrewarmsByDomain.removeValue(forKey: domain) }
                self.prewarmLock.unlock()
            }
        }
        if let domain {
            prewarmLock.lock()
            let previous = activePrewarmsByDomain.updateValue((batchID, backgroundTask), forKey: domain)
            prewarmLock.unlock()
            previous?.task.cancel()
        }

        let cancelCurrent = {
            if let domain { self.cancelPrewarm(domain: domain, matchingID: batchID) }
            else { backgroundTask.cancel() }
            latch.signal()
        }
        let timeoutTask = Task(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: budgetNanoseconds)
            if !Task.isCancelled { latch.signal() }
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { latch.wait($0) }
        } onCancel: { cancelCurrent() }
        timeoutTask.cancel()
        guard !Task.isCancelled else { cancelCurrent(); return .zero }

        let finishedAt = DispatchTime.now().uptimeNanoseconds
        let elapsedMs = finishedAt >= startedAt ? Double(finishedAt - startedAt) / 1_000_000 : 0
        let remainingKeys = missingKeys.filter { !memoryCache.isReadyForPresentation(for: $0) }
        if !remainingKeys.isEmpty, let domain {
            DebugInteractionLatencyProbe.prepareNavigationCoverBatch(domain: domain, batchID: batchID)
            let memoryCache = self.memoryCache
            Task(priority: .utility) {
                await backgroundTask.value
                let decoded = remainingKeys.filter { memoryCache.cachedImage(for: $0) != nil }.count
                let failed = remainingKeys.filter { memoryCache.hasFailedDecode(for: $0) }.count
                DebugInteractionLatencyProbe.completeNavigationCoverBatch(
                    batchID: batchID,
                    decoded: decoded,
                    failed: failed,
                    cancelled: max(0, remainingKeys.count - decoded - failed)
                )
            }
        }
        return LibraryCoverPrewarmStats(
            totalCount: uniqueKeys.count,
            syncHitCount: uniqueKeys.count - remainingKeys.count,
            asyncPendingCount: remainingKeys.count,
            elapsedMilliseconds: elapsedMs,
            batchID: remainingKeys.isEmpty ? nil : batchID
        )
    }

    func image(
        for key: LibraryCoverImageKey,
        epoch: UInt64 = LibraryCoverDecodeEpoch.current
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
                    epoch: epoch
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
        for key in Array(inFlight.keys) { invalidateInFlightRequest(for: key) }
    }

    func remove(path: String) {
        memoryCache.remove(path: path)
        pendingKeys.removeAll { $0.path == path }
        for key in inFlight.keys where key.path == path { invalidateInFlightRequest(for: key) }
    }

    private static func uniqueKeys(from keys: [LibraryCoverImageKey]) -> [LibraryCoverImageKey] {
        var seen: Set<LibraryCoverImageKey> = []
        return keys.filter { seen.insert($0).inserted }
    }

    private func invalidateInFlightRequest(for key: LibraryCoverImageKey) {
        guard var request = inFlight[key] else { return }
        for waiter in request.waiters.values {
            waiter.cancellation.cancel()
            waiter.continuation.resume(throwing: CancellationError())
        }
        request.waiters.removeAll(keepingCapacity: false)
        request.acceptsResult = false
        if let decodeCancellation = request.decodeCancellation {
            decodeCancellation.cancel()
            inFlight[key] = request
        } else {
            inFlight.removeValue(forKey: key)
        }
    }

    private func registerWaiter(
        _ continuation: CheckedContinuation<LibraryDecodedCoverImage?, Error>,
        cancellation: LibraryCoverImageWaiterCancellation,
        waiterID: UUID,
        key: LibraryCoverImageKey,
        epoch: UInt64
    ) {
        guard !cancellation.isCancelled else { continuation.resume(throwing: CancellationError()); return }
        if let decodedImage = cachedDecodedImage(for: key) { continuation.resume(returning: decodedImage); return }
        if memoryCache.hasFailedDecode(for: key) { continuation.resume(returning: nil); return }

        waiterSequence &+= 1
        let waiter = InFlightRequest.Waiter(
            continuation: continuation,
            cancellation: cancellation,
            epoch: epoch,
            enqueueSequence: waiterSequence
        )

        if var request = inFlight[key] {
            request.waiters[waiterID] = waiter
            inFlight[key] = request
            return
        }

        requestGeneration &+= 1
        inFlight[key] = InFlightRequest(
            generation: requestGeneration,
            waiters: [waiterID: waiter],
            decodeCancellation: nil,
            acceptsResult: true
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

        waiter.continuation.resume(throwing: CancellationError())
        let hasLiveWaiters = request.waiters.values.contains { !$0.cancellation.isCancelled }
        guard !hasLiveWaiters else {
            inFlight[key] = request
            return
        }

        for remainingWaiter in request.waiters.values {
            remainingWaiter.continuation.resume(throwing: CancellationError())
        }
        request.waiters.removeAll(keepingCapacity: false)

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
        var bestRank: (epoch: UInt64, sequence: UInt64)?
        var index = 0

        while index < pendingKeys.count {
            let key = pendingKeys[index]
            guard var request = inFlight[key], request.decodeCancellation == nil else {
                pendingKeys.remove(at: index)
                continue
            }

            let cancelledIDs = request.waiters.compactMap { $0.value.cancellation.isCancelled ? $0.key : nil }
            if !cancelledIDs.isEmpty {
                for id in cancelledIDs {
                    request.waiters.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
                }
                if request.waiters.isEmpty {
                    inFlight.removeValue(forKey: key)
                    pendingKeys.remove(at: index)
                    continue
                }
                inFlight[key] = request
            }

            guard let rank = request.highestLiveRank else {
                inFlight.removeValue(forKey: key)
                pendingKeys.remove(at: index)
                continue
            }
            if bestRank.map({ InFlightRequest.isHigherRank(rank, than: $0) }) ?? true {
                bestRank = rank
                bestIndex = index
            }
            index += 1
        }

        return bestIndex.map { pendingKeys.remove(at: $0) }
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
            if !liveWaiters.isEmpty {
                if let decodedImage {
                    insert(decodedImage, for: key)
                } else {
                    memoryCache.recordFailedDecode(for: key)
                }
            }
            for waiter in liveWaiters.values {
                waiter.continuation.resume(returning: decodedImage)
            }
            for waiter in cancelledWaiters.values {
                waiter.continuation.resume(throwing: CancellationError())
            }
        } else if liveWaiters.isEmpty {
            inFlight.removeValue(forKey: key)
            for waiter in cancelledWaiters.values {
                waiter.continuation.resume(throwing: CancellationError())
            }
        } else {
            requestGeneration &+= 1
            request.generation = requestGeneration
            request.waiters = liveWaiters
            request.acceptsResult = true
            inFlight[key] = request
            pendingKeys.append(key)
            for waiter in cancelledWaiters.values {
                waiter.continuation.resume(throwing: CancellationError())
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
