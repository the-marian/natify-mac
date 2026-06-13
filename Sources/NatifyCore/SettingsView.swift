import SwiftUI
import AppKit
import Carbon
import ServiceManagement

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

/// Wraps `SMAppService.mainApp` so Settings can offer a launch-at-login toggle.
/// Registration fails outside a real .app bundle (e.g. a bare `swift build`
/// binary), so failures surface in the row's subtitle instead of crashing.
final class LoginItemState: ObservableObject {
    @Published var isEnabled = SMAppService.mainApp.status == .enabled
    @Published var errorMessage: String?

    func setEnabled(_ enable: Bool) {
        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}

struct SettingsView: View {
    @AppStorage(RewriteStyle.defaultsKey) private var styleRaw = RewriteStyle.polish.rawValue
    @State private var prompt = RewriteStyle.current().activePrompt()

    @AppStorage("shortcutKeyCode") private var keyCode = 3
    @AppStorage("shortcutModifierRaw") private var modifierRaw = 524_288

    @StateObject private var permission = PermissionState()
    @StateObject private var loginItem = LoginItemState()

    private var style: RewriteStyle {
        RewriteStyle(rawValue: styleRaw) ?? .polish
    }

    var body: some View {
        VStack(spacing: 16) {
            generalCard
            promptCard
        }
        .padding(20)
        .frame(width: 520, height: 620)
        .onAppear {
            permission.start()
            prompt = style.activePrompt()
        }
        .onDisappear { permission.stop() }
        .onChange(of: keyCode) { _ in
            HotkeyManager.shared.updateShortcut(keyCode: keyCode, modifierRaw: modifierRaw)
        }
        .onChange(of: modifierRaw) { _ in
            HotkeyManager.shared.updateShortcut(keyCode: keyCode, modifierRaw: modifierRaw)
        }
        // The editor shows the prompt of whichever style is selected (the style
        // can also change from the menu bar submenu), so swap its text on a
        // style change and persist edits under the selected style's own key.
        .onChange(of: styleRaw) { _ in
            prompt = style.activePrompt()
        }
        .onChange(of: prompt) { _ in
            if prompt == style.defaultPrompt {
                // Keep unmodified styles on the built-in default so prompt
                // improvements shipped in updates reach them.
                UserDefaults.standard.removeObject(forKey: style.promptKey)
            } else {
                UserDefaults.standard.set(prompt, forKey: style.promptKey)
            }
        }
    }

    private var generalCard: some View {
        SettingsCard {
            SettingsRow(
                symbol: permission.isTrusted ? "checkmark" : "hand.raised.fill",
                tint: permission.isTrusted ? .green : .orange,
                title: "Accessibility access",
                subtitle: permission.isTrusted
                    ? "Granted — Natify can read and replace your selection."
                    : "Required to read the selected text and paste the rewrite back. If the toggle in System Settings is already on but this stays off, click Reset."
            ) {
                if permission.isTrusted {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                } else {
                    Button("Reset") {
                        AccessibilityManager.shared.resetPermission()
                    }
                    // Like the welcome window's Grant button: deep-links the pane
                    // (the requestPermissions() dialog duplicates it), but first
                    // clears a stale grant via tccutil if the rebuild signature no
                    // longer matches the TCC row.
                    Button("Grant…") {
                        AccessibilityManager.shared.grantAccess()
                    }
                }
            }

            SettingsDivider()

            SettingsRow(
                symbol: "keyboard.fill",
                tint: .blue,
                title: "Keyboard shortcut",
                subtitle: "Press it with text selected in any app to rewrite it in place."
            ) {
                ShortcutRecorder(keyCode: $keyCode, modifierRaw: $modifierRaw)
            }

            SettingsDivider()

            SettingsRow(
                symbol: "power",
                tint: .purple,
                title: "Start at login",
                subtitle: loginItem.errorMessage ?? "Keep Natify ready in the menu bar after a restart."
            ) {
                Toggle("", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { loginItem.setEnabled($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }
        }
    }

    private var promptCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                SettingsRow(
                    symbol: "wand.and.stars",
                    tint: .indigo,
                    title: "Rewrite style",
                    subtitle: style.summary
                ) {
                    Picker("", selection: $styleRaw) {
                        ForEach(RewriteStyle.allCases) { style in
                            Text(style.displayName).tag(style.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }

                SettingsDivider()

                SettingsRow(
                    symbol: "text.quote",
                    tint: .teal,
                    title: "\(style.displayName) instructions",
                    subtitle: "Sent to the model with your selected text. Each style keeps its own instructions."
                ) {
                    Button("Reset to Default") { prompt = style.defaultPrompt }
                        .disabled(prompt == style.defaultPrompt)
                }

                TextEditor(text: $prompt)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(maxHeight: .infinity)
                    .background(
                        Color(nsColor: .textBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08))
                    )
                    .padding([.horizontal, .bottom], 14)
            }
        }
    }
}

/// The grouped-card container shared by the Settings rows — same visual
/// language as the welcome window's callouts.
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(
                Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06))
            )
    }
}

struct SettingsDivider: View {
    var body: some View {
        Divider().padding(.leading, 56)
    }
}

/// One icon-tile row: colored symbol, title + caption, trailing control.
struct SettingsRow<Trailing: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.medium)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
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
        let parts = ShortcutDisplay.string(keyCode: keyCode, modifierRaw: modifierRaw)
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

/// Renders a stored shortcut (key code + modifier flags) as "⌥F"-style text.
/// Shared by the Settings recorder, the welcome window, and the menu bar hint.
enum ShortcutDisplay {
    static func string(keyCode: Int, modifierRaw: Int) -> String {
        let flags = CGEventFlags(rawValue: UInt64(modifierRaw))
        var parts = ""
        if flags.contains(.maskControl) { parts += "⌃" }
        if flags.contains(.maskAlternate) { parts += "⌥" }
        if flags.contains(.maskShift) { parts += "⇧" }
        if flags.contains(.maskCommand) { parts += "⌘" }
        parts += keyName(for: UInt16(keyCode))
        return parts
    }

    static func current() -> String {
        let defaults = UserDefaults.standard
        let keyCode = defaults.object(forKey: "shortcutKeyCode") as? Int ?? 3
        let modifierRaw = defaults.object(forKey: "shortcutModifierRaw") as? Int ?? 524_288
        return string(keyCode: keyCode, modifierRaw: modifierRaw)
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
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 620),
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
