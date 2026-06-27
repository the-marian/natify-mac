import AppKit
import Sparkle

/// Owns Sparkle's updater. Lives in the executable target (not NatifyCore) so
/// the Sparkle framework never has to be linked into the test target.
///
/// `SPUStandardUpdaterController` starts the updater and drives the background
/// checks on the `SUScheduledCheckInterval` from Info.plist; it also exposes the
/// `checkForUpdates:` action that the menu bar's "Check for Updates…" item
/// targets.
final class UpdaterController: NSObject, SPUStandardUserDriverDelegate {
    private(set) var controller: SPUStandardUpdaterController!

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: self
        )
    }

    /// The action the "Check for Updates…" menu item should invoke. Targeting
    /// the controller directly (rather than a closure) lets Sparkle enable and
    /// disable the item via `validateMenuItem` while a check is in flight.
    var checkForUpdatesAction: Selector { #selector(SPUStandardUpdaterController.checkForUpdates(_:)) }

    // MARK: SPUStandardUserDriverDelegate

    // Natify is LSUIElement (no Dock icon), so it's usually inactive when a
    // scheduled check surfaces an update — the alert/update window would open
    // behind the frontmost app. Pull the app forward before Sparkle shows UI.
    func standardUserDriverWillShowModalAlert() {
        NSApp.activate(ignoringOtherApps: true)
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        if handleShowingUpdate {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
