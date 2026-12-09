import SwiftUI
import CueSeekerCore

enum LibraryRenameDialogError: Equatable {
    case empty
    case unchanged
    case startsWithPeriod
    case invalidCharacters
    case filesChangedSinceIndex
    case destinationExists(name: String)
    case renameFailed
    case databaseUpdateFailed

    init(_ error: LibraryRenameNameError) {
        switch error {
        case .empty:
            self = .empty
        case .unchanged:
            self = .unchanged
        case .startsWithPeriod:
            self = .startsWithPeriod
        case .invalidCharacters:
            self = .invalidCharacters
        }
    }

    init(_ error: Error) {
        switch error {
        case LibraryRenameConflict.filesChangedSinceIndex:
            self = .filesChangedSinceIndex
        case LibraryRenameConflict.destinationExists(let name):
            self = .destinationExists(name: name)
        case LibraryRenameError.invalidCharacters:
            self = .invalidCharacters
        case LibraryRenameError.databaseUpdateFailed,
             LibraryTaskFailure.databaseNotInitialized:
            self = .databaseUpdateFailed
        case LibraryRenameError.renameFailed:
            self = .renameFailed
        default:
            self = .renameFailed
        }
    }

    var localizedMessage: String {
        switch self {
        case .empty:
            L("rename.validation.empty")
        case .unchanged:
            L("rename.validation.unchanged")
        case .startsWithPeriod:
            L("rename.validation.starts_with_period")
        case .invalidCharacters:
            L("rename.validation.invalid_characters")
        case .filesChangedSinceIndex:
            L("rename.error.files_changed")
        case .destinationExists(let name):
            L("rename.error.exists", name)
        case .renameFailed:
            L("rename.error.rename_failed")
        case .databaseUpdateFailed:
            L("rename.error.database_failed")
        }
    }
}

/// One open rename dialog: what is being renamed, the name typed so far, and
/// what the dialog has said about it. Presented like the other dialog
/// sessions: the page writes it, the window presents it.
@MainActor
final class LibraryRenameSession: ObservableObject, Identifiable {
    enum Target {
        case folder(IndexedContentFolder)
        case rootFolder(URL)
        case files(IndexedContentObject, baseName: String)
    }

    enum Info: Equatable {
        case folder(
            path: String,
            folderCount: Int,
            videoCount: Int,
            subtitleCount: Int
        )
        case files(
            currentName: String,
            extensions: String,
            folderPath: String,
            videoCount: Int,
            subtitleCount: Int
        )
    }

    let id = UUID()
    let target: Target
    let info: Info
    @Published var newName: String {
        didSet {
            if newName != oldValue, validationError != nil {
                validationError = nil
            }
        }
    }
    @Published private(set) var validationError: LibraryRenameDialogError?
    @Published private(set) var isSubmitting = false

    init(folder: IndexedContentFolder, folderInfo: FileDetailFolderInfo? = nil) {
        target = .folder(folder)
        let fallbackPath = folder.folderPath.isRemoteMediaPath
            ? URL.fromMediaPath(folder.folderPath).standardizedMediaURL.mediaPath
            : MediaFolderPathMatching.normalizedFolderPath(folder.folderPath)
        info = Self.makeFolderInfo(fallbackPath: fallbackPath, folderInfo: folderInfo)
        newName = LibraryRenamer.lastPathComponent(of: folder.folderPath)
    }

    init(rootFolder: URL, folderInfo: FileDetailFolderInfo? = nil) {
        target = .rootFolder(rootFolder)
        let fallbackPath = rootFolder.isRemoteMediaURL
            ? rootFolder.mediaPath
            : MediaFolderPathMatching.normalizedFolderPath(rootFolder.path)
        info = Self.makeFolderInfo(fallbackPath: fallbackPath, folderInfo: folderInfo)
        newName = IndexingStore.displayName(for: rootFolder)
    }

    private static func makeFolderInfo(
        fallbackPath: String,
        folderInfo: FileDetailFolderInfo?
    ) -> Info {
        .folder(
            path: RemoteAddressParser.decodedDisplayAddress(folderInfo?.path ?? fallbackPath),
            folderCount: folderInfo?.folderCount ?? 0,
            videoCount: folderInfo?.videoCount ?? 0,
            subtitleCount: folderInfo?.subtitleCount ?? 0
        )
    }

    /// Nil when the video and its subtitles share no base name, which the
    /// index rules do not produce; the menu item then does nothing.
    init?(object: IndexedContentObject) {
        guard let baseName = LibraryFileGroupNaming.commonBaseName(
            videoName: object.videoName,
            subtitleNames: object.subtitles.map(\.name)
        ) else {
            return nil
        }
        let fileNames = [object.videoName] + object.subtitles.map(\.name)
        let extensions = fileNames
            .compactMap { LibraryFileGroupNaming.preservedSuffix(of: $0, after: baseName) }
            .joined(separator: ", ")
        let folderPath = RemoteAddressParser.decodedDisplayAddress(
            LibraryRenamer.parentPath(of: object.videoPath)
        )
        target = .files(object, baseName: baseName)
        info = .files(
            currentName: baseName,
            extensions: extensions,
            folderPath: folderPath,
            videoCount: 1,
            subtitleCount: object.subtitles.count
        )
        newName = baseName
    }

