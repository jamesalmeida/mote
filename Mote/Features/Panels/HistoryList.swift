import SwiftUI

/// The conversation so far, live. It has always been saved; this is the first
/// place the person can see it. `embedded` draws bare rows for use inside
/// another list; otherwise it is its own scrolling list, opened at the end.
struct HistoryList: View {
    let embedded: Bool

    @Environment(CanvasStore.self) private var store
    @State private var messages: [HistoryMessage] = []
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if embedded {
                rows
            } else {
                ScrollViewReader { proxy in
                    List { rows }
                        .onChange(of: messages.last?.id) { _, latest in
                            guard let latest else { return }
                            withAnimation { proxy.scrollTo(latest, anchor: .bottom) }
                        }
                }
            }
        }
        .task {
            // Follows the live query while visible; reconnects if the socket drops.
            while !Task.isCancelled {
                do {
                    for try await fresh in MoteConvex.live("history:list", as: [HistoryMessage].self) {
                        messages = fresh
                        hasLoaded = true
                    }
                } catch {}
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// "You", or Mote's name plus the model that wrote the reply, so answers
    /// from different models can be told apart when comparing them.
    private func speaker(of message: HistoryMessage) -> String {
        if message.isFromPerson { return "You" }
        let name = store.assistantName ?? "Mote"
        guard let modelID = message.model else { return name }
        let options = store.setting("model")?.options ?? []
        let label = options.first { $0.value.hasSuffix(":\(modelID)") }?.label ?? modelID
        return "\(name) · \(label)"
    }

    @ViewBuilder private var rows: some View {
        if messages.isEmpty {
            Text(hasLoaded ? "Nothing said yet." : "Loading…")
                .foregroundStyle(.secondary)
        } else {
            ForEach(messages) { message in
                VStack(alignment: .leading, spacing: 4) {
                    Text(speaker(of: message))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let images = message.images, !images.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(images, id: \.self) { address in
                                AsyncImage(url: URL(string: address)) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    Color(.secondarySystemFill)
                                }
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .accessibilityLabel("Picture")
                            }
                        }
                    }
                    if !message.text.isEmpty {
                        Text(message.text)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 2)
                .id(message.id)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
