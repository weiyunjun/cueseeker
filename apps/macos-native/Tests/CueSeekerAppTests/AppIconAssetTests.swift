import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct AppIconAssetTests {
    @MainActor
    @Test
    func everyIconAssetExistsInAppResources() {
        for icon in AppIcon.allCases {
            #expect(
                Bundle.appResources.url(forResource: icon.rawValue, withExtension: "svg") != nil,
                "missing SVG asset for \(icon.rawValue)"
            )
        }

        let filled: [AppIcon] = [
            .checkCircle, .minusCircle, .bookmarkSimple, .pushPin,
            .play, .pause, .skipBack, .skipForward, .dotsThree
        ]
        for icon in filled {
            #expect(
                Bundle.appResources.url(forResource: "\(icon.rawValue)-fill", withExtension: "svg") != nil,
                "missing fill SVG asset for \(icon.rawValue)"
            )
        }

        #expect(AppIcon.allCases.contains(.pushPin))
        #expect(AppIconStore.image(.pushPin, size: PlaybackChromeMetrics.cueQueuePinIconSize, weight: .regular) != nil)
        #expect(AppIconStore.image(.pushPin, size: PlaybackChromeMetrics.cueQueuePinIconSize, weight: .fill) != nil)
        #expect(AppIcon.allCases.contains(.taskList))
        #expect(!AppIcon.allCases.map(\.rawValue).contains("tray"))
        #expect(Bundle.appResources.url(forResource: "task-list", withExtension: "svg") != nil)
        #expect(AppIconStore.image(.taskList, size: WorkbenchControlMetrics.redesignControlIconSize) != nil)
        #expect(!AppIcon.allCases.map(\.rawValue).contains("folder-open"))
        #expect(!AppIcon.allCases.map(\.rawValue).contains("folders"))
        #expect(AppIconStore.image(.folder, size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS) != nil)
        #expect(AppIconStore.image(.play, size: WorkbenchControlMetrics.redesignMenuItemSymbolFontSizeMacOS, weight: .fill) != nil)
        #expect(AppIcon.allCases.contains(.copy))
        #expect(AppIcon.allCases.contains(.clipboard))
        #expect(AppIcon.allCases.contains(.arrowUUpLeft))
        #expect(AppIcon.allCases.contains(.power))
        #expect(AppIconStore.image(.clipboard, size: WorkbenchControlMetrics.redesignControlIconSize) != nil)
        #expect(AppIconStore.image(.arrowUUpLeft, size: WorkbenchControlMetrics.redesignControlIconSize) != nil)
        #expect(AppIconStore.image(.power, size: WorkbenchControlMetrics.redesignControlIconSize) != nil)
        #expect(AppEmptyStateIcon.allCases.contains(.taskCheck))
        #expect(AppEmptyStateIcon.allCases.contains(.taskCross))
        #expect(!AppEmptyStateIcon.allCases.map(\.rawValue).contains("task-tray"))
    }
}
