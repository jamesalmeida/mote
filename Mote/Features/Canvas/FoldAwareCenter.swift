import SwiftUI

/// Where the screen is divided by an active iPhone Duo fold, if anywhere.
///
/// On iPhone and iPad there is no fold. On iPhone Duo, when the device is
/// partly folded the system reports the fold as an active "division" region;
/// anything centered would sit across the hinge. The orb, and anything in the
/// centered top and bottom slots, moves to one side of it: the trailing half
/// for a book fold, the lower half for a table fold (same convention as Memex).
struct FoldDivision: Equatable {
    /// The fold, in the coordinate space of the full screen.
    var frame: CGRect
    /// The full screen it divides.
    var bounds: CGRect

    /// A book fold runs top to bottom; a table fold runs side to side.
    var isBookFold: Bool { frame.height > frame.width }

    /// The side of the fold that centered content should use.
    var usableArea: CGRect {
        if isBookFold {
            return CGRect(x: frame.maxX, y: bounds.minY, width: bounds.maxX - frame.maxX, height: bounds.height)
        }
        return CGRect(x: bounds.minX, y: frame.maxY, width: bounds.width, height: bounds.maxY - frame.maxY)
    }

    /// The active fold strictly inside `geometry`, or nil when the screen is whole.
    static func active(in geometry: GeometryProxy) -> FoldDivision? {
        let bounds = CGRect(origin: .zero, size: geometry.size)
        guard #available(iOS 27.1, *),
              let region = geometry.reservedRegions(kind: .division).first(where: { $0.isActive })
        else { return nil }

        let fold = region.frame.intersection(bounds)
        guard !fold.isNull, fold.width > 0, fold.height > 0 else { return nil }
        let division = FoldDivision(frame: fold, bounds: bounds)
        // A fold touching an edge isn't dividing this view.
        if division.isBookFold {
            guard fold.minX > bounds.minX, fold.maxX < bounds.maxX else { return nil }
        } else {
            guard fold.minY > bounds.minY, fold.maxY < bounds.maxY else { return nil }
        }
        return division
    }
}

extension EnvironmentValues {
    /// The active fold across the canvas, for views that center things.
    @Entry var foldDivision: FoldDivision?
    /// Where the canvas's bottom row starts, in screen coordinates. The orb's
    /// captions stay above it.
    @Entry var canvasFloor: CGFloat?
}

/// Centers its content on the physical screen, or on the usable side of an
/// active fold. `side` gives the content the shorter edge of the area it was
/// placed in, so it can size itself to the space (the orb scales up on iPad
/// and Duo). Reports the fold it found through `onFoldChange`.
struct FoldAwareCenter<Content: View>: View {
    var onFoldChange: (FoldDivision?) -> Void = { _ in }
    /// Where the content's middle is, in screen coordinates: the line anything
    /// else centred on the canvas lines up on.
    var onCenterChange: (CGFloat) -> Void = { _ in }
    @ViewBuilder var content: (_ side: CGFloat) -> Content

    var body: some View {
        GeometryReader { geometry in
            let fold = FoldDivision.active(in: geometry)
            let area = fold?.usableArea ?? CGRect(origin: .zero, size: geometry.size)
            content(min(area.width, area.height))
                .position(x: area.midX, y: area.midY)
                .onChange(of: fold, initial: true) { _, fresh in onFoldChange(fresh) }
                .onChange(of: geometry.frame(in: .global).minX + area.midX, initial: true) { _, axis in onCenterChange(axis) }
        }
        // Center on the physical screen, not the safe area: an open Duo keeps
        // its status items in a strip down one side, which would otherwise
        // push the orb visibly off-center. The keyboard still counts, so the
        // orb moves up out of its way instead of hiding behind it.
        .ignoresSafeArea(.container)
    }
}
