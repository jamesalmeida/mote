import Foundation
import Observation
import SwiftUI
import os

/// The person's screen, as data. The server owns it; this keeps a copy on disk
/// so the app draws their layout the instant it launches, then follows the
/// live query for changes (including ones the model makes mid-turn).
@MainActor
@Observable
final class CanvasStore {
    private(set) var state: CanvasState
    /// True once the server has answered at least once this launch.
    private(set) var isLive = false

    @ObservationIgnored private let backend = MoteBackend()
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "com.gsv.mote", category: "canvas")

    init() {
        state = Self.loadCache() ?? .empty
    }

    /// Follow the server for as long as the app is in front. Safe to call repeatedly.
    func connect() {
        guard listening == nil else { return }
        listening = Task { [weak self] in
            var delay: Duration = .seconds(1)
            while !Task.isCancelled {
                do {
                    for try await fresh in MoteConvex.live("canvas:get", as: CanvasState.self) {
                        guard let self else { return }
                        self.apply(fresh)
                        delay = .seconds(1)
                    }
                } catch {
                    self?.log.error("canvas subscription dropped: \(error.localizedDescription, privacy: .public)")
                }
                try? await Task.sleep(for: delay)
                delay = min(delay * 2, .seconds(30))
            }
        }
    }

    /// Told whenever a setting's value changes, whether by a control here or
    /// on another of the person's devices, so behaviour can follow at once.
    func whenSettingChanges(_ action: @escaping @MainActor (_ key: String, _ value: SettingValue) -> Void) {
        settingWatchers.append(action)
    }
    @ObservationIgnored private var settingWatchers: [@MainActor (String, SettingValue) -> Void] = []

    private func announceChanges(from old: [Setting], to new: [Setting]) {
        for setting in new where old.first(where: { $0.key == setting.key })?.value != setting.value {
            settingWatchers.forEach { $0(setting.key, setting.value) }
        }
    }

    private func apply(_ fresh: CanvasState) {
        isLive = true
        guard fresh != state else { return }
        let before = state.settings
        withAnimation(.snappy(duration: 0.3)) { state = fresh }
        announceChanges(from: before, to: fresh.settings)
        Self.saveCache(fresh)
    }

    // MARK: Reading

    /// Whether the canvas is wider than tall (landscape, an open Duo). Set by
    /// the canvas from its own size; every part's `wide` form follows it.
    var isWide = false

    /// The components as drawn on this screen's shape.
    private var shaped: [Component] {
        state.components.compactMap { $0.shaped(wide: isWide) }
    }

    /// Components sitting directly on the canvas in `slot`, in order.
    func components(in slot: Slot) -> [Component] {
        shaped.filter { $0.canvasSlot == slot && $0.kind != nil && $0.kind != .panel && $0.kind != .section && $0.kind != .list }
    }

    /// What's inside a panel, section or stack, in order.
    func children(of containerKey: String) -> [Component] {
        shaped.filter { $0.parent == containerKey && $0.kind != nil && $0.kind != .panel }
    }

    /// Panels shown just for one answer: they open by themselves and are removed once closed.
    var temporaryPanels: [String] {
        state.components.filter { $0.kind == .panel && $0.temporary == true }.map(\.key)
    }

    func panel(_ key: String) -> Component? {
        state.components.first { $0.key == key && $0.kind == .panel }
    }

    func setting(_ key: String) -> Setting? {
        state.settings.first { $0.key == key }
    }

    func flag(_ key: String, default fallback: Bool) -> Bool {
        setting(key)?.value.boolValue ?? fallback
    }

    /// Whether Mote speaks with the server's natural voice (anything but the
    /// phone's built-in one). True until settings say otherwise.
    var usesNeuralVoice: Bool {
        setting("voice")?.value.stringValue != "system"
    }

    /// The person's light/dark choice; nil follows the device.
    var colorScheme: ColorScheme? {
        switch setting("appearance")?.value.stringValue {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }

    /// The name the person gave Mote, if any.
    var assistantName: String? {
        let name = setting("assistantName")?.value.stringValue?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? nil : name
    }

    /// Who said a message: "You", or Mote's name plus the model that wrote
    /// the reply, so answers from different models can be told apart.
    func speaker(of message: HistoryMessage) -> String {
        if message.isFromPerson { return "You" }
        let name = assistantName ?? "Mote"
        guard let modelID = message.model else { return name }
        let options = setting("model")?.options ?? []
        let label = options.first { $0.value.hasSuffix(":\(modelID)") }?.label ?? modelID
        return "\(name) · \(label)"
    }

    // MARK: Changing things by touch

    /// Update a setting from a control. Shown immediately; rolled back if the server refuses.
    func set(_ key: String, to value: SettingValue) {
        guard let index = state.settings.firstIndex(where: { $0.key == key }) else { return }
        let previous = state.settings[index].value
        guard previous != value else { return }
        state.settings[index].value = value
        settingWatchers.forEach { $0(key, value) }
        Task {
            do {
                try await backend.setSetting(key, to: value)
            } catch {
                log.error("setting \(key, privacy: .public) not saved: \(error.localizedDescription, privacy: .public)")
                if let index = state.settings.firstIndex(where: { $0.key == key }) {
                    state.settings[index].value = previous
                }
            }
        }
    }

    func undoLastChange() async throws -> Int { try await backend.undoLastChange() }
    func resetScreen() async throws -> Int { try await backend.resetScreen() }

    // MARK: Disk cache

    private static var cacheURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("canvas.json")
    }

    private static func loadCache() -> CanvasState? {
        guard let url = cacheURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CanvasState.self, from: data)
    }

    private static func saveCache(_ state: CanvasState) {
        guard let url = cacheURL, let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
