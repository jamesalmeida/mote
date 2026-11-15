import Foundation
import Observation
import ReplayKit
import UIKit
import os

/// Whether the person is sharing their screen with Mote, and the way to get
/// what it looks like at the moment they ask something.
///
/// The capturing happens in the broadcast extension (`MoteScreen`), a separate
/// process the system starts when the person taps Start Broadcast. This is the
/// app's side of it: it hears the extension start and stop, and asks it for a
/// frame when a question is about to be sent.
@MainActor
@Observable
final class ScreenShare {
    static let shared = ScreenShare()
    static let extensionBundleID = "com.gsv.mote.screen"

    private(set) var isActive = false
    /// Called when sharing starts or stops.
    @ObservationIgnored var onChange: ((Bool) -> Void)?

    @ObservationIgnored private var observer: ScreenSignalObserver?
    @ObservationIgnored private var waiter: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var picker: RPSystemBroadcastPickerView?
    @ObservationIgnored private let log = Logger(subsystem: "com.gsv.mote", category: "screen")

    /// How long to wait for the extension to upload a frame before asking without one.
    static let frameWait: Duration = .seconds(4)

    private init() {
        observer = ScreenSignalObserver([.started, .stopped, .frameReady]) { signal in
            Task { @MainActor in ScreenShare.shared.received(signal) }
        }
    }

    /// Asks the extension whether a broadcast is already running (the app may
    /// have been relaunched under one).
    func check() {
        ScreenSignal.ping.post()
    }

    /// Shows the system's Start Broadcast sheet. Only the person can start a
    /// broadcast, by tapping the button on it; the same sheet stops one.
    func present() {
        guard let window = Self.keyWindow else { return }
        let picker = self.picker ?? {
            // Kept off screen: it is only here to have its button pressed for it.
            let fresh = RPSystemBroadcastPickerView(frame: CGRect(x: -200, y: -200, width: 44, height: 44))
            fresh.preferredExtension = Self.extensionBundleID
            // The app does its own listening; the broadcast only needs the screen.
            fresh.showsMicrophoneButton = false
            fresh.accessibilityElementsHidden = true
            self.picker = fresh
            return fresh
        }()
        if picker.superview == nil { window.addSubview(picker) }
        // The picker is a view with one system button inside; pressing that is how the sheet opens.
        for case let button as UIButton in picker.subviews {
            button.sendActions(for: .touchUpInside)
        }
    }

    /// Ends the broadcast from Mote's side. The system tells the person it ended.
    func stop() {
        ScreenSignal.stopWanted.post()
    }

    /// The id of an uploaded picture of the screen as it is now, or nil if
    /// sharing isn't on or the extension didn't answer in time.
    func latestFrame() async -> String? {
        guard isActive else { return nil }
        let asked = Date().timeIntervalSince1970
        ScreenSignal.frameWanted.post()

        let timeout = Task { [weak self] in
            try? await Task.sleep(for: Self.frameWait)
            guard !Task.isCancelled else { return }
            self?.release()
        }
        await withCheckedContinuation { waiter = $0 }
        timeout.cancel()

        guard let record = ScreenFrameStore.fresh(ScreenFrameStore.load(), askedAt: asked) else {
            log.debug("no frame arrived for this turn")
            return nil
        }
        if let shape = record.shape { Breadcrumbs.shared.note("screen: frame \(shape)") }
        return record.id
    }

    private func received(_ signal: ScreenSignal) {
        switch signal {
        case .started:
            guard !isActive else { return }
            isActive = true
            log.debug("screen sharing started")
            onChange?(true)
        case .stopped:
            guard isActive else { return }
            isActive = false
            release()
            log.debug("screen sharing stopped")
            onChange?(false)
        case .frameReady:
            release()
        default:
            break
        }
    }

    private func release() {
        waiter?.resume()
        waiter = nil
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }
}
