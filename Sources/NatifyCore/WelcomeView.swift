import SwiftUI
import AppKit

/// Purely informational, Shottr-style welcome for a menu-bar-only app.
/// All configuration happens in Settings — the welcome window only links there.
struct WelcomeView: View {
    @AppStorage("shortcutKeyCode") private var keyCode = 3
    @AppStorage("shortcutModifierRaw") private var modifierRaw = 524_288

    @StateObject private var permission = PermissionState()

    private var shortcut: String {
        ShortcutDisplay.string(keyCode: keyCode, modifierRaw: modifierRaw)
    }

    var body: some View {
        VStack(spacing: 20) {
            header
            shortcutCallout
            if !permission.isTrusted {
                permissionCallout
            }
            footer
        }
        .padding(28)
        .frame(width: 460)
        .onAppear { permission.start() }
        .onDisappear { permission.stop() }
        .onChange(of: permission.isTrusted) { _ in
            WelcomeWindowController.shared.resizeToFit()
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.33, green: 0.45, blue: 0.96),
                                     Color(red: 0.56, green: 0.33, blue: 0.91)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 76, height: 76)
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                Image(systemName: "textformat.abc")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(spacing: 5) {
                Text("Welcome to Natify")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text("Your writing, polished in place — anywhere on your Mac.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var shortcutCallout: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "keyboard")
                .font(.system(size: 26))
                .frame(width: 34)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                Text("One shortcut is all there is")
                    .fontWeight(.semibold)
                Text("Select text in any app and press **\(shortcut)** — Natify rewrites it right where it is, so it reads naturally.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.accentColor.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    /// Shown only while Accessibility is missing; `PermissionState` polls every
    /// second, so the section vanishes the moment the user grants access in
    /// System Settings. Launch deliberately never prompts — this is where the
    /// user opts in, on their own time.
    private var permissionCallout: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 26))
                .frame(width: 34)
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.red)
                            .frame(width: 8, height: 8)
                        Text("Accessibility access needed")
                            .fontWeight(.semibold)
                    }
                    Text("Turn on Natify under Privacy & Security → Accessibility so it can read and rewrite your selection. If Natify isn't in the list, click + and add it from Applications.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Deliberately no `requestPermissions()` here: its system dialog
                // ("Natify would like to control…" with Open System Settings /
                // Deny) is redundant when we deep-link the pane ourselves —
                // two windows for one action. The cost is that on a machine
                // where Natify was never prompted the list may lack a Natify
                // row, hence the "click +" hint above.
                Button("Grant Access…") {
                    AccessibilityManager.shared.openAccessibilitySettings()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.red.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private var footer: some View {
        HStack {
            Button("Settings…") {
                SettingsWindowController.shared.show()
            }
            Spacer()
            Button("Got It") {
                WelcomeWindowController.shared.close()
            }
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// Popover content anchored to the menu bar icon — the Shottr-style "the app
/// lives up here" callout.
struct MenuBarHintView: View {
    let shortcut: String
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("👋 Natify lives here")
                .font(.headline)
            Text("Click this icon for settings. To rewrite text, select it in any app and press \(shortcut).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Got It", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}

public final class WelcomeWindowController: NSWindowController {
    public static let shared = WelcomeWindowController()

    private let hostingController = NSHostingController(rootView: WelcomeView())

    private init() {
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Natify"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        // Stop AppKit from auto-resizing the window whenever the SwiftUI
        // content's size changes (the permission callout disappearing): that
        // automatic resize re-anchors the window unpredictably, making it jump
        // on screen. With sizing options cleared, show()/resizeToFit() are the
        // only things that ever size or move this window.
        hostingController.sizingOptions = []
        super.init(window: window)
    }

    /// The content's ideal size, asked of SwiftUI directly — with
    /// `sizingOptions = []` the hosting view no longer reports an intrinsic
    /// size, so `fittingSize` can't be used.
    private var idealContentSize: NSSize {
        hostingController.sizeThatFits(
            in: NSSize(width: CGFloat.greatestFiniteMagnitude,
                       height: CGFloat.greatestFiniteMagnitude)
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func show() {
        guard let window else { return }
        if !window.isVisible {
            // The content may differ from last time (permission callout shown
            // or not), so size from scratch before centering.
            window.setContentSize(idealContentSize)
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Re-fits the window to its SwiftUI content while visible — needed when the
    /// permission callout disappears after the grant, since auto-sizing is
    /// disabled (see init). Keeps the top edge and horizontal position fixed so
    /// the window shrinks in place instead of jumping.
    func resizeToFit() {
        guard let window, window.isVisible else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: idealContentSize))
        frame.origin.x = window.frame.origin.x
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true, animate: true)
    }
}
