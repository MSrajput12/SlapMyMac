import XCTest
#if canImport(SlapMyMacCore)
@testable import SlapMyMacCore
#endif

@MainActor
final class AudioLibraryTests: XCTestCase {
    private func importer(_ harness: Harness) -> AudioImporter {
        AudioImporter(audioDirectory: harness.library.audioDirectory, inspector: FakeInspector())
    }

    func testMultipleImportCopiesFilesAndSelectsNothing() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.wav", "c.m4a", "d.aac", "e.aiff", "f.caf"], select: false)
        XCTAssertEqual(items.count, 6)
        XCTAssertEqual(h.library.items.count, 6)
        XCTAssertNil(h.library.activeID, "The user chooses the voice")
        for item in items {
            XCTAssertTrue(FileManager.default.fileExists(atPath: h.library.url(for: item).path))
        }
    }

    func testFolderImportIsRecursiveAndSkipsUnsupportedFiles() async throws {
        let h = try Harness()
        let folder = h.root.appendingPathComponent("Pack")
        try writeFile("top.MP3", in: folder)
        try writeFile("nested/deeper/low.flac", in: folder)
        try writeFile("notes.txt", in: folder)
        try writeFile(".hidden.mp3", in: folder)
        let report = importer(h).run([folder])
        XCTAssertEqual(Set(report.imported.map(\.title)), ["top", "low"])
        XCTAssertEqual(Set(report.imported.map(\.format)), ["MP3", "FLAC"])
    }

    func testBadInputsAreReportedAndLeaveNoCopies() async throws {
        let h = try Harness()
        let originals = h.root.appendingPathComponent("Originals")
        let corrupt = try writeFile("broken.mp3", in: originals, contents: "bad data")
        let text = try writeFile("readme.txt", in: originals)
        let missing = originals.appendingPathComponent("gone.mp3")
        let empty = originals.appendingPathComponent("EmptyFolder")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let report = importer(h).run([corrupt, text, missing, empty])
        XCTAssertTrue(report.imported.isEmpty)
        XCTAssertEqual(report.skipped.count, 4)
        let copies = try FileManager.default.contentsOfDirectory(atPath: h.library.audioDirectory.path)
        XCTAssertTrue(copies.isEmpty)
    }

    func testExactlyOneActiveVoice() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        XCTAssertEqual(h.library.activeID, items[0].id)
        try h.library.setActive(items[1].id)
        XCTAssertEqual(h.library.activeID, items[1].id)
        XCTAssertEqual(h.library.items.filter { $0.id == h.library.activeID }.count, 1)
        XCTAssertThrowsError(try h.library.setActive(UUID()))
        XCTAssertEqual(h.library.activeID, items[1].id)
    }

    func testImportingMoreDoesNotChangeSelection() async throws {
        let h = try Harness()
        let first = try h.addVoices(["a.mp3"])[0]
        try h.addVoices(["b.mp3"], select: false)
        XCTAssertEqual(h.library.activeID, first.id)
    }

    func testRenameChangesTitleOnly() async throws {
        let h = try Harness()
        let item = try h.addVoices(["original.mp3"])[0]
        try h.library.rename(item.id, to: "  New Title  ")
        XCTAssertEqual(h.library.item(item.id)?.title, "New Title")
        XCTAssertEqual(h.library.item(item.id)?.fileName, item.fileName)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: h.root.appendingPathComponent("Originals/original.mp3").path))
        XCTAssertThrowsError(try h.library.rename(item.id, to: "   "))
    }

    func testDeletingActiveVoiceClearsSelectionAndKeepsOriginal() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        try h.library.delete(items[0].id)
        XCTAssertNil(h.library.activeID)
        XCTAssertEqual(h.library.items.map(\.id), [items[1].id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: h.library.url(for: items[0]).path))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: h.root.appendingPathComponent("Originals/a.mp3").path))
    }

    func testDeletingAnotherVoiceKeepsSelection() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        try h.library.delete(items[1].id)
        XCTAssertEqual(h.library.activeID, items[0].id)
    }

    func testLibraryAndSelectionSurviveRestart() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        try h.library.setActive(items[1].id)
        try h.library.rename(items[1].id, to: "Hello")
        let reopened = AudioLibraryManager(rootDirectory: h.library.rootDirectory)
        try reopened.load()
        XCTAssertEqual(reopened.items.count, 2)
        XCTAssertEqual(reopened.activeItem?.title, "Hello")
        XCTAssertTrue(reopened.loadWarnings.isEmpty)
    }

    func testMissingFileIsDroppedWithWarning() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        try FileManager.default.removeItem(at: h.library.url(for: items[0]))
        let reopened = AudioLibraryManager(rootDirectory: h.library.rootDirectory)
        try reopened.load()
        XCTAssertEqual(reopened.items.map(\.id), [items[1].id])
        XCTAssertNil(reopened.activeID)
        XCTAssertEqual(reopened.loadWarnings.count, 1)
    }

    func testDamagedIndexIsBackedUpAndRebuilt() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        let manifest = h.library.rootDirectory.appendingPathComponent("library.json")
        try Data("{not json".utf8).write(to: manifest)
        let reopened = AudioLibraryManager(rootDirectory: h.library.rootDirectory)
        try reopened.load(inspector: FakeInspector())
        XCTAssertEqual(Set(reopened.items.map(\.id)), Set(items.map(\.id)))
        XCTAssertEqual(reopened.items.first?.duration, 2.5)
        let names = try FileManager.default.contentsOfDirectory(atPath: h.library.rootDirectory.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("library.corrupt-") })
    }

    func testFailedSaveRollsBack() async throws {
        let h = try Harness()
        let items = try h.addVoices(["a.mp3", "b.mp3"])
        let manifest = h.library.rootDirectory.appendingPathComponent("library.json")
        // A directory where the index should be makes every write fail.
        try FileManager.default.removeItem(at: manifest)
        try FileManager.default.createDirectory(
            at: manifest.appendingPathComponent("block"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try h.library.setActive(items[1].id))
        XCTAssertEqual(h.library.activeID, items[0].id)
        XCTAssertThrowsError(try h.library.delete(items[0].id))
        XCTAssertEqual(h.library.items.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: h.library.url(for: items[0]).path))
    }

    func testLargeLibrary() async throws {
        let h = try Harness()
        let items = try h.addVoices((0..<500).map { "voice\($0).mp3" })
        XCTAssertEqual(items.count, 500)
        XCTAssertEqual(h.library.items.count, 500)
    }

    func testSearchFilterAndSort() async throws {
        func item(_ title: String, _ format: String, _ duration: Double, _ age: Double) -> AudioItem {
            AudioItem(id: UUID(), title: title, fileName: "x", format: format, duration: duration,
                      byteSize: 1, addedAt: Date(timeIntervalSince1970: age))
        }
        let items = [item("Beta", "MP3", 5, 1), item("alpha", "WAV", 9, 2), item("Café", "MP3", 1, 3)]
        func titles(_ q: String, _ f: String?, _ s: LibrarySortOrder) -> [String] {
            LibraryFilter.apply(items, query: q, format: f, sort: s).map(\.title)
        }
        XCTAssertEqual(titles("", nil, .newest), ["Café", "alpha", "Beta"])
        XCTAssertEqual(titles("", nil, .title), ["alpha", "Beta", "Café"])
        XCTAssertEqual(titles("", "MP3", .duration), ["Café", "Beta"])
        XCTAssertEqual(titles(" cafe ", nil, .title), ["Café"])
        XCTAssertTrue(titles("zzz", nil, .title).isEmpty)
    }

    func testDurationFormatting() async {
        XCTAssertEqual(AudioItem.format(duration: 2.46), "2.5 s")
        XCTAssertEqual(AudioItem.format(duration: 75), "1:15")
        XCTAssertEqual(AudioItem.format(duration: 3723), "1:02:03")
        XCTAssertEqual(AudioItem.format(duration: .nan), "0:00")
    }
}
