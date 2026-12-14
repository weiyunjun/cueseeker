import Combine
import CueSeekerCore
import Foundation

enum PlaybackPlaylistSourceKind: Hashable, Sendable {
    case search
    case excerpt
}

enum PlaybackCueQueueSource: Hashable, Sendable {
    case search(query: String)
    case excerpt(listName: String)
    case deepLink

    var icon: AppIcon {
        switch self {
        case .search:
            .magnifyingGlass
        case .excerpt:
            .bookmarkSimple
        case .deepLink:
            .linkSimple
        }
    }

    var iconWeight: AppIconWeight {
        switch self {
        case .excerpt:
            .fill
        case .search, .deepLink:
            .regular
        }
    }

    var displayText: String {
        switch self {
        case .search(let query):
            query
        case .excerpt(let listName):
            listName
        case .deepLink:
            L("playback.cue_queue.source.deep_link")
        }
    }

    var searchQuery: String? {
        if case .search(let query) = self {
            return query
        }
        return nil
    }
}

enum PlaybackPlaylistExcerptScope: Hashable, Sendable {
    case cueIDs([Int64], listID: Int64? = nil)
}

struct PlaybackSearchPromotion: Equatable, Sendable {
    let query: String
    let scopePaths: [String]
    let selectedOrdinal: Int

    init(query: String, scopePaths: [String], selectedOrdinal: Int) {
        self.query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        self.scopePaths = scopePaths
        self.selectedOrdinal = max(0, selectedOrdinal)
    }
}

enum PlaybackPlaylistSourceOrigin: Hashable, Sendable {
    case search(resultListGeneration: UInt64)
    case cue(cueID: Int64)
    case excerpt(scope: PlaybackPlaylistExcerptScope)
    case unspecified(PlaybackPlaylistSourceKind)

    var kind: PlaybackPlaylistSourceKind {
        switch self {
        case .search, .cue:
            .search
        case .excerpt:
            .excerpt
        case .unspecified(let kind):
            kind
        }
    }
}

enum PlaybackPlaylistItemIdentity: Hashable, Sendable {
    case search(Int64)
    case excerpt(Int64)
}

enum PlaybackPlaylistPrimaryCueIdentity: Hashable, Sendable {
    case cue(Int64)
    case legacyExcerpt(Int64)
}

enum PlaybackPlaylistItemTarget: Equatable, Sendable {
    case search(SubtitleSearchResult)
    case excerpt(Excerpt)
}

struct PlaybackPlaylistItem: Equatable, Sendable {
    let identity: PlaybackPlaylistItemIdentity
    let primaryCueIdentity: PlaybackPlaylistPrimaryCueIdentity
    let ordinal: Int
    let primaryCueText: String
    let additionalCueTexts: [String]
    let additionalCueIDs: [Int64]
    let target: PlaybackPlaylistItemTarget
    let actionContext: PlaybackSubtitleFocusActionContext?

    var cueGroupCopyText: String? {
        additionalCueTexts.isEmpty ? nil : additionalCueTexts.joined(separator: "\n")
    }

    var additionalCueDeepLinkInputs: [(cueText: String, cueID: Int64)] {
        guard additionalCueIDs.count == additionalCueTexts.count else {
            return []
        }
        return zip(additionalCueTexts, additionalCueIDs).map { (cueText: $0, cueID: $1) }
    }

    var subtitlePath: String {
        switch target {
        case .search(let result):
            result.subtitlePath
        case .excerpt(let excerpt):
            excerpt.subtitlePath
        }
    }

    var cueID: Int64? {
        switch primaryCueIdentity {
        case .cue(let cueID):
            cueID
        case .legacyExcerpt:
            actionContext?.cue.id
        }
    }

    var videoPath: String {
        switch target {
        case .search(let result):
            result.videoPath
        case .excerpt(let excerpt):
            excerpt.videoPath
        }
    }

