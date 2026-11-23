import SwiftUI

struct ExcerptListCoverView<Overlay: View>: View {
    let coverPath: String?
    var imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    private let overlay: Overlay

    init(
        coverPath: String?,
        imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top
    ) where Overlay == EmptyView {
        self.coverPath = coverPath
        self.imageVerticalAlignment = imageVerticalAlignment
        self.overlay = EmptyView()
    }

    init(
        coverPath: String?,
        imageVerticalAlignment: LibraryCoverImageFillLayout.VerticalAlignment = .top,
        @ViewBuilder overlay: () -> Overlay
    ) {
        self.coverPath = coverPath
        self.imageVerticalAlignment = imageVerticalAlignment
        self.overlay = overlay()
    }

    var body: some View {
        LibraryCachedCoverImage(
            coverPath: coverPath,
            coverRevision: coverPath,
            imageVerticalAlignment: imageVerticalAlignment,
            placeholderIcon: .excerpt
        ) {
            overlay
        }
    }
}
