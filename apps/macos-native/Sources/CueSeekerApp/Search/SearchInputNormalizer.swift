import Foundation

enum SearchInputNormalizer {
    static let maxSearchQueryCharacterCount = 512

    static func strippingInvisibleControlCharacters(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: isStrippedControlScalar) else {
            return text
        }
        return String(String.UnicodeScalarView(
            text.unicodeScalars.filter { !isStrippedControlScalar($0) }
        ))
    }

    private static func isStrippedControlScalar(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x0009, 0x000A, 0x000D: false
        case 0x0000...0x001F, 0x007F...0x009F, 0xFEFF: true
        default: false
        }
    }

    static func singleLine(_ text: String) -> String {
        strippingInvisibleControlCharacters(text)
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
