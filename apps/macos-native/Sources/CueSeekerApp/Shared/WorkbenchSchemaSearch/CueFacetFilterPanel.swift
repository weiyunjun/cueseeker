import Combine
import SwiftUI
import CueSeekerCore

/// The open Filter dialog, if any. Search and the Excerpt detail each open it
/// over their own table, and the window's dialog layer presents it.
///
/// See `docs/human/requirements/20260915-UI-Filter Menu Becomes Filter
/// Dialog.md`.
final class CueFacetFilterDialogCenter: ObservableObject {
    @Published var session: CueFacetFilterDialogSession?
}

/// One opening of the Filter dialog. Checking an option changes only the
/// dialog's own selection; the table keeps the selection it had when the
/// dialog opened until Show hands it a different one.
@MainActor
final class CueFacetFilterDialogSession: ObservableObject, Identifiable {
    enum Source {
        case search
        case excerpt
    }

    let id = UUID()
    let source: Source
    /// The table's selection when the dialog opened.
    let appliedFilter: CueFacetFilter
    @Published var filter: CueFacetFilter
    private let apply: (CueFacetFilter) -> Void

    init(
        source: Source,
        filter: CueFacetFilter,
        apply: @escaping (CueFacetFilter) -> Void
    ) {
        self.source = source
        appliedFilter = filter
        self.filter = filter
        self.apply = apply
    }

    /// Show: the table takes the dialog's selection only when it differs from
    /// the one the table already has.
    func show() {
        guard filter != appliedFilter else { return }
        apply(filter)
    }
}

extension CueFacetFilterDialogSession.Source {
    func primaryActionTitle(
        totalCount: Int?,
        selectedFilterCount: Int,
        isQueryEmpty: Bool
    ) -> String {
        if self == .search, isQueryEmpty {
            let count = max(0, selectedFilterCount)
            return count == 1
                ? L("filter_dialog.apply_filters.one")
                : L("filter_dialog.apply_filters.other", count)
        }
        return totalCount.map { showTitle(totalCount: $0) }
            ?? L("facet.calculating")
    }

    func showTitle(totalCount: Int) -> String {
        switch (self, totalCount) {
        case (.search, 1):
            L("filter_dialog.show_results.one")
        case (.search, let count):
            L("filter_dialog.show_results.other", count)
        case (.excerpt, 1):
            L("filter_dialog.show_excerpts.one")
        case (.excerpt, let count):
            L("filter_dialog.show_excerpts.other", count)
        }
    }
}

struct CueFacetOption: Identifiable {
    let id: String
    let title: String
    /// Nil while the count is not known.
    let count: Int?
    let isSelected: Bool
    let toggle: () -> Void
}

struct CueFacetSection: Identifiable {
    let id: CueFacetKind
    let title: String
    let icon: AppIcon
    let options: [CueFacetOption]

    var selectedCount: Int {
        options.filter(\.isSelected).count
    }

