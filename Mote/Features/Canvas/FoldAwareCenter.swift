import SwiftUI

/// Centers its content in the part of the screen the user can comfortably see.
///
/// On iPhone and iPad that is simply the middle. On iPhone Duo, when the
/// device is partly folded the system reports the fold as an active
/// "division" region; anything centered would sit across the hinge. In that
/// case the content moves to one side of the fold: the trailing half for a
/// book fold, the lower half for a table fold (same convention as Memex).
///
/// `side` gives the content the shorter edge of the area it was placed in, so
/// it can size itself to the space (the orb scales up on iPad and Duo).
struct FoldAwareCenter<Content: View>: View {
    @ViewBuilder var content: (_ side: CGFloat) -> Content

    var body: some View {
        GeometryReader { geometry in
            let area = usableArea(in: geometry)
            content(min(area.width, area.height))
                .position(x: area.midX, y: area.midY)
        }
        // Center on the physical screen, not the safe area: an open Duo keeps
        // its status items in a strip down one side, which would otherwise
        // push the orb visibly off-center.
        .ignoresSafeArea()
    }

    private func usableArea(in geometry: GeometryProxy) -> CGRect {
        let bounds = CGRect(origin: .zero, size: geometry.size)
        guard #available(iOS 27.1, *),
              let region = geometry.reservedRegions(kind: .division).first(where: { $0.isActive })
        else { return bounds }

        let fold = region.frame.intersection(bounds)
        guard !fold.isNull, fold.width > 0, fold.height > 0 else { return bounds }

        if fold.height > fold.width {
            // Book fold: only displace when the fold is strictly inside the view.
            guard fold.minX > bounds.minX, fold.maxX < bounds.maxX else { return bounds }
            return CGRect(x: fold.maxX, y: bounds.minY,
                          width: bounds.maxX - fold.maxX, height: bounds.height)
        }
        // Table fold.
        guard fold.minY > bounds.minY, fold.maxY < bounds.maxY else { return bounds }
        return CGRect(x: bounds.minX, y: fold.maxY,
                      width: bounds.width, height: bounds.maxY - fold.maxY)
    }
}
