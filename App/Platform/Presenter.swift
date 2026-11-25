import GameKit

#if os(iOS)
import UIKit

typealias PlatformViewController = UIViewController

/// Presents UIKit/AppKit view controllers (Game Center screens) from SwiftUI.
@MainActor
enum Presenter {
    static func present(_ viewController: UIViewController) {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        top.present(viewController, animated: true)
    }

    static func dismiss(_ viewController: UIViewController) {
        viewController.dismiss(animated: true)
    }
}

#elseif os(macOS)
import AppKit

typealias PlatformViewController = NSViewController

@MainActor
enum Presenter {
    static func present(_ viewController: NSViewController) {
        if let gameKitController = viewController as? (NSViewController & GKViewController) {
            let dialog = GKDialogController.shared()
            dialog.parentWindow = NSApp.keyWindow ?? NSApp.windows.first
            dialog.present(gameKitController)
        } else {
            (NSApp.keyWindow ?? NSApp.windows.first)?.contentViewController?.presentAsSheet(viewController)
        }
    }

    static func dismiss(_ viewController: NSViewController) {
        if viewController is GKViewController {
            GKDialogController.shared().dismiss(viewController)
        } else {
            viewController.dismiss(nil)
        }
    }
}
#endif

/// Runs `body` on the main actor. Unlike separate `Task { @MainActor in }` hops, calls made from
/// one framework callback queue run in the order they were made, so a peer's messages are never
/// reordered (e.g. a move overtaking the handshake).
func onMain(_ body: @escaping @MainActor () -> Void) {
    DispatchQueue.main.async { MainActor.assumeIsolated(body) }
}
