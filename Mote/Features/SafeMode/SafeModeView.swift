import GSVAbout
import SwiftUI

/// The escape hatch behind a long press on the orb. It is deliberately not
/// part of the generated UI: whatever the person has built or removed, this
/// sheet still opens. It can undo or clear what was built without going
/// through the model, and shows what the canvas can't: which model last
/// answered, the last thing that went wrong, and the build.
struct SafeModeView: View {
    let conversation: Conversation
    let store: CanvasStore

    @Environment(\.dismiss) private var dismiss
    @State private var confirmsReset = false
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

                Section("Status") {
                    LabeledContent("On screen", value: "\(store.state.components.count) components")
                    LabeledContent("Last answered by", value: conversation.lastModel ?? "Nothing yet")
                    if let problem = conversation.lastProblem {
                        LabeledContent("Last problem") {
                            Text(problem)
                                .multilineTextAlignment(.trailing)
                        }
                    }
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
