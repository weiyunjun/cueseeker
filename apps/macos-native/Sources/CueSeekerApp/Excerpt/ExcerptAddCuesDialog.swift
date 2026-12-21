import SwiftUI
import CueSeekerCore

enum ExcerptAddCuesValidationError: Equatable, Sendable {
    case noValidDeepLinks
    case noMatchingCuesInLibrary
    case allCuesAlreadyExist(count: Int)
    case listNotFound
    case databaseUpdateFailed

    var localizedMessage: String {
        switch self {
        case .noValidDeepLinks:
            L("excerpt.add_cues.error.no_valid_links")
        case .noMatchingCuesInLibrary:
            L("excerpt.add_cues.error.no_matching_cues")
        case .allCuesAlreadyExist(let count):
            count == 1
                ? L("excerpt.add_cues.error.already_exists.one")
                : L("excerpt.add_cues.error.already_exists.other")
        case .listNotFound:
            L("excerpt.list.not_found")
        case .databaseUpdateFailed:
            L("excerpt.add_cues.error.database_failed")
        }
    }
}

@MainActor
final class ExcerptAddCuesSession: ObservableObject, Identifiable {
    let id = UUID()
    let listID: Int64

    @Published var rawText = "" {
        didSet {
            if rawText != oldValue, validationError != nil {
                validationError = nil
            }
        }
    }
    @Published var validationError: ExcerptAddCuesValidationError?
    @Published var isSubmitting = false

    init(listID: Int64) {
        self.listID = listID
    }

    var validationMessage: String? {
        validationError?.localizedMessage
    }
}

struct ExcerptAddCuesDialog: View {
    @ObservedObject var session: ExcerptAddCuesSession
    let onConfirm: () -> Void
    let onClose: () -> Void

    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        WorkbenchDialogContainer(
            title: L("excerpt.add_cues"),
            width: WorkbenchControlMetrics.redesignDialogWidthLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .scrollFitContent(),
            isCloseEnabled: !session.isSubmitting,
            onClose: onClose
        ) {
            WorkbenchFormTextArea(
                label: L("excerpt.add_cues.label"),
                placeholder: L("excerpt.add_cues.placeholder"),
                text: $session.rawText,
                validationMessage: session.validationMessage,
                height: WorkbenchControlMetrics.redesignAddCuesTextAreaHeight,
                autofocus: true,
                accessibilityNodeID: AccessibilityNodeID.excerptAddCuesInput
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("excerpt-add-cues-input")
        } footer: {
            actions
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    private var actions: some View {
        HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            Spacer(minLength: 0)

            WorkbenchButton(
                title: L("common.cancel"),
                accessibilityNodeID: AccessibilityNodeID.excerptAddCuesCancel,
                action: onClose
            )
            .disabled(session.isSubmitting)
            .keyboardShortcut(.cancelAction)

            WorkbenchPrimaryButton(
                title: session.isSubmitting
                    ? L("excerpt.add_cues.adding")
                    : L("excerpt.add_cues.confirm"),
                showsSpinner: session.isSubmitting,
                accessibilityNodeID: AccessibilityNodeID.excerptAddCuesConfirm,
                action: onConfirm
            )
            .disabled(session.isSubmitting)
            .accessibilityIdentifier("excerpt-add-cues-confirm")
        }
    }
}
