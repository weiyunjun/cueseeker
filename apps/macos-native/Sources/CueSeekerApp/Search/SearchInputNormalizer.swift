import CueSeekerCore
import Foundation

enum SearchInputNormalizer {
    static let maxSearchQueryCharacterCount = 512

    static func singleLine(_ text: String) -> String {
        SearchQueryPlanner.strippingInvisibleControlCharacters(text)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
            .joined(separator: " ")
    }

    static func truncated(_ text: String, maxCharacterCount: Int) -> String {
        let limit = max(0, maxCharacterCount)
        guard let endIndex = text.index(
            text.startIndex,
            offsetBy: limit,
            limitedBy: text.endIndex
        ) else {
            return text
        }
        return String(text[..<endIndex])
    }

    static func searchQuery(_ text: String) -> String {
        truncated(singleLine(text), maxCharacterCount: maxSearchQueryCharacterCount)
    }

    static func trimmedSearchQuery(_ text: String) -> String {
        truncated(
            singleLine(text).trimmingCharacters(in: .whitespacesAndNewlines),
            maxCharacterCount: maxSearchQueryCharacterCount
        )
    }
}
