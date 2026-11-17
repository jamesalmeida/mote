import PhotosUI
import SwiftUI

/// Draws one generated component, and the parts inside it for a stack.
/// `Placement` picks the styling: glass chrome when it floats on the canvas,
/// plain system rows inside a panel. Sections and lists are drawn by their
/// panel (`PanelView`); panels by the router.
struct ComponentView: View {
    enum Placement {
        case canvas, panel
    }

    let component: Component
    let placement: Placement

    @Environment(CanvasStore.self) private var store
    @Environment(Conversation.self) private var conversation
    @Environment(PanelRouter.self) private var router

    private var actions: CanvasActions { CanvasActions(store: store, conversation: conversation, router: router) }

    var body: some View {
        switch component.kind {
        case .button:
            GeneratedButton(component: component, placement: placement) { actions.run(component.action) }
        case .menu:
            GeneratedMenu(component: component, placement: placement) { actions.run($0) }
        case .text:
            Text(component.text ?? "")
                .font(Self.font(for: component.look, placement: placement))
                .foregroundStyle(placement == .canvas && component.look == nil ? .secondary : .primary)
                .multilineTextAlignment(placement == .canvas ? .center : .leading)
        case .image:
            GeneratedImage(component: component, placement: placement)
        case .progress:
            GeneratedProgress(component: component, placement: placement)
        case .divider:
            Divider()
        case .spacer:
            Spacer(minLength: 0)
        case .stack:
            let children = store.children(of: component.key)
            if component.look == "row" {
                HStack(spacing: 12) { parts(children) }
            } else {
                VStack(alignment: placement == .canvas ? .center : .leading, spacing: 12) { parts(children) }
            }
        case .toggle where component.look == "button":
            if let key = component.bind, let setting = store.setting(key) {
                IconToggle(component: component, setting: setting, placement: placement)
            }
        case .toggle, .picker, .slider, .stepper, .textField, .datePicker:
            if let key = component.bind, let setting = store.setting(key) {
                SettingControl(setting: setting, part: component.kind, look: component.look, label: component.label, placement: placement)
            }
        case .composer:
            MessageField(placeholder: component.text, attaches: component.attach == true, placement: placement)
        case .panel, .section, .list, .none:
            EmptyView()
        }
    }

    private func parts(_ children: [Component]) -> some View {
        ForEach(children) { child in
            ComponentView(component: child, placement: placement)
        }
    }

    static func font(for look: String?, placement: Placement) -> Font {
        switch look {
        case "title": .title2.weight(.semibold)
        case "headline": .headline
        case "caption": .caption
        default: placement == .canvas ? .callout : .body
        }
    }
}

/// An on/off setting as one round button: tapping it flips the setting, and
/// its symbol says which way it is (issue #2).
struct IconToggle: View {
    let component: Component
    let setting: Setting
    let placement: ComponentView.Placement

    @Environment(CanvasStore.self) private var store

    private var isOn: Bool { setting.value.boolValue ?? false }