    var displayTitle: String {
        switch target {
        case .search(let result):
            result.displayTitle
        case .excerpt(let excerpt):
            excerpt.displayTitle
        }
    }

    var timeRange: String {
        switch target {
        case .search(let result):
            result.timeRange
        case .excerpt(let excerpt):
            excerpt.timeRange
        }
    }

    init(searchResult: SubtitleSearchResult, ordinal: Int) {
        let resolvedOrdinal = max(0, ordinal)
        identity = .search(searchResult.entryID)
        primaryCueIdentity = .cue(searchResult.entryID)
        self.ordinal = resolvedOrdinal
        primaryCueText = searchResult.content
        additionalCueTexts = Self.additionalValues(
            from: searchResult.cueGroupLines,
            primaryGroupIndex: searchResult.primaryGroupIndex
        )
        additionalCueIDs = searchResult.cueGroupCueIDs.count == searchResult.cueGroupLines.count
            ? Self.additionalValues(
                from: searchResult.cueGroupCueIDs,
                primaryGroupIndex: searchResult.primaryGroupIndex
            )
            : []
        target = .search(searchResult)
        actionContext = PlaybackSubtitleFocusActionContext(
            source: SubtitleFocusSourceIdentity(
                subtitleFileID: searchResult.subtitleFileID,
                videoPath: searchResult.videoPath,
                subtitlePath: searchResult.subtitlePath,
                subtitleFormat: searchResult.subtitleFormat
            ),
            cue: SubtitleFocusCue(
                id: searchResult.entryID,
                cueGroupID: searchResult.cueGroupID,
                ordinal: resolvedOrdinal,
                eventIndex: searchResult.cueEventIndex,
                displayOrder: searchResult.cueDisplayOrder,
                startMilliseconds: searchResult.startMilliseconds,
                endMilliseconds: searchResult.endMilliseconds,
                content: searchResult.content
            )
        )
    }

    init(excerptCueContent cueContent: CueContent, ordinal: Int) {
        self.init(
            excerpt: Excerpt(cueContent: cueContent),
            cuePresentation: ExcerptCuePresentation(cueContent: cueContent),
            ordinal: ordinal
        )
    }

    init(
        excerpt: Excerpt,
        cuePresentation: ExcerptCuePresentation?,
        ordinal: Int
    ) {
        let resolvedOrdinal = max(0, ordinal)
        identity = .excerpt(excerpt.id)
        primaryCueIdentity = cuePresentation?.cueID.map {
            .cue($0)
        } ?? .legacyExcerpt(excerpt.id)
        self.ordinal = resolvedOrdinal
        primaryCueText = excerpt.content
        let cueGroupTexts = cuePresentation?.cueGroupTexts ?? []
        let cueGroupCueIDs = cuePresentation?.cueGroupCueIDs ?? []
        additionalCueTexts = Self.additionalValues(
            from: cueGroupTexts,
            primaryGroupIndex: cuePresentation?.primaryGroupIndex
        )
        additionalCueIDs = cueGroupCueIDs.count == cueGroupTexts.count
            ? Self.additionalValues(
                from: cueGroupCueIDs,
                primaryGroupIndex: cuePresentation?.primaryGroupIndex
            )
            : []
        target = .excerpt(excerpt)

        if let cueID = cuePresentation?.cueID,
           let cueGroupID = cuePresentation?.cueGroupID,
           let eventIndex = excerpt.cueEventIndex {
            actionContext = PlaybackSubtitleFocusActionContext(
                source: SubtitleFocusSourceIdentity(
                    subtitleFileID: excerpt.subtitleFileID,
                    videoPath: excerpt.videoPath,
                    subtitlePath: excerpt.subtitlePath,
                    subtitleFormat: excerpt.subtitleFormat
                ),
                cue: SubtitleFocusCue(
                    id: cueID,
                    cueGroupID: cueGroupID,
                    ordinal: resolvedOrdinal,
                    eventIndex: eventIndex,
                    displayOrder: excerpt.cueDisplayOrder ?? 0,
                    startMilliseconds: excerpt.startMilliseconds,
                    endMilliseconds: excerpt.endMilliseconds,
                    content: excerpt.content
                )
            )
        } else {
            actionContext = nil
        }
    }

