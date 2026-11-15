import GSVAbout
import SwiftUI

/// The escape hatch behind a long press on the orb. It is deliberately not
/// part of the generated UI: whatever the user has built or removed, this
/// sheet still opens. It shows what the blank canvas can't: which model last
/// answered, the last thing that went wrong, and the build. Reset and undo
/// land here once there is generated UI to reset.
struct SafeModeView: View {
    let conversation: Conversation
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Status") {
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
        }
    }
}

#Preview {
    SafeModeView(conversation: Conversation())
}
