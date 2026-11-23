import Foundation

public struct DatabaseStorageStats: Equatable, Sendable {
    public static let compactionMinimumReclaimableBytes: Int64 = 100 * 1024 * 1024
    public static let compactionMinimumFreelistRatio = 0.25

    public let databaseFileBytes: Int64
    public let walFileBytes: Int64
    public let shmFileBytes: Int64
    public let pageSize: Int
    public let pageCount: Int
    public let freelistCount: Int
    public let autoVacuumMode: Int

    public var freelistBytes: Int64 {
        Int64(pageSize) * Int64(freelistCount)
    }

    public var freelistRatio: Double {
        guard pageCount > 0 else {
            return 0
        }

        return Double(freelistCount) / Double(pageCount)
    }

    public var isCompactionRecommended: Bool {
        freelistBytes >= Self.compactionMinimumReclaimableBytes
            && freelistRatio >= Self.compactionMinimumFreelistRatio
    }

    public func hasEnoughDiskSpaceForCompaction(availableBytes: Int64) -> Bool {
        availableBytes >= max(databaseFileBytes, Self.compactionMinimumReclaimableBytes)
    }
}
