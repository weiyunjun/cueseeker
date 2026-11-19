import CueSeekerCore
import Foundation

/// Versioned JSON payload stored in `task_records.error_message` for dynamically
/// localized task failure reasons.
struct TaskErrorPayload: Codable, Equatable {
    static let currentVersion = 1

    let cueSeekerTaskError: Int
    let key: String
    let args: [String]?

    init(key: String, args: [String]? = nil) {
        self.cueSeekerTaskError = Self.currentVersion
        self.key = key
        self.args = (args?.isEmpty == false) ? args : nil
    }
}

enum TaskErrorCodec {
    private static let missingKeySentinel = "__cueseeker_missing_localization_key__"
    private static let maxDecodeDepth = 4
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static let cancelledPayload = encoded(key: "task.error.cancelled")
    static let interruptedPayload = encoded(key: "task.error.interrupted")

    static func encoded(for error: Error) -> String {
        guard let payload = payload(for: error),
              let data = try? encoder.encode(payload),
              let json = String(data: data, encoding: .utf8)
        else { return rawDescription(for: error) }
        return json
    }

    static func encoded(key: String, args: [String] = []) -> String {
        guard let data = try? encoder.encode(TaskErrorPayload(key: key, args: args)),
              let json = String(data: data, encoding: .utf8)
        else { return key }
        return json
    }

    static func englishText(for stored: String) -> String {
        displayText(for: stored, bundle: AppLocalization.bundle(for: .english))
    }

    static func displayText(
        for stored: String,
        bundle: Bundle = AppLocalization.bundle,
        depth: Int = 0
    ) -> String {
        guard depth < maxDecodeDepth,
              stored.utf8.first == UInt8(ascii: "{"),
              let data = stored.data(using: .utf8),
              let payload = try? JSONDecoder().decode(TaskErrorPayload.self, from: data),
              payload.cueSeekerTaskError == TaskErrorPayload.currentVersion,
              !payload.key.isEmpty
        else { return stored }
        let template = bundle.localizedString(forKey: payload.key, value: missingKeySentinel, table: nil)
        guard template != missingKeySentinel, !template.isEmpty else { return stored }
        let args = (payload.args ?? []).map { displayText(for: $0, bundle: bundle, depth: depth + 1) }
        return format(template: template, key: payload.key, args: args) ?? stored
    }

    private static func format(template: String, key: String, args: [String]) -> String? {
        var specs: [Int: Character] = [:]
        var nextPos = 1
        var i = template.startIndex
        while i < template.endIndex {
            guard template[i] == "%" else { i = template.index(after: i); continue }
            var j = template.index(after: i)
            guard j < template.endIndex else { return nil }
            if template[j] == "%" { i = template.index(after: j); continue }
            let numStart = j
            while j < template.endIndex, template[j].isASCII, template[j].isNumber { j = template.index(after: j) }
            let pos: Int
            if j > numStart, j < template.endIndex, template[j] == "$" {
                guard let parsed = Int(template[numStart..<j]), (1...2).contains(parsed) else { return nil }
                pos = parsed
                j = template.index(after: j)
            } else if j == numStart {
                pos = nextPos
                nextPos += 1
            } else { return nil }
            guard j < template.endIndex, template[j] == "@" || template[j] == "d" else { return nil }
            if let existing = specs[pos], existing != template[j] { return nil }
            specs[pos] = template[j]
            i = template.index(after: j)
        }
        if key == "export.error.process_exit" {
            guard args.count == 2, specs == [1: "@", 2: "d"], let code = Int32(args[1]) else { return nil }
            return String(format: template, args[0], code)
        }
        let expected = Dictionary(uniqueKeysWithValues: args.indices.map { ($0 + 1, Character("@")) })
        guard specs == expected else { return nil }
        switch args.count {
        case 0: return String(format: template)
        case 1: return String(format: template, args[0])
        case 2: return String(format: template, args[0], args[1])
        default: return nil
        }
    }

