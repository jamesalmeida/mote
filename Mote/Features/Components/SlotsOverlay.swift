import SwiftUI

/// Lays the person's canvas components out in the fixed slots around the orb.
///
/// The slots form a frame: a top row and a bottom row, each made of a leading
/// corner, a center, and a trailing corner; and two side columns at
/// mid-height. The center is centred on the screen, under the orb, whatever
/// the corners hold: it gets the room between the wider corner and its mirror
/// image, so a wide text field never runs under a corner button (issue #5).
///
/// Sits inside the safe area, so the bottom row rises with the keyboard.
struct SlotsOverlay: View {
    /// Where the bottom row starts, in screen coordinates: the floor the
    /// orb's captions must stay above.
    var onFloorChange: (CGFloat) -> Void = { _ in }

    @Environment(CanvasStore.self) private var store
    @Environment(\.foldDivision) private var fold
    /// Where the physical screen's middle is, relative to the middle of this
    /// view. Not zero when the safe area is lopsided, as on a Duo in landscape
    /// with its status bar down one side; the orb is centred on the screen.
    @State private var screenCenterOffset: CGFloat = 0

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
        }
        .padding(.horizontal, Self.edge)
        .padding(.vertical, 8)
        .onGeometryChange(for: CGFloat.self) { proxy in
            (proxy.safeAreaInsets.trailing - proxy.safeAreaInsets.leading) / 2
        } action: { screenCenterOffset = $0 }
    }

    @ViewBuilder
    private func row(_ leading: Slot, _ center: Slot, _ trailing: Slot, alignment: VerticalAlignment) -> some View {
        let leadingItems = store.components(in: leading)
        let centerItems = store.components(in: center)
        let trailingItems = store.components(in: trailing)

        if !(leadingItems.isEmpty && centerItems.isEmpty && trailingItems.isEmpty) {
            CenteredRow(
                spacing: Self.spacing,
                alignment: alignment,
                centerOffset: screenCenterOffset,
                centerMaxWidth: centerWidth(besideTrailing: !trailingItems.isEmpty),
                centerBesideTrailing: fold?.isBookFold == true
            ) {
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

    /// On a partly folded Duo held like a book, the centered slots stay on the
    /// trailing page beside the orb instead of running across the hinge.
    /// Corner and side slots stay at the real edges of the screen.
    private func centerWidth(besideTrailing: Bool) -> CGFloat {
        guard let fold, fold.isBookFold else { return .infinity }
        let cornerAllowance: CGFloat = besideTrailing ? 44 + Self.spacing : 0
        return max(120, fold.usableArea.width - Self.edge * 2 - cornerAllowance)
    }
}

/// A row of three: leading corner, center, trailing corner. The center is
/// centred on the screen (the orb's middle, `centerOffset` from the row's
/// own), not in the space the corners leave, and gets equal room either side
/// of that middle. On a book-folded Duo it sits against the trailing corner
/// instead, on the orb's page.
struct CenteredRow: Layout {
    var spacing: CGFloat
    var alignment: VerticalAlignment
    var centerOffset: CGFloat = 0
    var centerMaxWidth: CGFloat = .infinity
    var centerBesideTrailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 3 else { return .zero }
        let leading = subviews[0].sizeThatFits(.unspecified)
        let trailing = subviews[2].sizeThatFits(.unspecified)
        let width = proposal.width ?? (leading.width + trailing.width + spacing * 2 + subviews[1].sizeThatFits(.unspecified).width)
        let room = Self.centerRoom(width: width, leading: leading.width, trailing: trailing.width, spacing: spacing, offset: centerOffset, besideTrailing: centerBesideTrailing, most: centerMaxWidth)
        let center = subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil))
        return CGSize(width: width, height: max(leading.height, trailing.height, center.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let leading = subviews[0].sizeThatFits(.unspecified)
        let trailing = subviews[2].sizeThatFits(.unspecified)
        let room = Self.centerRoom(width: bounds.width, leading: leading.width, trailing: trailing.width, spacing: spacing, offset: centerOffset, besideTrailing: centerBesideTrailing, most: centerMaxWidth)
        let center = subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil))
        let y = { (height: CGFloat) in alignment == .top ? bounds.minY : alignment == .bottom ? bounds.maxY - height : bounds.midY - height / 2 }

        subviews[0].place(at: CGPoint(x: bounds.minX, y: y(leading.height)), proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX - trailing.width, y: y(trailing.height)), proposal: .unspecified)
        let x = centerBesideTrailing
            ? bounds.maxX - trailing.width - (trailing.width > 0 ? spacing : 0) - center.width
            : bounds.midX + centerOffset - center.width / 2
        subviews[1].place(at: CGPoint(x: x, y: y(center.height)), proposal: ProposedViewSize(width: room, height: nil))
    }

    /// The width the center may take: twice the distance from the screen's
    /// middle to the nearer of the two corners. Pure.
    static func centerRoom(
        width: CGFloat, leading: CGFloat, trailing: CGFloat, spacing: CGFloat,
        offset: CGFloat = 0, besideTrailing: Bool, most: CGFloat
    ) -> CGFloat {
        let gap = { (side: CGFloat) in side > 0 ? side + spacing : 0 }
        if besideTrailing { return max(0, min(width - gap(leading) - gap(trailing), most)) }
        let middle = width / 2 + offset
        let room = 2 * min(middle - gap(leading), width - gap(trailing) - middle)
        return max(0, min(room, most))
    }
}
