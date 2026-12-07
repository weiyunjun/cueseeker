import Foundation
import Testing
@testable import CueSeekerPlayback

@Suite
struct SRTSubtitleStyleRenderingTests {
    @Test
    func srtStyleRoundTripsThroughJSONAndMapsLegacyOpaqueBoxToBackgroundBox() throws {
        var style = SRTSubtitleStyle()
        #expect(style.size == 70)
        style.fontName = "HiraginoSans-W6"
        style.borderType = .backgroundBox
        style.verticalAlignment = .top
        style.textColor = SRTSubtitleStyle.Color(red: 0.2, green: 0.4, blue: 0.6, alpha: 0.8)

        let data = try JSONEncoder().encode(style)
        #expect(try JSONDecoder().decode(SRTSubtitleStyle.self, from: data) == style)

        let legacyType = try JSONDecoder().decode(
            SRTSubtitleStyle.BorderType.self,
            from: Data("\"opaqueBox\"".utf8)
        )
        #expect(legacyType == .backgroundBox)
    }
}
