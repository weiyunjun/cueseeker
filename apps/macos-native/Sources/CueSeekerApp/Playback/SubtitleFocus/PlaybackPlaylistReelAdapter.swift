import AppKit
import CueSeekerCore
import Foundation

/// Session-scoped presentation adapter between Current/Collage cues or a
/// Playlist/Search Result dataset and the shared viewport-virtualized Reel.
@MainActor
final class PlaybackCueResultReelAdapter {
    private struct CueSliceSignature: Equatable {
        let totalCount: Int
        let cueCount: Int
        let firstID: Int64?
        let lastID: Int64?
        let firstOrdinal: Int?
        let lastOrdinal: Int?
        let storageAddress: UInt?

        init(cues: [SubtitleFocusCue], totalCount: Int) {
            self.totalCount = totalCount
            cueCount = cues.count
            firstID = cues.first?.id
            lastID = cues.last?.id
            firstOrdinal = cues.first?.ordinal
            lastOrdinal = cues.last?.ordinal
            storageAddress = cues.withUnsafeBufferPointer { buffer in
                buffer.baseAddress.map { UInt(bitPattern: $0) }
            }
        }
    }

    private struct CueSliceState {
        static let defaultDatasetID = "current"

        var cues: [SubtitleFocusCue] = []
        var firstLoadedOrdinal = 0
        var signature: CueSliceSignature?
        var revision: UInt64 = 0
        var displayTitle = ""
        var snapshot = PlaybackVirtualReelSnapshot(
            datasetID: AnyHashable(defaultDatasetID),
            generation: 0,
            revision: 0,
            totalCount: 0,
            loadedOrdinalRange: 0..<0,
            loadedItemCount: 0,
            isComplete: true
        )
    }

    private enum Source {
        case windowStore(PlaybackCueResultSessionWindowStore)
        case cueSlice(CueSliceState)
    }

    private var source: Source
    private let measurementCache: PlaybackCueResultMeasurementCache
    private let layout = PlaybackCueResultLayout()
    private let measurementCacheCapacity: Int
    private var itemLayouts: [AnyHashable: PlaybackCueResultLayout] = [:]
    private var itemLayoutAccess: [AnyHashable: UInt64] = [:]
    private var itemLayoutAccessSequence: UInt64 = 0
    private var lastSelectionLayout: PlaybackCueResultLayout?
    private var presentationRevision: UInt64 = 0
    private var isActive = true

    private(set) var showsCueGroup: Bool

    init(
        windowStore: PlaybackCueResultSessionWindowStore,
        showsCueGroup: Bool,
        measurementCacheCapacity: Int = 64
    ) {
        source = .windowStore(windowStore)
        self.showsCueGroup = showsCueGroup
        let resolvedCapacity = max(1, measurementCacheCapacity)
        self.measurementCacheCapacity = resolvedCapacity
        measurementCache = PlaybackCueResultMeasurementCache(
            capacity: resolvedCapacity
        )
        measurementCache.layoutProvider = { [weak self] itemID in
            self?.cachedLayout(for: itemID)
        }
    }

    init(measurementCacheCapacity: Int = 64) {
        source = .cueSlice(CueSliceState())
        showsCueGroup = false
        let resolvedCapacity = max(1, measurementCacheCapacity)
        self.measurementCacheCapacity = resolvedCapacity
        measurementCache = PlaybackCueResultMeasurementCache(
            capacity: resolvedCapacity
        )
        measurementCache.layoutProvider = { [weak self] itemID in
            self?.cachedLayout(for: itemID)
        }
    }

    var snapshot: PlaybackVirtualReelSnapshot {
        switch source {
        case .windowStore(let windowStore):
            let windowSnapshot = windowStore.snapshot
            return PlaybackVirtualReelSnapshot(
                datasetID: reelDatasetID(from: windowSnapshot.datasetID),
                generation: windowSnapshot.generation,
                revision: windowSnapshot.revision &+ presentationRevision,
                totalCount: windowSnapshot.totalCount,
                loadedOrdinalRange: windowSnapshot.loadedOrdinalRange,
                loadedItemCount: windowSnapshot.loadedItemCount,
                isComplete: windowSnapshot.isComplete
            )
        case .cueSlice(let state):
            return state.snapshot
        }
    }

