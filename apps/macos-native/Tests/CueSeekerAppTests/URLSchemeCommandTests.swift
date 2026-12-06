import Testing
@testable import CueSeekerApp

@Test
func urlSchemeCommandParsesEncodedSearchKeywordAndStripsControlCharacters() {
    #expect(
        URLSchemeCommand(urlString: "cueseeker://search?q=%E5%A4%A7%E4%B8%88%E5%A4%AB")
            == .search(keyword: "大丈夫")
    )
    #expect(
        URLSchemeCommand(urlString: "cueseeker://search?q=%E5%A4%A7%E4%B8%88%E5%A4%AB%00")
            == .search(keyword: "大丈夫")
    )
    #expect(
        URLSchemeCommand(urlString: "cueseeker://search?q=%EF%BB%BF%07hello%1Bworld%7F")
            == .search(keyword: "helloworld")
    )
}

@Test
func urlSchemeCommandTrimsKeywordAndAcceptsCaseInsensitiveRoute() {
    #expect(
        URLSchemeCommand(urlString: "CUESEEKER://SEARCH/?q=%20hello%20")
            == .search(keyword: "hello")
    )
}

@Test
func urlSchemeCommandPreservesUnencodedSpecialCharsAndInvalidUTF8PercentSequences() {
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=A&B") == .search(keyword: "A&B"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=R&B") == .search(keyword: "R&B"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=one&q=two") == .search(keyword: "one&q=two"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=C#") == .search(keyword: "C#"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=#1") == .search(keyword: "#1"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=hello#fragment") == .search(keyword: "hello#fragment"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=100%be") == .search(keyword: "100%be"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=100%") == .search(keyword: "100%"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=50% off") == .search(keyword: "50% off"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=C++") == .search(keyword: "C++"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=%ZZ") == .search(keyword: "%ZZ"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=%be%E5%A4%A7") == .search(keyword: "%be大"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=%E5%A4%E5%A4%A7") == .search(keyword: "%E5%A4大"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=%ED%A0%80") == .search(keyword: "%ED%A0%80"))
    #expect(URLSchemeCommand(urlString: "cueseeker://search?q=%C0%AF") == .search(keyword: "%C0%AF"))
    #expect(
        URLSchemeCommand(urlString: "cueseeker://search?q=\"quoted\" [bracket] | pipe")
            == .search(keyword: "\"quoted\" [bracket] | pipe")
    )
}

@Test
func urlSchemeCommandParsesPositiveCueID() {
    #expect(
        URLSchemeCommand(urlString: "cueseeker://cue?id=123456")
            == .cue(id: 123_456)
    )
    #expect(
        URLSchemeCommand(urlString: "CUESEEKER://CUE/?id=%31")
            == .cue(id: 1)
    )
}

@Test(arguments: [
    "https://search?q=hello",
    "cueseeker://iwsjfisajfisdaj",
    "cueseeker://play?q=hello",
    "cueseeker://search",
    "cueseeker://search?x=hello",
    "cueseeker://search?Q=hello",
    "cueseeker://search?q=",
    "cueseeker://search?q=%00",
    "cueseeker://search?q=%EF%BB%BF",
    "cueseeker://search?q=%07%1B",
    "cueseeker://search?q=%20%0A",
    "cueseeker://user@search?q=hello",
    "cueseeker://search:42?q=hello",
    "cueseeker://search/path?q=hello",
    "cueseeker://cue",
    "cueseeker://cue?id=",
    "cueseeker://cue?id=0",
    "cueseeker://cue?id=-1",
    "cueseeker://cue?id=+1",
    "cueseeker://cue?id=%201",
    "cueseeker://cue?id=1.0",
    "cueseeker://cue?id=9223372036854775808",
    "cueseeker://cue?id=1&id=2",
    "cueseeker://cue?id=1&scope=all",
    "cueseeker://cue/path?id=1",
    "cueseeker://cue?id=1#fragment"
])
func urlSchemeCommandRejectsInvalidInput(_ urlString: String) {
    #expect(URLSchemeCommand(urlString: urlString) == nil)
}
