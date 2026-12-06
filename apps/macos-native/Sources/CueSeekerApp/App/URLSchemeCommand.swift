import Foundation

enum URLSchemeCommand: Equatable, Sendable {
    case search(keyword: String)
    case cue(id: Int64)

    init?(urlString: String) {
        if let keyword = Self.parseSearchKeyword(from: urlString) {
            self = .search(keyword: keyword)
            return
        }

        guard Self.hasValidPercentEncoding(urlString),
              let components = URLComponents(string: urlString),
              components.scheme?.lowercased() == "cueseeker",
              components.host?.lowercased() == "cue",
              components.user == nil,
              components.password == nil,
              components.port == nil,
              components.fragment == nil,
              components.percentEncodedPath.isEmpty || components.percentEncodedPath == "/",
              let queryItems = components.queryItems,
              queryItems.count == 1,
              queryItems[0].name == "id",
              let value = queryItems[0].value,
              !value.isEmpty,
              value.unicodeScalars.allSatisfy({ (48...57).contains($0.value) }),
              let cueID = Int64(value),
              cueID > 0
        else {
            return nil
        }
        self = .cue(id: cueID)
    }

    private static func parseSearchKeyword(from urlString: String) -> String? {
        let schemePrefix = "cueseeker://"
        guard urlString.count > schemePrefix.count,
              urlString.prefix(schemePrefix.count).lowercased() == schemePrefix
        else { return nil }
        let remainder = urlString.dropFirst(schemePrefix.count)
        guard let questionIndex = remainder.firstIndex(of: "?") else { return nil }
        let authorityAndPath = remainder[..<questionIndex].lowercased()
        guard authorityAndPath == "search" || authorityAndPath == "search/" else { return nil }
        let rawQuery = remainder[remainder.index(after: questionIndex)...]
        guard rawQuery.hasPrefix("q=") else { return nil }
        let keyword = SearchInputNormalizer.trimmedSearchQuery(
            decodeLenientUTF8PercentEncoding(String(rawQuery.dropFirst(2)))
        )
        return keyword.isEmpty ? nil : keyword
    }

    static func decodeLenientUTF8PercentEncoding(_ raw: String) -> String {
        let bytes = Array(raw.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            guard bytes[i] == 0x25, i + 2 < bytes.count,
                  let hi = bytes[i + 1].asciiHexValue, let lo = bytes[i + 2].asciiHexValue
            else {
                output.append(bytes[i])
                i += 1
                continue
            }
            let runStart = i
            var decodedRun: [UInt8] = [(hi << 4) | lo]
            i += 3
            while i + 2 < bytes.count, bytes[i] == 0x25,
                  let nextHi = bytes[i + 1].asciiHexValue, let nextLo = bytes[i + 2].asciiHexValue
            {
                decodedRun.append((nextHi << 4) | nextLo)
                i += 3
            }
            var k = 0
            while k < decodedRun.count {
                var decoder = UTF8()
                var iterator = decodedRun[k...].makeIterator()
                if case .scalarValue(let scalar) = decoder.decode(&iterator) {
                    output.append(contentsOf: scalar.utf8)
                    k += scalar.utf8.count
                } else {
                    let start = runStart + k * 3
                    output.append(contentsOf: bytes[start..<(start + 3)])
                    k += 1
                }
            }
        }
        return String(decoding: output, as: UTF8.self)
    }

    private static func hasValidPercentEncoding(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        var index = 0
        while index < bytes.count {
            guard bytes[index] == 0x25 else {
                index += 1
                continue
            }
            guard index + 2 < bytes.count,
                  bytes[index + 1].asciiHexValue != nil,
                  bytes[index + 2].asciiHexValue != nil
            else {
                return false
            }
            index += 3
        }
        return true
    }
}

private extension UInt8 {
    var asciiHexValue: UInt8? {
        switch self {
        case 0x30...0x39: self - 0x30
        case 0x41...0x46: self - 0x41 + 10
        case 0x61...0x66: self - 0x61 + 10
        default: nil
        }
    }
}
