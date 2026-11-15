import SwiftUI
import UIKit

/// The system camera, for taking one photo to send to Mote.
///
/// iOS asks for camera access the first time this appears. There is no camera
/// in the simulator, so `isAvailable` hides every way in there.
struct CameraCapture: UIViewControllerRepresentable {
    /// Called with the photo, or nil if the person backed out.
    let finished: (PickedPhoto?) -> Void

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(finished: finished)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let finished: (PickedPhoto?) -> Void

        init(finished: @escaping (PickedPhoto?) -> Void) {
            self.finished = finished
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = info[.originalImage] as? UIImage
            let finished = finished
            Task {
                let photo = await image.asyncFlatMap { await PickedPhoto.make(from: $0) }
                await MainActor.run { finished(photo) }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            finished(nil)
        }
    }
}

private extension Optional {
    func asyncFlatMap<T>(_ transform: (Wrapped) async -> T?) async -> T? {
        guard let self else { return nil }
        return await transform(self)
    }
}
