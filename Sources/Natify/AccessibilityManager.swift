import Cocoa
import ApplicationServices

class AccessibilityManager {
    static let shared = AccessibilityManager()

    func checkPermissions() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    func requestPermissions() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    func natifySelectedText() {
        guard checkPermissions() else {
            requestPermissions()
            return
        }

        guard let app = frontmostApp(),
              let focusedElement = focusedElement(from: app),
              let selectedText = selectedText(from: focusedElement),
              !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            NSSound.beep()
            return
        }

        APIService.shared.natify(selectedText) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let natifiedText):
                    self?.replaceText(in: focusedElement, with: natifiedText)
                case .failure:
                    NSSound.beep()
                }
            }
        }
    }

    private func frontmostApp() -> AXUIElement? {
        guard let pid = NSWorkspace.shared.runningApplications.first(where: { $0.isActive })?.processIdentifier else {
            return nil
        }
        return AXUIElementCreateApplication(pid)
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
        if result != .success {
            replaceViaFullValue(element: element, newText: text)
        }
    }

    private func replaceViaFullValue(element: AXUIElement, newText: String) {
        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue) == .success,
              let rangeValue,
              CFGetTypeID(rangeValue) == AXValueGetTypeID()
        else {
            NSSound.beep()
            return
        }

        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeValue as! AXValue, .cfRange, &range) else {
            NSSound.beep()
            return
        }

        var fullValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &fullValue) == .success,
              let fullText = fullValue as? String
        else {
            NSSound.beep()
            return
        }

        let nsFullText = fullText as NSString
        guard range.location + range.length <= nsFullText.length else {
            NSSound.beep()
            return
        }

        let natified = nsFullText.replacingCharacters(
            in: NSRange(location: range.location, length: range.length),
            with: newText
        )
        AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, natified as CFTypeRef)

        var newCursor = CFRange(location: range.location + (newText as NSString).length, length: 0)
        if let axRange = AXValueCreate(.cfRange, &newCursor) {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, axRange as CFTypeRef)
        }
    }
}