    /// The five groups in dialog order. Each option carries its count for the
    /// dialog's selection, and toggles itself in that selection.
    static func sections(
        counts: CueFacetFilterCounts,
        availableLanguages: [SubtitleLanguageCode],
        availableFolders: [CueFacetFolderOption],
        selection: CueFacetFilter,
        update: @escaping ((inout CueFacetFilter) -> Void) -> Void
    ) -> [CueFacetSection] {
        func options<Value: Hashable>(
            _ values: [Value],
            at keyPath: WritableKeyPath<CueFacetFilter, Set<Value>>,
            id: (Value) -> String,
            title: (Value) -> String,
            count: (CueFacetDistribution, Value) -> Int?
        ) -> [CueFacetOption] {
            values.map { value in
                let isSelected = selection[keyPath: keyPath].contains(value)
                return CueFacetOption(
                    id: id(value),
                    title: title(value),
                    count: counts.isCalculating
                        ? nil
                        : counts.distribution.flatMap { count($0, value) } ?? 0,
                    isSelected: isSelected,
                    toggle: {
                        update { filter in
                            if filter[keyPath: keyPath].contains(value) {
                                filter[keyPath: keyPath].remove(value)
                            } else {
                                filter[keyPath: keyPath].insert(value)
                            }
                        }
                    }
                )
            }
        }

        return [
            CueFacetSection(
                id: .duration,
                title: L("facet.duration"),
                icon: .clock,
                options: options(
                    CueDurationFacet.allCases,
                    at: \.durations,
                    id: { $0.rawValue },
                    title: { $0.title },
                    count: { $0.durationCounts[$1] }
                )
            ),
            CueFacetSection(
                id: .characters,
                title: L("facet.character"),
                icon: .textAa,
                options: options(
                    CueCharacterFacet.allCases,
                    at: \.characters,
                    id: { $0.rawValue },
                    title: { $0.title },
                    count: { $0.characterCounts[$1] }
                )
            ),
            CueFacetSection(
                id: .languages,
                title: L("facet.language"),
                icon: .globe,
                options: options(
                    availableLanguages,
                    at: \.languages,
                    id: { $0.rawValue },
                    title: { $0.title },
                    count: { $0.languageCounts[$1] }
                )
            ),
            CueFacetSection(
                id: .watchState,
                title: L("facet.watch_status"),
                icon: .eye,
                options: options(
                    LibraryWatchState.facetCases,
                    at: \.watchStates,
                    id: { $0.rawValue },
                    title: { $0.title },
                    count: { $0.watchStateCounts[$1] }
                )
            ),
            CueFacetSection(
                id: .folder,
                title: L("facet.folder"),
                icon: .folder,
                options: availableFolders.map { folder in
                    CueFacetOption(
                        id: folder.path,
                        title: folder.title,
                        count: counts.isCalculating
                            ? nil
                            : counts.distribution.flatMap { $0.folderCounts[folder.path] } ?? 0,
                        isSelected: selection.isFolderSelected(folder.path),
                        toggle: {
                            update { filter in
                                filter.toggleFolder(folder.path, listed: availableFolders.map(\.path))
                            }
                        }
                    )
                }
            ),
        ]
    }
}

/// The Filter dialog: the five groups as rows of options, each with its
/// selected number, and Show, which hands the dialog's selection to the
/// table.
struct CueFacetFilterDialog: View {
    @ObservedObject var session: CueFacetFilterDialogSession
    let counts: CueFacetFilterCounts
    let availableLanguages: [SubtitleLanguageCode]
    let availableFolders: [CueFacetFolderOption]
    var isQueryEmpty: Bool = false
    let onClose: () -> Void

    @State private var languageRevision = 0

