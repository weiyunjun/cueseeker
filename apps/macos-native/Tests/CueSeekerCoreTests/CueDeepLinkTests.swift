import Testing
@testable import CueSeekerCore

@Test
func cueDeepLinkNormalizesLineBreaksAndEscapesMarkdownLabel() {
    let lineBreakText = [
        "  first  ",
        "second",
        "",
        "third",
        "fourth",
        "fifth",
        "sixth",
        "seventh  ",
    ].joined(separator: "\r\n")
        + "\rthird-cr\u{000B}third-vt\u{000C}third-ff\u{0085}third-nel"
        + "\u{2028}third-ls\u{2029}third-ps"

    #expect(
        CueDeepLink.markdownLink(cueText: lineBreakText, cueID: 42)
            == "[first second third fourth fifth sixth seventh third-cr third-vt third-ff third-nel third-ls third-ps](cueseeker://cue?id=42)"
    )
    #expect(
        CueDeepLink.markdownLink(
            cueText: "slash\\ brackets[] angle<> emphasis*_ code` strike~ entity& pipe|",
            cueID: 42
        )
            == "[slash\\\\ brackets\\[\\] angle\\<\\> emphasis\\*\\_ code\\` strike\\~ entity\\& pipe\\|](cueseeker://cue?id=42)"
    )
    #expect(
        CueDeepLink.markdownLink(
            cueText: " \t\u{00A0}\r\n\u{3000} ",
            cueID: 42
        )
            == "[Cue #42](cueseeker://cue?id=42)"
    )
    #expect(CueDeepLink.markdownLink(cueText: "cue", cueID: 0) == nil)
}

@Test
func cueDeepLinksPreserveInputOrderAndRejectPartialOutput() {
    #expect(
        CueDeepLink.markdownLinks([
            ("second\nline", 2),
            ("first", 1),
        ])
            == """
            [second line](cueseeker://cue?id=2)
            [first](cueseeker://cue?id=1)
            """
    )
    #expect(CueDeepLink.markdownLinks([]) == nil)
    #expect(
        CueDeepLink.markdownLinks([
            ("valid", 1),
            ("invalid", 0),
        ]) == nil
    )
}

@Test
func extractCueIDsHandlesFreeTextTablesCaseSlashAndDeduplicatesInFirstSeenOrder() {
    let text = """
    | # | Cue | Link |
    | --- | --- | --- |
    | 1 | [Hello](cueseeker://cue?id=42) | cueseeker://cue/?id=10 |
    "CUESEEKER://CUE?id=7","CueSeeker://Cue/?id=42"
    tsv-col1\tcueseeker://cue?id=99\tmore
    请看cueseeker://cue?id=100。这是cueseeker://cue?id=101，还有（cueseeker://cue?id=102）！
    Sentence end cueseeker://cue?id=103. Next; cueseeker://cue?id=104;
    <cueseeker://cue?id=105> [cueseeker://cue?id=106] {cueseeker://cue?id=107} 'cueseeker://cue?id=108'
    Duplicate again: cueseeker://cue?id=10 and max cueseeker://cue?id=\(Int64.max)
    Leading zeros: cueseeker://cue?id=007 and cueseeker://cue?id=00109
    Search ignored: cueseeker://search?q=hello
    """

    #expect(
        CueDeepLink.extractCueIDs(from: text)
            == [42, 10, 7, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, Int64.max, 109]
    )
}

@Test
func extractCueIDsRejectsInvalidLeadingTrailingBoundariesZeroAndOverflow() {
    let invalidSamples = [
        "",
        "   \n\t  ",
        "plain text without links",
        "cueseeker://search?q=test",
        "cueseeker://cue",
        "cueseeker://cue?id=",
        "cueseeker://cue?ID=123",
        "cueseeker://cue//?id=123",
        "cueseeker://cue/path?id=123",
        "cueseeker://user@cue?id=123",
        "cueseeker://cue:80?id=123",
        "cueseeker://cue?id=0",
        "cueseeker://cue?id=000",
        "cueseeker://cue?id=-1",
        "cueseeker://cue?id=+1",
        "cueseeker://cue?id=9223372036854775808",
        "cueseeker://cue?id=99999999999999999999999999",
        "xcueseeker://cue?id=123",
        "Acueseeker://cue?id=123",
        "9cueseeker://cue?id=123",
        "+cueseeker://cue?id=123",
        "-cueseeker://cue?id=123",
        ".cueseeker://cue?id=123",
        "cueseeker://cue?id=123abc",
        "cueseeker://cue?id=123Z",
        "cueseeker://cue?id=123_4",
        "cueseeker://cue?id=123&a=1",
        "cueseeker://cue?id=123#top",
        "cueseeker://cue?id=123?x=1",
        "cueseeker://cue?id=123=1",
        "cueseeker://cue?id=123%20",
        "cueseeker://cue?id=123/extra",
        "cueseeker://cue?id=123+1",
        "cueseeker://cue?id=123-1",
        "cueseeker://cue?id=123:45",
        "cueseeker://cue?id=123.0",
        "cueseeker://cue?id=123.45",
        "cueseeker://cue?id=123cueseeker://cue?id=456",
    ]

    for sample in invalidSamples {
        #expect(CueDeepLink.extractCueIDs(from: sample).isEmpty, "Expected empty for: \(sample)")
    }

    #expect(
        CueDeepLink.extractCueIDs(
            from: "cueseeker://cue?id=123abc cueseeker://cue?id=456 cueseeker://cue?id=789.5"
        ) == [456]
    )
}