    var presentationStyleToken: AnyHashable {
        switch source {
        case .windowStore:
            AnyHashable(showsCueGroup)
        case .cueSlice(let state):
            AnyHashable(state.displayTitle)
        }
    }

    func update(
        cues: [SubtitleFocusCue],
        totalCount: Int,
        displayTitle: String,
        datasetID: String = CueSliceState.defaultDatasetID,
        generation: UInt64
    ) {
        guard case .cueSlice(var state) = source else {
            assertionFailure("update(cues:...) requires a cue-slice adapter")
            return
        }
        isActive = true
        let resolvedDatasetID = AnyHashable(datasetID)
        let resolvedTotalCount = max(0, totalCount)
        let nextSignature = CueSliceSignature(
            cues: cues,
            totalCount: resolvedTotalCount
        )
        if state.snapshot.datasetID != resolvedDatasetID
            || state.snapshot.generation != generation {
            state.revision = 0
            invalidateMeasurements()
        } else if state.signature != nextSignature
            || state.displayTitle != displayTitle {
            state.revision &+= 1
        }
        state.signature = nextSignature
        state.cues = cues
        state.displayTitle = displayTitle
        state.firstLoadedOrdinal = cues.first?.ordinal ?? 0
        let loadedOrdinalRange: Range<Int>
        if let firstOrdinal = cues.first?.ordinal,
           let lastOrdinal = cues.last?.ordinal {
            loadedOrdinalRange = firstOrdinal..<(lastOrdinal + 1)
        } else {
            loadedOrdinalRange = 0..<0
        }
        state.snapshot = PlaybackVirtualReelSnapshot(
            datasetID: resolvedDatasetID,
            generation: generation,
            revision: state.revision,
            totalCount: resolvedTotalCount,
            loadedOrdinalRange: loadedOrdinalRange,
            loadedItemCount: cues.count,
            isComplete: cues.count == resolvedTotalCount
                && loadedOrdinalRange == 0..<resolvedTotalCount
        )
        source = .cueSlice(state)
    }

    @discardableResult
    func setShowsCueGroup(_ showsCueGroup: Bool) -> Bool {
        guard isActive,
              case .windowStore = source,
              self.showsCueGroup != showsCueGroup
        else {
            return false
        }
        self.showsCueGroup = showsCueGroup
        presentationRevision &+= 1
        invalidateMeasurements()
        return true
    }

    func item(at ordinal: Int) -> PlaybackCueResultItem? {
        guard isActive, case .windowStore(let windowStore) = source else {
            return nil
        }
        return windowStore.item(at: ordinal)
    }

    func cueResult(at ordinal: Int) -> PlaybackCueResult? {
        guard isActive else {
            return nil
        }
        switch source {
        case .windowStore(let windowStore):
            guard let item = windowStore.item(at: ordinal),
                  item.ordinal == ordinal
            else {
                return nil
            }
            return item.cueResult()
        case .cueSlice(let state):
            let index = ordinal - state.firstLoadedOrdinal
            guard state.cues.indices.contains(index),
                  state.cues[index].ordinal == ordinal
            else {
                return nil
            }
            return PlaybackCueResult(
                cue: state.cues[index],
                displayTitle: state.displayTitle
            )
        }
    }

    func metadata(at ordinal: Int) -> PlaybackCueMetadata? {
        cueResult(at: ordinal)?.metadata
    }

    func itemID(at ordinal: Int) -> AnyHashable? {
        cueResult(at: ordinal)?.itemID
    }

    func extent(
        at ordinal: Int,
        isSelected _: Bool,
        contentWidth: CGFloat,
        viewportHeight: CGFloat
    ) -> PlaybackVirtualReelItemExtent? {
        guard let result = cueResult(at: ordinal) else {
            return nil
        }
        return measurementCache.extent(
            for: result,
            showsCueGroup: showsCueGroup,
            width: contentWidth,
            viewportHeight: viewportHeight
        )
    }

