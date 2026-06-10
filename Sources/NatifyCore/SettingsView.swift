import SwiftUI
import AppKit
import Carbon

/// Polls Accessibility trust on a timer while the Settings window is open so the
/// indicator reflects grants made in System Settings without a relaunch. Mirrors
/// the launch-time polling in `AppDelegate` and re-arms the hotkey the moment
/// trust is (re)granted — needed after a Reset, which kills the live event tap.
final class PermissionState: ObservableObject {
    @Published var isTrusted = AccessibilityManager.shared.checkPermissions()
    private var timer: Timer?

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let trusted = AccessibilityManager.shared.checkPermissions()
            guard trusted != self.isTrusted else { return }
            self.isTrusted = trusted
            if trusted { HotkeyManager.shared.register() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

struct SettingsView: View {
    @AppStorage("prompt") private var prompt = Constants.prompt

    @AppStorage("shortcutKeyCode") private var keyCode = 3
    @AppStorage("shortcutModifierRaw") private var modifierRaw = 524_288

    @StateObject private var permission = PermissionState()

    var body: some View {
        Form {
            Section("Permission") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(permission.isTrusted ? Color.green : Color.red)
                        .frame(width: 10, height: 10)
                    Text(permission.isTrusted ? "Accessibility access granted" : "Accessibility access required")
                        .fontWeight(.medium)
                    Spacer()
                    if !permission.isTrusted {
                        Button("Open Accessibility Settings…") {
                            AccessibilityManager.shared.openAccessibilitySettings()
                        }
                        Button("Reset Permission") {
                            AccessibilityManager.shared.resetPermission()
                        }
                    }
                }
                if !permission.isTrusted {
                    Text("Natify needs Accessibility access to read the selected text in other apps and paste the rewrite back in place. Turn it on in System Settings; if the toggle is already on but the status stays red, click Reset Permission.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Keyboard Shortcut") {
                HStack {
                    Text("Trigger shortcut")
                    Spacer()
                    ShortcutRecorder(keyCode: $keyCode, modifierRaw: $modifierRaw)
                }
                Text("Select text in any app, then press this shortcut to rewrite it in place.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("System Prompt") {
                TextEditor(text: $prompt)
                    .font(.body)
                    .frame(minHeight: 120)
                HStack {
                    Text("This instruction is sent to the model with your selected text on every rewrite.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Reset to Default") { prompt = Constants.prompt }
                        .disabled(prompt == Constants.prompt)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 440)
        .onAppear { permission.start() }
        .onDisappear { permission.stop() }
        .onChange(of: keyCode) { _ in
            HotkeyManager.shared.updateShortcut(keyCode: keyCode, modifierRaw: modifierRaw)
        }
        .onChange(of: modifierRaw) { _ in
            HotkeyManager.shared.updateShortcut(keyCode: keyCode, modifierRaw: modifierRaw)
        }
    }
}

struct ShortcutRecorder: View {
    @Binding var keyCode: Int
    @Binding var modifierRaw: Int
    @State private var isRecording = false
    @State private var keyMonitor: Any?
    @State private var mouseMonitor: Any?
    @State private var cancelledByMouse = false

    var body: some View {
        Button(action: buttonAction) {
            HStack(spacing: 4) {
                if isRecording {
                    Image(systemName: "keyboard")
                    Text("Press shortcut...")
                } else {
                    Text(shortcutDisplayString)
                }
            }
            .frame(minWidth: 140, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .onDisappear(perform: stopMonitoring)
    }

    private var shortcutDisplayString: String {
        let flags = CGEventFlags(rawValue: UInt64(modifierRaw))
        var parts = ""
        if flags.contains(.maskControl) { parts += "⌃" }
        if flags.contains(.maskAlternate) { parts += "⌥" }
        if flags.contains(.maskShift) { parts += "⇧" }
        if flags.contains(.maskCommand) { parts += "⌘" }
        parts += keyName(for: UInt16(keyCode))
        return parts.isEmpty ? "Click to set" : parts
    }

    private func buttonAction() {
        if cancelledByMouse {
            cancelledByMouse = false
            return
        }
        isRecording ? stopMonitoring() : startRecording()
    }

    private func startRecording() {
        isRecording = true

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
            DispatchQueue.main.async {
                guard self.isRecording else { return }
                if event.keyCode == 0x35 {
                    self.stopMonitoring()
                    return
                }
                keyCode = Int(event.keyCode)
                modifierRaw = Int(event.modifierFlags.rawValue)
                self.stopMonitoring()
            }
            return nil
        }

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [self] event in
            if isRecording {
                cancelledByMouse = true
                DispatchQueue.main.async { self.stopMonitoring() }
            }
            return event
        }
    }

    private func stopMonitoring() {
        isRecording = false
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
    }
}

private func keyName(for keyCode: UInt16) -> String {
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let layoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else {
        return fallbackKeyName(for: keyCode)
    }
    let cfData = unsafeBitCast(layoutData, to: CFData.self)
    let ptr = CFDataGetBytePtr(cfData)
    let layout = ptr?.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { $0 }
    guard let layout else { return fallbackKeyName(for: keyCode) }

    var deadKeyState: UInt32 = 0
    var length = 0
    var chars = [UniChar](repeating: 0, count: 4)

    let state = UCKeyTranslate(
        layout,
        keyCode,
        UInt16(kUCKeyActionDown),
        0,
        UInt32(LMGetKbdType()),
        OptionBits(kUCKeyTranslateNoDeadKeysBit),
        &deadKeyState,
        4,
        &length,
        &chars
    )

    if state == noErr, length > 0 {
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
    return fallbackKeyName(for: keyCode)
}

private func fallbackKeyName(for keyCode: UInt16) -> String {
    switch keyCode {
    case  0: "A"; case  1: "S"; case  2: "D"; case  3: "F"
    case  4: "H"; case  5: "G"; case  6: "Z"; case  7: "X"
    case  8: "C"; case  9: "V"; case 11: "B"; case 12: "Q"
    case 13: "W"; case 14: "E"; case 15: "R"; case 16: "Y"
    case 17: "T"; case 18: "1"; case 19: "2"; case 20: "3"
    case 21: "4"; case 22: "6"; case 23: "5"; case 24: "="
    case 25: "9"; case 26: "7"; case 27: "-"; case 28: "8"
    case 29: "0"; case 30: "]"; case 31: "O"; case 32: "U"
    case 33: "["; case 34: "I"; case 35: "P"; case 37: "L"
    case 38: "J"; case 39: "'"; case 40: "K"; case 41: ";"
    case 42: "\\"; case 43: ","; case 44: "/"; case 45: "N"
    case 46: "M"; case 47: "."
    case 48: "⇥"; case 49: "␣"; case 50: "`"; case 51: "⌫"
    case 53: "⎋"; case 123: "←"; case 124: "→"
    case 125: "↓"; case 126: "↑"
    default: keyCode < 128 ? String(UnicodeScalar(0x40 + keyCode)!) : "?"
    }
}

class ShortcutHostingView<Content: View>: NSHostingView<Content> {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "x":
            NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil); return true
        case "c":
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil); return true
        case "v":
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil); return true
        case "a":
            NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: nil); return true
        case "z":
            if event.modifierFlags.contains(.shift) {
                NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
            } else {
                NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
            }
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }
}

class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Natify Settings"
        window.contentView = ShortcutHostingView(rootView: SettingsView())
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
