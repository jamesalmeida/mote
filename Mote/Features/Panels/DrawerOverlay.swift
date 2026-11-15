import SwiftUI

/// A panel that slides in from the side, the way a menu does.
///
/// Sits over the whole canvas: a dimmed backdrop that closes the drawer when
/// tapped, and the panel against the leading or trailing edge. It can also be
/// pushed back toward its edge to close. On an open iPhone Duo the drawer
/// fills the half of the screen on its side of the fold.
struct DrawerOverlay: View {
    @Environment(CanvasStore.self) private var store
    @Environment(PanelRouter.self) private var router
    @Environment(\.foldDivision) private var fold
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var push: CGFloat = 0

    /// The open panel and the edge it belongs to, if it is a drawer.
    private var drawer: (key: String, edge: HorizontalEdge)? {
        guard let route = router.open, let panel = store.panel(route.key) else { return nil }
        switch panel.panelStyle {
        case .sheet: return nil
        case .drawerLeading: return (route.key, .leading)
        case .drawerTrailing: return (route.key, .trailing)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: drawer?.edge == .trailing ? .trailing : .leading) {
                if let drawer {
                    Color.black.opacity(0.3)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture(perform: close)
                        .accessibilityLabel("Close")
                        .accessibilityAddTraits(.isButton)
                        // The backdrop's middle is under the drawer, where a
                        // simulated tap would land; close directly instead.
                        .accessibilityAction(.default, close)
                        .transition(.opacity)

                    PanelView(panelKey: drawer.key)
                        .frame(width: Self.width(in: geometry.size.width, fold: fold, edge: drawer.edge))
                        .background(Color(.systemBackground))
                        .ignoresSafeArea(.container, edges: .vertical)
                        .shadow(color: .black.opacity(0.18), radius: 16)
                        .offset(x: push)
                        .gesture(pushToClose(toward: drawer.edge))
                        .transition(.move(edge: drawer.edge == .leading ? .leading : .trailing))
                        .accessibilityAddTraits(.isModal)
                        .id(drawer.key)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: drawer?.edge == .trailing ? .trailing : .leading)
            .animation(.snappy(duration: 0.3), value: router.open)
        }
        .onChange(of: router.open) { push = 0 }
    }

    private func close() {
        router.open = nil
    }

    /// Dragging the drawer back toward its own edge closes it.
    private func pushToClose(toward edge: HorizontalEdge) -> some Gesture {
        // +1 when "toward the edge" is a drag to the right on screen.
        let leadingIsLeft = layoutDirection == .leftToRight
        let direction: CGFloat = (edge == .leading) == leadingIsLeft ? -1 : 1
        return DragGesture(minimumDistance: 24)
            .onChanged { value in
                // Only follow a mostly sideways drag, so scrolling a list inside isn't hijacked.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let along = value.translation.width * direction
                push = along > 0 ? along * direction : 0
            }
            .onEnded { value in
                let along = value.predictedEndTranslation.width * direction
                if along > 120 {
                    close()
                } else {
                    withAnimation(.snappy(duration: 0.2)) { push = 0 }
                }
            }
    }

    /// Most of a phone's width, a fixed comfortable width on an iPad, and
    /// exactly one half of an open Duo.
    static func width(in screenWidth: CGFloat, fold: FoldDivision?, edge: HorizontalEdge) -> CGFloat {
        if let fold, fold.isBookFold {
            let half = edge == .leading ? fold.frame.minX - fold.bounds.minX : fold.bounds.maxX - fold.frame.maxX
            if half > 200 { return half }
        }
        return min(screenWidth * 0.86, 360)
    }
}
