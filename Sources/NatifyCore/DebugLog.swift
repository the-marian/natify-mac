import Foundation
import Combine

/// In-app diagnostic log. Records timestamped messages from the rewrite
/// pipeline so failures can be seen (and copied) from the Log window instead of
/// guessed at. Observable so the SwiftUI log view updates live.
final class DebugLog: ObservableObject {
    static let shared = DebugLog()

    struct Entry: Identifiable {
        let id = UUID()
        let date: Date
        let message: String
    }

    @Published private(set) var entries: [Entry] = []

    private static let maxEntries = 1000
    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private init() {}

    /// Appends a timestamped line. Safe to call from any thread.
    func log(_ message: String) {
        let entry = Entry(date: Date(), message: message)
        if Thread.isMainThread {
            append(entry)
        } else {
            DispatchQueue.main.async { self.append(entry) }
        }
    }

    private func append(_ entry: Entry) {
        entries.append(entry)
        if entries.count > Self.maxEntries {
            entries.removeFirst(entries.count - Self.maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }

    /// The full log as a single copy-pasteable string.
    var plainText: String {
        entries
            .map { "\(Self.timestampFormatter.string(from: $0.date))  \($0.message)" }
            .joined(separator: "\n")
    }

    static func timestamp(_ date: Date) -> String {
        timestampFormatter.string(from: date)
    }
}

/// Convenience free function so call sites read `logEvent("...")`.
/// (Named `logEvent` rather than `log` to avoid shadowing the C math `log`.)
func logEvent(_ message: String) {
    DebugLog.shared.log(message)
}
