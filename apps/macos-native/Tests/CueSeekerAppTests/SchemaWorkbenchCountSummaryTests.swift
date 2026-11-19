import CoreGraphics
import Testing
@testable import CueSeekerApp

@MainActor
@Test
func schemaWorkbenchFormatsSearchAndSelectionCounts() {
    defer { AppLocalization.apply(.english) }
    AppLocalization.apply(.english)
    #expect(schemaWorkbenchResultCountText(0) == "0 results")
    #expect(schemaWorkbenchResultCountText(1) == "1 result")
    #expect(schemaWorkbenchResultCountText(42) == "42 results")
    #expect(schemaWorkbenchResultCountText(-1) == "0 results")
    #expect(schemaWorkbenchExcerptCountText(0) == "0 cues")
    #expect(schemaWorkbenchExcerptCountText(1) == "1 cue")
    #expect(schemaWorkbenchExcerptCountText(42) == "42 cues")
    #expect(schemaWorkbenchExcerptCountText(-1) == "0 cues")

    let excerptCopyExpectations: [(AppLanguage, String, String, String)] = [
        (.english, "1 cue", "2 cues", "Search cues"),
        (.simplifiedChinese, "1 条台词", "2 条台词", "搜索台词"),
        (.traditionalChinese, "1 條台詞", "2 條台詞", "搜尋台詞"),
    ]
    for (language, expectedOne, expectedTwo, expectedPlaceholder) in excerptCopyExpectations {
        AppLocalization.apply(language)
        #expect(schemaWorkbenchExcerptCountText(1) == expectedOne)
        #expect(schemaWorkbenchExcerptCountText(2) == expectedTwo)
        #expect(L("excerpt.table.search_placeholder") == expectedPlaceholder)
        let summaryContent = excerptCoverSummarySupportingContent(
            description: "",
            cueCount: 2,
            createdAt: "2026-11-19T00:00:00Z"
        )
        if case .metadata(let primary, _, _) = summaryContent {
            #expect(primary.hasPrefix("\(expectedTwo)  "))
        } else {
            Issue.record("Expected metadata supporting content for \(language)")
        }
    }

    AppLocalization.apply(.english)
    #expect(
        schemaWorkbenchSelectedCountText(selectedRowCount: 0, selectableRowCount: 4)
            == "0 / 4 rows selected"
    )
    #expect(
        schemaWorkbenchSelectedCountText(selectedRowCount: 3, selectableRowCount: 4)
            == "3 / 4 rows selected"
    )
    #expect(
        schemaWorkbenchSelectedCountText(selectedRowCount: -1, selectableRowCount: -1)
            == "0 / 0 rows selected"
    )
}

@Test
func schemaWorkbenchSelectionModeRequiresExactResultsWithASelectableRow() {
    #expect(!schemaWorkbenchCanEnterSelectionMode(
        hasExactResultSet: false,
        selectableRowCount: 3
    ))
    #expect(!schemaWorkbenchCanEnterSelectionMode(
        hasExactResultSet: true,
        selectableRowCount: 0
    ))
    #expect(schemaWorkbenchCanEnterSelectionMode(
        hasExactResultSet: true,
        selectableRowCount: 1
    ))
}

@Test
func schemaWorkbenchApplyRowSelectionClickInterceptsWhenNotReady() {
    var selection = TableSandboxRowSelectionState()
    var isSelectionMode = false

    let didToggleRow = schemaWorkbenchApplyRowSelectionClick(
        canEnterSelectionMode: false,
        rowSelection: &selection,
        isSelectionMode: &isSelectionMode,
        rowCount: 5
    ) {
        $0.toggle(row: 1, rowCount: 5)
    }
    #expect(!didToggleRow)
    #expect(!isSelectionMode)
    #expect(selection == TableSandboxRowSelectionState())

    let didShiftSelect = schemaWorkbenchApplyRowSelectionClick(
        canEnterSelectionMode: false,
        rowSelection: &selection,
        isSelectionMode: &isSelectionMode,
        rowCount: 5
    ) {
        $0.shiftClick(row: 3, rowCount: 5)
    }
    #expect(!didShiftSelect)
    #expect(!isSelectionMode)
    #expect(selection == TableSandboxRowSelectionState())

    let didToggleAll = schemaWorkbenchApplyRowSelectionClick(
        canEnterSelectionMode: false,
        rowSelection: &selection,
        isSelectionMode: &isSelectionMode,
        rowCount: 5
    ) {
        $0.toggleAll(rowCount: 5)
    }
    #expect(!didToggleAll)
    #expect(!isSelectionMode)
    #expect(selection == TableSandboxRowSelectionState())
}

