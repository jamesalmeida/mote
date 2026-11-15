import GSVAbout
import SwiftUI

/// The escape hatch behind a long press on the orb. It is deliberately not
/// part of the generated UI: whatever the person has built or removed, this
/// sheet still opens. It can undo or clear what was built without going
/// through the model, offers a way to type that needs no generated UI and no
/// working microphone, and shows what the canvas can't: which model last
/// answered, how long it took, the last thing that went wrong, and the build.
struct SafeModeView: View {
    let conversation: Conversation
    let store: CanvasStore

    @Environment(\.dismiss) private var dismiss
    @State private var confirmsReset = false
    @State private var draft = ""
    @State private var outcome: String?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Undo last change") {
                        run { count in count == 0 ? "Nothing to undo." : "Undone." } work: { try await store.undoLastChange() }
                    }
                    Button("Clear the screen", role: .destructive) { confirmsReset = true }
                } header: {
                    Text("Your screen")
                } footer: {
                    Text(outcome ?? "Clearing removes everything you've added and leaves the orb. Your conversation and settings stay, and it can be undone.")
                }
                .disabled(isWorking)

                Section {
                    HStack(alignment: .bottom) {
                        TextField("Message", text: $draft, axis: .vertical)
                            .lineLimit(1...4)
                            .submitLabel(.send)
                            .onSubmit(sendDraft)
                        Button("Send", action: sendDraft)
                            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || conversation.phase == .thinking)
                    }
                    if let reply = conversation.lastReply {
                        Text(reply)
                            .textSelection(.enabled)
                    } else if conversation.phase == .thinking {
                        Text("Thinking…")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Type to Mote")
                } footer: {
                    Text("Always here, whether or not you've added a text field or the microphone is working.")
                }

                ConnectionsSection()

                Section {
                    if ScreenShare.shared.isActive {
                        Button("Stop sharing your screen", systemImage: "rectangle.dashed.badge.record", role: .destructive) {
                            ScreenShare.shared.stop()
                        }
                    } else {
                        Button("Share your screen with Mote", systemImage: "rectangle.dashed.badge.record") {
                            dismiss()
                            // The system sheet is presented over the canvas, once this one is out of the way.
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(500))
                                ScreenShare.shared.present()
                            }
                        }
                    }
                } header: {
                    Text("Screen")
                } footer: {
                    Text("While you share, you can leave Mote and talk to it from other apps. It keeps listening, and sees your screen at the moment you ask something. The microphone stays on until you stop sharing.")
                }
                Section("Status") {
                    LabeledContent("On screen", value: "\(store.state.components.count) components")
                    LabeledContent("Last answered by", value: conversation.lastModel ?? "Nothing yet")
                    if let time = conversation.lastAnswerTime {
                        LabeledContent("First words after", value: time.formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 1))))
                    }
                    LabeledContent("Voice", value: voiceName)
                    if let voice = conversation.lastVoice {
                        if let after = voice.soundAfter {
                            LabeledContent("Sound after", value: after.formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 1))))
                        }
                        if let problem = voice.problem {
                            LabeledContent("Voice problem") {
                                Text("Used the phone's voice: \(problem)")
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                    if let problem = conversation.lastProblem {
                        LabeledContent("Last problem") {
                            Text(problem)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
                Section {
                    DisclosureGroup("Recent events (\(Breadcrumbs.shared.entries.count))") {
                        if Breadcrumbs.shared.entries.isEmpty {
                            Text("Nothing recorded yet.")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(Breadcrumbs.shared.transcript)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                            Button("Copy", systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = Breadcrumbs.shared.transcript
                            }
                            Button("Clear", systemImage: "trash", role: .destructive) {
                                Breadcrumbs.shared.clear()
                            }
                        }
                    }
                } footer: {
                    Text("What Mote did while you were sharing your screen, and any problems. Kept on this phone; copy it out if something went wrong.")
                }
                GSVBuildSection()
            }
            .navigationTitle("Safe Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Clear everything you've added?", isPresented: $confirmsReset, titleVisibility: .visible) {
                Button("Clear the screen", role: .destructive) {
                    run { count in count == 0 ? "The screen was already clear." : "Cleared. Undo brings it back." } work: { try await store.resetScreen() }
                }
            }
        }
    }

    /// The chosen voice as the settings list names it.
    private var voiceName: String {
        guard let setting = store.setting("voice"), let value = setting.value.stringValue else { return "Default" }
        return setting.options?.first { $0.value == value }?.label ?? value
    }

    private func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        conversation.say(text)
        draft = ""
    }

    private func run(_ describe: @escaping (Int) -> String, work: @escaping () async throws -> Int) {
        isWorking = true
        Task {
            do {
                outcome = describe(try await work())
            } catch {
                outcome = "That didn't work: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
            }
            isWorking = false
        }
    }
}

#Preview {
    let store = CanvasStore()
    return SafeModeView(conversation: Conversation(settings: store), store: store)
}
