import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct AppIconAssetTests {
    @Test
    func everyIconAssetExistsInAppResources() {
        for icon in AppIcon.allCases {
            #expect(
                Bundle.appResources.url(forResource: icon.rawValue, withExtension: "svg") != nil,
                "missing SVG asset for \(icon.rawValue)"
            )
        }

        let filled: [AppIcon] = [
            .checkCircle, .minusCircle, .bookmarkSimple,
            .play, .pause, .skipBack, .skipForward, .dotsThree
        ]
        for icon in filled {
            #expect(
                Bundle.appResources.url(forResource: "\(icon.rawValue)-fill", withExtension: "svg") != nil,
                "missing fill SVG asset for \(icon.rawValue)"
            )
        }
    }
}
