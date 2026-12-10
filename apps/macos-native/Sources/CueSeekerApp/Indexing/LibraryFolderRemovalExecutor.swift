import Foundation
import CueSeekerCore

protocol LibraryFolderRemovalExecuting: Sendable {
    /// Removes a root and what it holds, except what lies in `nestedRoots`,
    /// the groups inside it that stay. Answers whether any indexed content
    /// rows were removed along with the removed media counts and change details.
    @discardableResult
    func removeFolder(
        _ folder: URL,
        keepingNestedRoots nestedRoots: [URL],
        selectedRoots: [URL],
        databaseURL: URL
    ) async throws -> IndexedFolderRemovalResult
}

actor LibraryFolderRemovalExecutor: LibraryFolderRemovalExecuting {
    @discardableResult
    func removeFolder(
        _ folder: URL,
        keepingNestedRoots nestedRoots: [URL],
        selectedRoots: [URL],
        databaseURL: URL
    ) async throws -> IndexedFolderRemovalResult {
        let database = try IndexingDatabase(path: databaseURL)
        return try database.removeIndexedFolder(
            folder,
            keepingNestedRoots: nestedRoots,
            selectedRoots: selectedRoots,
            compactAfterRemovingSubtitles: true
        )
    }
}