    /// The same item at another place in its playlist.
    func moved(to ordinal: Int) -> PlaybackPlaylistItem {
        PlaybackPlaylistItem(
            identity: identity,
            primaryCueIdentity: primaryCueIdentity,
            ordinal: ordinal,
            primaryCueText: primaryCueText,
            additionalCueTexts: additionalCueTexts,
            additionalCueIDs: additionalCueIDs,
            target: target,
            actionContext: actionContext.map {
                PlaybackSubtitleFocusActionContext(
                    source: $0.source,
                    cue: SubtitleFocusCue(
                        id: $0.cue.id,
                        cueGroupID: $0.cue.cueGroupID,
                        ordinal: ordinal,
                        eventIndex: $0.cue.eventIndex,
                        displayOrder: $0.cue.displayOrder,
                        startMilliseconds: $0.cue.startMilliseconds,
                        endMilliseconds: $0.cue.endMilliseconds,
                        content: $0.cue.text
                    )
                )
            }
        )
    }

    private init(
        identity: PlaybackPlaylistItemIdentity,
        primaryCueIdentity: PlaybackPlaylistPrimaryCueIdentity,
        ordinal: Int,
        primaryCueText: String,
        additionalCueTexts: [String],
        additionalCueIDs: [Int64],
        target: PlaybackPlaylistItemTarget,
        actionContext: PlaybackSubtitleFocusActionContext?
    ) {
        self.identity = identity
        self.primaryCueIdentity = primaryCueIdentity
        self.ordinal = ordinal
        self.primaryCueText = primaryCueText
        self.additionalCueTexts = additionalCueTexts
        self.additionalCueIDs = additionalCueIDs
        self.target = target
        self.actionContext = actionContext
    }

    func cueResult() -> PlaybackCueResult {
        PlaybackCueResult(
            itemID: AnyHashable(identity),
            primaryCueIdentity: AnyHashable(primaryCueIdentity),
            primaryCueText: primaryCueText,
            additionalCueTexts: additionalCueTexts,
            metadata: PlaybackCueMetadata(
                ordinal: ordinal,
                displayTitle: displayTitle,
                timeRange: timeRange
            )
        )
    }

    private static func additionalValues<Element>(
        from values: [Element],
        primaryGroupIndex: Int?
    ) -> [Element] {
        guard let primaryGroupIndex,
              values.indices.contains(primaryGroupIndex)
        else {
            return []
        }

        var result = values
        result.remove(at: primaryGroupIndex)
        return result
    }
}

struct PlaybackPlaylistSourceBoundary: Equatable {
    let datasetID: UUID
    let generation: UInt64
    let revision: UInt64
    let totalCount: Int
    let isComplete: Bool
}

struct PlaybackPlaylistPosition: Equatable, Sendable {
    let datasetID: UUID
    let itemIdentity: PlaybackPlaylistItemIdentity
    let ordinal: Int
}

typealias PlaybackPlaylistSharedItemProvider = @MainActor (
    _ ordinal: Int
) -> PlaybackPlaylistItem?

@MainActor
final class PlaybackPlaylistSource: ObservableObject {
    let origin: PlaybackPlaylistSourceOrigin
    let cueQueueSource: PlaybackCueQueueSource?

    var kind: PlaybackPlaylistSourceKind {
        origin.kind
    }

    @Published private(set) var boundary: PlaybackPlaylistSourceBoundary

    private var itemProvider: PlaybackPlaylistSharedItemProvider?
    private(set) var residentCueIDs: [Int64]
    private var isActive = true
    /// Set once the playlist holds its own items: the stores it was read from
    /// no longer reach it.
    private(set) var isHeld = false

