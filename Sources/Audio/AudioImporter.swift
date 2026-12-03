import Foundation

public struct InspectedAudio: Sendable {
    public var duration: Double
    public init(duration: Double) { self.duration = duration }
}

/// Reads a file's properties and throws if it is not playable audio.
public protocol AudioInspecting: Sendable {
    func inspect(_ url: URL) throws -> InspectedAudio
}

public struct ImportReport: Sendable {
    public struct Skipped: Sendable, Equatable {
        public let name: String
        public let reason: String
    }
    public var imported: [AudioItem] = []
    public var skipped: [Skipped] = []
}

/// Copies audio files into the library folder. Safe to run on a background thread.
public struct AudioImporter: Sendable {
    public static let supportedExtensions: Set<String> =
        ["mp3", "m4a", "m4b", "mp4", "aac", "ac3", "wav", "aif", "aiff", "aifc",
         "caf", "flac", "au", "snd"]

    private let audioDirectory: URL
    private let inspector: AudioInspecting

    public init(audioDirectory: URL, inspector: AudioInspecting) {
        self.audioDirectory = audioDirectory
        self.inspector = inspector
    }

    /// Accepts any mix of files and folders. Folders are searched recursively.
    public func run(_ urls: [URL]) -> ImportReport {
        var report = ImportReport()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        } catch {
            report.skipped = urls.map {
                .init(name: $0.lastPathComponent, reason: "The library folder could not be created")
            }
            return report
        }

        for url in urls {
            #if os(macOS)
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            #endif
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                report.skipped.append(.init(name: url.lastPathComponent, reason: "File not found"))
                continue
            }
            if isDirectory.boolValue {
                let found = audioFiles(in: url)
                if found.isEmpty {
                    report.skipped.append(.init(name: url.lastPathComponent, reason: "No supported audio in folder"))
                }
                for file in found { importFile(file, into: &report) }
            } else {
                importFile(url, into: &report)
            }
        }
        return report
    }

    private func audioFiles(in folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var files: [URL] = []
        for case let file as URL in enumerator
        where Self.supportedExtensions.contains(file.pathExtension.lowercased()) {
            let isRegular = (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile
            if isRegular == true { files.append(file) }
        }
        return files.sorted { $0.path < $1.path }
    }

    private func importFile(_ source: URL, into report: inout ImportReport) {
        let name = source.lastPathComponent
        let ext = source.pathExtension.lowercased()
        guard Self.supportedExtensions.contains(ext) else {
            report.skipped.append(.init(name: name, reason: "Unsupported format"))
            return
        }
        let id = UUID()
        let fileName = "\(id.uuidString).\(ext)"
        let destination = audioDirectory.appendingPathComponent(fileName)
        let fm = FileManager.default
        do {
            // Resolve symbolic links so that the data, not the link, is copied.
            try fm.copyItem(at: source.resolvingSymlinksInPath(), to: destination)
        } catch {
            report.skipped.append(.init(name: name, reason: "Could not be copied"))
            return
        }
        do {
            let info = try inspector.inspect(destination)
            guard info.duration.isFinite, info.duration > 0 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let size = (try? fm.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value ?? 0
            let title = source.deletingPathExtension().lastPathComponent
            report.imported.append(AudioItem(
                id: id, title: title, fileName: fileName, format: ext.uppercased(),
                duration: info.duration, byteSize: size, addedAt: Date()))
        } catch {
            try? fm.removeItem(at: destination)
            report.skipped.append(.init(name: name, reason: "Not a readable audio file"))
        }
    }
}
