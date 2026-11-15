import SwiftUI
import UIKit

/// The share sheet's entry point. Everything on screen is `ShareView`; this
/// only hands it what was shared and closes the sheet when it is finished.
final class ShareViewController: UIViewController {
    private let session = ShareSession()

    override func viewDidLoad() {
        super.viewDidLoad()
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let root = ShareView(session: session) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await session.load(items) }
    }
}