    var body: some View {
        let symbol = Self.symbol(isOn: isOn, icon: component.icon, iconOff: component.iconOff)
        Button {
            store.set(setting.key, to: .bool(!isOn))
        } label: {
            switch placement {
            case .canvas:
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            case .panel:
                Label(component.label ?? setting.label, systemImage: symbol)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(component.label ?? setting.label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    /// The symbol for the current state: `iconOff` while off, or the "on"
    /// symbol with a slash through it when that exists, or the same symbol. Pure.
    static func symbol(isOn: Bool, icon: String?, iconOff: String?, exists: (String) -> Bool = { UIImage(systemName: $0) != nil }) -> String {
        let on = icon.flatMap { exists($0) ? $0 : nil } ?? "circle"
        if isOn { return on }
        if let off = iconOff, exists(off) { return off }
        let slashed = on.hasSuffix(".fill") ? on.replacingOccurrences(of: ".fill", with: ".slash.fill") : "\(on).slash"
        return exists(slashed) ? slashed : on
    }
}

/// An SF Symbol or a picture from the web.
private struct GeneratedImage: View {
    let component: Component
    let placement: ComponentView.Placement

    var body: some View {
        Group {
            if let address = component.url, let url = URL(string: address) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    ProgressView()
                }
                .frame(maxWidth: placement == .canvas ? 240 : .infinity, maxHeight: 240)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if let icon = component.icon, UIImage(systemName: icon) != nil {
                Image(systemName: icon)
                    .font(.system(size: placement == .canvas ? 32 : 24))
                    .foregroundStyle(.tint)
            }
        }
        .accessibilityLabel(component.label ?? "")
        .accessibilityHidden(component.label == nil)
    }
}

/// How far along something is: a fixed value, or a number setting within its range.
private struct GeneratedProgress: View {
    let component: Component
    let placement: ComponentView.Placement

    @Environment(CanvasStore.self) private var store

    /// From 0 to 1.
    private var fraction: Double {
        if let value = component.value { return value / 100 }
        guard let key = component.bind, let setting = store.setting(key), let value = setting.value.numberValue else { return 0 }
        let low = setting.min ?? 0
        let high = setting.max ?? 100
        return high > low ? min(max((value - low) / (high - low), 0), 1) : 0
    }

    private var label: String {
        component.label ?? component.bind.flatMap { store.setting($0)?.label } ?? ""
    }

    var body: some View {
        Group {
            if component.look == "ring" {
                Gauge(value: fraction) { Text(label) } currentValueLabel: { Text(fraction, format: .percent.precision(.fractionLength(0))) }
                    .gaugeStyle(.accessoryCircularCapacity)
            } else {
                ProgressView(value: fraction) { if !label.isEmpty { Text(label) } }
                    .frame(maxWidth: placement == .canvas ? 280 : .infinity)
            }
        }
        .padding(placement == .canvas ? 12 : 0)
        .modifier(CanvasGlass(placement: placement, shape: RoundedRectangle(cornerRadius: 20, style: .continuous)))
    }
}

/// Glass behind a part that floats on the canvas; nothing inside a panel.
struct CanvasGlass<S: Shape>: ViewModifier {
    let placement: ComponentView.Placement
    let shape: S

    func body(content: Content) -> some View {
        switch placement {
        case .canvas: content.glassEffect(.regular, in: shape)
        case .panel: content
        }
    }
}

/// A short list of choices behind an icon or a label.
private struct GeneratedMenu: View {
    let component: Component
    let placement: ComponentView.Placement
    let run: (Component.Action) -> Void

    private var symbol: String? {
        guard let icon = component.icon, UIImage(systemName: icon) != nil else { return nil }
        return icon
    }

    var body: some View {
        Menu {
            ForEach(Array((component.items ?? []).enumerated()), id: \.offset) { _, item in
                if let icon = item.icon, UIImage(systemName: icon) != nil {
                    Button(item.label, systemImage: icon) { run(item.action) }
                } else {
                    Button(item.label) { run(item.action) }
                }
            }
        } label: {
            switch placement {
            case .canvas:
                if let label = component.label {
                    HStack(spacing: 8) {
                        if let symbol { Image(systemName: symbol) }
                        Text(label).lineLimit(1)
                    }
                    .font(.body.weight(.medium))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .glassEffect(.regular.interactive(), in: Capsule())
                } else {
                    Image(systemName: symbol ?? "ellipsis")
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
            case .panel:
                if let symbol {
                    Label(component.label ?? "More", systemImage: symbol)
                } else {
                    Text(component.label ?? "More")
                }
            }
        }
        .menuOrder(.fixed)
        .accessibilityLabel(component.label ?? component.key.replacingOccurrences(of: "_", with: " ").capitalized)
    }
}

private struct GeneratedButton: View {
    let component: Component
    let placement: ComponentView.Placement
    let action: () -> Void

    @Environment(CanvasStore.self) private var store

    /// The symbol to draw, only if this OS actually has it. Models misremember names.
    private var symbol: String? {
        guard let icon = component.icon, UIImage(systemName: icon) != nil else { return nil }
        return icon
    }

    private var spokenLabel: String {
        if let label = component.label { return label }
        if component.action?.kind == "open", let key = component.action?.panel, let title = store.panel(key)?.text {
            return title
        }
        if component.action?.kind == "share", let source = component.action?.source {
            return "Share \(store.state.sources?[source]?.title.lowercased() ?? source)"
        }
        return component.key.replacingOccurrences(of: "_", with: " ").capitalized
    }

    var body: some View {
        Button(action: action) {
            switch placement {
            case .canvas: canvasLabel
            case .panel: panelLabel
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenLabel)
    }

    @ViewBuilder private var canvasLabel: some View {
        if let label = component.label {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(label).lineLimit(1)
            }
            .font(.body.weight(.medium))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            Image(systemName: symbol ?? "circle.dashed")
                .font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: Circle())
        }
    }

    @ViewBuilder private var panelLabel: some View {
        if let symbol {
            Label(spokenLabel, systemImage: symbol)
        } else {
            Text(spokenLabel)
        }
    }
}

/// A place to type to Mote instead of speaking.
private struct MessageField: View {
    let placeholder: String?
    /// Whether photos can be added to the message (the person asked for that).
    let attaches: Bool
    let placement: ComponentView.Placement

    @Environment(Conversation.self) private var conversation
    @State private var draft = ""
    @State private var picks: [PhotosPickerItem] = []
    @State private var photos: [PickedPhoto] = []
    @State private var showsLibrary = false
    @State private var showsCamera = false
    @FocusState private var focused: Bool

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSend: Bool { !trimmed.isEmpty || !photos.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !photos.isEmpty { chosenPhotos }
            HStack(alignment: .bottom, spacing: 8) {
                if attaches {
                    photoButton
                        .buttonStyle(.plain)
                        .disabled(photos.count >= PickedPhoto.most)
                        .accessibilityLabel("Add photos")
                }
                TextField(placeholder ?? "Message", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.vertical, 7)
                    .accessibilityLabel("Message to Mote")
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 26))
                        // The arrow is small; the place to tap shouldn't be.
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Send")
            }
        }
        .modifier(FieldChrome(placement: placement, leadingInset: attaches ? 8 : 16))
        .photosPicker(
            isPresented: $showsLibrary,
            selection: $picks,
            maxSelectionCount: max(PickedPhoto.most - photos.count, 1),
            matching: .images
        )
        .fullScreenCover(isPresented: $showsCamera) {
            CameraCapture { photo in
                showsCamera = false
                if let photo, photos.count < PickedPhoto.most { photos.append(photo) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: picks) { _, chosen in
            guard !chosen.isEmpty else { return }
            picks = []
            Task {
                for item in chosen where photos.count < PickedPhoto.most {
                    if let photo = await PickedPhoto.load(item) { photos.append(photo) }
                }
            }
        }
    }

    /// Where there is a camera, a tap offers it or the library; where there
    /// isn't (the simulator, some iPads), it goes straight to the library.
    @ViewBuilder private var photoButton: some View {
        let icon = Image(systemName: "photo.badge.plus")
            .font(.system(size: 20))
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
        if CameraCapture.isAvailable {
            Menu {
                Button("Take Photo", systemImage: "camera") { showsCamera = true }
                Button("Choose from Library", systemImage: "photo.on.rectangle") { showsLibrary = true }
            } label: {
                icon
            }
            .menuOrder(.fixed)
        } else {
            Button {
                showsLibrary = true
            } label: {
                icon
            }
        }
    }

    /// The photos waiting to go with the message, each removable.
    private var chosenPhotos: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(photos) { photo in
                    Image(uiImage: photo.preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            Button {
                                photos.removeAll { $0.id == photo.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.6))
                                    .padding(2)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove photo")
                        }
                        .accessibilityLabel("Photo to send")
                }
            }
            .padding(.top, 4)
        }
    }

    private func send() {
        guard canSend else { return }
        conversation.say(trimmed, images: photos.map(\.jpeg))
        draft = ""
        photos = []
        // Put the keyboard away: it covers the orb, and the answer is about to appear there.
        focused = false
    }
}

private struct FieldChrome: ViewModifier {
    let placement: ComponentView.Placement
    var leadingInset: CGFloat = 16

    func body(content: Content) -> some View {
        switch placement {
        case .canvas:
            content
                .padding(.leading, leadingInset)
                .padding(.trailing, 8)
                .padding(.vertical, 4)
                .frame(minHeight: 44)
                .frame(maxWidth: 520)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        case .panel:
            content
        }
    }
}
