import SwiftUI

/// An outside service the person has connected, as `connections:list` returns it.
/// The token is never part of this; the server keeps it.
struct Connection: Decodable, Identifiable, Equatable {
    let name: String
    let label: String
    let host: String
    let hasToken: Bool
    let tools: [String]

    var id: String { name }
}

/// Safe Mode's list of connections. Connecting a service is done here, by
/// touch, because it involves a secret token that must never be spoken or
/// typed into a conversation.
struct ConnectionsSection: View {
    @State private var connections: [Connection] = []
    @State private var problem: String?
    private let backend = MoteBackend()

    var body: some View {
        Section {
            ForEach(connections) { connection in
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.label)
                    Text("\(connection.host) · \(connection.tools.count) \(connection.tools.count == 1 ? "tool" : "tools")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .onDelete(perform: remove)

            NavigationLink("Connect a service") {
                AddConnectionView()
            }
        } header: {
            Text("Connections")
        } footer: {
            Text(problem ?? "Services Mote can use when you ask, over MCP. Swipe one to disconnect it.")
        }
        .task {
            while !Task.isCancelled {
                do {
                    for try await fresh in MoteConvex.live("connections:list", as: [Connection].self) {
                        connections = fresh
                    }
                } catch {}
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func remove(at offsets: IndexSet) {
        let names = offsets.map { connections[$0].name }
        connections.remove(atOffsets: offsets)
        Task {
            for name in names {
                do {
                    try await backend.removeConnection(named: name)
                    problem = nil
                } catch {
                    problem = "Couldn't disconnect: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
                }
            }
        }
    }
}

/// The form for connecting a service: a name, its MCP address, and a token if it needs one.
private struct AddConnectionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var label = ""
    @State private var address = ""
    @State private var token = ""
    @State private var isConnecting = false
    @State private var problem: String?
    private let backend = MoteBackend()

    private var canConnect: Bool {
        !label.trimmingCharacters(in: .whitespaces).isEmpty && !address.trimmingCharacters(in: .whitespaces).isEmpty && !isConnecting
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $label)
                    .textInputAutocapitalization(.words)
                TextField("Address", text: $address, prompt: Text("https://…/mcp"))
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Token (if it needs one)", text: $token)
                    .textContentType(.password)
            } footer: {
                Text("The address is the service's MCP endpoint. The token is sent to Mote's server once, kept there, and used only to call this service. It is never shown again and the AI model never sees it.")
            }

            Section {
                Button {
                    connect()
                } label: {
                    HStack {
                        Text(isConnecting ? "Connecting…" : "Connect")
                        if isConnecting {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!canConnect)
            } footer: {
                if let problem {
                    Text(problem)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Connect a service")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func connect() {
        isConnecting = true
        problem = nil
        Task {
            do {
                try await backend.addConnection(label: label, address: address, token: token)
                dismiss()
            } catch {
                problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isConnecting = false
        }
    }
}