    convenience init(
        kind: PlaybackPlaylistSourceKind,
        cueQueueSource: PlaybackCueQueueSource? = nil,
        totalCount: Int,
        residentCueIDs: [Int64] = [],
        isComplete: Bool = true,
        itemProvider: @escaping PlaybackPlaylistSharedItemProvider
    ) {
        self.init(
            origin: .unspecified(kind),
            cueQueueSource: cueQueueSource,
            totalCount: totalCount,
            residentCueIDs: residentCueIDs,
            isComplete: isComplete,
            itemProvider: itemProvider
        )
    }

    init(
        origin: PlaybackPlaylistSourceOrigin,
        cueQueueSource: PlaybackCueQueueSource? = nil,
        totalCount: Int,
        residentCueIDs: [Int64] = [],
        isComplete: Bool = true,
        itemProvider: @escaping PlaybackPlaylistSharedItemProvider
    ) {
        self.origin = origin
        if let cueQueueSource {
            self.cueQueueSource = cueQueueSource
        } else if case .cue = origin {
            self.cueQueueSource = .deepLink
        } else {
            self.cueQueueSource = nil
        }
        self.residentCueIDs = residentCueIDs
        self.itemProvider = itemProvider
        boundary = PlaybackPlaylistSourceBoundary(
            datasetID: UUID(),
            generation: 1,
            revision: 0,
            totalCount: max(0, totalCount),
            isComplete: isComplete
        )
    }

    var activeSearchCueIDs: [Int64] {
        guard isActive, !isHeld, case .search = origin else {
            return []
        }
        return residentCueIDs
    }

    var activeExcerptCueIDs: [Int64] {
        guard isActive, !isHeld, case .excerpt = origin else {
            return []
        }
        return residentCueIDs
    }

    var hasItems: Bool {
        isActive && boundary.totalCount > 0
    }

    func item(at ordinal: Int) -> PlaybackPlaylistItem? {
        guard isActive,
              boundary.totalCount > ordinal,
              ordinal >= 0
        else {
            return nil
        }
        guard let item = itemProvider?(ordinal), item.ordinal == ordinal else {
            return nil
        }
        return item
    }

    @discardableResult
    func updateBoundary(
        totalCount: Int,
        isComplete: Bool? = nil
    ) -> Bool {
        guard isActive, !isHeld else {
            return false
        }

        publishBoundary(
            totalCount: totalCount,
            isComplete: isComplete ?? boundary.isComplete,
            preservesPrefix: false
        )
        return true
    }

    @discardableResult
    func replaceResidentItems(
        totalCount: Int,
        residentCueIDs: [Int64] = [],
        isComplete: Bool? = nil,
        itemProvider: @escaping PlaybackPlaylistSharedItemProvider
    ) -> Bool {
        guard isActive, !isHeld else {
            return false
        }

        let previousCount = boundary.totalCount
        let resolvedIsComplete = isComplete ?? boundary.isComplete
        let preservesPrefix = !boundary.isComplete
            && previousCount > 0
            && totalCount >= previousCount
            && self.residentCueIDs.count == previousCount
            && residentCueIDs.count >= previousCount
            && residentCueIDs.prefix(previousCount).elementsEqual(self.residentCueIDs)
        self.residentCueIDs = residentCueIDs
        self.itemProvider = itemProvider
        publishBoundary(
            totalCount: totalCount,
            isComplete: resolvedIsComplete,
            preservesPrefix: preservesPrefix
        )
        return true
    }

    /// Every item it has now, in order.
    func currentItems() -> [PlaybackPlaylistItem] {
        (0..<boundary.totalCount).compactMap { item(at: $0) }
    }

