import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

/// One share to Mote: what was shared, the note written about it, and Mote's answer.
@MainActor
@Observable
final class ShareSession {
    enum Stage: Equatable {
        /// Reading what the other app handed over.
        case loading
        case composing
        case sending
        case answered
        case failed(String)
    }

    struct Photo: Identifiable {
        let id = UUID()
        let jpeg: Data
        let preview: UIImage
    }

    private(set) var stage: Stage = .loading
    /// What the person adds about the thing they shared. Optional.
    var note = ""
    private(set) var sharedText = ""
    private(set) var photos: [Photo] = []
    private(set) var reply = ""

    /// The server takes four pictures with one message.
    static let mostPhotos = 4

    private let backend = MoteBackend()
    private var work: Task<Void, Never>?

    var hasSomethingToSend: Bool {
        !photos.isEmpty || !sharedText.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Reading what was shared

    func load(_ items: [NSExtensionItem]) async {
        var texts: [String] = []
        var loaded: [Photo] = []
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    if loaded.count < Self.mostPhotos, let photo = await Self.photo(from: provider) { loaded.append(photo) }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    if let url = await Self.value(from: provider, as: UTType.url) as? URL, !url.isFileURL {
                        texts.append(url.absoluteString)
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let text = await Self.value(from: provider, as: UTType.plainText) as? String { texts.append(text) }
                }
            }
            // A web page shared from a browser carries its title here.
            if let caption = item.attributedContentText?.string { texts.append(caption) }
        }
        photos = loaded
        sharedText = ShareText.joined(texts)
        stage = .composing
    }

    private static func photo(from provider: NSItemProvider) async -> Photo? {
        // From a file when there is one, so a large photo is never held whole in memory.
        let fromFile: Data? = await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
                // The file only exists until this closure returns.
                continuation.resume(returning: url.flatMap { ImagePrep.jpeg(fromFileAt: $0) })
            }
        }
        var jpeg = fromFile
        if jpeg == nil {
            // Some apps (a screenshot being edited) hand over an image in memory instead.
            let raw: Data? = await withCheckedContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            jpeg = raw.flatMap { ImagePrep.jpeg(from: $0) }
        }
        guard let jpeg, let small = ImagePrep.jpeg(from: jpeg, longestEdge: 240), let preview = UIImage(data: small) else { return nil }
        return Photo(jpeg: jpeg, preview: preview)
    }

    private static func value(from provider: NSItemProvider, as type: UTType) async -> Any? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { item, _ in
                // Reduced to plain values here: the item itself can't cross threads.
                switch item {
                case let url as URL: continuation.resume(returning: url)
                case let text as String: continuation.resume(returning: text)
                case let data as Data: continuation.resume(returning: String(data: data, encoding: .utf8))
                default: continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: Sending

    func send() {
        guard stage == .composing || isFailed, hasSomethingToSend else { return }
        stage = .sending
        reply = ""
        let words = ShareText.message(note: note, sharedText: sharedText)
        let pictures = photos.map(\.jpeg)
        work = Task { [backend] in
            do {
                var attachments: [String] = []
                for picture in pictures {
                    attachments.append(try await backend.upload(picture))
                }
                for try await event in backend.turn(words, attachments: attachments, fromShareSheet: true) {
                    if case .text(let piece) = event {
                        reply += piece
                        stage = .answered
                    }
                }
                stage = .answered
            } catch is CancellationError {
                // The sheet was closed.
            } catch {
                stage = .failed((error as? LocalizedError)?.errorDescription ?? "That couldn't be sent.")
            }
        }
    }

    func cancel() {
        work?.cancel()
    }

    private var isFailed: Bool {
        if case .failed = stage { return true }
        return false
    }
}
