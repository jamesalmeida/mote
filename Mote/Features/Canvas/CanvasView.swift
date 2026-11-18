import PhotosUI
import SwiftUI

/// The whole app: an empty canvas, the mote, and whatever the person has
/// asked to have around it.
///
/// The orb is the one element that is not generated and can never be removed,
/// and a long press on it always opens Safe Mode, so nobody can talk
/// themselves into a dead end.
struct CanvasView: View {
    @State private var store: CanvasStore
    @State private var conversation: Conversation
    @State private var router = PanelRouter()
    private let phone = PhoneBridge.shared
    @State private var showsSafeMode = false
    @State private var fold: FoldDivision?
    /// Where the bottom row of the canvas starts; see `SlotsOverlay.onFloorChange`.
    @State private var floor: CGFloat?
    /// The orb's middle on screen: the line centred slots line up on.
    @State private var orbAxis: CGFloat?
    /// Temporary panels already opened this launch.
    @State private var seenTemporary: Set<String> = []
    /// Ones left over from before this launch, being cleared: ignored until they
    /// are gone, so a new one under the same key still opens.
    @State private var staleTemporary: Set<String> = []
    @State private var showsPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var wordsForPhoto = ""
    @State private var showsCamera = false
    @State private var asksPhotoSource = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = CanvasStore()
        _store = State(initialValue: store)
        _conversation = State(initialValue: Conversation(settings: store))
    }

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()
                // The one place the canvas's shape is decided (issue #9).
                .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { wide in
                    #if DEBUG
                    // `-moteDebugWide YES`: the simulator's screenshots don't turn, so this shows the wide layout upright.
                    if UserDefaults.standard.bool(forKey: "moteDebugWide") { store.isWide = true; return }
                    #endif
                    store.isWide = wide
                }
                // Tapping an empty part of the canvas puts the keyboard away.
                .onTapGesture(perform: Self.dismissKeyboard)

            FoldAwareCenter(onFoldChange: { fold = $0 }, onCenterChange: { orbAxis = $0 }) { side in
                orb(size: Self.orbSize(for: side))
            }
            .environment(\.canvasFloor, floor)

            SlotsOverlay(orbAxis: orbAxis, onFloorChange: { floor = $0 })
                .environment(\.foldDivision, fold)
        }
        .overlay {
            DrawerOverlay()
                .environment(\.foldDivision, fold)
        }
        .sheet(item: sheetRoute) { route in
            PanelView(panelKey: route.key)
                .environment(store)
                .environment(conversation)
                .environment(router)
                .preferredColorScheme(store.colorScheme)
        }
        // A "send a photo" button: pick one, and it goes to Mote with the button's words.
        .photosPicker(isPresented: $showsPhotoPicker, selection: $pickedPhoto, matching: .images)
        .onChange(of: router.photoRequest) { _, request in
            guard let request else { return }
            wordsForPhoto = request.text ?? ""
            router.photoRequest = nil
            switch Self.photoSource(wanted: request.from, cameraAvailable: CameraCapture.isAvailable) {
            case .camera: showsCamera = true
            case .library: showsPhotoPicker = true
            case .ask: asksPhotoSource = true
            }
        }
        .confirmationDialog("Send a photo", isPresented: $asksPhotoSource) {
            Button("Take Photo") { showsCamera = true }
            Button("Choose from Library") { showsPhotoPicker = true }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraCapture { photo in
                showsCamera = false
                if let photo { conversation.say(wordsForPhoto, images: [photo.jpeg]) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            let words = wordsForPhoto
            Task {
                guard let photo = await PickedPhoto.load(item) else { return }
                conversation.say(words, images: [photo.jpeg])
            }
        }
        .sheet(isPresented: $showsSafeMode) {
            SafeModeView(conversation: conversation, store: store)
                .preferredColorScheme(store.colorScheme)
        }
        .environment(store)
        .environment(conversation)
        .environment(router)
        .preferredColorScheme(store.colorScheme)
        // Temporary panels (issues #11, #15): shown for one answer. One that
        // arrives opens by itself; closing it removes it. Any left over from
        // before this launch belonged to an old answer and are cleared.
        .onChange(of: store.isLive) { _, live in
            guard live else { return }
            staleTemporary = Set(store.temporaryPanels)
            for key in staleTemporary { dismissTemporary(key) }
        }
        .onChange(of: store.temporaryPanels) { _, keys in
            guard store.isLive else { return }
            staleTemporary.formIntersection(keys)
            for key in keys where !seenTemporary.contains(key) && !staleTemporary.contains(key) {
                seenTemporary.insert(key)
                router.open = .init(key: key)
            }
        }
        .onChange(of: router.open) { old, new in
            if let old, old != new, store.panel(old.key)?.temporary == true { dismissTemporary(old.key) }
        }
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            switch newPhase {
            case .active:
                store.connect()
                phone.start()
                // Their other devices may have made themselves known since this one last looked.
                PersonLink.shared.check()
                // Timers may have rung while the app was away.
                AlarmCenter.shared.refresh()
                RoutineCenter.shared.refresh()
                PushCenter.shared.check()
                // They may have just changed one in the Settings app.
                Task { await PermissionCenter.shared.refresh() }
                RoutineCenter.shared.sync()
                // Sharing the screen turns on listening from other apps, and turns it off again.
                ScreenShare.shared.onChange = { [conversation] sharing in conversation.setCompanion(sharing) }
                ScreenShare.shared.check()
                if conversation.companion { Breadcrumbs.shared.note("app: back on screen") }
            case .background:
                // Never keep the microphone open, or keep talking, in the
                // background, except while the person is sharing their screen
                // so that they can talk to Mote from other apps.
                if conversation.companion {
                    Breadcrumbs.shared.note("app: minimized, still listening")
                } else {
                    conversation.standDown()
                }
            default:
                // `.inactive` also covers the permission prompts on first use;
                // standing down there would cancel the very turn that asked.
                break
            }
        }
        // A routine's notification was tapped: do what it says, as if they had asked.
        .onChange(of: RoutineCenter.shared.due, initial: true) { _, _ in
            guard let due = RoutineCenter.shared.takeDue() else { return }
            conversation.say(RoutineCenter.message(title: due.title, prompt: due.prompt))
        }
        #if DEBUG
        .task {
            // Simulator hook: `-moteDebugSay "hello"` runs one turn without the mic.
            // `-moteDebugCompanion YES` puts the audio in the held-open mode
            // screen sharing uses, without a broadcast (the simulator has none).
            if UserDefaults.standard.bool(forKey: "moteDebugCompanion") {
                conversation.setCompanion(true)
            }
            if let text = UserDefaults.standard.string(forKey: "moteDebugSay"), !text.isEmpty {
                // `-moteDebugSayAfter 20` waits, so the app can be minimized first.
                let wait = UserDefaults.standard.double(forKey: "moteDebugSayAfter")
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                conversation.say(text)
            }
            // `-moteDebugPanel history_panel` opens a panel by key, once the screen has it:
            // UI automation's taps don't always register on the canvas's glass buttons.
            if let key = UserDefaults.standard.string(forKey: "moteDebugPanel"), !key.isEmpty {
                for _ in 0..<40 where store.panel(key) == nil { try? await Task.sleep(for: .milliseconds(250)) }
                if store.panel(key) != nil { router.open = .init(key: key) }
            }
            // `-moteDebugPhase listening [-moteDebugHeard "words"]` holds one orb look for a screenshot.
            if let name = UserDefaults.standard.string(forKey: "moteDebugPhase"),
               let phase = OrbPhase.allCases.first(where: { "\($0)" == name }) {
                conversation.debugShow(
                    phase,
                    heard: UserDefaults.standard.string(forKey: "moteDebugHeard") ?? "",
                    level: UserDefaults.standard.double(forKey: "moteDebugLevel")
                )
            }
        }
        #endif
    }

    /// The open panel, if it is one that appears as a sheet. Drawers are drawn
    /// by `DrawerOverlay` instead.
    private var sheetRoute: Binding<PanelRouter.Route?> {
        Binding(
            get: {
                guard let route = router.open, store.panel(route.key)?.panelStyle ?? .sheet == .sheet else { return nil }
                return route
            },
            set: { router.open = $0 }
        )
    }

    private func dismissTemporary(_ key: String) {
        // Shown again later (from the history), it should open by itself again.
        seenTemporary.remove(key)
        Task { try? await MoteBackend().dismissPanel(key) }
    }

    enum PhotoSource: Equatable {
        case camera, library, ask
    }

    /// Where a "send a photo" button gets its photo: what the button says, or
    /// a choice each time; always the library when there is no camera.
    static func photoSource(wanted: String?, cameraAvailable: Bool) -> PhotoSource {
        guard cameraAvailable else { return .library }
        switch wanted {
        case "camera": return .camera
        case "library": return .library
        default: return .ask
        }
    }

    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// The orb takes about 42% of the shorter edge it sits in: 168 pt on an
    /// iPhone, larger on iPad and an open Duo, capped so it stays an orb and
    /// not a backdrop.
    static func orbSize(for side: CGFloat) -> CGFloat {
        min(max(side * 0.42, 140), 260)
    }

    private func orb(size: CGFloat) -> some View {
        OrbView(size: size)
            .contentShape(Circle())
            .onTapGesture {
                Self.dismissKeyboard()
                conversation.orbTapped()
            }
            .onLongPressGesture(minimumDuration: 0.6) {
                showsSafeMode = true
            }
            .sensoryFeedback(.selection, trigger: conversation.phase)
            .accessibilityElement()
            .accessibilityLabel(conversation.phase.accessibilityLabel)
            .accessibilityHint(conversation.phase.accessibilityHint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Open Safe Mode") {
                showsSafeMode = true
            }
    }
}

#Preview {
    CanvasView()
}
