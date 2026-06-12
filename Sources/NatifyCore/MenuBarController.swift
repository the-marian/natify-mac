import AppKit
import SwiftUI

public class MenuBarController {
    public static let shared = MenuBarController()
    private let statusItem: NSStatusItem
    private var hintPopover: NSPopover?

    private init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            let image = NSImage(named: "MenuBarIcon")
            image?.accessibilityDescription = "Natify"
            image?.isTemplate = true
            button.image = image
        }

        setupMenu()
    }

    private func setupMenu() {
        let menu = NSMenu()

        let natifyItem = NSMenuItem(
            title: "Natify Selected Text",
            action: #selector(natifyText),
            keyEquivalent: ""
        )
        natifyItem.target = self
        menu.addItem(natifyItem)

        menu.addItem(NSMenuItem.separator())

        let welcomeItem = NSMenuItem(
            title: "Welcome to Natify...",
            action: #selector(openWelcome),
            keyEquivalent: ""
        )
        welcomeItem.target = self
        menu.addItem(welcomeItem)

        let settingsItem = NSMenuItem(
            title: "Settings...",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let logItem = NSMenuItem(
            title: "Show Log...",
            action: #selector(openLog),
            keyEquivalent: "l"
        )
        logItem.target = self
        menu.addItem(logItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "Quit",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func natifyText() {
        AccessibilityManager.shared.natifySelectedText()
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func openLog() {
        LogWindowController.shared.show()
    }

    @objc private func openWelcome() {
        WelcomeWindowController.shared.show()
    }

    /// Shows the Shottr-style "the app lives up here" popover anchored to the
    /// status item. The small delay lets the status item settle into the menu
    /// bar (and the welcome window appear) before the arrow points at it.
    public func showMenuBarHint(after delay: TimeInterval = 0.5) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.presentHintPopover()
        }
    }

    private func presentHintPopover() {
        guard let button = statusItem.button, hintPopover?.isShown != true else { return }

        let popover = NSPopover()
        popover.behavior = .transient
        let host = NSHostingController(
            rootView: MenuBarHintView(shortcut: ShortcutDisplay.current()) { [weak self] in
                self?.hintPopover?.close()
            }
        )
        popover.contentViewController = host
        // NSPopover sizes *and positions* itself from the content view
        // controller's `preferredContentSize`, but `NSHostingController` reports
        // that as `.zero` until it's hosted in a window — so the popover would
        // anchor against a bogus size and drift down toward the centre of the
        // screen instead of sitting under the menu bar icon. Pin the size to the
        // SwiftUI view's fitting size so the anchor maths is correct from the
        // first frame.
        popover.contentSize = host.view.fittingSize
        hintPopover = popover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

        // Transient popovers stay up until the user clicks elsewhere; make sure
        // it never lingers forever if they walk away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak popover] in
            popover?.close()
        }
    }
}