    var body: some View {
        let _ = languageRevision
        let sections = CueFacetSection.sections(
            counts: counts,
            availableLanguages: availableLanguages,
            availableFolders: availableFolders,
            selection: session.filter,
            update: { change in change(&session.filter) }
        )
        let selectedFilterCount = sections.reduce(0) { $0 + $1.selectedCount }

        WorkbenchDialogContainer(
            title: L("table.filter"),
            width: WorkbenchControlMetrics.redesignDialogWidthXLarge,
            spacing: WorkbenchControlMetrics.redesignSpacing4,
            layoutMode: .fixedHeight(WorkbenchControlMetrics.redesignFilterDialogHeight),
            onClose: onClose
        ) {
            VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing4) {
                ForEach(sections) { section in
                    sectionView(section)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } footer: {
            footer(selectedFilterCount: selectedFilterCount)
        }
        .onReceive(NotificationCenter.default.publisher(for: .cueSeekerAppLanguageChanged)) { _ in
            languageRevision &+= 1
        }
    }

    private func sectionView(_ section: CueFacetSection) -> some View {
        VStack(alignment: .leading, spacing: WorkbenchControlMetrics.redesignSpacing2) {
            HStack(spacing: WorkbenchControlMetrics.redesignSpacing2) {
                AppIconImage(section.icon, size: WorkbenchControlMetrics.redesignControlIconSize)
                    .foregroundStyle(WorkbenchRedesignColors.textSecondary)

                WorkbenchSelectableText(
                    section.title,
                    fontSize: WorkbenchControlMetrics.redesignFontSizeControl,
                    weight: .medium,
                    color: WorkbenchRedesignColors.textSecondary,
                    lineLimit: 1
                )
                .fixedSize(horizontal: true, vertical: false)

                if section.selectedCount > 0 {
                    TaskCountBadge(
                        count: section.selectedCount,
                        isCompact: true
                    )
                }
            }

            WrappingFlowLayout(
                alignment: .leading,
                horizontalSpacing: WorkbenchControlMetrics.redesignSpacing2,
                verticalSpacing: WorkbenchControlMetrics.redesignSpacing2
            ) {
                ForEach(section.options) { option in
                    WorkbenchFilterChip(
                        title: option.title,
                        count: option.count,
                        isSelected: option.isSelected,
                        accessibilityNodeID: "filter.chip.\(String(describing: section.id)).\(option.id)",
                        action: option.toggle
                    )
                }
            }
        }
    }

    static func isResetEnabled(
        filter: CueFacetFilter,
        availableFolders: [CueFacetFolderOption]
    ) -> Bool {
        !filter.normalizingFolders(listed: availableFolders.map(\.path)).isEmpty
    }

    static func isShowEnabled(
        source: CueFacetFilterDialogSession.Source,
        isQueryEmpty: Bool,
        counts: CueFacetFilterCounts
    ) -> Bool {
        !(source == .search && isQueryEmpty) ? counts.totalCount != nil : true
    }

    private func footer(selectedFilterCount: Int) -> some View {
        let isResetDisabled = !Self.isResetEnabled(
            filter: session.filter,
            availableFolders: availableFolders
        )
        let showsCalculatingPrimaryAction = !Self.isShowEnabled(
            source: session.source,
            isQueryEmpty: isQueryEmpty,
            counts: counts
        )

        return HStack(spacing: WorkbenchControlMetrics.redesignSpacing4) {
            // Reset clears the dialog's selection only; the table waits for
            // Show like any other change.
            WorkbenchButton(
                title: L("common.reset"),
                accessibilityNodeID: "filter.reset",
                action: { session.filter = CueFacetFilter() }
            )
            // A Folder selection that leaves out every listed folder is no
            // selection, even before the dialog rewrites it.
            .disabled(isResetDisabled)
            .workbenchTooltip(
                scenarioID: "disabled.filter.reset",
                isActive: isResetDisabled,
                label: L("tooltip.disabled.filter.reset")
            )

            Spacer(minLength: 0)

            WorkbenchButton(
                title: L("common.cancel"),
                accessibilityNodeID: "filter.cancel",
                action: onClose
            )
            .keyboardShortcut(.cancelAction)

            // Show waits for the total when a query is active: until it is
            // known the button says it is calculating, and a selection is
            // handed to the table only once it is.
            WorkbenchPrimaryButton(
                title: session.source.primaryActionTitle(
                    totalCount: counts.totalCount,
                    selectedFilterCount: selectedFilterCount,
                    isQueryEmpty: isQueryEmpty
                ),
                showsSpinner: showsCalculatingPrimaryAction,
                accessibilityNodeID: "filter.show",
                action: {
                    session.show()
                    onClose()
                }
            )
            .disabled(showsCalculatingPrimaryAction)
        }
    }
}

/// The Filter dialog over Search. It follows only what it shows of the
/// search, so it redraws when a count, the total or the calculating state
/// changes, not on every row the search adds.
struct SearchFacetFilterDialog: View {
    @ObservedObject var session: CueFacetFilterDialogSession
    let search: SearchStore
    let onClose: () -> Void

    @State private var searchState: SearchFacetDialogSearchState