    /// Keeps `items`, renumbered in order, from now on. What the stores it was
    /// read from do next no longer reaches it: a database change must not move
    /// a playlist the Playback Overlay is showing, and once the change is in,
    /// the playlist keeps what is still in the library.
    func holdItems(_ items: [PlaybackPlaylistItem]) {
        guard isActive else {
            return
        }
        let heldItems = items.enumerated().map { ordinal, item in
            item.ordinal == ordinal ? item : item.moved(to: ordinal)
        }
        isHeld = true
        residentCueIDs = []
        itemProvider = { ordinal in
            heldItems.indices.contains(ordinal) ? heldItems[ordinal] : nil
        }
        publishBoundary(
            totalCount: heldItems.count,
            isComplete: true,
            preservesPrefix: false
        )
    }

    private func publishBoundary(
        totalCount: Int,
        isComplete: Bool,
        preservesPrefix: Bool
    ) {
        let resolvedTotalCount = max(0, totalCount)
        let isIncompleteTailExtension = !boundary.isComplete
            && boundary.totalCount > 0
            && resolvedTotalCount >= boundary.totalCount
            && preservesPrefix
        let changesCompletenessBackward = boundary.isComplete && !isComplete
        let changesIdentityBoundary = changesCompletenessBackward
            || (boundary.totalCount != resolvedTotalCount && !isIncompleteTailExtension)
        boundary = PlaybackPlaylistSourceBoundary(
            datasetID: boundary.datasetID,
            generation: changesIdentityBoundary
                ? boundary.generation &+ 1
                : boundary.generation,
            revision: changesIdentityBoundary
                ? 0
                : boundary.revision &+ 1,
            totalCount: resolvedTotalCount,
            isComplete: isComplete
        )
    }

    func itemIdentity(at ordinal: Int) -> PlaybackPlaylistItemIdentity? {
        item(at: ordinal)?.identity
    }

    func makeSessionWindowStore(
        includingEmpty: Bool = false,
        initialPosition: PlaybackPlaylistPosition? = nil
    ) -> PlaybackPlaylistSessionWindowStore? {
        guard isActive,
              includingEmpty || boundary.totalCount > 0
        else {
            return nil
        }
        return PlaybackPlaylistSessionWindowStore(
            source: self,
            initialPosition: initialPosition
        )
    }

    func invalidate() {
        guard isActive else {
            return
        }
        isActive = false
        residentCueIDs = []
        itemProvider = nil
        boundary = PlaybackPlaylistSourceBoundary(
            datasetID: boundary.datasetID,
            generation: boundary.generation &+ 1,
            revision: 0,
            totalCount: 0,
            isComplete: true
        )
    }
}

@MainActor
final class PlaybackPlaylistSessionWindowStore: ObservableObject {
    @Published private(set) var snapshot: PlaybackVirtualReelSnapshot
    @Published private(set) var selectedOrdinal: Int?

    private(set) var selectedItemIdentity: PlaybackPlaylistItemIdentity?
    private var source: PlaybackPlaylistSource?
    private var boundaryCancellable: AnyCancellable?
    private var isActive = true

    init(
        source: PlaybackPlaylistSource,
        initialPosition: PlaybackPlaylistPosition? = nil
    ) {
        self.source = source
        let boundary = source.boundary
        if let initialPosition,
           initialPosition.datasetID == boundary.datasetID,
           initialPosition.ordinal >= 0,
           initialPosition.ordinal < boundary.totalCount,
           source.itemIdentity(at: initialPosition.ordinal)
               == initialPosition.itemIdentity {
            selectedOrdinal = initialPosition.ordinal
            selectedItemIdentity = initialPosition.itemIdentity
        } else {
            let fallbackOrdinal = boundary.totalCount > 0 ? 0 : nil
            selectedOrdinal = fallbackOrdinal
            selectedItemIdentity = fallbackOrdinal.flatMap {
                source.itemIdentity(at: $0)
            }
        }
        snapshot = Self.snapshot(boundary: boundary)
        boundaryCancellable = source.$boundary
            .dropFirst()
            .sink { [weak self] boundary in
                self?.applySourceBoundary(boundary)
            }
    }

    var reelDatasetID: String? {
        (snapshot.datasetID.base as? UUID)?.uuidString
    }

