import AppKit
import NatifyCore

@main
struct NatifyApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = MenuBarController.shared

        // The event tap can only be created once the process is trusted for
        // Accessibility. Register immediately if it already is; otherwise prompt and
        // poll until permission is granted (TCC grants apply without relaunch, but only
        // a retry picks them up).
        if AccessibilityManager.shared.checkPermissions() {
            HotkeyManager.shared.register()
        } else {
            AccessibilityManager.shared.requestPermissions()
            startPermissionPolling()
        }
    }

    private func startPermissionPolling() {
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard AccessibilityManager.shared.checkPermissions() else { return }
            HotkeyManager.shared.register()
            timer.invalidate()
            self?.permissionTimer = nil
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        HotkeyManager.shared.unregister()
    }
}