@Test
func schemaWorkbenchApplyRowSelectionClickUpdatesSelectionAndModeWhenReady() {
    var selection = TableSandboxRowSelectionState()
    var isSelectionMode = false
    let unselectable: Set<Int> = [1]

    let didClickUnavailable = schemaWorkbenchApplyRowSelectionClick(
        canEnterSelectionMode: true,
        rowSelection: &selection,
        isSelectionMode: &isSelectionMode,
        rowCount: 4
    ) {
        $0.toggle(row: 1, rowCount: 4, unselectableRows: unselectable)
    }
    #expect(didClickUnavailable)
    #expect(!isSelectionMode)
    #expect(selection.selectedCount(rowCount: 4) == 0)

    let didClickRow = schemaWorkbenchApplyRowSelectionClick(
        canEnterSelectionMode: true,
        rowSelection: &selection,
        isSelectionMode: &isSelectionMode,
        rowCount: 4
    ) {
        $0.toggle(row: 0, rowCount: 4, unselectableRows: unselectable)
    }
    #expect(didClickRow)
    #expect(isSelectionMode)
    #expect(selection.selectedRows(rowCount: 4) == [0])

    let didShiftExtend = schemaWorkbenchApplyRowSelectionClick(
        canEnterSelectionMode: true,
        rowSelection: &selection,
        isSelectionMode: &isSelectionMode,
        rowCount: 4
    ) {
        $0.shiftClick(row: 3, rowCount: 4, unselectableRows: unselectable)
    }
    #expect(didShiftExtend)
    #expect(isSelectionMode)
    #expect(selection.selectedRows(rowCount: 4) == [0, 2, 3])
    #expect(selection.headerState(rowCount: 4, unselectableRows: unselectable) == .checked)

    let didToggleAllOff = schemaWorkbenchApplyRowSelectionClick(
        canEnterSelectionMode: true,
        rowSelection: &selection,
        isSelectionMode: &isSelectionMode,
        rowCount: 4
    ) {
        $0.toggleAll(rowCount: 4, unselectableRows: unselectable)
    }
    #expect(didToggleAllOff)
    #expect(!isSelectionMode)
    #expect(selection.selectedCount(rowCount: 4) == 0)
}

@Test
func schemaWorkbenchTablesUseDocumentedColumnWeightsAndMinimums() {
    #expect(SchemaWorkbenchSearchDefaults.columns.map(\.id) == [
        "rowNumber", "cues", "display", "time",
    ])
    #expect(SchemaWorkbenchSearchDefaults.columns.map(\.width) == [
        .fixed(50),
        .weighted(weight: 6, min: 240),
        .weighted(weight: 3, min: 180),
        .weighted(weight: 2, min: 140),
    ])
    #expect(SchemaWorkbenchSearchDefaults.excerptColumns.map(\.id) == [
        "rowNumber", "cues", "display", "time", "dateAdded",
    ])
    #expect(SchemaWorkbenchSearchDefaults.excerptColumns.map(\.width) == [
        .fixed(50),
        .weighted(weight: 6, min: 240),
        .weighted(weight: 3, min: 180),
        .weighted(weight: 2, min: 140),
        .weighted(weight: 2, min: 120),
    ])
}

@Test
func schemaWorkbenchSelectionActionExportActionsExcludeExitButton() {
    let actions = SchemaWorkbenchSelectionAction.exportActions(
        exportToAnki: {},
        copyDeepLinks: {},
        copyTable: {}
    )
    #expect(actions.count == 3)
    #expect(actions.map(\.id) == ["anki", "copy-deep-links", "copy-table"])
    #expect(actions.map(\.icon) == [.export, .linkSimple, .copy])
    #expect(!actions.contains(where: { $0.id == "exit" }))
}

