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
        for expectedAboutIcon in ["envelope-simple", "arrow-square-out", "github-logo", "bilibili-logo", "x-logo", "x"] {
            #expect(rawValues.contains(expectedAboutIcon))
        }
        for retired in ["push-pin", "tray", "folders", "funnel-simple"] {
            #expect(!rawValues.contains(retired))
        }

        let aboutIconSpecs: [(icon: AppIcon, size: CGFloat, isSolidBrand: Bool)] = [
            (.envelopeSimple, WorkbenchControlMetrics.redesignControlIconSize, false),
            (.arrowSquareOut, WorkbenchControlMetrics.redesignButtonIconSize, false),
            (.githubLogo, WorkbenchControlMetrics.redesignButtonIconSize, true),
            (.bilibiliLogo, WorkbenchControlMetrics.redesignControlIconSize, true),
            (.xLogo, WorkbenchControlMetrics.redesignControlIconSize, true),
        ]
        for spec in aboutIconSpecs {
            let image = AppIconStore.image(spec.icon, size: spec.size)
            #expect(image != nil, "failed to load \(spec.icon.rawValue) at \(spec.size)pt")
            #expect(image?.isTemplate == true, "\(spec.icon.rawValue) must render as template image")
            let url = Bundle.appResources.url(forResource: spec.icon.rawValue, withExtension: "svg")
            let svg = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            #expect(svg.contains("viewBox=\"0 0 256 256\""))
            if spec.isSolidBrand {
                #expect(svg.contains("fill=\"currentColor\""))
                #expect(!svg.contains("stroke-width=\"16\""))
            } else {
                #expect(svg.contains("stroke-width=\"16\""))
            }
        }

        #expect(AppEmptyStateIcon.allCases.contains(.taskCheck))
        #expect(AppEmptyStateIcon.allCases.contains(.taskCross))
        #expect(!AppEmptyStateIcon.allCases.map(\.rawValue).contains("task-tray"))
    }
}
