import Foundation
import CueSeekerCore

enum SubtitleTableCueState: Equatable {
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

    var subtitleFileIsAvailable: Bool {
        switch self {
        case .normal, .contentChanged, .unavailable(.videoMissing), .unavailable(.cueMissing):
            true
        case .unavailable:
            false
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
        var actions: Set<SubtitleTableRowAction> = [
            .play,
            .saveToExcerpt,
            .moveToList,
            .duplicateToList,
        ]
        if !subtitleFileIsAvailable {
            actions.insert(.openSubtitleFolder)
        }
        return actions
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
    let startTime: String
    let endTime: String
    let timeRange: String
    /// Exact source text for the Cue that owns the row and all default actions.
    let primaryCueText: String
    /// Exact Cue texts in stable source display order for the owning Cue Group.
    let cueGroupTexts: [String]
    /// Position of the primary Cue in `cueGroupTexts`, or `nil` for unresolved
    /// legacy Excerpt snapshots that have no durable Cue identity.
    let primaryGroupIndex: Int?
    let tags: [WorkbenchTag]
    let cueState: SubtitleTableCueState
    /// 1-based `#` column sequence number for available rows, or `nil` for
    /// unavailable rows (or when falls back to `rowIndex + 1`).
    var displayIndex: Int?

    /// Compatibility alias used by existing table drawing and clipboard paths.
    /// It intentionally never expands when Show Cue Group is enabled.
    var cues: String {
        primaryCueText
    }

    var primaryCueIdentity: SubtitleTablePrimaryCueIdentity {
        primaryCueID.map(SubtitleTablePrimaryCueIdentity.cue) ?? .rowFallback(id)
    }

    var measurementDigest: SubtitleTableRowMeasurementDigest {
        SubtitleTableRowMeasurementDigest(row: self)
    }

    /// Additional Cue texts keep their stable source order. Index-based removal
    /// is required because two sibling Cues may contain identical text.
    var additionalCueTexts: [String] {
        guard let primaryGroupIndex,
              cueGroupTexts.indices.contains(primaryGroupIndex)
        else {
            return []
        }

        return cueGroupTexts.enumerated().compactMap { index, text in
            index == primaryGroupIndex ? nil : text
        }
    }

    /// Clipboard payload for the complete Cue Group in stable source order.
    var cueGroupCopyText: String {
        cueGroupTexts.joined(separator: "\n")
    }

    init(
        id: Int,
        primaryCueID: Int64? = nil,
        subtitlePath: String = "",
        dateAdded: String = "",
        displayTitle: String,
        startTime: String = "",
        endTime: String = "",
        timeRange: String? = nil,
        primaryCueText: String,
        cueGroupTexts: [String],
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
        self.startTime = startTime
        self.endTime = endTime
        self.timeRange = timeRange ?? (
            startTime.isEmpty
                ? endTime
                : (endTime.isEmpty ? startTime : "\(startTime) - \(endTime)")
        )
        let candidateCueGroupTexts = cueGroupTexts.isEmpty ? [primaryCueText] : cueGroupTexts
        let resolvedPrimaryGroupIndex = primaryGroupIndex.flatMap { index in
            candidateCueGroupTexts.indices.contains(index) ? index : nil
        }
        let resolvedCueGroupTexts = primaryGroupIndex != nil && resolvedPrimaryGroupIndex == nil
            ? [primaryCueText]
            : candidateCueGroupTexts
        self.primaryCueText = primaryCueText
        self.cueGroupTexts = resolvedCueGroupTexts
        self.primaryGroupIndex = resolvedPrimaryGroupIndex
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
        startTime: String = "",
        endTime: String = "",
        timeRange: String? = nil,
        cues: String,
        tags: [WorkbenchTag] = []
    ) {
        self.init(
            id: id,
            primaryCueID: Int64(id),
            subtitlePath: subtitlePath,
            dateAdded: dateAdded,
            displayTitle: displayTitle,
            startTime: startTime,
            endTime: endTime,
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
    let rowID: Int
    let primaryCueIdentity: SubtitleTablePrimaryCueIdentity
    let primaryGroupIndex: Int?
    let contentDigestA: UInt64
    let contentDigestB: UInt64

    init(row: SubtitleTableRow) {
        rowID = row.id
        primaryCueIdentity = row.primaryCueIdentity
        primaryGroupIndex = row.primaryGroupIndex

        var mixer = SubtitleTableRowDigestMixer()
        mixer.mix(row.id)
        switch row.primaryCueID {
        case .some(let cueID):
            mixer.mix(UInt8(1))
            mixer.mix(cueID)
        case .none:
            mixer.mix(UInt8(0))
        }
        switch row.primaryGroupIndex {
        case .some(let index):
            mixer.mix(UInt8(1))
            mixer.mix(index)
        case .none:
            mixer.mix(UInt8(0))
        }
        mixer.mix(string: row.dateAdded)
        mixer.mix(string: row.displayTitle)
        mixer.mix(string: row.timeRange)
        mixer.mix(string: row.primaryCueText)
        mixer.mix(strings: row.cueGroupTexts)
        mixer.mix(tags: row.tags)
        mixer.mix(cueState: row.cueState)
        (contentDigestA, contentDigestB) = mixer.finalize()
    }
}

private struct SubtitleTableRowDigestMixer {
    private var hasher = Hasher()
    private var fnvHash: UInt64 = 0xcbf2_9ce4_8422_2325

    mutating func mix(_ value: Int) {
        hasher.combine(value)
        mixFNV64(UInt64(bitPattern: Int64(value)))
    }

    mutating func mix(_ value: Int64) {
        hasher.combine(value)
        mixFNV64(UInt64(bitPattern: value))
    }

    mutating func mix(_ byte: UInt8) {
        hasher.combine(byte)
        fnvHash ^= UInt64(byte)
        fnvHash &*= 0x0000_0100_0000_01b3
    }

    mutating func mix(string: String) {
        let utf8 = string.utf8
        mix(utf8.count)
        hasher.combine(string)
        for byte in utf8 {
            fnvHash ^= UInt64(byte)
            fnvHash &*= 0x0000_0100_0000_01b3
        }
    }

    mutating func mix(strings: [String]) {
        mix(strings.count)
        for string in strings {
            mix(string: string)
        }
    }

    mutating func mix(tags: [WorkbenchTag]) {
        mix(tags.count)
        for tag in tags {
            mix(string: tag.key)
            mix(string: tag.label)
            mix(string: tag.colorID.rawValue)
        }
    }

    mutating func mix(cueState: SubtitleTableCueState) {
        switch cueState {
        case .normal:
            mix(UInt8(0))
        case .contentChanged(let previous, let current):
            mix(UInt8(1))
            mix(string: previous)
            mix(string: current)
        case .unavailable(let reason):
            mix(UInt8(2))
            mix(string: reason.rawValue)
        }
    }

    func finalize() -> (UInt64, UInt64) {
        let primary = UInt64(bitPattern: Int64(hasher.finalize()))
        var secondary = fnvHash
        secondary = (secondary ^ (secondary >> 30)) &* 0xbf58_476d_1ce4_e5b9
        secondary = (secondary ^ (secondary >> 27)) &* 0x94d0_49bb_1331_11eb
        secondary ^= secondary >> 31
        return (primary, secondary)
    }

    private mutating func mixFNV64(_ value: UInt64) {
        var remaining = value
        for _ in 0..<8 {
            fnvHash ^= UInt64(truncatingIfNeeded: remaining) & 0xff
            fnvHash &*= 0x0000_0100_0000_01b3
            remaining >>= 8
        }
    }
}
