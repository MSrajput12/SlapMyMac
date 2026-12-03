import Foundation

public enum LibraryError: Error, Equatable {
    case itemNotFound
    case emptyTitle
}

/// Persistent audio library. At most one item is active, and only the user
/// chooses it: nothing is selected automatically.
@MainActor
public final class AudioLibraryManager {
    private struct Manifest: Codable {
        var items: [AudioItem]
        var activeID: UUID?
    }

    public let rootDirectory: URL
    public var audioDirectory: URL { rootDirectory.appendingPathComponent("Audio", isDirectory: true) }
    private var manifestURL: URL { rootDirectory.appendingPathComponent("library.json") }

    public private(set) var items: [AudioItem] = []
    public private(set) var activeID: UUID?
    /// Human-readable notes about repairs made while loading.
    public private(set) var loadWarnings: [String] = []
    public var onChange: (() -> Void)?

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
    }

    public var activeItem: AudioItem? { items.first { $0.id == activeID } }

    public func item(_ id: UUID) -> AudioItem? { items.first { $0.id == id } }

    public func url(for item: AudioItem) -> URL {
        audioDirectory.appendingPathComponent(item.fileName)
    }

    /// Reads the library from disk. Safe to call again. The inspector, if given,
    /// restores durations when a damaged index has to be rebuilt.
    public func load(inspector: AudioInspecting? = nil) throws {
        loadWarnings = []
        let fm = FileManager.default
        try fm.createDirectory(at: audioDirectory, withIntermediateDirectories: true)

        var manifest = Manifest(items: [], activeID: nil)
        if fm.fileExists(atPath: manifestURL.path) {
            let data = try Data(contentsOf: manifestURL)
            do {
                manifest = try JSONDecoder().decode(Manifest.self, from: data)
            } catch {
                let backup = rootDirectory.appendingPathComponent(
                    "library.corrupt-\(Int(Date().timeIntervalSince1970)).json")
                try fm.moveItem(at: manifestURL, to: backup)
                manifest.items = recoveredItems(inspector: inspector)
                loadWarnings.append("The library index was damaged. It was backed up and rebuilt from the audio files.")
            }
        }

        let present = manifest.items.filter { fm.fileExists(atPath: url(for: $0).path) }
        if present.count != manifest.items.count {
            loadWarnings.append("\(manifest.items.count - present.count) item(s) had no audio file and were removed.")
        }
        items = present
        activeID = manifest.activeID
        repairSelection()
        try save()
        onChange?()
    }

    private func recoveredItems(inspector: AudioInspecting?) -> [AudioItem] {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: audioDirectory.path)) ?? []
        return names.sorted().compactMap { name in
            let file = audioDirectory.appendingPathComponent(name)
            let ext = file.pathExtension.lowercased()
            guard AudioImporter.supportedExtensions.contains(ext),
                  let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { return nil }
            let size = (try? fm.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
            return AudioItem(id: id, title: "Recovered \(id.uuidString.prefix(4))", fileName: name,
                             format: ext.uppercased(),
                             duration: (try? inspector?.inspect(file))?.duration ?? 0,
                             byteSize: size, addedAt: Date())
        }
    }

    /// Adds files already copied by `AudioImporter`.
    public func add(_ newItems: [AudioItem]) throws {
        guard !newItems.isEmpty else { return }
        try transaction { items.append(contentsOf: newItems) }
    }

    /// Makes one item the active voice, replacing any previous choice.
    public func setActive(_ id: UUID) throws {
        guard item(id) != nil else { throw LibraryError.itemNotFound }
        try transaction { activeID = id }
    }

    public func rename(_ id: UUID, to title: String) throws {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw LibraryError.emptyTitle }
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw LibraryError.itemNotFound }
        try transaction { items[index].title = String(clean.prefix(200)) }
    }

    /// Removes the library's private copy. The user's original file is untouched.
    public func delete(_ id: UUID) throws {
        guard let item = item(id) else { throw LibraryError.itemNotFound }
        let file = url(for: item)
        try transaction {
            items.removeAll { $0.id == id }
            repairSelection()
        }
        // The index no longer refers to the file, so a failed removal only leaves
        // an unused copy behind.
        try? FileManager.default.removeItem(at: file)
    }

    /// Clears a selection that points at nothing.
    private func repairSelection() {
        if let activeID, !items.contains(where: { $0.id == activeID }) {
            self.activeID = nil
        }
    }

    /// Applies a change and rolls it back if it cannot be saved.
    private func transaction(_ change: () -> Void) throws {
        let previousItems = items
        let previousActive = activeID
        change()
        do {
            try save()
        } catch {
            items = previousItems
            activeID = previousActive
            throw error
        }
        onChange?()
    }

    private func save() throws {
        let data = try JSONEncoder().encode(Manifest(items: items, activeID: activeID))
        try data.write(to: manifestURL, options: .atomic)
    }
}
