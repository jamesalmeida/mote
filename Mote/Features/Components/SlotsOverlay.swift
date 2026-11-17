import SwiftUI

/// Lays the person's canvas components out in the fixed slots around the orb.
///
/// The slots form a frame: a top row and a bottom row, each made of a leading
/// corner, a center, and a trailing corner; and two side columns at
/// mid-height. The corners hug the edges. The centers line up under the orb,
/// wherever the orb is: `orbAxis` is where the orb actually sits, reported by
/// `FoldAwareCenter`, so a lopsided safe area (a Duo in landscape, its status
/// bar down one side), a fold, or anything that moves the orb later can't
/// separate them (issue #5). The center gets equal room either side of that
/// line, up to the nearer corner, so it never runs under a corner button.
///
/// Sits inside the safe area, so the bottom row rises with the keyboard.
struct SlotsOverlay: View {
    /// The orb's middle, in screen coordinates; nil until it has been placed.
    var orbAxis: CGFloat?
    /// Where the bottom row starts, in screen coordinates: the floor the
    /// orb's captions must stay above.
    var onFloorChange: (CGFloat) -> Void = { _ in }

    @Environment(CanvasStore.self) private var store
    /// The middle of the rows, in screen coordinates.
    @State private var rowsMiddle: CGFloat?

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
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { onFloorChange($0) }
                // With nothing at the bottom, the floor is the bottom of the safe area.
                Color.clear.frame(height: 0)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { bottom in
                        if !hasBottomRow { onFloorChange(bottom) }
                    }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { rowsMiddle = $0 }
        }
        .padding(.horizontal, Self.edge)
        .padding(.vertical, 8)
    }

    /// How far the orb's middle is from the rows' middle.
    private var axisOffset: CGFloat {
        guard let orbAxis, let rowsMiddle else { return 0 }
        return orbAxis - rowsMiddle
    }

    @ViewBuilder
    private func row(_ leading: Slot, _ center: Slot, _ trailing: Slot, alignment: VerticalAlignment) -> some View {
        let leadingItems = store.components(in: leading)
        let centerItems = store.components(in: center)
        let trailingItems = store.components(in: trailing)

        if !(leadingItems.isEmpty && centerItems.isEmpty && trailingItems.isEmpty) {
            CenteredRow(spacing: Self.spacing, alignment: alignment, centerOffset: axisOffset) {
                group(leadingItems)
                group(centerItems)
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

    private var hasBottomRow: Bool {
        [Slot.bottomLeading, .bottom, .bottomTrailing].contains { !store.components(in: $0).isEmpty }
    }

    /// One slot's parts side by side. Always one view, even when empty, so a
    /// row always has its three places.
    @ViewBuilder
    private func group(_ items: [Component]) -> some View {
        if items.isEmpty {
            Color.clear.frame(width: 0, height: 0)
        } else {
            HStack(alignment: .center, spacing: Self.spacing) { views(items) }
        }
    }

    private func views(_ items: [Component]) -> some View {
        ForEach(items) { component in
            ComponentView(component: component, placement: .canvas)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        }
    }
}

/// A row of three: leading corner, center, trailing corner. The center is
/// centred on a given line (`centerOffset` from the row's own middle: the
/// orb's middle) and gets equal room either side of it, up to the nearer
/// corner.
struct CenteredRow: Layout {
    var spacing: CGFloat
    var alignment: VerticalAlignment
    var centerOffset: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 3 else { return .zero }
        let leading = subviews[0].sizeThatFits(.unspecified)
        let trailing = subviews[2].sizeThatFits(.unspecified)
        let width = proposal.width ?? (leading.width + trailing.width + spacing * 2 + subviews[1].sizeThatFits(.unspecified).width)
        let room = Self.centerRoom(width: width, leading: leading.width, trailing: trailing.width, spacing: spacing, offset: centerOffset)
        let center = subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil))
        return CGSize(width: width, height: max(leading.height, trailing.height, center.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let leading = subviews[0].sizeThatFits(.unspecified)
        let trailing = subviews[2].sizeThatFits(.unspecified)
        let room = Self.centerRoom(width: bounds.width, leading: leading.width, trailing: trailing.width, spacing: spacing, offset: centerOffset)
        let center = subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil))
        let y = { (height: CGFloat) in alignment == .top ? bounds.minY : alignment == .bottom ? bounds.maxY - height : bounds.midY - height / 2 }

        subviews[0].place(at: CGPoint(x: bounds.minX, y: y(leading.height)), proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX - trailing.width, y: y(trailing.height)), proposal: .unspecified)
        subviews[1].place(at: CGPoint(x: bounds.midX + centerOffset - center.width / 2, y: y(center.height)), proposal: ProposedViewSize(width: room, height: nil))
    }

    /// The width the center may take: twice the distance from its line to the
    /// nearer corner (or edge). Pure.
    static func centerRoom(width: CGFloat, leading: CGFloat, trailing: CGFloat, spacing: CGFloat, offset: CGFloat = 0) -> CGFloat {
        let gap = { (side: CGFloat) in side > 0 ? side + spacing : 0 }
        let line = width / 2 + offset
        return max(0, 2 * min(line - gap(leading), width - gap(trailing) - line))
    }
}