    private static func payload(for error: Error) -> TaskErrorPayload? {
        switch error {
        case AnkiPackageExportError.emptyItems: return TaskErrorPayload(key: "export.error.no_items")
        case AnkiPackageExportError.allCardsFailed: return TaskErrorPayload(key: "export.error.all_cards_failed")
        case AnkiPackageExportError.ffmpegNotFound: return TaskErrorPayload(key: "export.error.ffmpeg_missing")
        case AnkiPackageExportError.sqliteOpenFailed(let m): return TaskErrorPayload(key: "export.error.database_create", args: [m])
        case AnkiPackageExportError.sqliteExecuteFailed(let m): return TaskErrorPayload(key: "export.error.database_execute", args: [m])
        case AnkiPackageExportError.sqlitePrepareFailed(let m): return TaskErrorPayload(key: "export.error.database_prepare", args: [m])
        case AnkiPackageExportError.sqliteBindFailed(let m): return TaskErrorPayload(key: "export.error.database_bind", args: [m])
        case AnkiPackageExportError.sqliteStepFailed(let m): return TaskErrorPayload(key: "export.error.database_write", args: [m])
        case AnkiPackageExportError.processFailed(let exe, let code): return TaskErrorPayload(key: "export.error.process_exit", args: [exe, "\(code)"])
        case AnkiExportRefusal.renameRunning: return TaskErrorPayload(key: "anki_export.error.rename_running")
        case LibraryRenameConflict.filesChangedSinceIndex: return TaskErrorPayload(key: "rename.error.files_changed")
        case LibraryRenameConflict.destinationExists(let name): return TaskErrorPayload(key: "rename.error.exists", args: [name])
        case LibraryRenameError.renameFailed(let path): return TaskErrorPayload(key: "rename.error.rename_failed", args: [path])
        case LibraryRenameError.databaseUpdateFailed: return TaskErrorPayload(key: "rename.error.database_failed")
        case LibraryTaskFailure.databaseNotInitialized: return TaskErrorPayload(key: "status.database_not_initialized")
        case LibraryTaskFailure.folderIndexRemovalFailed(let inner):
            return TaskErrorPayload(key: "status.folder_index_removal_failed", args: [encoded(for: inner)])
        case let SubtitleIndexingError.incomplete(path, stage, cause):
            let key = stage == .libraryScan
                ? "task.error.indexing.library_scan_incomplete"
                : "task.error.indexing.video_matching_incomplete"
            let causeText = cause.underlyingError.map { encoded(for: $0) } ?? cause.errorDescription
            return TaskErrorPayload(key: key, args: [causeText, path])
        case SubtitleFileScanningError.rootIsNotReadableDirectory(let path):
            return TaskErrorPayload(key: "task.error.scan.root_not_readable", args: [path])
        case SubtitleFileScanningError.enumerationFailed(let path):
            return TaskErrorPayload(key: "task.error.scan.enumeration_failed", args: [path])
        case SubtitleFileScanningError.metadataReadFailed(let path):
            return TaskErrorPayload(key: "task.error.scan.metadata_read_failed", args: [path])
        case VideoMatchingError.directoryEnumerationFailed(let path):
            return TaskErrorPayload(key: "task.error.matching.directory_enumeration_failed", args: [path])
        case VideoMatchingError.metadataReadFailed(let path):
            return TaskErrorPayload(key: "task.error.matching.metadata_read_failed", args: [path])
        default: return remotePayload(for: error)
        }
    }

    private static func remotePayload(for error: Error) -> TaskErrorPayload? {
        let remote: (String) -> TaskErrorPayload = { suffix in
            let proto = switch error {
            case is WebDAVError: "WebDAV"
            case is SMBError: "SMB"
            case is FTPError: "FTP"
            default: "NFS"
            }
            return TaskErrorPayload(key: "task.error.remote.\(suffix)", args: [proto])
        }
        switch error {
        case WebDAVError.httpError(let code): return TaskErrorPayload(key: "task.error.webdav.http_error", args: ["\(code)"])
        case WebDAVError.invalidResponse: return TaskErrorPayload(key: "task.error.webdav.invalid_response")
        case NFSError.authenticationFailed: return TaskErrorPayload(key: "task.error.nfs.authentication_failed")
        case WebDAVError.invalidAddress, SMBError.invalidAddress, FTPError.invalidAddress, NFSError.invalidAddress: return remote("invalid_address")
        case SMBError.invalidPort, FTPError.invalidPort: return remote("invalid_port")
        case WebDAVError.authenticationFailed, SMBError.authenticationFailed, FTPError.authenticationFailed: return remote("authentication_failed")
        case WebDAVError.directoryNotFound, SMBError.directoryNotFound, FTPError.directoryNotFound, NFSError.directoryNotFound: return remote("directory_not_found")
        case WebDAVError.notADirectory, SMBError.notADirectory, FTPError.notADirectory, NFSError.notADirectory: return remote("not_a_directory")
        case SMBError.targetAlreadyExists, FTPError.targetAlreadyExists, NFSError.targetAlreadyExists: return remote("target_already_exists")
        default: return nil
        }
    }

    private static func rawDescription(for error: Error) -> String {
        if let localized = (error as? LocalizedError)?.errorDescription, !localized.isEmpty { return localized }
        if let dbError = error as? SQLiteDatabaseError { return dbError.description }
        if let bootstrapError = error as? DatabaseBootstrapError { return bootstrapError.description }
        return error.localizedDescription
    }
}

extension TaskRecord {
    var displayErrorMessage: String? {
        errorMessage.map { TaskErrorCodec.displayText(for: $0) }
    }
}
