import Foundation
import Testing
@testable import JustNotes

struct MarkdownExportTests {
    let created = Date(timeIntervalSince1970: 1_700_000_000)
    let updated = Date(timeIntervalSince1970: 1_800_000_000)

    private func note(_ title: String, _ text: String = "", createdAt: Date? = nil) -> ExportedNote {
        ExportedNote(id: UUID(), title: title, text: text,
                     createdAt: createdAt ?? created, updatedAt: updated)
    }

    // MARK: Contents

    @Test func markdownHasFrontMatterHeadingAndText() {
        let note = note("Shopping list", "Milk\nEggs\n")

        let expected = """
            ---
            id: \(note.id.uuidString)
            created: \(created.ISO8601Format())
            updated: \(updated.ISO8601Format())
            ---

            # Shopping list

            Milk
            Eggs

            """
        #expect(MarkdownExport.markdown(for: note) == expected)
    }

    @Test func noteWithoutTitleHasNoHeading() {
        let markdown = MarkdownExport.markdown(for: note("  ", "Just text"))
        #expect(!markdown.contains("#"))
        #expect(markdown.hasSuffix("---\n\nJust text\n"))
    }

    @Test func multiLineTitleBecomesOneHeading() {
        let markdown = MarkdownExport.markdown(for: note("Trip\nto Rome"))
        #expect(markdown.contains("# Trip to Rome\n"))
    }

    // MARK: File names

    @Test func fileNameReplacesUnsafeCharacters() {
        #expect(MarkdownExport.baseName(for: note("Plans: 2026/27?")) == "Plans 2026 27")
        #expect(MarkdownExport.baseName(for: note("..hidden")) == "hidden")
    }

    @Test func noteWithoutTitleIsNamedAfterItsFirstLine() {
        #expect(MarkdownExport.baseName(for: note("", "\n  Buy milk\nand eggs")) == "Buy milk")
        #expect(MarkdownExport.baseName(for: note("", " ")) == "Untitled")
    }

    @Test func longTitleIsShortened() {
        let name = MarkdownExport.baseName(for: note(String(repeating: "a", count: 100)))
        #expect(name.count == MarkdownExport.maxNameLength)
    }

    @Test func sameNamesGetNumbersInCreationOrder() {
        let older = note("Idea", createdAt: created)
        let newer = note("idea", createdAt: updated)

        let names = MarkdownExport.files(for: [newer, older]).map(\.name)

        #expect(names == ["Idea.md", "idea 2.md"])
    }

    // MARK: Writing

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "MarkdownExportTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func mdFiles(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { $0.hasSuffix(".md") }
            .sorted()
    }

    @Test func writesOneFilePerNote() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = MarkdownExport.files(for: [note("One", "1"), note("Two", "2")])

        let summary = try MarkdownExport.write(files, to: folder)

        #expect(summary == ExportSummary(written: 2, deleted: 0, total: 2))
        #expect(try mdFiles(in: folder) == ["One.md", "Two.md"])
        let one = try String(contentsOf: folder.appending(path: "One.md"), encoding: .utf8)
        // Both notes have the same creation date, so their order depends on the random ids:
        // look the file up by name instead of by index.
        #expect(one == files.first { $0.name == "One.md" }?.contents)
    }

    @Test func unchangedFilesAreNotRewritten() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = MarkdownExport.files(for: [note("One")])
        try MarkdownExport.write(files, to: folder)

        let summary = try MarkdownExport.write(files, to: folder)

        #expect(summary.written == 0)
    }

    @Test func filesOfDeletedOrRenamedNotesAreRemoved() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var kept = note("Kept")
        let deleted = note("Deleted")
        try MarkdownExport.write(MarkdownExport.files(for: [kept, deleted]), to: folder)

        kept.title = "Renamed"
        let summary = try MarkdownExport.write(MarkdownExport.files(for: [kept]), to: folder)

        #expect(summary.deleted == 2)
        #expect(try mdFiles(in: folder) == ["Renamed.md"])
    }

    @Test func otherFilesInTheFolderAreKept() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ownFile = folder.appending(path: "My own.md")
        try Data("mine".utf8).write(to: ownFile)

        try MarkdownExport.write(MarkdownExport.files(for: [note("Note")]), to: folder)
        try MarkdownExport.write([], to: folder)

        #expect(try mdFiles(in: folder) == ["My own.md"])
    }

    // MARK: Drawings

    @Test func drawingIsMarkedInTheFrontMatter() {
        var withDrawing = note("Sketch")
        withDrawing.hasDrawing = true

        #expect(MarkdownExport.markdown(for: withDrawing).contains("drawing: true\n---"))
        #expect(!MarkdownExport.markdown(for: note("Plain")).contains("drawing:"))
    }

    @Test func noteWithOnlyADrawingIsNamedDrawing() {
        var drawingOnly = note("", "")
        drawingOnly.hasDrawing = true

        #expect(MarkdownExport.baseName(for: drawingOnly) == "Drawing")
    }
}
