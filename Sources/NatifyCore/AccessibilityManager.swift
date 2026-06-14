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

    /// Drives the "Grant Access" buttons (welcome window + Settings). The button
    /// is only shown while untrusted, so reaching here means `checkPermissions()`
    /// is false. Always clear the TCC entry via `tccutil` and re-prompt: if the
    /// existing grant is *stale* (a rebuild changed the signature, so System
    /// Settings shows the toggle ON but `AXIsProcessTrusted()` says no and
    /// flipping it does nothing) the reset is the only escape, and the re-prompt
    /// recreates a row matching the running binary. If there's no entry yet
    /// (fresh install) the reset is a harmless no-op and the prompt creates the
    /// row, so the user doesn't have to hunt for the "+" button. We can't read
    /// the toggle state to tell the two apart, and we mustn't depend on having
    /// once recorded trust — a grant that's stale from this build's very first
    /// launch never got the chance to record it.
    public func grantAccess() {
        guard !checkPermissions() else {
            openAccessibilitySettings()
            return
        }
        resetPermission()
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

        // Read the focused element up front; we keep it for the plain-text
        // native-AX write path (browsers/Electron return nil here and fall to paste).
        var axElement: AXUIElement?
        if let element = focusedElement(from: app) {
            logEvent("Focused element role: \(elementRole(element))")
            axElement = element
        } else {
            logEvent("• Could not read focused UI element (kAXFocusedUIElementAttribute).")
        }

        // Capture the selection by synthesising ⌘C. Unlike kAXSelectedTextAttribute
        // (plain text only), the clipboard carries the app's rich flavours (RTF/HTML)
        // — the only way to see, and later restore, lists, bold, underline, and
        // links. We read both the plain string (for the LLM) and an attributed
        // string (to re-apply formatting after the rewrite). Falls back to the AX
        // selected-text string if the copy yields nothing.
        var plain: String
        var attributed: NSAttributedString?
        if let captured = captureSelectionViaClipboard(),
           !captured.plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            logEvent("✓ Captured selection via ⌘C (\(captured.plain.count) chars).")
            let resolved = SelectionInput.resolve(rawPlain: captured.plain, attributed: captured.attributed)
            plain = resolved.plain
            attributed = resolved.attributedToPreserve
            if attributed != nil {
                logEvent("• Rich formatting detected — preserving it on write-back.")
            }
        } else if let element = axElement, let text = selectedText(from: element),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            logEvent("• ⌘C empty — falling back to kAXSelectedTextAttribute string.")
            plain = text
        } else {
            logEvent("✗ No selection could be read (⌘C and AX both empty). Is any text actually selected?")
            NSSound.beep()
            return
        }

        logEvent("✓ Selection (\(plain.count) chars): \"\(TextPreview.format(plain))\"")
        logEvent("Sending to API…")

        let originalPlain = plain
        let apiStart = Date()
        APIService.shared.natify(plain) { [weak self] result in
            let proxyMs = Date().timeIntervalSince(apiStart) * 1000
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let response):
                    let natifiedText = response.text
                    logEvent("✓ API returned (\(natifiedText.count) chars) in \(Self.ms(proxyMs)): \"\(TextPreview.format(natifiedText))\"")
                    self.writeNatified(natifiedText,
                                       attributed: attributed,
                                       originalPlain: originalPlain,
                                       axElement: axElement,
                                       isChromium: isChromium)
                    let e2eMs = Date().timeIntervalSince(triggeredAt) * 1000
                    let localMs = e2eMs - proxyMs
                    // The proxy round trip (proxyMs) splits into the upstream LLM
                    // call it reports back and the client↔proxy network leg.
                    let providerMs = response.providerLatencyMs
                    let networkMs = max(0, proxyMs - providerMs)
                    logEvent("⏱ Latency — e2e \(Self.ms(e2eMs)) (proxy \(Self.ms(proxyMs)): provider \(Self.ms(providerMs)) + network \(Self.ms(networkMs)); local \(Self.ms(localMs)))")
                case .failure(let error):
                    logEvent("✗ API failed after \(Self.ms(proxyMs)): \(error.localizedDescription)")
                    NSSound.beep()
                }
            }
        }
    }

    /// Routes the rewritten text to the correct write path. When the selection
    /// carried real formatting, we re-apply it to the rewrite and paste rich
    /// (RTF/HTML) — the Accessibility write can only carry plain text. Otherwise we
    /// keep the proven plain paths: native AX, or synthetic paste for Chromium /
    /// when no usable AX element was available.
    private func writeNatified(_ natified: String,
                               attributed: NSAttributedString?,
                               originalPlain: String,
                               axElement: AXUIElement?,
                               isChromium: Bool) {
        if let attributed, shouldReapplyFormatting(originalPlain: originalPlain, natified: natified) {
            let styled = AttributeTransfer.reapply(attributed, polishedPlain: natified)
            replaceViaRichPaste(styled)
            return
        }

        // Chromium/Electron apps read fine through AX but silently drop the AX
        // write (returning .success), so they must use the paste path even though
        // we hold a usable element. WriteStrategy is the single source of truth.
        let strategy = WriteStrategy.choose(hasUsableAXElement: axElement != nil,
                                            isChromium: isChromium)
        switch strategy {
        case .nativeAX where axElement != nil:
            replaceText(in: axElement!, with: natified)
        default:
            replaceViaPaste(natified)
        }
    }

    /// Guards the formatting transfer against a wildly divergent rewrite (a refusal
    /// that slipped through, or a full rephrase): if the lengths differ by more than
    /// 3×, the diff-based attribute mapping would be meaningless, so we paste plain.
    private func shouldReapplyFormatting(originalPlain: String, natified: String) -> Bool {
        let o = originalPlain.utf16.count
        let n = natified.utf16.count
        guard o > 0, n > 0 else { return false }
        return Double(max(o, n)) / Double(min(o, n)) <= 3.0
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

    /// A selection captured off the pasteboard: the plain text plus, when the app
    /// supplied a rich flavour (RTF/HTML), an attributed string carrying its
    /// formatting.
    private struct ClipboardSelection {
        let plain: String
        let attributed: NSAttributedString?
    }

    /// Captures the current selection by synthesising ⌘C and reading the
    /// pasteboard, then restores the previous clipboard. Returns nil if the copy
    /// produced nothing (no selection, or the app didn't respond in time).
    private func captureSelectionViaClipboard() -> ClipboardSelection? {
        logEvent("→ ⌘C clipboard capture…")
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        let beforeCount = pasteboard.changeCount

        sendCommandKey(CGKeyCode(kVK_ANSI_C))

        // Poll for the target app to write the copied text. A tight 2 ms cadence
        // means we detect the write almost as soon as the app posts it, instead of
        // sitting out up to a full coarse interval — the poll granularity is pure
        // added latency on the Chrome/Electron ⌘C path. The spin is bounded by the
        // 400 ms deadline and only runs for the handful of ms the copy takes.
        var changed = false
        let deadline = Date().addingTimeInterval(0.4)
        while Date() < deadline {
            if pasteboard.changeCount != beforeCount {
                changed = true
                break
            }
            usleep(2_000) // 2 ms
        }

        let result: ClipboardSelection?
        if changed {
            result = ClipboardSelection(plain: pasteboard.string(forType: .string) ?? "",
                                        attributed: readAttributedString(from: pasteboard))
        } else {
            logEvent("• ⌘C produced no clipboard change within 400 ms.")
            result = nil
        }

        // Restore the user's original clipboard.
        pasteboard.clearContents()
        if let saved {
            pasteboard.setString(saved, forType: .string)
        }
        return result
    }

    /// Reads the richest attributed-string representation the pasteboard offers
    /// (RTFD/RTF/HTML), normalised so list markers live in the list attribute rather
    /// than the text (see `RichText.normalizedForEditing`); nil if it only holds
    /// plain text. The text-system conversions are backed by WebKit and must run on
    /// the main thread, so we hop there when needed.
    private func readAttributedString(from pasteboard: NSPasteboard) -> NSAttributedString? {
        let work: () -> NSAttributedString? = {
            guard let raw = pasteboard.readObjects(forClasses: [NSAttributedString.self], options: nil)?.first as? NSAttributedString else {
                return nil
            }
            return RichText.normalizedForEditing(raw)
        }
        return Thread.isMainThread ? work() : DispatchQueue.main.sync(execute: work)
    }

    /// Replaces the current selection with formatted text by writing RTF, HTML, and
    /// plain flavours to the pasteboard and synthesising ⌘V — every target app then
    /// picks the richest flavour it understands (RTF for Notes/Mail/TextEdit, HTML
    /// for browsers/Electron, plain as the floor). Restores the prior clipboard.
    private func replaceViaRichPaste(_ attributed: NSAttributedString) {
        logEvent("→ Rich paste: writing RTF + HTML + plain to clipboard and sending ⌘V.")
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        let fullRange = NSRange(location: 0, length: attributed.length)
        let rtf = try? attributed.data(from: fullRange,
                                       documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let html = try? attributed.data(from: fullRange,
                                        documentAttributes: [.documentType: NSAttributedString.DocumentType.html])

        pasteboard.clearContents()
        pasteboard.declareTypes([.rtf, .html, .string], owner: nil)
        if let rtf { pasteboard.setData(rtf, forType: .rtf) }
        if let html { pasteboard.setData(html, forType: .html) }
        pasteboard.setString(attributed.string, forType: .string)

        sendCommandKey(CGKeyCode(kVK_ANSI_V))
        logEvent("✓ ⌘V posted (rich). (If formatting is lost, the app may have taken the plain flavour.)")

        // Restore the user's clipboard once the paste has had time to land.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            pasteboard.clearContents()
            if let saved {
                pasteboard.setString(saved, forType: .string)
            }
        }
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
    ///
    /// Plain text only: a contenteditable surface (Chromium/Electron, e.g. Claude)
    /// strips an HTML flavour's `<br>`/paragraph breaks and smashes the whole thing
    /// onto one line, whereas the plain string keeps the newlines. We can't beat the
    /// editor's collapsing of *consecutive* blank lines, but plain is strictly better
    /// than HTML here.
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
    /// out its whole timeout. `CommandKeystroke` builds the balanced sequence whose
    /// final event clears the flags; see it (and `CommandKeystrokeTests`) for why.
    private func sendCommandKey(_ keyCode: CGKeyCode) {
        waitForModifierKeysReleased()
        let source = CGEventSource(stateID: .combinedSessionState)
        for event in CommandKeystroke.events(for: keyCode) {
            let cgEvent = CGEvent(keyboardEventSource: source, virtualKey: event.keyCode, keyDown: event.keyDown)
            cgEvent?.flags = event.flags
            cgEvent?.post(tap: .cgSessionEventTap)
        }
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
