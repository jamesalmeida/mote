import SwiftUI

/// Lays the person's canvas components out in the fixed slots around the orb.
/// Sits inside the safe area, so a bottom text field rises with the keyboard
/// while the orb stays where it is.
struct SlotsOverlay: View {
    @Environment(CanvasStore.self) private var store

    var body: some View {
        ZStack {
            ForEach(Slot.allCases, id: \.self) { slot in
                let components = store.components(in: slot)
                if !components.isEmpty {
                    stack(for: slot, components)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: slot.alignment)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func stack(for slot: Slot, _ components: [Component]) -> some View {
        // GlassEffectContainer lets neighbouring glass controls blend correctly.
        GlassEffectContainer(spacing: 12) {
            if slot.stacksVertically {
                VStack(alignment: slot.alignment.horizontal, spacing: 12) { items(components) }
            } else {
                HStack(alignment: .center, spacing: 12) { items(components) }
            }
        }
    }

    private func items(_ components: [Component]) -> some View {
        ForEach(components) { component in
            ComponentView(component: component, placement: .canvas)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        }
    }
}

private extension Slot {
    var alignment: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .top: .top
        case .topTrailing: .topTrailing
        case .leading: .leading
        case .trailing: .trailing
        case .bottomLeading: .bottomLeading
        case .bottom: .bottom
        case .bottomTrailing: .bottomTrailing
        }
    }

    /// Side slots stack downward; top and bottom rows run across.
    var stacksVertically: Bool {
        self == .leading || self == .trailing
    }
}