    init(
        session: CueFacetFilterDialogSession,
        search: SearchStore,
        onClose: @escaping () -> Void
    ) {
        self.session = session
        self.search = search
        self.onClose = onClose
        _searchState = State(initialValue: SearchFacetDialogSearchState(search))
    }

    var body: some View {
        CueFacetFilterDialog(
            session: session,
            counts: searchState.counts(for: session.filter),
            availableLanguages: searchState.availableLanguages,
            availableFolders: searchState.availableFolders,
            isQueryEmpty: searchState.isQueryEmpty,
            onClose: onClose
        )
        .onReceive(search.objectWillChange.receive(on: DispatchQueue.main)) { _ in
            let next = SearchFacetDialogSearchState(search)
            if next != searchState {
                searchState = next
            }
        }
    }
}

/// The Filter dialog over an Excerpt list. The list is in memory, so every
/// selection is answered at once. It lists the same languages and folders as
/// Search: the library's, not only the list's.
struct ExcerptFacetFilterDialog: View {
    @ObservedObject var session: CueFacetFilterDialogSession
    @ObservedObject var excerptStore: ExcerptStore
    let searchStore: SearchStore
    let appState: AppCoordinator
    let onClose: () -> Void
    @State private var emptySearchDistribution: CueFacetDistribution?

    init(
        session: CueFacetFilterDialogSession,
        excerptStore: ExcerptStore,
        searchStore: SearchStore,
        appState: AppCoordinator,
        onClose: @escaping () -> Void
    ) {
        self.session = session
        self.excerptStore = excerptStore
        self.searchStore = searchStore
        self.appState = appState
        self.onClose = onClose
        _emptySearchDistribution = State(initialValue: searchStore.emptySearchFacetDistribution)
    }

    var body: some View {
        let resolved = ExcerptFacetDialogState.resolve(
            for: session.filter,
            excerptStore: excerptStore,
            emptySearchDistribution: emptySearchDistribution,
            distributionForFilter: { searchText, filter in
                appState.residentExcerptTableProjection(
                    searchText: searchText,
                    facetFilter: filter
                ).distribution
            }
        )
        CueFacetFilterDialog(
            session: session,
            counts: resolved.counts,
            availableLanguages: resolved.availableLanguages,
            availableFolders: resolved.availableFolders,
            onClose: onClose
        )
        .onReceive(searchStore.$emptySearchFacetDistribution) { distribution in
            if emptySearchDistribution != distribution {
                emptySearchDistribution = distribution
            }
        }
    }
}

private extension CueDurationFacet {
    var title: String {
        switch self {
        case .underOneSecond:
            return L("facet.duration.under_1s")
        case .oneToUnderThreeSeconds:
            return L("facet.duration.1_to_3s")
        case .threeToUnderFiveSeconds:
            return L("facet.duration.3_to_5s")
        case .fiveSecondsOrMore:
            return L("facet.duration.5s_and_up")
        }
    }
}

private extension CueCharacterFacet {
    var title: String {
        switch self {
        case .oneToTen:
            return "1–10"
        case .elevenToTwenty:
            return "11–20"
        case .twentyOneToThirty:
            return "21–30"
        case .thirtyOneOrMore:
            return "31+"
        }
    }
}

private extension SubtitleLanguageCode {
    var title: String {
        switch self {
        case .english:
            return L("facet.language.english")
        case .japanese:
            return L("facet.language.japanese")
        case .chinese:
            return L("facet.language.chinese")
        case .simplifiedChinese:
            return L("facet.language.simplified_chinese")
        case .traditionalChinese:
            return L("facet.language.traditional_chinese")
        case .unknown:
            return L("facet.language.unknown")
        }
    }
}

private extension LibraryWatchState {
    var title: String {
        switch self {
        case .finished:
            return L("facet.watch_status.finished")
        case .watching:
            return L("facet.watch_status.watching")
        case .unwatched:
            return L("facet.watch_status.unwatched")
        }
    }
}
