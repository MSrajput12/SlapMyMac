import Foundation

public struct AudioItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    /// Name of the private copy inside the library's Audio folder.
    public var fileName: String
    public var format: String
    public var duration: Double
    public var byteSize: Int64
    public var addedAt: Date

    public init(id: UUID, title: String, fileName: String, format: String,
                duration: Double, byteSize: Int64, addedAt: Date) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.format = format
        self.duration = duration
        self.byteSize = byteSize
        self.addedAt = addedAt
    }

    public var formattedDuration: String { Self.format(duration: duration) }

    public static func format(duration: Double) -> String {
        guard duration.isFinite, duration >= 0 else { return "0:00" }
        if duration < 10 { return String(format: "%.1f s", duration) }
        let total = Int(duration.rounded())
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

public enum LibrarySortOrder: String, CaseIterable, Sendable, Identifiable {
    case newest, title, duration
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .newest: return "Newest first"
        case .title: return "Title"
        case .duration: return "Duration"
        }
    }
}

public enum LibraryFilter {
    public static func apply(_ items: [AudioItem], query: String, format: String?,
                             sort: LibrarySortOrder) -> [AudioItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = items.filter { item in
            (format == nil || item.format == format) &&
            (needle.isEmpty || item.title.range(
                of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        }
        switch sort {
        case .newest:
            return matches.sorted { $0.addedAt > $1.addedAt }
        case .title:
            return matches.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .duration:
            return matches.sorted { $0.duration < $1.duration }
        }
    }
}
