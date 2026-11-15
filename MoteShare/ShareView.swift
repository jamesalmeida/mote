import SwiftUI

/// What the share sheet shows: the thing being shared, a place to say
/// something about it, and then Mote's answer, read rather than heard.
struct ShareView: View {
    @Bindable var session: ShareSession
    let close: () -> Void

    @FocusState private var writing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    shared
                    switch session.stage {
                    case .loading:
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    case .composing, .failed:
                        if session.photos.isEmpty, session.sharedText.isEmpty {
                            Text("Mote can't read what was shared here yet. It takes text, links and pictures. You can still send it a note.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        TextField("Say something about it (optional)", text: $session.note, axis: .vertical)
                            .lineLimit(1...5)
                            .focused($writing)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if case .failed(let problem) = session.stage {
                            Label(problem, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    case .sending, .answered:
                        if !session.note.isEmpty {
                            Text(session.note)
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                        if session.reply.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Mote is looking")
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text(session.reply.trimmingCharacters(in: .whitespacesAndNewlines))
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Mote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if session.stage != .answered {
                        Button("Cancel") {
                            session.cancel()
                            close()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    switch session.stage {
                    case .composing, .failed:
                        Button("Send", action: session.send)
                            .disabled(!session.hasSomethingToSend)
                    case .answered:
                        Button("Done", action: close)
                    case .loading, .sending:
                        EmptyView()
                    }
                }
            }
            .onChange(of: session.stage) { _, stage in
                if stage == .composing { writing = true }
            }
        }
    }

    /// The pictures and words handed over by the other app.
    @ViewBuilder private var shared: some View {
        if !session.photos.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(session.photos) { photo in
                        Image(uiImage: photo.preview)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityLabel("Picture being shared")
                    }
                }
            }
        }
        if !session.sharedText.isEmpty {
            Text(session.sharedText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(6)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel("Text being shared: \(session.sharedText)")
        }
    }
}
