import AppKit
import Foundation
import SwiftUI
import CueSeekerCore

enum IndexingStatus: Equatable {
    case idle
    case indexing(URL)
    case indexingAll(currentFolder: URL, completedFolders: Int, totalFolders: Int)
    case completed(URL, SubtitleIndexingResult)
    case completedAll(folderCount: Int, SubtitleIndexingResult)
    case failed(URL, String)

    var isIndexing: Bool {
        switch self {
        case .indexing, .indexingAll:
            return true
        case .idle, .completed, .completedAll, .failed:
            return false
        }
    }

    static func running(
        for folders: [URL],
        at offset: Int,
        isAllFolders: Bool
    ) -> IndexingStatus {
        guard isAllFolders else {
            return .indexing(folders[offset])
        }
        return .indexingAll(
            currentFolder: folders[offset],
            completedFolders: offset,
            totalFolders: folders.count
        )
    }

    static func completed(
        for folders: [URL],
        result: SubtitleIndexingResult,
        isAllFolders: Bool
    ) -> IndexingStatus {
        guard isAllFolders else {
            return .completed(folders[0], result)
        }
        return .completedAll(folderCount: folders.count, result)
    }
}

struct IndexingAuxiliaryFailure: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case videoMetadata
        case automaticCover
        case libraryPresentation
    }

    let kind: Kind
    let message: String
}

enum LibraryFolderRemovalStatus: Equatable {
    case idle
    case removing(URL)

    var isRemoving: Bool {
        if case .removing = self {
            return true
        }

        return false
    }
}

enum SearchStatus: Equatable {
    case idle
    case searching
    case completed
    case failed(String)
}

enum LibraryStatus: Equatable {
    case idle
    case loading
    case completed
    case failed(String)

    var isResolved: Bool {
        switch self {
        case .completed, .failed:
            return true
        case .idle, .loading:
            return false
        }
    }

    var isFailed: Bool {
        if case .failed = self {
            return true
        }
        return false
    }
}

enum DatabaseMaintenanceStatus: Equatable {
    case idle
    case loadingStats
    case compacting
    case completed(String)
    case failed(String)

    var isCompacting: Bool {
        if case .compacting = self {
            return true
        }

        return false
    }
}

enum PlaybackStatus: Equatable {
    case idle
    case opening
    case playing
    case paused
    /// The current video, as the database names it, could not be loaded: the
    /// player is empty while everything the database holds stays usable.
    case loadFailed

    var isOpening: Bool {
        if case .opening = self {
            return true
        }

        return false
    }
}

/// The two lines of the player's error banner, video above subtitle.
enum PlaybackErrorLine: CaseIterable {
    case video
    case subtitle
    /// An item the library no longer holds was asked to play.
    case notInLibrary
}

enum ActivePlaybackSource: Equatable {
    case none
    case library(videoPath: String)
    case search
    case excerpt
}

struct PlaylistCueEffectiveSettings: Equatable {
    let autoPauseEnabled: Bool
    let autoSwitchEnabled: Bool
    let autoSwitchGapMilliseconds: Int
}

enum SearchResultNavigationDirection: Equatable {
    case previous
    case next
}

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case light
    case dark
    case auto

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .light:
            L("settings.appearance.light")
        case .dark:
            L("settings.appearance.dark")
        case .auto:
            L("settings.appearance.auto")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .light:
            NSAppearance(named: .aqua)
        case .dark:
            NSAppearance(named: .darkAqua)
        case .auto:
            nil
        }
    }
}

struct ExcerptFileGroup: Identifiable, Equatable {
    let subtitlePath: String
    let subtitleDisplayTitle: String
    let excerpts: [Excerpt]
    let isCollapsed: Bool

    var id: String { subtitlePath }
    var totalCount: Int { excerpts.count }
}

struct LibraryVideoRow: Identifiable {
    let video: LibraryVideo
    let displayTitle: String
    let fileExtension: String
    let duration: Double?

    var id: String {
        video.videoPath
    }
}

struct LibraryFolderGroup: Identifiable {
    let folderPath: String
    let folderTitle: String
    let videos: [LibraryVideoRow]

    var id: String {
        folderPath
    }
}

nonisolated func appErrorMessage(for error: Error) -> String {
    if let localized = error as? LocalizedError,
       let description = localized.errorDescription,
       !description.isEmpty {
        return description
    }
    return String(describing: error)
}
