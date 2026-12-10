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

    static func encoded(for error: Error, forTask: Bool = false) -> String {
        guard let payload = payload(for: error, forTask: forTask),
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
        if payload.key == "task.error.indexing.library_scan_incomplete"
            || payload.key == "task.error.indexing.video_matching_incomplete",
           let inner = payload.args?.first, !inner.isEmpty
        {
            return displayText(for: inner, bundle: bundle, depth: depth + 1)
        }
        let lookupKey = resolvedLocalizationKey(for: payload.key)
        let template = bundle.localizedString(forKey: lookupKey, value: missingKeySentinel, table: nil)
        guard template != missingKeySentinel, !template.isEmpty else { return stored }
        let args = (payload.args ?? []).map { displayText(for: $0, bundle: bundle, depth: depth + 1) }
        return format(template: template, key: lookupKey, args: args) ?? stored
    }

    private static func resolvedLocalizationKey(for key: String) -> String {
        switch key {
        case "export.error.database_execute",
             "export.error.database_prepare",
             "export.error.database_bind",
             "export.error.database_write":
            return "export.error.package_write"
        case "status.folder_index_removal_failed":
            return "task.error.folder_removal_failed"
        case "status.database_not_initialized":
            return "task.error.database_unavailable"
        case "task.error.scan.volume_disconnected",
             "task.error.scan.disk_io_error":
            return "task.error.scan.local_folder_read_failed"
        default:
            return key
        }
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
        if specs.isEmpty {
            return template.replacingOccurrences(of: "%%", with: "%")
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

    private static func isInsufficientLocalStorageError(_ error: Error) -> Bool {
        if case LibraryTaskFailure.insufficientLocalStorageSpace = error { return true }
        if let dbError = error as? SQLiteDatabaseError {
            return dbError.description.localizedCaseInsensitiveContains("database or disk is full")
        }
        let ns = error as NSError
        if (ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError)
            || (ns.domain == NSPOSIXErrorDomain && (ns.code == Int(ENOSPC) || ns.code == Int(EDQUOT))) {
            return true
        }
        return (ns.userInfo[NSUnderlyingErrorKey] as? Error).map(isInsufficientLocalStorageError) ?? false
    }

    private static func protocolLabel(_ protocolKind: RemoteMediaProtocol?) -> String {
        switch protocolKind {
        case .webdav: "WebDAV"
        case .smb: "SMB"
        case .ftp: "FTP"
        case .nfs, nil: "NFS"
        }
    }

    private static func payload(for error: Error, forTask: Bool) -> TaskErrorPayload? {
        if isInsufficientLocalStorageError(error) {
            return TaskErrorPayload(key: "task.error.insufficient_local_storage")
        }
        switch error {
        case AnkiPackageExportError.emptyItems: return TaskErrorPayload(key: "export.error.no_items")
        case AnkiPackageExportError.singleCardFailed: return TaskErrorPayload(key: "export.error.all_cards_failed.one")
        case AnkiPackageExportError.allCardsFailed: return TaskErrorPayload(key: "export.error.all_cards_failed")
        case AnkiPackageExportError.ffmpegNotFound: return TaskErrorPayload(key: "export.error.ffmpeg_missing")
        case AnkiPackageExportError.sqliteOpenFailed(let m): return TaskErrorPayload(key: "export.error.database_create", args: [m])
        case AnkiPackageExportError.packageWriteFailed(let m): return TaskErrorPayload(key: "export.error.package_write", args: [m])
        case AnkiPackageExportError.processFailed(let exe, let code): return TaskErrorPayload(key: "export.error.process_exit", args: [exe, "\(code)"])
        case is SQLiteDatabaseError, is DatabaseBootstrapError, LibraryTaskFailure.databaseNotInitialized:
            return TaskErrorPayload(key: "task.error.database_unavailable")
        case LibraryTaskFailure.folderIndexRemovalFailed:
            return TaskErrorPayload(key: "task.error.folder_removal_failed")
        case SubtitleIndexingError.noValidPairs:
            return TaskErrorPayload(key: "task.error.indexing.no_valid_pairs")
        case let SubtitleIndexingError.incomplete(_, _, cause):
            return cause.underlyingError.flatMap { payload(for: $0, forTask: true) }
        case IndexIOError.networkOffline:
            return TaskErrorPayload(key: "task.error.remote.network_offline")
        case IndexIOError.idleReadTimeout(let isRemote, let protocolKind):
            return isRemote
                ? TaskErrorPayload(key: "task.error.remote.connection_failed", args: [protocolLabel(protocolKind)])
                : TaskErrorPayload(key: "task.error.scan.local_folder_read_failed")
        case SubtitleFileScanningError.volumeDisconnected,
             SubtitleFileScanningError.diskIOError:
            return TaskErrorPayload(key: "task.error.scan.local_folder_read_failed")
        case SubtitleFileScanningError.folderNotFound:
            return TaskErrorPayload(key: "task.error.scan.folder_not_found")
        case SubtitleFileScanningError.permissionDenied,
             NFSError.permissionDenied:
            return TaskErrorPayload(key: "task.error.scan.permission_denied")
        default: return remotePayload(for: error, forTask: forTask)
        }
    }

    private static func remotePayload(for error: Error, forTask: Bool) -> TaskErrorPayload? {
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
        case WebDAVError.networkError, SMBError.networkError, FTPError.networkError, NFSError.networkError:
            return remote(forTask ? "connection_failed" : "network_error")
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
