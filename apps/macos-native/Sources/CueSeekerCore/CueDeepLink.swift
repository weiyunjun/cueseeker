import Foundation

public enum CueDeepLink {
    private static let markdownLinkEscapedCharacters: Set<Character> = [
        "\\", "[", "]", "<", ">", "*", "_", "`", "~", "&", "|",
    ]

    public static func markdownLink(cueText: String, cueID: Int64) -> String? {
        guard cueID > 0 else {
            return nil
        }

        let normalizedCueText = cueText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let label = normalizedCueText.isEmpty
            ? "Cue #\(cueID)"
            : normalizedCueText
        var escapedLabel = ""
        escapedLabel.reserveCapacity(label.count)
        for character in label {
            if markdownLinkEscapedCharacters.contains(character) {
                escapedLabel.append("\\")
            }
            escapedLabel.append(character)
        }
        return "[\(escapedLabel)](cueseeker://cue?id=\(cueID))"
    }

    public static func markdownLinks(
        _ cues: [(cueText: String, cueID: Int64)]
    ) -> String? {
        guard !cues.isEmpty else {
            return nil
        }
        var links: [String] = []
        links.reserveCapacity(cues.count)
        for cue in cues {
            guard let link = markdownLink(
                cueText: cue.cueText,
                cueID: cue.cueID
            ) else {
                return nil
            }
            links.append(link)
        }
        return links.joined(separator: "\n")
    }

    public static func extractCueIDs(from text: String) -> [Int64] {
        guard !text.isEmpty else {
            return []
        }
        if let extracted = text.utf8.withContiguousStorageIfAvailable(extractCueIDs(from:)) {
            return extracted
        }
        let bytes = Array(text.utf8)
        return bytes.withUnsafeBufferPointer(extractCueIDs(from:))
    }

    private static func extractCueIDs(from buffer: UnsafeBufferPointer<UInt8>) -> [Int64] {
        let count = buffer.count
        guard count >= 20 else { // minimum: "cueseeker://cue?id=1" (20 bytes)
            return []
        }

        var cueIDs: [Int64] = []
        var seen = Set<Int64>()
        var i = 9
        let maxAnchorIndex = count - 11 // need "://cue?id=1" (11 bytes) starting at i

        while i <= maxAnchorIndex {
            guard buffer[i] == 0x3A, buffer[i + 1] == 0x2F, buffer[i + 2] == 0x2F else {
                i += 1
                continue
            }

            let schemeStart = i - 9
            guard (schemeStart == 0 || !isSchemeContinuationByte(buffer[schemeStart - 1])),
                  matchesCueSeekerScheme(buffer, at: schemeStart)
            else {
                i += 3
                continue
            }

            var cursor = i + 3
            guard cursor + 8 <= count,
                  (buffer[cursor] | 0x20) == 0x63,     // c
                  (buffer[cursor + 1] | 0x20) == 0x75, // u
                  (buffer[cursor + 2] | 0x20) == 0x65  // e
            else {
                i += 3
                continue
            }
            cursor += 3
            if cursor < count && buffer[cursor] == 0x2F { cursor += 1 }

            guard cursor + 4 < count,
                  buffer[cursor] == 0x3F,     // ?
                  buffer[cursor + 1] == 0x69, // i
                  buffer[cursor + 2] == 0x64, // d
                  buffer[cursor + 3] == 0x3D  // =
            else {
                i = cursor
                continue
            }
            cursor += 4

            let digitStart = cursor
            var value: Int64 = 0
            var overflowed = false
            while cursor < count {
                let byte = buffer[cursor]
                guard byte >= 0x30 && byte <= 0x39 else { break }
                if !overflowed {
                    let (multiplied, mulOverflow) = value.multipliedReportingOverflow(by: 10)
                    let (sum, addOverflow) = multiplied.addingReportingOverflow(Int64(byte - 0x30))
                    if mulOverflow || addOverflow {
                        overflowed = true
                    } else {
                        value = sum
                    }
                }
                cursor += 1
            }

            if cursor > digitStart, !overflowed, value > 0,
               cursor == count || !isInvalidTrailingByte(buffer[cursor], nextByte: cursor + 1 < count ? buffer[cursor + 1] : nil),
               seen.insert(value).inserted
            {
                cueIDs.append(value)
            }
            i = cursor
        }

        return cueIDs
    }

    private static func matchesCueSeekerScheme(_ b: UnsafeBufferPointer<UInt8>, at s: Int) -> Bool {
        (b[s] | 0x20) == 0x63 && (b[s + 1] | 0x20) == 0x75 && (b[s + 2] | 0x20) == 0x65
            && (b[s + 3] | 0x20) == 0x73 && (b[s + 4] | 0x20) == 0x65 && (b[s + 5] | 0x20) == 0x65
            && (b[s + 6] | 0x20) == 0x6B && (b[s + 7] | 0x20) == 0x65 && (b[s + 8] | 0x20) == 0x72
    }

    private static func isSchemeContinuationByte(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A)
            || (byte >= 0x30 && byte <= 0x39)
            || byte == 0x2B || byte == 0x2D || byte == 0x2E // + - .
    }

    private static func isInvalidTrailingByte(_ byte: UInt8, nextByte: UInt8?) -> Bool {
        if (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) {
            return true
        }
        switch byte {
        case 0x5F, 0x26, 0x23, 0x3F, 0x3D, 0x25, 0x2F, 0x2B, 0x2D, 0x3A:
            return true
        case 0x2E:
            return nextByte.map { $0 >= 0x30 && $0 <= 0x39 } ?? false
        default:
            return false
        }
    }
}
