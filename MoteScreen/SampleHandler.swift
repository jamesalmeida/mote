import CoreImage
import CoreMedia
import ReplayKit

/// The screen-broadcast extension: while the person is sharing their screen
/// with Mote, the system hands every frame of it to this process.
///
/// Nothing is sent anywhere as frames arrive. The latest one is kept, shrunk,
/// in memory. Only when the app says the person has just asked Mote something
/// is that one frame uploaded, to go with their question.
final class SampleHandler: RPBroadcastSampleHandler {
    private let frames = FrameKeeper()
    private let backend = MoteBackend()
    private var observer: ScreenSignalObserver?
    private let lock = NSLock()
    private var sending = false
    private var stopping = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        ScreenFrameStore.save(nil)
        observer = ScreenSignalObserver([.frameWanted, .ping, .stopWanted]) { [weak self] signal in
            self?.handle(signal)
        }
        ScreenSignal.started.post()
    }

    override func broadcastFinished() {
        observer = nil
        ScreenFrameStore.save(nil)
        ScreenSignal.stopped.post()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        frames.consider(sampleBuffer)
    }

    private func handle(_ signal: ScreenSignal) {
        switch signal {
        case .ping:
            // Once asked to stop, this is no longer a running broadcast, even for the moment it takes to end.
            guard !lock.withLock({ stopping }) else { return }
            ScreenSignal.started.post()
        case .stopWanted:
            // Said here, because ending the broadcast this way does not reliably reach `broadcastFinished`.
            lock.withLock { stopping = true }
            ScreenFrameStore.save(nil)
            ScreenSignal.stopped.post()
            // The system shows this sentence to the person as the reason the broadcast ended.
            finishBroadcastWithError(NSError(
                domain: "com.gsv.mote.screen", code: 0,
                userInfo: [NSLocalizedDescriptionKey: "Mote has stopped looking at your screen."]
            ))
        case .frameWanted:
            sendLatestFrame()
        default:
            break
        }
    }

    private func sendLatestFrame() {
        let busy = lock.withLock {
            let was = sending
            sending = true
            return was
        }
        guard !busy else { return }

        let frame = frames.latest
        Task { [backend] in
            if let frame, let id = try? await backend.upload(frame.jpeg) {
                ScreenFrameStore.save(.init(id: id, at: Date().timeIntervalSince1970, shape: frame.shape))
            }
            // Said either way: the app is waiting, and reads the store to see whether there is a frame.
            ScreenSignal.frameReady.post()
            self.lock.withLock { self.sending = false }
        }
    }
}

/// Holds the most recent frame as a small JPEG. Frames arrive many times a
/// second on the system's queue; one a second is turned into a picture, and
/// the rest are let go untouched, because this process may use very little memory.
final class FrameKeeper {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    private var kept: Frame?
    private var lastKept = Date.distantPast

    struct Frame {
        var jpeg: Data
        /// Size and noted orientation as delivered, before any turning.
        var shape: String
    }

    static let longestEdge: CGFloat = 1_568
    static let interval: TimeInterval = 1

    var latest: Frame? {
        lock.lock()
        defer { lock.unlock() }
        return kept
    }

    func consider(_ sampleBuffer: CMSampleBuffer) {
        let now = Date()
        lock.lock()
        let due = now.timeIntervalSince(lastKept) >= Self.interval
        if due { lastKept = now }
        lock.unlock()
        guard due, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        var image = CIImage(cvPixelBuffer: pixels)
        // Frames come in the device's upright shape with a note saying how it is being held.
        let noted = (CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber)?.uint32Value
        let shape = "\(Int(image.extent.width))x\(Int(image.extent.height)) turned \(noted.map(String.init) ?? "?")"
        if let noted, let orientation = CGImagePropertyOrientation(rawValue: noted) {
            image = image.oriented(ScreenFrameTurn.upright(orientation))
        }
        let scale = Self.scale(width: image.extent.width, height: image.extent.height)
        if scale < 1 { image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = context.jpegRepresentation(
                  of: image, colorSpace: space,
                  options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.7]
              )
        else { return }
        lock.lock()
        kept = Frame(jpeg: data, shape: shape)
        lock.unlock()
    }

    /// How much to shrink a frame so its longest edge fits; never enlarges.
    static func scale(width: CGFloat, height: CGFloat) -> CGFloat {
        let longest = max(width, height)
        guard longest > 0 else { return 1 }
        return min(1, longestEdge / longest)
    }
}