    func drawItem(
        at ordinal: Int,
        isSelected: Bool,
        selectionProgress: CGFloat,
        isEnabled: Bool,
        selectedTextRange: NSRange?,
        in rect: CGRect
    ) {
        guard let result = cueResult(at: ordinal) else {
            return
        }
        let itemLayout = cachedLayout(for: result.itemID)
        itemLayout.prepare(
            result: result,
            showsCueGroup: showsCueGroup,
            isSelected: isSelected,
            selectionProgress: selectionProgress,
            isEnabled: isEnabled,
            updatesColors: true,
            width: rect.width,
            viewportHeight: rect.height
        )
        itemLayout.drawPreparedPlan(
            in: rect,
            selectedTextRange: selectedTextRange,
            isEnabled: isEnabled
        )
    }

    func textSelectionHit(
        at ordinal: Int,
        point: CGPoint,
        in rect: CGRect,
        constrainedToLine lineUTF16Range: NSRange?
    ) -> PlaybackTextSelectionHit? {
        guard let result = cueResult(at: ordinal) else {
            return nil
        }
        let itemLayout = cachedLayout(for: result.itemID)
        lastSelectionLayout = itemLayout
        itemLayout.prepare(
            result: result,
            showsCueGroup: showsCueGroup,
            isSelected: false,
            updatesColors: false,
            width: rect.width,
            viewportHeight: rect.height
        )
        return itemLayout.textSelectionHit(
            at: point,
            in: rect,
            constrainedToLine: lineUTF16Range
        )
    }

    func selectedText(at ordinal: Int, range: NSRange) -> String? {
        guard let result = cueResult(at: ordinal) else {
            return nil
        }
        return (
            itemLayouts[result.itemID]
                ?? lastSelectionLayout
                ?? layout
        ).selectedText(forUTF16Range: range)
    }

    func selectableTextRects(at ordinal: Int, in rect: CGRect) -> [CGRect] {
        guard let result = cueResult(at: ordinal) else {
            return []
        }
        let itemLayout = cachedLayout(for: result.itemID)
        let plan = itemLayout.prepare(
            result: result,
            showsCueGroup: showsCueGroup,
            isSelected: false,
            updatesColors: false,
            width: rect.width,
            viewportHeight: rect.height
        )
        return plan.visibleTypographicRects(in: rect)
    }

    func invalidateMeasurements() {
        measurementCache.removeAll()
        itemLayouts.removeAll(keepingCapacity: true)
        itemLayoutAccess.removeAll(keepingCapacity: true)
        lastSelectionLayout = nil
    }

    func invalidate() {
        switch source {
        case .windowStore:
            guard isActive else {
                return
            }
            isActive = false
            invalidateMeasurements()
            // A module View can disappear while the Overlay Session remains open.
            // The Session owns and destroys the window; this adapter owns only its
            // presentation caches.
        case .cueSlice(var state):
            state.cues.removeAll(keepingCapacity: false)
            state.firstLoadedOrdinal = 0
            state.signature = nil
            state.displayTitle = ""
            source = .cueSlice(state)
            invalidateMeasurements()
        }
    }

    private func reelDatasetID(from datasetID: AnyHashable) -> AnyHashable {
        guard let uuid = datasetID.base as? UUID else {
            return datasetID
        }
        return AnyHashable(uuid.uuidString)
    }

    private func cachedLayout(
        for itemID: AnyHashable
    ) -> PlaybackCueResultLayout {
        itemLayoutAccessSequence &+= 1
        if let existing = itemLayouts[itemID] {
            itemLayoutAccess[itemID] = itemLayoutAccessSequence
            return existing
        }
        let created = PlaybackCueResultLayout()
        itemLayouts[itemID] = created
        itemLayoutAccess[itemID] = itemLayoutAccessSequence
        while itemLayouts.count > measurementCacheCapacity,
              let oldestID = itemLayoutAccess.min(by: {
                  $0.value < $1.value
              })?.key {
            itemLayouts.removeValue(forKey: oldestID)
            itemLayoutAccess.removeValue(forKey: oldestID)
        }
        return created
    }
}

typealias PlaybackPlaylistReelAdapter = PlaybackCueResultReelAdapter
