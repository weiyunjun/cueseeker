import AppKit
import CueSeekerCore

enum CueClipboard {
    static func copy(
        _ text: String,
        to pasteboard: NSPasteboard
    ) -> Bool {
        guard !text.isEmpty else {
            return false
        }
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    static func copyDeepLink(
        cueText: String,
        cueID: Int64,
        to pasteboard: NSPasteboard
    ) -> Bool {
        guard let deepLink = CueDeepLink.markdownLink(
            cueText: cueText,
            cueID: cueID
        ) else {
            return false
        }
        return copy(deepLink, to: pasteboard)
    }

    static func copyDeepLinks(
        _ cues: [(cueText: String, cueID: Int64)],
        to pasteboard: NSPasteboard
    ) -> Bool {
        guard let deepLinks = CueDeepLink.markdownLinks(cues) else {
            return false
        }
        return copy(deepLinks, to: pasteboard)
    }

    static func additionalCueGroup(
        texts: [String],
        cueIDs: [Int64],
        excluding primaryGroupIndex: Int?
    ) -> (texts: [String], cueIDs: [Int64]) {
        guard texts.count > 1,
              let primaryGroupIndex,
              texts.indices.contains(primaryGroupIndex)
        else {
            return ([], [])
        }
        var remainingTexts = texts
        remainingTexts.remove(at: primaryGroupIndex)
        guard cueIDs.count == texts.count else {
            return (remainingTexts, [])
        }
        var remainingIDs = cueIDs
        remainingIDs.remove(at: primaryGroupIndex)
        return (remainingTexts, remainingIDs)
    }

    static func cueGroupCopyText(from additionalTexts: [String]) -> String? {
        additionalTexts.isEmpty ? nil : additionalTexts.joined(separator: "\n")
    }

    static func cueGroupDeepLinkInputs(
        texts: [String],
        cueIDs: [Int64]
    ) -> [(cueText: String, cueID: Int64)] {
        cueIDs.count == texts.count
            ? zip(texts, cueIDs).map { (cueText: $0, cueID: $1) }
            : []
    }
}
