import CoreGraphics
import Testing
@testable import CueSeekerApp

@Suite
struct SubtitleTableVirtualRowTests {
    @Test
    func subtitleTableColumnLayoutUsesDocumentedMinimumWidths() {
        let searchMinimumWidth = SubtitleTableColumnLayout.minimumContentWidth(
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth
        )
        let excerptMinimumWidth = SubtitleTableColumnLayout.minimumContentWidth(
            showsDateAddedColumn: true,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth
        )
        let allOptionalColumnsMinimumWidth = SubtitleTableColumnLayout.minimumContentWidth(
            showsDateAddedColumn: true,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: true,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth
        )

        #expect(searchMinimumWidth == 690)
        #expect(excerptMinimumWidth == 810)
        #expect(allOptionalColumnsMinimumWidth == 930)
    }

    @Test
    func subtitleTableColumnLayoutRedistributesWidthAfterMinimumConstraints() {
        let layout = SubtitleTableColumnLayout.resolve(
            contentWidth: 816,
            height: 64,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["cues", "display", "time"]
        )

        #expect(layout.indexRect.width == 50)
        #expect(layout.nameRect.width == 182)
        #expect(layout.cuesRect.width == 364)
        #expect(layout.timeRect?.width == 220)
        #expect(layout.cuesRect.minX == layout.indexRect.maxX)
        #expect(layout.nameRect.minX == layout.cuesRect.maxX)
        #expect(layout.timeRect?.minX == layout.nameRect.maxX)
        #expect(layout.contentWidth == 816)
    }

    @Test
    func subtitleTableColumnLayoutExpandsNarrowDocumentsToAllVisibleMinimums() {
        let layout = SubtitleTableColumnLayout.resolve(
            contentWidth: 320,
            height: 64,
            showsDateAddedColumn: true,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["display", "cues", "time", "dateAdded"]
        )

        #expect(layout.indexRect.width == 50)
        #expect(layout.nameRect.width == 180)
        #expect(layout.cuesRect.width == 240)
        #expect(layout.timeRect?.width == 220)
        #expect(layout.dateAddedRect?.width == 120)
        #expect(layout.contentWidth == 810)
    }

    @Test
    func subtitleTableColumnLayoutExcludesHiddenColumnsFromWeightedAllocation() {
        let layout = SubtitleTableColumnLayout.resolve(
            contentWidth: 500,
            height: 64,
            showsDisplayTitleColumn: true,
            showsTimeColumn: false,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["display", "cues", "time"]
        )

        #expect(layout.nameRect.width == 180)
        #expect(layout.cuesRect.width == 270)
        #expect(layout.timeRect == nil)
        #expect(layout.contentWidth == 500)
    }

    @Test
    func subtitleTableColumnLayoutUsesUnconstrainedWeightsInWideDocuments() {
        let layout = SubtitleTableColumnLayout.resolve(
            contentWidth: 1_350,
            height: 64,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["display", "cues", "time"]
        )
        let timeWidth = layout.timeRect?.width ?? 0

        #expect(layout.nameRect.width == 355)
        #expect(layout.cuesRect.width == 709)
        #expect(timeWidth == 236)
        #expect(layout.indexRect.width + layout.nameRect.width + layout.cuesRect.width + timeWidth == 1_350)
    }

    @Test
    func subtitleTableColumnLayoutSnapsFractionalWidthsToWholePoints() {
        let integerLayout = SubtitleTableColumnLayout.resolve(
            contentWidth: 1_350,
            height: 64,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["display", "cues", "time"]
        )
        let fractionalLayout = SubtitleTableColumnLayout.resolve(
            contentWidth: 1_350.4,
            height: 64,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: false,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["display", "cues", "time"]
        )

        #expect(fractionalLayout.nameRect.width == fractionalLayout.nameRect.width.rounded())
        #expect(fractionalLayout.cuesRect.width == fractionalLayout.cuesRect.width.rounded())
        #expect(fractionalLayout.timeRect?.width == fractionalLayout.timeRect?.width.rounded())
        #expect(fractionalLayout.rowMeasurementLayoutKey == integerLayout.rowMeasurementLayoutKey)
    }

    @Test
    func subtitleTableColumnLayoutMeasurementKeyIncludesEveryVisibleColumnWidth() {
        let oldLayout = SubtitleTableColumnLayout.resolve(
            contentWidth: 1_700,
            height: 64,
            showsDateAddedColumn: true,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: true,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["display", "cues", "language", "time", "dateAdded"]
        )
        let newLayout = SubtitleTableColumnLayout.resolve(
            contentWidth: 1_850,
            height: 64,
            showsDateAddedColumn: true,
            showsDisplayTitleColumn: true,
            showsTimeColumn: true,
            showsLanguageColumn: true,
            cuesMinimumWidth: SubtitleTableMetrics.cuesColumnMinimumWidth,
            columnOrder: ["display", "cues", "language", "time", "dateAdded"]
        )

        #expect(oldLayout.rowMeasurementLayoutKey.columnWidths == [
            "selection": 5_000,
            "dateAdded": 22_000,
            "display": 33_000,
            "time": 22_000,
            "cues": 66_000,
            "language": 22_000,
        ])
        #expect(newLayout.rowMeasurementLayoutKey != oldLayout.rowMeasurementLayoutKey)
        #expect(newLayout.nameRect.width > oldLayout.nameRect.width)
        #expect((newLayout.timeRect?.width ?? 0) > (oldLayout.timeRect?.width ?? 0))
        #expect((newLayout.dateAddedRect?.width ?? 0) > (oldLayout.dateAddedRect?.width ?? 0))
        #expect((newLayout.languageRect?.width ?? 0) > (oldLayout.languageRect?.width ?? 0))
        #expect(newLayout.languageRect?.minX == newLayout.cuesRect.maxX)
        #expect(newLayout.timeRect?.minX == newLayout.languageRect?.maxX)
        #expect(newLayout.cuesRect.width > oldLayout.cuesRect.width)
    }
}
