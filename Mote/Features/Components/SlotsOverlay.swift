import SwiftUI

/// Lays the person's canvas components out in the fixed slots around the orb.
///
/// The slots form a frame: a top row and a bottom row, each made of a leading
/// corner, a center that takes the space between, and a trailing corner; and
/// two side columns at mid-height. Rows are real rows, so a wide text field in
/// the bottom center makes room for a button in the bottom corner instead of
/// sitting underneath it.
///
/// Sits inside the safe area, so the bottom row rises with the keyboard.
struct SlotsOverlay: View {
    @Environment(CanvasStore.self) private var store
    @Environment(\.foldDivision) private var fold

    private static let spacing: CGFloat = 12
    private static let edge: CGFloat = 16

    var body: some View {
        // GlassEffectContainer lets neighbouring glass controls blend correctly.
        GlassEffectContainer(spacing: Self.spacing) {
            VStack(spacing: 0) {
                row(.topLeading, .top, .topTrailing, alignment: .top)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    column(.leading, alignment: .leading)
                    Spacer(minLength: 0)
                    column(.trailing, alignment: .trailing)
                }
                Spacer(minLength: 0)
                row(.bottomLeading, .bottom, .bottomTrailing, alignment: .bottom)
            }
        }
        .padding(.horizontal, Self.edge)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func row(_ leading: Slot, _ center: Slot, _ trailing: Slot, alignment: VerticalAlignment) -> some View {
        let leadingItems = store.components(in: leading)
        let centerItems = store.components(in: center)
        let trailingItems = store.components(in: trailing)

        if !(leadingItems.isEmpty && centerItems.isEmpty && trailingItems.isEmpty) {
            HStack(alignment: alignment, spacing: Self.spacing) {
                group(leadingItems)
                if centerItems.isEmpty {
                    // Nothing in the middle: a spacer keeps the corners in their corners.
                    Spacer(minLength: 0)
                } else {
                    group(centerItems)
                        .frame(maxWidth: centerWidth(besideTrailing: !trailingItems.isEmpty), alignment: .center)
                        .frame(maxWidth: .infinity, alignment: fold?.isBookFold == true ? .trailing : .center)
                }
                group(trailingItems)
            }
        }
    }

    @ViewBuilder
    private func column(_ slot: Slot, alignment: HorizontalAlignment) -> some View {
        let items = store.components(in: slot)
        if !items.isEmpty {
            VStack(alignment: alignment, spacing: Self.spacing) { views(items) }
        }
    }

    @ViewBuilder
    private func group(_ items: [Component]) -> some View {
        if !items.isEmpty {
            HStack(alignment: .center, spacing: Self.spacing) { views(items) }
        }
    }

    private func views(_ items: [Component]) -> some View {
        ForEach(items) { component in
            ComponentView(component: component, placement: .canvas)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        }
    }

    /// On a partly folded Duo held like a book, the centered slots stay on the
    /// trailing page beside the orb instead of running across the hinge.
    /// Corner and side slots stay at the real edges of the screen.
    private func centerWidth(besideTrailing: Bool) -> CGFloat {
        guard let fold, fold.isBookFold else { return .infinity }
        let cornerAllowance: CGFloat = besideTrailing ? 44 + Self.spacing : 0
        return max(120, fold.usableArea.width - Self.edge * 2 - cornerAllowance)
    }
}
