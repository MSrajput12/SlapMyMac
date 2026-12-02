import Foundation

public enum LogLevel: String, Codable, Sendable {
    case info, warning, error
}

public struct LogEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var level: LogLevel
    public var category: String
    public var message: String
}

/// A small on-device event log. It never receives audio, and callers log item
/// identifiers rather than file names. `sanitize` is a second line of defence.
@MainActor
public final class DiagnosticsManager {
    public static let capacity = 500

    public private(set) var entries: [LogEntry] = []
    public private(set) var lastError: LogEntry?
    public var onChange: (() -> Void)?

    private let fileURL: URL?
    private let now: () -> Date

    public init(fileURL: URL?, now: @escaping () -> Date = { Date() }) {
        self.fileURL = fileURL
        self.now = now
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([LogEntry].self, from: data) {
            entries = Array(saved.suffix(Self.capacity))
            lastError = entries.last { $0.level == .error }
        }
    }

    public func log(_ message: String, level: LogLevel = .info, category: String) {
        let entry = LogEntry(id: UUID(), date: now(), level: level, category: category,
                             message: Self.sanitize(message))
        entries.append(entry)
        if entries.count > Self.capacity {
            entries.removeFirst(entries.count - Self.capacity)
        }
        if level == .error { lastError = entry }
        if level != .info { flush() }
        onChange?()
    }

    /// Records an error by domain and code only. Localised descriptions often
    /// contain file names, so they are deliberately left out.
    public func record(_ error: Error, doing action: String, category: String) {
        log("\(action) failed (\(Self.describe(error)))", level: .error, category: category)
    }

    public nonisolated static func describe(_ error: Error) -> String {
        let ns = error as NSError
        return "\(ns.domain) code \(ns.code)"
    }

    public nonisolated static func sanitize(_ message: String) -> String {
        var result = message
        let patterns: [(String, String)] = [
            (#"file://[^\n]*"#, "<path>"),
            (#"(?:/Users|/home|/Volumes|/private|/var)/[^\n]*"#, "<path>"),
            (#"~/[^\n]*"#, "<path>"),
            (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "<email>"),
            (#"[“"][^”"\n]*[”"]"#, "<name>"),
        ]
        for (pattern, replacement) in patterns {
            result = result.replacingOccurrences(
                of: pattern, with: replacement, options: .regularExpression)
        }
        return String(result.prefix(400))
    }

    /// Plain-text report for export.
    public func report(status: [(String, String)]) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = ["Slap My Mac diagnostic report", "Generated: \(formatter.string(from: now()))", "", "Status"]
        lines += status.map { "  \($0.0): \(Self.sanitize($0.1))" }
        lines += ["", "Events (oldest first)"]
        lines += entries.map {
            "  \(formatter.string(from: $0.date)) [\($0.level.rawValue)] \($0.category): \($0.message)"
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public func flush() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
        } catch {
            // Logging must never take the app down; the in-memory log stays usable.
        }
    }

    public func clear() {
        entries = []
        lastError = nil
        flush()
        onChange?()
    }
}
