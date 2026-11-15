import GSVAbout
import SwiftUI

/// The escape hatch behind a long press on the orb. It is deliberately not
/// part of the generated UI: whatever the user has built or removed, this
/// sheet still opens. Build info lives here now; reset and undo land here
/// once there is generated UI to reset.
struct SafeModeView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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
    SafeModeView()
}
