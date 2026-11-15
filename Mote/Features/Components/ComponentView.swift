import PhotosUI
import SwiftUI

/// Draws one generated component. `Placement` picks the styling: glass chrome
/// when it floats on the canvas, plain system rows inside a panel's list.
struct ComponentView: View {
    enum Placement {
        case canvas, panel
    }

    let component: Component
    let placement: Placement

    @Environment(CanvasStore.self) private var store
    @Environment(Conversation.self) private var conversation
    @Environment(PanelRouter.self) private var router

    var body: some View {
        switch component.kind {
        case .button:
            GeneratedButton(component: component, placement: placement) {
                CanvasActions(store: store, conversation: conversation, router: router).run(component.action)
            }
        case .text:
            Text(component.text ?? "")
                .font(placement == .canvas ? .callout : .body)
                .foregroundStyle(placement == .canvas ? .secondary : .primary)
                .multilineTextAlignment(.center)
        case .textInput:
            MessageField(placeholder: component.text, attaches: component.attach == true, placement: placement)
        case .setting:
            if let key = component.settingKey, let setting = store.setting(key) {
                SettingControl(setting: setting, placement: placement)
            }
        case .list, .panel, .none:
            // Lists are drawn by their panel; panels by the router; unknown types not at all.
            EmptyView()
        }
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
        if component.action?.kind == "openPanel", let key = component.action?.panel, let title = store.panel(key)?.text {
            return title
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
