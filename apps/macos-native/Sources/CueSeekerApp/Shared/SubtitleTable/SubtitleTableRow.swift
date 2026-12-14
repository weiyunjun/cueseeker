import Foundation
import CueSeekerCore

enum SubtitleTableCueState: Hashable {
    case normal
    case contentChanged(previous: String, current: String)
    case unavailable(ExcerptUnavailableReason)

    var isUnavailable: Bool {
        if case .unavailable = self {
            return true
        }
        return false
    }

    var icon: AppIcon? {
        switch self {
        case .normal:
            nil
        case .contentChanged:
            .clockCounterClockwise
        case .unavailable:
            .question
        }
    }

    var unavailableMessage: String? {
        guard case .unavailable(let reason) = self else {
            return nil
        }
        switch reason {
        case .libraryUnavailable:
            return L("table.state.library_unavailable")
        case .videoMissing:
            return L("table.state.video_missing")
        case .subtitleMissing:
            return L("table.state.subtitle_missing")
        case .cueMissing:
            return L("table.state.cue_missing")
        }
    }

    var tooltipMessage: String? {
        switch self {
        case .normal:
            nil
        case .contentChanged:
            L("table.state.changed_after_reindex")
        case .unavailable:
            unavailableMessage
        }
    }

    var disabledRowActions: Set<SubtitleTableRowAction> {
        guard isUnavailable else {
            return []
        }
        return [
            .play,
            .saveToExcerpt,
            .moveToList,
            .duplicateToList,
        ]
    }
}

/// Row view-model shared by the Search and Excerpt table surfaces.
struct SubtitleTableRow: Identifiable, Equatable {
    let id: Int
    /// Stable identity of the primary Cue. Excerpt row identity remains the
    /// Excerpt ID, so scroll anchoring cannot safely substitute `id` here.
    let primaryCueID: Int64?
    let subtitlePath: String
    let dateAdded: String
    let displayTitle: String
    let timeRange: String
    /// Exact source text for the Cue that owns the row and all default actions.
    let primaryCueText: String
    /// Additional Cue Group texts in stable source display order, excluding the primary Cue.
    let additionalCueTexts: [String]
    /// Cue IDs aligned 1-to-1 with `additionalCueTexts` when available (empty for tombstone snapshots).
    let additionalCueIDs: [Int64]
    let tags: [WorkbenchTag]
    let cueState: SubtitleTableCueState
    /// 1-based `#` column sequence number for available rows, or `nil` for
    /// unavailable rows (or when falls back to `rowIndex + 1`).
    var displayIndex: Int?

    var primaryCueIdentity: SubtitleTablePrimaryCueIdentity {
        primaryCueID.map(SubtitleTablePrimaryCueIdentity.cue) ?? .rowFallback(id)
    }

    var measurementDigest: SubtitleTableRowMeasurementDigest {
        SubtitleTableRowMeasurementDigest(row: self)
    }

    /// Clipboard payload for additional Cue Group lines in stable source order,
    /// or `nil` when the row has no additional Cue Group lines.
    var cueGroupCopyText: String? {
        additionalCueTexts.isEmpty ? nil : additionalCueTexts.joined(separator: "\n")
    }

    /// Deep link inputs for additional Cue Group lines in stable source display order,
    /// excluding the primary Cue.
    var additionalCueDeepLinkInputs: [(cueText: String, cueID: Int64)] {
        guard additionalCueIDs.count == additionalCueTexts.count else {
            return []
        }
        return zip(additionalCueTexts, additionalCueIDs).map { (cueText: $0, cueID: $1) }
    }

    /// Decoded human-readable subtitle path for the Display Title cell Tooltip.
    var decodedSubtitlePath: String {
        Self.decodedSubtitlePath(for: subtitlePath)
    }

    static func decodedSubtitlePath(for rawPath: String) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.isRemoteMediaPath {
            let url = URL.fromMediaPath(trimmed)
            return url.isRemoteMediaURL
                ? url.mediaPath
                : RemoteAddressParser.decodedDisplayAddress(trimmed)
        }
        return URL.fromMediaPath(trimmed).mediaPath
    }

    init(
        id: Int,
        primaryCueID: Int64? = nil,
        subtitlePath: String = "",
        dateAdded: String = "",
        displayTitle: String,
        timeRange: String = "",
        primaryCueText: String,
        cueGroupTexts: [String],
        cueGroupCueIDs: [Int64] = [],
        primaryGroupIndex: Int?,
        tags: [WorkbenchTag] = [],
        cueState: SubtitleTableCueState = .normal,
        displayIndex: Int? = nil
    ) {
        self.id = id
        self.primaryCueID = primaryCueID
        self.subtitlePath = subtitlePath
        self.dateAdded = dateAdded
        self.displayTitle = displayTitle
        self.timeRange = timeRange
        self.primaryCueText = primaryCueText
        if let primaryGroupIndex, cueGroupTexts.indices.contains(primaryGroupIndex) {
            var remaining = cueGroupTexts
            remaining.remove(at: primaryGroupIndex)
            self.additionalCueTexts = remaining
            if cueGroupCueIDs.count == cueGroupTexts.count {
                var remainingIDs = cueGroupCueIDs
                remainingIDs.remove(at: primaryGroupIndex)
                self.additionalCueIDs = remainingIDs
            } else {
                self.additionalCueIDs = []
            }
        } else {
            self.additionalCueTexts = []
            self.additionalCueIDs = []
        }
        self.tags = tags
        self.cueState = cueState
        self.displayIndex = displayIndex
    }

    /// Compatibility initializer for fixtures and call sites that model only a
    /// single Cue. Production Search/Excerpt mappings use the explicit group form.
    init(
        id: Int,
        subtitlePath: String = "",
        dateAdded: String = "",
        displayTitle: String,
        timeRange: String = "",
        cues: String,
        tags: [WorkbenchTag] = []
    ) {
        self.init(
            id: id,
            primaryCueID: Int64(id),
            subtitlePath: subtitlePath,
            dateAdded: dateAdded,
            displayTitle: displayTitle,
            timeRange: timeRange,
            primaryCueText: cues,
            cueGroupTexts: [cues],
            primaryGroupIndex: 0,
            tags: tags
        )
    }
}

enum SubtitleTablePrimaryCueIdentity: Hashable {
    case cue(Int64)
    case rowFallback(Int)
}

/// Lightweight scalar fingerprint used by the row measurement cache to detect
/// identity or layout-affecting content changes without retaining row strings or tags.
struct SubtitleTableRowMeasurementDigest: Equatable {
    let primaryCueIdentity: SubtitleTablePrimaryCueIdentity
    private let contentDigest: Int

    init(row: SubtitleTableRow) {
        primaryCueIdentity = row.primaryCueIdentity
        var hasher = Hasher()
        hasher.combine(row.id)
        hasher.combine(row.primaryCueID)
        hasher.combine(row.dateAdded)
        hasher.combine(row.displayTitle)
        hasher.combine(row.timeRange)
        hasher.combine(row.primaryCueText)
        hasher.combine(row.additionalCueTexts)
        hasher.combine(row.tags)
        hasher.combine(row.cueState)
        contentDigest = hasher.finalize()
    }
}
