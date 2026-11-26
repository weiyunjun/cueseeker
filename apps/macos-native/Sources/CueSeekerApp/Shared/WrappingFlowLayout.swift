import SwiftUI

/// Wrapping row. The items keep their full width and move to another line when
/// the space is too narrow, so nothing is ever shortened. Its width is the
/// widest line, never more than it is offered.
struct WrappingFlowLayout: Layout {
    /// Where each line sits inside the width: `.leading` or `.trailing`.
    var alignment: HorizontalAlignment
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat

    struct Cache {
        var sizes: [CGSize] = []
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    }

    static func measure(
        in maxWidth: CGFloat,
        sizes: [CGSize],
        horizontalSpacing: CGFloat,
        verticalSpacing: CGFloat
    ) -> CGSize {
        let rows = rows(
            in: maxWidth,
            sizes: sizes,
            horizontalSpacing: horizontalSpacing
        )
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height }
            + verticalSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGSize {
        if cache.sizes.count != subviews.count {
            cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        }
        return Self.measure(
            in: proposal.width ?? .infinity,
            sizes: cache.sizes,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing
        )
    }

    func explicitAlignment(
        of _: HorizontalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout Cache
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: VerticalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout Cache
    ) -> CGFloat? {
        nil
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) {
        if cache.sizes.count != subviews.count {
            cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        }
        var y = bounds.minY
        for row in Self.rows(
            in: bounds.width,
            sizes: cache.sizes,
            horizontalSpacing: horizontalSpacing
        ) {
            var x = alignment == .trailing ? bounds.maxX - row.width : bounds.minX
            for index in row.indices {
                let size = cache.sizes[index]
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(size)
                )
                x += size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private static func rows(
        in maxWidth: CGFloat,
        sizes: [CGSize],
        horizontalSpacing: CGFloat
    ) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, size) in sizes.enumerated() {
            let advance = row.indices.isEmpty
                ? size.width
                : horizontalSpacing + size.width
            if !row.indices.isEmpty, row.width + advance > maxWidth {
                rows.append(row)
                row = Row()
                row.indices = [index]
                row.width = size.width
                row.height = size.height
            } else {
                row.indices.append(index)
                row.width += advance
                row.height = max(row.height, size.height)
            }
        }
        if !row.indices.isEmpty {
            rows.append(row)
        }
        return rows
    }
}
