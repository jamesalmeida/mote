import SwiftUI

/// One thing Mote remembers, as `memories:list` returns it.
struct RememberedFact: Codable, Equatable, Identifiable {
    var id: String
    var text: String
    var at: Double
}

/// What Mote remembers about the person, live, newest first. Swipe one away
/// to make Mote forget it. The same list on every device of theirs.
struct MemoriesList: View {
    @State private var facts: [RememberedFact] = []
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if facts.isEmpty {
                Text(hasLoaded ? "Nothing remembered yet. Tell Mote something about you and it will keep it." : "Loading…")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(facts) { fact in
                    Text(fact.text)
                        .textSelection(.enabled)
                        .swipeActions {
                            Button("Forget", role: .destructive) { forget(fact) }
                        }
                }
            }
        }
        .task {
            // Follows the live query while visible; reconnects if the socket drops.
            while !Task.isCancelled {
                do {
                    for try await fresh in MoteConvex.live("memories:list", as: [RememberedFact].self) {
                        withAnimation { facts = fresh }
                        hasLoaded = true
                    }
                } catch {}
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func forget(_ fact: RememberedFact) {
        // Gone at once; the live list puts it back if the server didn't forget it.
        withAnimation { facts.removeAll { $0.id == fact.id } }
        Task { try? await MoteBackend().forgetMemory(id: fact.id) }
    }
}
