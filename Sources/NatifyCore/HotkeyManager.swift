import Cocoa

public class HotkeyManager {
    public static let shared = HotkeyManager()
    private var monitor: GlobalHotkeyMonitor?

    private init() {}

    @discardableResult
    public func register() -> Bool {
        let keyCode = UserDefaults.standard.object(forKey: "shortcutKeyCode") as? Int ?? 3
        let modifierRaw = UserDefaults.standard.object(forKey: "shortcutModifierRaw") as? Int ?? 524288
        return startMonitor(keyCode: keyCode, modifierRaw: modifierRaw)
    }

    func updateShortcut(keyCode: Int, modifierRaw: Int) {
        // Restart the tap if there is no monitor or the existing one is dead (a previous
        // start() failed because Accessibility permission wasn't granted yet). Otherwise
        // just update the matched combo in place.
        if let monitor, monitor.isActive {
            monitor.update(keyCode: keyCode, modifierRaw: modifierRaw)
        } else {
            startMonitor(keyCode: keyCode, modifierRaw: modifierRaw)
        }
    }

    public func unregister() {
        monitor?.stop()
        monitor = nil
    }

    @discardableResult
    private func startMonitor(keyCode: Int, modifierRaw: Int) -> Bool {
        let m = GlobalHotkeyMonitor(keyCode: keyCode, modifierRaw: modifierRaw)
        let started = m.start()
        monitor = m
        return started
    }
}
