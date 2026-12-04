import CoreGraphics

struct SubtitleTableRowMeasurementLayoutKey: Equatable {
    let columnWidths: [String: Int]

    init(columnWidths: [String: CGFloat]) {
        self.columnWidths = columnWidths.mapValues(Self.widthKey)
    }

    private static func widthKey(_ width: CGFloat) -> Int {
        Int((max(0, width) * 100).rounded())
    }
}

struct SubtitleTableRowCacheLookup<Value> {
    let value: Value
    let isCacheHit: Bool
}

extension SubtitleTableRowCacheLookup where Value == SubtitleTableRowMeasurement {
    var measurement: SubtitleTableRowMeasurement { value }
    var height: CGFloat { value.height }
}

typealias SubtitleTableRowHeightCacheLookup = SubtitleTableRowCacheLookup<SubtitleTableRowMeasurement>
typealias SubtitleTableRowHeightCache = SubtitleTableRowCache<SubtitleTableRowMeasurement>

struct SubtitleTableRowCache<Value> {
    static var defaultCapacity: Int { 256 }

    let capacity: Int
    private var entries: [Int: CacheEntry<Value>] = [:]
    private var accessClock: UInt64 = 0

    init(capacity: Int = Self.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    var count: Int {
        entries.count
    }

    mutating func lookup(
        rowIndex: Int,
        row: SubtitleTableRow,
        layoutKey: SubtitleTableRowMeasurementLayoutKey,
        showsCueGroup: Bool,
        isEnabled: Bool = true,
        styleRevision: Int,
        compute: () -> Value
    ) -> SubtitleTableRowCacheLookup<Value> {
        lookupOrReuse(
            rowIndex: rowIndex,
            row: row,
            layoutKey: layoutKey,
            showsCueGroup: showsCueGroup,
            isEnabled: isEnabled,
            styleRevision: styleRevision,
            compute: { _ in compute() }
        )
    }

    mutating func lookupOrReuse(
        rowIndex: Int,
        row: SubtitleTableRow,
        layoutKey: SubtitleTableRowMeasurementLayoutKey,
        showsCueGroup: Bool,
        isEnabled: Bool = true,
        styleRevision: Int,
        compute: (_ reusable: Value?) -> Value
    ) -> SubtitleTableRowCacheLookup<Value> {
        guard rowIndex >= 0 else {
            return SubtitleTableRowCacheLookup(value: compute(nil), isCacheHit: false)
        }

        let validationDigest = row.measurementDigest
        var reusable: Value?
        if var entry = entries[rowIndex],
           entry.matchesContent(
               validationDigest: validationDigest,
               showsCueGroup: showsCueGroup,
               isEnabled: isEnabled,
               styleRevision: styleRevision
           )
        {
            if entry.layoutKey == layoutKey {
                accessClock &+= 1
                entry.lastUsedTick = accessClock
                entries[rowIndex] = entry
                return SubtitleTableRowCacheLookup(value: entry.value, isCacheHit: true)
            }
            reusable = entry.value
        }

        let value = compute(reusable)
        accessClock &+= 1
        entries[rowIndex] = CacheEntry(
            validationDigest: validationDigest,
            layoutKey: layoutKey,
            showsCueGroup: showsCueGroup,
            isEnabled: isEnabled,
            styleRevision: styleRevision,
            lastUsedTick: accessClock,
            value: value
        )
        evictIfNeeded(preserving: rowIndex)
        return SubtitleTableRowCacheLookup(value: value, isCacheHit: false)
    }

    func cachedValue(
        rowIndex: Int,
        row: SubtitleTableRow,
        layoutKey: SubtitleTableRowMeasurementLayoutKey,
        showsCueGroup: Bool,
        isEnabled: Bool = true,
        styleRevision: Int
    ) -> Value? {
        let validationDigest = row.measurementDigest
        guard let entry = entries[rowIndex],
              entry.matches(
                  validationDigest: validationDigest,
                  layoutKey: layoutKey,
                  showsCueGroup: showsCueGroup,
                  isEnabled: isEnabled,
                  styleRevision: styleRevision
              )
        else {
            return nil
        }
        return entry.value
    }

    func cachedValue(
        rowIndex: Int,
        primaryCueIdentity: SubtitleTablePrimaryCueIdentity
    ) -> Value? {
        guard let entry = entries[rowIndex],
              entry.validationDigest.primaryCueIdentity == primaryCueIdentity
        else {
            return nil
        }
        return entry.value
    }

    mutating func removeAll() {
        entries.removeAll(keepingCapacity: false)
    }

    mutating func remove(rowIndex: Int) {
        entries.removeValue(forKey: rowIndex)
    }

    mutating func retain(rowIndices: Range<Int>) {
        entries = entries.filter { rowIndices.contains($0.key) }
    }

    mutating func retain(layoutKey: SubtitleTableRowMeasurementLayoutKey) {
        entries = entries.filter { $0.value.layoutKey == layoutKey }
    }

    private mutating func evictIfNeeded(preserving protectedRowIndex: Int) {
        while entries.count > capacity {
            var oldestKey: Int?
            var oldestTick = UInt64.max
            for (key, entry) in entries where key != protectedRowIndex {
                if entry.lastUsedTick < oldestTick {
                    oldestTick = entry.lastUsedTick
                    oldestKey = key
                }
            }
            guard let oldestKey else { break }
            entries.removeValue(forKey: oldestKey)
        }
    }
}

extension SubtitleTableRowCache where Value == SubtitleTableRowMeasurement {
    func cachedMeasurement(
        rowIndex: Int,
        row: SubtitleTableRow,
        layoutKey: SubtitleTableRowMeasurementLayoutKey,
        showsCueGroup: Bool,
        isEnabled: Bool = true,
        styleRevision: Int
    ) -> SubtitleTableRowMeasurement? {
        cachedValue(
            rowIndex: rowIndex,
            row: row,
            layoutKey: layoutKey,
            showsCueGroup: showsCueGroup,
            isEnabled: isEnabled,
            styleRevision: styleRevision
        )
    }

    func cachedMeasurement(
        rowIndex: Int,
        primaryCueIdentity: SubtitleTablePrimaryCueIdentity
    ) -> SubtitleTableRowMeasurement? {
        cachedValue(rowIndex: rowIndex, primaryCueIdentity: primaryCueIdentity)
    }
}

private struct CacheEntry<Value> {
    let validationDigest: SubtitleTableRowMeasurementDigest
    let layoutKey: SubtitleTableRowMeasurementLayoutKey
    let showsCueGroup: Bool
    let isEnabled: Bool
    let styleRevision: Int
    var lastUsedTick: UInt64
    let value: Value

    func matchesContent(
        validationDigest: SubtitleTableRowMeasurementDigest,
        showsCueGroup: Bool,
        isEnabled: Bool,
        styleRevision: Int
    ) -> Bool {
        self.validationDigest == validationDigest
            && self.showsCueGroup == showsCueGroup
            && self.isEnabled == isEnabled
            && self.styleRevision == styleRevision
    }

    func matches(
        validationDigest: SubtitleTableRowMeasurementDigest,
        layoutKey: SubtitleTableRowMeasurementLayoutKey,
        showsCueGroup: Bool,
        isEnabled: Bool,
        styleRevision: Int
    ) -> Bool {
        self.layoutKey == layoutKey
            && matchesContent(
                validationDigest: validationDigest,
                showsCueGroup: showsCueGroup,
                isEnabled: isEnabled,
                styleRevision: styleRevision
            )
    }
}
