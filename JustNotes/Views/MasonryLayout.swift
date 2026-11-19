import SwiftUI

/// Staggered grid like Google Keep: each item goes into the currently shortest column,
/// so cards of different heights pack without gaps. Columns are at least `minColumnWidth` wide.
struct MasonryLayout: Layout {
    var minColumnWidth: CGFloat = 150
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let height = frames(for: subviews, in: width).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(for: subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    func columnCount(for width: CGFloat) -> Int {
        max(1, Int((width + spacing) / (minColumnWidth + spacing)))
    }

    private func frames(for subviews: Subviews, in width: CGFloat) -> [CGRect] {
        let count = columnCount(for: width)
        let columnWidth = (width - spacing * CGFloat(count - 1)) / CGFloat(count)
        var columnHeights = Array(repeating: CGFloat.zero, count: count)

        return subviews.map { subview in
            // Ties go to the leftmost column, so the newest notes fill the top row left to right.
            let column = columnHeights.indices.min { columnHeights[$0] < columnHeights[$1] } ?? 0
            let height = subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
            let frame = CGRect(
                x: CGFloat(column) * (columnWidth + spacing),
                y: columnHeights[column],
                width: columnWidth,
                height: height
            )
            columnHeights[column] += height + spacing
            return frame
        }
    }
}
