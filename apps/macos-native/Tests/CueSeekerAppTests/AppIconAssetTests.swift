import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct AppIconAssetTests {
    @MainActor
    @Test
    func everyIconAssetExistsInAppResources() {
        for icon in AppIcon.allCases where icon != .finder {
            #expect(
                Bundle.appResources.url(forResource: icon.rawValue, withExtension: "svg") != nil,
                "missing SVG asset for \(icon.rawValue)"
            )
            #expect(
                AppIconStore.image(icon, size: WorkbenchControlMetrics.redesignControlIconSize) != nil,
                "failed to load regular image for \(icon.rawValue)"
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
            #expect(
                AppIconStore.image(icon, size: WorkbenchControlMetrics.redesignControlIconSize, weight: .fill) != nil,
                "failed to load fill image for \(icon.rawValue)"
            )
        }

        #expect(Bundle.appResources.url(forResource: "finder", withExtension: "svg") == nil)
        let finderIcon = AppIconStore.image(
            .finder,
            size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS
        )
        #expect(finderIcon != nil)
        #expect(finderIcon?.isTemplate == false)

        let rawValues = Set(AppIcon.allCases.map(\.rawValue))
        #expect(rawValues.contains("folder-open"))
        for retired in ["push-pin", "tray", "folders", "funnel-simple"] {
            #expect(!rawValues.contains(retired))
        }

        #expect(AppEmptyStateIcon.allCases.contains(.taskCheck))
        #expect(AppEmptyStateIcon.allCases.contains(.taskCross))
        #expect(!AppEmptyStateIcon.allCases.map(\.rawValue).contains("task-tray"))
    }
}
