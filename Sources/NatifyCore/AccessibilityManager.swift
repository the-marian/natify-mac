import Cocoa
import ApplicationServices
import Carbon.HIToolbox

public class AccessibilityManager {
    public static let shared = AccessibilityManager()

    public func checkPermissions() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    public func requestPermissions() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// Opens System Settings directly on the Privacy → Accessibility pane so the
    /// user can grant (or re-add) Natify without hunting through the UI.
    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Clears Natify's stale Accessibility grant via `tccutil`, then re-prompts.
    ///
    /// Ad-hoc rebuilds change the binary's code signature, leaving a TCC entry
    /// that shows as enabled but no longer matches the running binary (so
    /// `checkPermissions()` returns false). Resetting removes that entry and the
    /// fresh prompt re-registers the current binary — automating the manual
    /// "remove and re-add" the user would otherwise do in System Settings.
    public func resetPermission() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", Constants.bundleIdentifier]
        do {
            try process.run()
            process.waitUntilExit()
            logEvent("tccutil reset Accessibility \(Constants.bundleIdentifier) → exit \(process.terminationStatus)")
        } catch {
            logEvent("✗ tccutil reset failed to launch: \(error.localizedDescription)")
        }
        requestPermissions()
    }

    func natifySelectedText() {
        // Stamp the trigger instant here, before the thread hop, so the end-to-end
        // latency we report covers the user's full wait from keypress to text write.
        let triggeredAt = Date()
        // Run off the main thread. The body may briefly block while waiting for the
        // trigger modifiers to be released; blocking the main thread would freeze
        // the hotkey event tap (it lives on the main run loop), which lets the
        // held-down ⌥F auto-repeat leak through to the app as stray "ƒ" characters.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.performNatify(triggeredAt: triggeredAt)
        }
    }

    private func performNatify(triggeredAt: Date) {
        logEvent("Hotkey fired — natifySelectedText()")

        guard checkPermissions() else {
            logEvent("✗ Accessibility permission not granted — prompting.")
            requestPermissions()
            return
        }

        guard let app = frontmostApp() else {
            logEvent("✗ No frontmost application found.")
            NSSound.beep()
            return
        }
        logEvent("Frontmost app: \(frontmostAppName())")

        // Chromium-based apps (Chrome, Electron) hide their AX tree until a client
        // asks for it via this attribute. Harmless for other apps. Accepting it
        // also identifies the app as Chromium, whose AX write is a no-op (see below).
        let isChromium = enableManualAccessibility(app)

        // Fast path: read the selection straight from the focused AX element. When
        // that element is usable, we keep it so the AX write paths can run.
        var axElement: AXUIElement?
        var selection: String?

        if let element = focusedElement(from: app) {
            logEvent("Focused element role: \(elementRole(element))")
            if let text = selectedText(from: element) {
                axElement = element
                selection = text
            } else {
                logEvent("• kAXSelectedTextAttribute returned no string on the focused element.")
            }
        } else {
            logEvent("• Could not read focused UI element (kAXFocusedUIElementAttribute). Will try ⌘C clipboard capture.")
        }

        // Fallback: capture the selection by synthesising ⌘C and reading the
        // clipboard. Works in browsers/Electron where AX read fails. Since AX is
        // not usable here, force the paste path for the write by clearing axElement.
        if selection == nil || selection!.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            axElement = nil
            if let text = selectedTextViaClipboard() {
                logEvent("✓ Captured selection via ⌘C (\(text.count) chars).")
                selection = text
            }
        }

        guard let selectedText = selection,
              !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            logEvent("✗ No selection could be read (AX and ⌘C both empty). Is any text actually selected?")
            NSSound.beep()
            return
        }

        logEvent("✓ Selection (\(selectedText.count) chars): \"\(TextPreview.format(selectedText))\"")
        logEvent("Sending to API…")

        // Chromium/Electron apps read fine through AX but silently drop the AX
        // write (returning .success), so they must use the paste path even though
        // we hold a usable element. WriteStrategy is the single source of truth.
        let strategy = WriteStrategy.choose(hasUsableAXElement: axElement != nil,
                                            isChromium: isChromium)

        let apiStart = Date()
        APIService.shared.natify(selectedText) { [weak self] result in
            let apiMs = Date().timeIntervalSince(apiStart) * 1000
            DispatchQueue.main.async {
                switch result {
                case .success(let natifiedText):
                    logEvent("✓ API returned (\(natifiedText.count) chars) in \(Self.ms(apiMs)): \"\(TextPreview.format(natifiedText))\"")
                    switch strategy {
                    case .nativeAX where axElement != nil:
                        self?.replaceText(in: axElement!, with: natifiedText)
                    default:
                        self?.replaceViaPaste(natifiedText)
                    }
                    let e2eMs = Date().timeIntervalSince(triggeredAt) * 1000
                    logEvent("⏱ Latency — e2e \(Self.ms(e2eMs)) (Groq API \(Self.ms(apiMs)), local \(Self.ms(e2eMs - apiMs)))")
                case .failure(let error):
                    logEvent("✗ API failed after \(Self.ms(apiMs)): \(error.localizedDescription)")
                    NSSound.beep()
                }
            }
        }
    }

    /// Formats a millisecond duration for the log: "842 ms" or "1.23 s".
    private static func ms(_ value: Double) -> String {
        value >= 1000
            ? String(format: "%.2f s", value / 1000)
            : String(format: "%.0f ms", value)
    }

    private func frontmostApp() -> AXUIElement? {
        guard let pid = NSWorkspace.shared.runningApplications.first(where: { $0.isActive })?.processIdentifier else {
            return nil
        }
        return AXUIElementCreateApplication(pid)
    }

    private func frontmostAppName() -> String {
        let app = NSWorkspace.shared.runningApplications.first(where: { $0.isActive })
        return app?.localizedName ?? "(unknown)"
    }

    /// Asks a Chromium-based app to build and expose its accessibility tree.
    /// No-op effect on apps that don't recognise the attribute. Returns true when
    /// the app accepted the attribute, which marks it as Chromium/Electron.
    private func enableManualAccessibility(_ app: AXUIElement) -> Bool {
        let result = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        logEvent("Requested AXManualAccessibility (\(AXErrorName.string(for: result))).")
        return result == .success
    }

    /// Captures the current selection by synthesising ⌘C and reading the
    /// pasteboard, then restores the previous clipboard. Returns nil if the copy
    /// produced nothing (no selection, or the app didn't respond in time).
    private func selectedTextViaClipboard() -> String? {
        logEvent("→ ⌘C clipboard capture…")
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        let beforeCount = pasteboard.changeCount

        sendCommandKey(CGKeyCode(kVK_ANSI_C))

        // Poll briefly for the target app to write the copied text.
        var copied: String?
        let deadline = Date().addingTimeInterval(0.4)
        while Date() < deadline {
            if pasteboard.changeCount != beforeCount {
                copied = pasteboard.string(forType: .string)
                break
            }
            usleep(15_000) // 15 ms
        }

        if copied == nil {
            logEvent("• ⌘C produced no clipboard change within 400 ms.")
        }

        // Restore the user's original clipboard.
        pasteboard.clearContents()
        if let saved {
            pasteboard.setString(saved, forType: .string)
        }
        return copied
    }

    private func elementRole(_ element: AXUIElement) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success,
              let role = value as? String else { return "(unknown)" }
        return role
    }

    private func focusedElement(from app: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value)
        guard result == .success, let element = value else { return nil }
        return (element as! AXUIElement)
    }

    private func selectedText(from element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value)
        guard result == .success, let text = value as? String else { return nil }
        return text
    }

    private func replaceText(in element: AXUIElement, with text: String) {
        let result = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFTypeRef)
        if result == .success {
            logEvent("✓ Replaced via kAXSelectedTextAttribute (native AX path).")
        } else {
            logEvent("• kAXSelectedTextAttribute set failed (\(AXErrorName.string(for: result))) → trying full-value path.")
            replaceViaFullValue(element: element, newText: text)
        }
    }

    /// Replaces the current selection by writing `text` to the pasteboard and
    /// synthesising ⌘V. Works in apps (browsers, Electron) whose web content is
    /// read-only through the Accessibility API. Restores the prior clipboard.
    private func replaceViaPaste(_ text: String) {
        logEvent("→ Paste fallback: writing to clipboard and sending ⌘V.")
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        sendCommandKey(CGKeyCode(kVK_ANSI_V))
        logEvent("✓ ⌘V posted. (If nothing changed, the app may block synthetic paste or the field lost focus.)")

        // Restore the user's clipboard once the paste has had time to land.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            pasteboard.clearContents()
            if let saved {
                pasteboard.setString(saved, forType: .string)
            }
        }
    }

    /// Posts a Cmd-modified keystroke (e.g. ⌘C / ⌘V) via a session-level `CGEvent`.
    ///
    /// The trigger hotkey (e.g. ⌥F) means the user is usually still holding ⌥ when
    /// this runs. macOS merges those held hardware modifiers into our synthetic
    /// event, so ⌘C would actually arrive as ⌥⌘C and do nothing. We therefore wait
    /// for the modifier keys to be released first, then send with clean flags.
    ///
    /// We bracket the letter with an explicit Command key-down/up rather than just
    /// stamping `.maskCommand` on the letter events. A bare letter-up still carrying
    /// `.maskCommand` leaves the Command modifier *asserted* in
    /// `.combinedSessionState` (nothing ever posts a Command release), so the next
    /// `waitForModifierKeysReleased` reads that phantom Command as "held" and spins
    /// out its whole timeout. The trailing Command key-up with empty flags clears it.
    private func sendCommandKey(_ keyCode: CGKeyCode) {
        waitForModifierKeysReleased()
        let source = CGEventSource(stateID: .combinedSessionState)
        let cmd = CGKeyCode(kVK_Command)

        let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: cmd, keyDown: true)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: cmd, keyDown: false)

        cmdDown?.flags = .maskCommand
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        cmdUp?.flags = []   // Command released — leaves the session modifier state clean.

        cmdDown?.post(tap: .cgSessionEventTap)
        keyDown?.post(tap: .cgSessionEventTap)
        keyUp?.post(tap: .cgSessionEventTap)
        cmdUp?.post(tap: .cgSessionEventTap)
    }

    /// Blocks (briefly) until no command/option/control/shift key is physically
    /// held, so synthetic ⌘-keystrokes aren't contaminated by the trigger hotkey.
    ///
    /// Reads the live hardware modifier state via `CGEventSource.flagsState`, not
    /// `NSEvent.modifierFlags`: the latter only refreshes as the main thread
    /// processes events, so when this runs on a blocked main thread (the paste path
    /// dispatches the write to `DispatchQueue.main`) it stays frozen with the
    /// trigger's modifiers "held" and we spin out the full timeout. `flagsState`
    /// queries the window server directly, independent of any run loop.
    private func waitForModifierKeysReleased(timeout: TimeInterval = 0.25) {
        let tracked: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let isHeld = { !CGEventSource.flagsState(.combinedSessionState).intersection(tracked).isEmpty }
        guard isHeld() else { return }

        logEvent("• Waiting for modifier keys to be released before synthesising keystroke…")
        if ModifierGate.waitUntilClear(timeout: timeout, isHeld: isHeld) {
            logEvent("✓ Modifiers released.")
        } else {
            logEvent("• Modifiers still held after \(Int(timeout * 1000)) ms — sending anyway (may not register).")
        }
    }

    private func replaceViaFullValue(element: AXUIElement, newText: String) {
        var rangeValue: CFTypeRef?
        let rangeResult = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue)
        guard rangeResult == .success,
              let rangeValue,
              CFGetTypeID(rangeValue) == AXValueGetTypeID()
        else {
            logEvent("• Could not read kAXSelectedTextRangeAttribute (\(AXErrorName.string(for: rangeResult))) → paste fallback.")
            replaceViaPaste(newText)
            return
        }

        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeValue as! AXValue, .cfRange, &range) else {
            logEvent("• Could not decode CFRange from range value → paste fallback.")
            replaceViaPaste(newText)
            return
        }

        var fullValue: CFTypeRef?
        let valueResult = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &fullValue)
        guard valueResult == .success,
              let fullText = fullValue as? String
        else {
            logEvent("• Could not read kAXValueAttribute (\(AXErrorName.string(for: valueResult))) → paste fallback.")
            replaceViaPaste(newText)
            return
        }

        guard let spliced = TextSplice.apply(fullText: fullText, range: range, replacement: newText) else {
            logEvent("• Selection range out of bounds of full value → paste fallback.")
            replaceViaPaste(newText)
            return
        }

        let setResult = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, spliced.text as CFTypeRef)
        guard setResult == .success else {
            logEvent("• kAXValueAttribute set failed (\(AXErrorName.string(for: setResult))) → paste fallback.")
            replaceViaPaste(newText)
            return
        }

        logEvent("✓ Replaced via kAXValueAttribute (full-value path).")
        var newCursor = CFRange(location: spliced.cursor, length: 0)
        if let axRange = AXValueCreate(.cfRange, &newCursor) {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, axRange as CFTypeRef)
        }
    }
}
