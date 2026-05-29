import Cocoa
import os.log

final class GlobalHotkeyMonitor {
    private static let log = Logger(subsystem: "com.marian.natify", category: "Hotkey")

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private var keyCode: Int
    private var modifierRaw: Int

    /// `true` when an event tap has been created and enabled.
    var isActive: Bool { eventTap != nil }

    init(keyCode: Int, modifierRaw: Int) {
        self.keyCode = keyCode
        self.modifierRaw = modifierRaw
    }

    /// Creates and enables the event tap. Returns `true` on success. Fails (returns
    /// `false`) when the process is not trusted for Accessibility.
    @discardableResult
    func start() -> Bool {
        stop()

        let eventMask = (1 << CGEventType.keyDown.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: Self.callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Self.log.error("CGEvent.tapCreate returned nil — is Accessibility permission granted?")
            return false
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Self.log.info("Hotkey event tap active (keyCode=\(self.keyCode), modifierRaw=\(self.modifierRaw))")
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    func update(keyCode: Int, modifierRaw: Int) {
        self.keyCode = keyCode
        self.modifierRaw = modifierRaw
    }

    private static let callback: CGEventTapCallBack = { proxy, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<GlobalHotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()

        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap = monitor.eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return nil

        case .keyDown:
            let modifierMask =
                CGEventFlags.maskCommand.rawValue
                | CGEventFlags.maskAlternate.rawValue
                | CGEventFlags.maskControl.rawValue
                | CGEventFlags.maskShift.rawValue

            let eventKeyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let eventModifiers = event.flags.rawValue & modifierMask
            let targetModifiers = UInt64(monitor.modifierRaw) & modifierMask

            guard Int(eventKeyCode) == monitor.keyCode, eventModifiers == targetModifiers else {
                return Unmanaged.passUnretained(event)
            }

            DispatchQueue.main.async {
                AccessibilityManager.shared.natifySelectedText()
            }
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    deinit {
        stop()
    }
}
