import Foundation

/// The language of every cue line is settled when its file is indexed and
/// stored in `subtitle_cue_line_languages`; Search, cue content and the facet
/// counts all read that table and nothing derives a language at query time.
/// A line whose language cannot be settled is stored as `unknown`.
enum CueLineLanguages {
    struct Detections {
        let fileLanguages: Set<SubtitleLanguageCode>?
        let styleLanguagesByName: [String: Set<SubtitleLanguageCode>]

        var hasAnyDetection: Bool {
            fileLanguages != nil || !styleLanguagesByName.isEmpty
        }

        static let none = Detections(fileLanguages: nil, styleLanguagesByName: [:])
    }

    /// The detections a file's language analysis publishes: only detections
    /// that name at least one language count, which is also what the stored
    /// detection codes preserve.
    static func detections(from analysis: SubtitleLanguageAnalysis?) -> Detections {
        guard let analysis else {
            return .none
        }
        let fileLanguages = analysis.fileDetection.map(\.languages)
            .flatMap { $0.isEmpty ? nil : $0 }
        var styleLanguagesByName: [String: Set<SubtitleLanguageCode>] = [:]
        for (styleName, detection) in analysis.styleDetections where !detection.languages.isEmpty {
            styleLanguagesByName[styleName] = detection.languages
        }
        return Detections(fileLanguages: fileLanguages, styleLanguagesByName: styleLanguagesByName)
    }

    /// The single language rule: a detected file or style language when the
    /// file has detections, otherwise a fresh recognition for a multi-line ASS
    /// group, otherwise the cue group's languages, otherwise `unknown`.
    static func resolve(
        sourceFormat: SubtitleFormat,
        sourceStyle: String?,
        content: String,
        fileFormat: SubtitleFormat,
        groupLineCount: Int,
        detections: Detections,
        cueGroupLanguages: Set<SubtitleLanguageCode>
    ) -> Set<SubtitleLanguageCode> {
        let languages = unresolved(
            sourceFormat: sourceFormat,
            sourceStyle: sourceStyle,
            content: content,
            fileFormat: fileFormat,
            groupLineCount: groupLineCount,
            detections: detections,
            cueGroupLanguages: cueGroupLanguages
        )
        return languages.isEmpty ? [.unknown] : languages
    }

    private static func unresolved(
        sourceFormat: SubtitleFormat,
        sourceStyle: String?,
        content: String,
        fileFormat: SubtitleFormat,
        groupLineCount: Int,
        detections: Detections,
        cueGroupLanguages: Set<SubtitleLanguageCode>
    ) -> Set<SubtitleLanguageCode> {
        if detections.hasAnyDetection {
            switch sourceFormat {
            case .srt, .vtt:
                return detections.fileLanguages ?? [.unknown]
            case .ass, .ssa:
                guard let styleName = SubtitleLanguageAnalyzer.canonicalASSStyleName(sourceStyle) else {
                    return SubtitleLanguageAnalyzer.languageSegments(from: content).isEmpty ? [] : [.unknown]
                }
                return detections.styleLanguagesByName[styleName] ?? [.unknown]
            }
        }
        if fileFormat.usesASSSemantics, groupLineCount > 1 {
            return SubtitleLanguageRecognizer(minimumEffectiveCharacterCount: 4)
                .detectLanguages(in: SubtitleLanguageAnalyzer.languageSegments(from: content))
                .languages
        }
        return cueGroupLanguages
    }

    private static let decodedLanguageMasks: [Set<SubtitleLanguageCode>] = (0..<64).map { mask in
        var set: Set<SubtitleLanguageCode> = []
        if (mask & 1) != 0 { set.insert(.english) }
        if (mask & 2) != 0 { set.insert(.japanese) }
        if (mask & 4) != 0 { set.insert(.chinese) }
        if (mask & 8) != 0 { set.insert(.simplifiedChinese) }
        if (mask & 16) != 0 { set.insert(.traditionalChinese) }
        if (mask & 32) != 0 { set.insert(.unknown) }
        return set.isEmpty ? [.unknown] : set
    }

    static func mask(for languages: Set<SubtitleLanguageCode>) -> Int {
        var mask = 0
        for language in languages {
            switch language {
            case .english: mask |= 1
            case .japanese: mask |= 2
            case .chinese: mask |= 4
            case .simplifiedChinese: mask |= 8
            case .traditionalChinese: mask |= 16
            case .unknown: mask |= 32
            }
        }
        return mask == 0 ? 32 : mask
    }

    static func languages(forMask mask: Int) -> Set<SubtitleLanguageCode> {
        let index = mask & 0x3F
        return index > 0 ? decodedLanguageMasks[index] : [.unknown]
    }

    static func insert(
        on database: SQLiteDatabase,
        cueID: Int64,
        languages: Set<SubtitleLanguageCode>
    ) throws {
        let statement = try database.prepare(
            """
            INSERT INTO subtitle_cue_line_languages(cue_id, language_code)
            VALUES (?, ?);
            """
        )
        for language in languages.sorted(by: { $0.rawValue < $1.rawValue }) {
            try statement.reset()
            try statement.clearBindings()
            try statement.bind(cueID, at: 1)
            try statement.bind(language.rawValue, at: 2)
            try statement.run()
        }
    }

    static func languages(
        forCueIDs cueIDs: [Int64],
        on database: SQLiteDatabase
    ) throws -> [Int64: Set<SubtitleLanguageCode>] {
        guard !cueIDs.isEmpty else {
            return [:]
        }
        let placeholders = cueIDs.map { _ in "?" }.joined(separator: ", ")
        let statement = try database.prepare(
            """
            SELECT cue_id, language_code
            FROM subtitle_cue_line_languages
            WHERE cue_id IN (\(placeholders));
            """
        )
        for (offset, cueID) in cueIDs.enumerated() {
            try statement.bind(cueID, at: Int32(offset + 1))
        }
        var languagesByCueID: [Int64: Set<SubtitleLanguageCode>] = [:]
        while try statement.step() {
            guard let language = SubtitleLanguageCode(rawValue: statement.stringColumn(1)) else {
                continue
            }
            languagesByCueID[statement.int64Column(0), default: []].insert(language)
        }
        return languagesByCueID
    }
}
