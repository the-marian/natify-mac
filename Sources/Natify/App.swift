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
    // Retained for the process lifetime: starts Sparkle's updater and owns the
    // background check schedule. Wired to the menu bar's "Check for Updates…"
    // item below.
    private let updater = UpdaterController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = MenuBarController.shared
        MenuBarController.shared.attachUpdater(
            updater.controller,
            action: updater.checkForUpdatesAction
        )

        // Shottr-style onboarding: the app has no Dock icon or main window, so
        // on the first run (or while Accessibility is still missing) show a
        // welcome window plus a popover pointing at the menu bar icon. Quiet
        // launches (login item, fully set up) stay invisible.
        let defaults = UserDefaults.standard
        let firstLaunch = !defaults.bool(forKey: "hasLaunchedBefore")
        defaults.set(true, forKey: "hasLaunchedBefore")

        // A stale grant after a rebuild (a previous run was trusted, but the new
        // signature no longer matches the TCC entry — System Settings shows the
        // toggle ON while AXIsProcessTrusted() says no) is deliberately NOT reset
        // at launch. The fix (tccutil reset + re-prompt) now runs only when the
        // user clicks "Grant Access" — see AccessibilityManager.grantAccess().
        if firstLaunch || !AccessibilityManager.shared.checkPermissions() {
            WelcomeWindowController.shared.show()
            MenuBarController.shared.showMenuBarHint()
        }

        // The event tap can only be created once the process is trusted for
        // Accessibility. Register immediately if it already is; otherwise just poll
        // until permission is granted (TCC grants apply without relaunch, but only
        // a retry picks them up). Deliberately no prompt here: the welcome window
        // surfaces the missing permission with its own Grant button, so launch
        // doesn't bombard the user with a second (system) dialog. The stale-grant
        // reset (tccutil + re-prompt) now runs from the Grant button, not here;
        // Settings → Reset remains the manual escape hatch.
        if AccessibilityManager.shared.checkPermissions() {
            HotkeyManager.shared.register()
        } else {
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

    // Fires when the user opens the app again (Finder, Launchpad, Spotlight)
    // while it's already running — with no Dock icon, "nothing happened" is the
    // confusing default. Re-show the welcome window and point at the menu bar.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        WelcomeWindowController.shared.show()
        MenuBarController.shared.showMenuBarHint()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        HotkeyManager.shared.unregister()
    }
}
