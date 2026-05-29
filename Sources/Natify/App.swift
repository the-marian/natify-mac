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
        // Accessibility. Register immediately if it already is; otherwise clear any
        // stale TCC grant and re-prompt, then poll until permission is granted (TCC
        // grants apply without relaunch, but only a retry picks them up).
        //
        // We reset rather than just prompt because an ad-hoc rebuild changes the
        // binary's code signature, leaving a TCC entry that still shows enabled in
        // System Settings but no longer matches the running binary — so the toggle
        // looks on yet `checkPermissions()` returns false and a bare re-prompt does
        // nothing. `resetPermission()` removes that entry (and re-prompts), which is
        // what the Settings "Reset Permission" button does. When there is no entry
        // (first launch) the reset is a harmless no-op before the prompt.
        if AccessibilityManager.shared.checkPermissions() {
            HotkeyManager.shared.register()
        } else {
            AccessibilityManager.shared.resetPermission()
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
