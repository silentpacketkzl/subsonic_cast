import Foundation
import Combine

@MainActor
public final class DiagnosticLogger: ObservableObject {
    public static let shared = DiagnosticLogger()

    @Published public private(set) var entries: [DiagnosticLogEntry] = []
    private let maxEntries = 500

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss.SSS"
        return df
    }()

    private init() {
        append(.info, "SubMusic diagnostic logger initialized")
    }

    public func append(_ category: DiagnosticCategory, _ message: String) {
        let entry = DiagnosticLogEntry(category: category, message: message)
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        print("[\(category.rawValue)] \(message)")
    }

    nonisolated public static func log(_ category: DiagnosticCategory, _ message: String) {
        Task { @MainActor in
            DiagnosticLogger.shared.append(category, message)
        }
    }

    public func clear() {
        entries.removeAll()
        append(.info, "Diagnostic logs cleared")
    }

    public func formattedExportText() -> String {
        return entries.map { entry in
            let ts = Self.timeFormatter.string(from: entry.timestamp)
            return "[\(ts)] [\(entry.category.rawValue)] \(entry.message)"
        }.joined(separator: "\n")
    }

    public static func formatTime(_ date: Date) -> String {
        return timeFormatter.string(from: date)
    }
}
