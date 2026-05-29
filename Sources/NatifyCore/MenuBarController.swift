import AppKit

public class MenuBarController {
    public static let shared = MenuBarController()
    private let statusItem: NSStatusItem

    private init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "textformat.abc", accessibilityDescription: "Natify")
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
}