    var title: String {
        switch target {
        case .folder, .rootFolder:
            L("rename.folder")
        case .files:
            L("rename.files")
        }
    }

    var hintMessage: String {
        switch target {
        case .folder, .rootFolder:
            L("rename.hint.folder")
        case .files:
            L("rename.hint.files")
        }
    }

    var validationMessage: String? {
        validationError?.localizedMessage
    }

    /// The current target name validated against `newName`: the folder's name,
    /// or the base name the video and its subtitles share.
    var currentName: String {
        switch target {
        case .folder(let folder):
            LibraryRenamer.lastPathComponent(of: folder.folderPath)
        case .rootFolder(let url):
            IndexingStore.displayName(for: url)
        case .files(_, let baseName):
            baseName
        }
    }

    var request: LibraryRenameRequest {
        switch target {
        case .folder(let folder):
            .folder(path: folder.folderPath, newName: newName)
        case .rootFolder(let url):
            .folder(path: url.mediaPath, newName: newName)
        case .files(let object, _):
            .fileGroup(videoPath: object.videoPath, newBaseName: newName)
        }
    }

    /// Applies the name rules on submit and retains the first broken error
    /// until `newName` actually changes.
    @discardableResult
    func validate() -> Bool {
        if let error = LibraryRenameNameValidator.validate(newName, currentName: currentName) {
            validationError = LibraryRenameDialogError(error)
            return false
        }
        validationError = nil
        return true
    }

    func beginSubmitting() {
        validationError = nil
        isSubmitting = true
    }

    func finishSubmitting(withError error: Error) {
        isSubmitting = false
        validationError = LibraryRenameDialogError(error)
    }

    func finishSubmittingSuccessfully() {
        isSubmitting = false
    }
}

/// The rename dialog (`L-06.3`): scrollable info card in the middle with the
/// New Name field (inline hint/validation slot) and action buttons pinned in
/// the footer.
struct LibraryRenameDialog: View {
    @ObservedObject var session: LibraryRenameSession
    let onConfirm: () -> Void
    let onClose: () -> Void

    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        WorkbenchDialogContainer(
            title: session.title,
            width: WorkbenchControlMetrics.redesignDialogWidthLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .scrollFitContent(),
            isCloseEnabled: !session.isSubmitting,
            onClose: onClose
        ) {
            infoSection
        } footer: {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                WorkbenchFormTextField(
                    label: L("rename.new_name"),
                    placeholder: "",
                    text: $session.newName,
                    validationMessage: session.validationMessage,
                    hintText: session.hintMessage,
                    labelWeight: .semibold,
                    labelLeadingPadding: WorkbenchControlMetrics.redesignSpacing4,
                    autofocus: true,
                    maxCharacterCount: 200,
                    accessibilityNodeID: AccessibilityNodeID.renameNewName
                )
                .disabled(session.isSubmitting)
                .accessibilityIdentifier("rename-new-name")

                actions
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    @ViewBuilder
    private var infoSection: some View {
        switch session.info {
        case let .folder(path, folderCount, videoCount, subtitleCount):
            SettingsGroup(title: L("file_detail.section.folder_info")) {
                FileDetailRow(label: L("file_detail.path"), value: path)
                SettingsRowDivider()
                FileDetailRow(label: L("file_detail.folder_count"), value: "\(folderCount)")
                SettingsRowDivider()
                FileDetailRow(label: L("file_detail.video_count"), value: "\(videoCount)")
                SettingsRowDivider()
                FileDetailRow(label: L("file_detail.subtitle_count"), value: "\(subtitleCount)")
            }

        case let .files(currentName, extensions, folderPath, videoCount, subtitleCount):
            SettingsGroup(title: L("rename.section.file_info")) {
                FileDetailRow(label: L("rename.current_name"), value: currentName)
                SettingsRowDivider()
                FileDetailRow(label: L("rename.extensions"), value: extensions)
                SettingsRowDivider()
                FileDetailRow(label: L("rename.folder_path"), value: folderPath)
                SettingsRowDivider()
                FileDetailRow(label: L("file_detail.video_count"), value: "\(videoCount)")
                SettingsRowDivider()
                FileDetailRow(label: L("file_detail.subtitle_count"), value: "\(subtitleCount)")
            }
        }
    }

    private var actions: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            Spacer(minLength: 0)

            WorkbenchButton(
                title: L("common.cancel"),
                accessibilityNodeID: "rename.cancel",
                action: onClose
            )
            .disabled(session.isSubmitting)
            .keyboardShortcut(.cancelAction)

            WorkbenchPrimaryButton(
                title: session.isSubmitting ? L("rename.renaming") : L("rename.confirm"),
                showsSpinner: session.isSubmitting,
                accessibilityNodeID: "rename.confirm",
                action: onConfirm
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("rename-confirm")
        }
    }
}
