import AppKit

// All access is on the main run loop.
final class RecentApplications: NSObject {
    var onActivation: ((NSRunningApplication) -> Void)?

    private let workspace = NSWorkspace.shared
    private var recent: [NSRunningApplication] = []

    func start() {
        if let app = workspace.frontmostApplication { record(app) }
        workspace.notificationCenter.addObserver(
            self, selector: #selector(didActivate(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
    }

    func stop() {
        workspace.notificationCenter.removeObserver(self)
    }

    func previous(excluding current: NSRunningApplication?) -> NSRunningApplication? {
        recent.first { !$0.isTerminated && $0 != current }
    }

    @objc private func didActivate(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.record(app)
            self?.onActivation?(app)
        }
    }

    private func record(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, app != NSRunningApplication.current else { return }
        recent.removeAll { $0 == app || $0.isTerminated }
        recent.insert(app, at: 0)
        if recent.count > 2 { recent.removeLast() }
    }
}