    func knownItemIdentity(at ordinal: Int) -> PlaybackPlaylistItemIdentity? {
        source?.itemIdentity(at: ordinal)
    }

    func item(at ordinal: Int) -> PlaybackPlaylistItem? {
        source?.item(at: ordinal)
    }

    func resetSelectionToFirst() {
        selectedOrdinal = snapshot.totalCount > 0 ? 0 : nil
        selectedItemIdentity = selectedOrdinal.flatMap { ordinal in
            item(at: ordinal)?.identity
                ?? source?.itemIdentity(at: ordinal)
        }
    }

    @discardableResult
    func restoreSelection(
        itemIdentity: PlaybackPlaylistItemIdentity,
        at ordinal: Int
    ) -> Bool {
        guard isActive,
              ordinal >= 0,
              ordinal < snapshot.totalCount,
              source?.itemIdentity(at: ordinal) == itemIdentity
        else {
            return false
        }
        selectedOrdinal = ordinal
        selectedItemIdentity = itemIdentity
        return true
    }

    @discardableResult
    func commitSelection(
        _ commit: PlaybackVirtualReelSelectionCommit
    ) -> Bool {
        guard isActive,
              let reelDatasetID,
              commit.datasetID == AnyHashable(reelDatasetID),
              commit.generation == snapshot.generation,
              snapshot.loadedOrdinalRange.contains(commit.ordinal),
              let selectedItem = item(at: commit.ordinal)
        else {
            return false
        }
        selectedOrdinal = commit.ordinal
        selectedItemIdentity = selectedItem.identity
        return true
    }

    func invalidate() {
        guard isActive else {
            return
        }
        isActive = false
        boundaryCancellable?.cancel()
        boundaryCancellable = nil
        source = nil
        selectedOrdinal = nil
        selectedItemIdentity = nil
        snapshot = PlaybackVirtualReelSnapshot(
            datasetID: snapshot.datasetID,
            generation: snapshot.generation &+ 1,
            revision: 0,
            totalCount: 0,
            loadedOrdinalRange: 0..<0,
            loadedItemCount: 0,
            isComplete: true
        )
    }

    private func applySourceBoundary(_ boundary: PlaybackPlaylistSourceBoundary) {
        guard isActive else {
            return
        }
        if let selectedOrdinal,
           selectedOrdinal >= boundary.totalCount {
            self.selectedOrdinal = boundary.totalCount > 0 ? 0 : nil
            selectedItemIdentity = self.selectedOrdinal.flatMap {
                source?.itemIdentity(at: $0)
            }
        } else if selectedOrdinal == nil, boundary.totalCount > 0 {
            selectedOrdinal = 0
            selectedItemIdentity = source?.itemIdentity(at: 0)
        } else if boundary.totalCount == 0 {
            selectedItemIdentity = nil
        } else if let selectedOrdinal {
            selectedItemIdentity = source?.itemIdentity(at: selectedOrdinal)
        }
        snapshot = Self.snapshot(boundary: boundary)
    }

    private static func snapshot(
        boundary: PlaybackPlaylistSourceBoundary
    ) -> PlaybackVirtualReelSnapshot {
        PlaybackVirtualReelSnapshot(
            datasetID: AnyHashable(boundary.datasetID),
            generation: boundary.generation,
            revision: boundary.revision,
            totalCount: boundary.totalCount,
            loadedOrdinalRange: 0..<boundary.totalCount,
            loadedItemCount: boundary.totalCount,
            isComplete: boundary.isComplete
        )
    }
}

// Playlist was the first playback module to consume this result transport.
// The neutral names let Playlist, Search, and Excerpt retain their complete
// session dataset while sharing one viewport-virtualized Reel.
typealias PlaybackCueResultItemIdentity = PlaybackPlaylistItemIdentity
typealias PlaybackCueResultItem = PlaybackPlaylistItem
typealias PlaybackCueResultSource = PlaybackPlaylistSource
typealias PlaybackCueResultSessionWindowStore = PlaybackPlaylistSessionWindowStore
