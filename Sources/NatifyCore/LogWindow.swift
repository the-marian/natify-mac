import SwiftUI
import AppKit

struct LogView: View {
    @ObservedObject private var logStore = DebugLog.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Debug Log")
                    .font(.headline)
                Spacer()
                Button("Copy All") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logStore.plainText, forType: .string)
                }
                .disabled(logStore.entries.isEmpty)
                Button("Clear") {
                    logStore.clear()
                }
                .disabled(logStore.entries.isEmpty)
            }
            .padding(8)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if logStore.entries.isEmpty {
                            Text("No log entries yet. Trigger the hotkey to record activity.")
                                .foregroundColor(.secondary)
                                .padding(8)
                        } else {
                            ForEach(logStore.entries) { entry in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(DebugLog.timestamp(entry.date))
                                        .foregroundColor(.secondary)
                                    Text(entry.message)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .id(entry.id)
                            }
                        }
                    }
                    .font(.system(.caption, design: .monospaced))
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: logStore.entries.count) { _ in
                    if let last = logStore.entries.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
        .frame(width: 640, height: 420)
    }
}

class LogWindowController: NSWindowController {
    static let shared = LogWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Natify Log"
        window.contentView = NSHostingView(rootView: LogView())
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
