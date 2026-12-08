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
        withDrawing.content.appendDrawing(Data([1]))

        #expect(MarkdownExport.markdown(for: withDrawing).contains("drawing: true\n---"))
        #expect(!MarkdownExport.markdown(for: note("Plain")).contains("drawing:"))
    }

    @Test func noteWithOnlyADrawingIsNamedDrawing() {
        var drawingOnly = note("", "")
        drawingOnly.content.appendDrawing(Data([1]))

        #expect(MarkdownExport.baseName(for: drawingOnly) == "Drawing")
    }

    // MARK: Drawing pictures (PNG)

    /// Stands in for PencilKit: "renders" a drawing as its own bytes, and counts renders.
    private final class FakeRenderer {
        var renders = 0
        func render(_ data: Data) -> Data? {
            renders += 1
            return Data("png:".utf8) + data
        }
    }

    private func sketch(_ title: String, drawing: [UInt8]) -> ExportedNote {
        var sketch = note(title, "Some text")
        sketch.content.appendDrawing(Data(drawing))
        return sketch
    }

    @Test func drawingGetsAPNGWithTheSameNameAndALink() {
        let files = MarkdownExport.files(for: [sketch("Trip to Rome", drawing: [1, 2])])

        #expect(files.map(\.name) == ["Trip to Rome.md", "Trip to Rome.png"])
        #expect(files[1].content == .drawing(Data([1, 2])))
        // The link comes last, with the space percent-encoded.
        #expect(files[0].contents?.hasSuffix("Some text\n\n![Drawing](Trip%20to%20Rome.png)\n") == true)
    }

    @Test func noteWithoutDrawingHasNoPNG() {
        let files = MarkdownExport.files(for: [note("Plain", "Text")])
        #expect(files.map(\.name) == ["Plain.md"])
        #expect(files[0].contents?.contains("![") == false)
    }

    @Test func sameNamesNumberThePictureToo() {
        let first = sketch("Sketch", drawing: [1])
        var second = sketch("Sketch", drawing: [2])
        second.createdAt = first.createdAt.addingTimeInterval(60)

        let names = MarkdownExport.files(for: [second, first]).map(\.name)
        #expect(names == ["Sketch.md", "Sketch.png", "Sketch 2.md", "Sketch 2.png"])
    }

    @Test func linkPathEncodesSpecialCharacters() {
        #expect(MarkdownExport.linkPath("Plan (v2) [draft].png") == "Plan%20%28v2%29%20%5Bdraft%5D.png")
    }

    @Test func pngIsWrittenAndCountedAsOneNote() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let renderer = FakeRenderer()

        let summary = try MarkdownExport.write(MarkdownExport.files(for: [sketch("Sketch", drawing: [7])]),
                                               to: folder, renderPNG: renderer.render)

        #expect(summary == ExportSummary(written: 2, deleted: 0, total: 1))
        let png = try Data(contentsOf: folder.appending(path: "Sketch.png"))
        #expect(png == Data("png:".utf8) + Data([7]))
    }

    /// Exports run after every save, so an unchanged drawing must not be rendered again.
    @Test func unchangedDrawingIsNotRenderedAgain() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let renderer = FakeRenderer()
        let files = MarkdownExport.files(for: [sketch("Sketch", drawing: [7])])

        try MarkdownExport.write(files, to: folder, renderPNG: renderer.render)
        let summary = try MarkdownExport.write(files, to: folder, renderPNG: renderer.render)

        #expect(renderer.renders == 1)
        #expect(summary.written == 0)
    }

    @Test func changedDrawingIsRenderedAgain() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let renderer = FakeRenderer()

        try MarkdownExport.write(MarkdownExport.files(for: [sketch("Sketch", drawing: [7])]),
                                 to: folder, renderPNG: renderer.render)
        try MarkdownExport.write(MarkdownExport.files(for: [sketch("Sketch", drawing: [8])]),
                                 to: folder, renderPNG: renderer.render)

        #expect(renderer.renders == 2)
        #expect(try Data(contentsOf: folder.appending(path: "Sketch.png")) == Data("png:".utf8) + Data([8]))
    }

    @Test func deletedPNGIsRenderedAgain() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let renderer = FakeRenderer()
        let files = MarkdownExport.files(for: [sketch("Sketch", drawing: [7])])

        try MarkdownExport.write(files, to: folder, renderPNG: renderer.render)
        try FileManager.default.removeItem(at: folder.appending(path: "Sketch.png"))
        try MarkdownExport.write(files, to: folder, renderPNG: renderer.render)

        #expect(renderer.renders == 2)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Sketch.png").path(percentEncoded: false)))
    }

    @Test func pngIsRemovedWithItsDrawingOrNote() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let renderer = FakeRenderer()
        let withDrawing = sketch("Sketch", drawing: [7])
        var cleared = withDrawing
        cleared.content.removeDrawing(at: 0)

        try MarkdownExport.write(MarkdownExport.files(for: [withDrawing]), to: folder, renderPNG: renderer.render)
        let summary = try MarkdownExport.write(MarkdownExport.files(for: [cleared]), to: folder, renderPNG: renderer.render)

        #expect(summary.deleted == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { !$0.hasPrefix(".") } == ["Sketch.md"])
    }

    /// Folders exported before drawings had a manifest that was a plain list of names.
    @Test func oldManifestIsStillRead() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try MarkdownExport.write(MarkdownExport.files(for: [note("Old")]), to: folder)
        let manifestURL = folder.appending(path: MarkdownExport.manifestName)
        try JSONEncoder().encode(["Old.md"]).write(to: manifestURL)

        #expect(MarkdownExport.readManifest(at: manifestURL) == MarkdownExport.Manifest(files: ["Old.md"]))
        let summary = try MarkdownExport.write([], to: folder)
        #expect(summary.deleted == 1)
    }

    // MARK: Several drawings

    private func layered() -> ExportedNote {
        var trip = note("Trip", "Day one")
        trip.content.appendDrawing(Data([1]))
        trip.content.texts[1] = "Day two"
        trip.content.appendDrawing(Data([2]))
        return trip
    }

    @Test func eachDrawingGetsItsOwnPNG() {
        let files = MarkdownExport.files(for: [layered()])
        #expect(files.map(\.name) == ["Trip.md", "Trip.png", "Trip (2).png"])
        #expect(files[2].content == .drawing(Data([2])))
    }

    @Test func picturesAreLinkedBetweenTheTextInOrder() {
        let markdown = MarkdownExport.files(for: [layered()])[0].contents ?? ""
        #expect(markdown.hasSuffix("# Trip\n\nDay one\n\n![Drawing](Trip.png)\n\nDay two\n\n![Drawing](Trip%20%282%29.png)\n"))
        #expect(markdown.contains("drawing: true\ndrawings: 2\n---"))
    }

    /// A later note whose own name would clash with an earlier note's second picture.
    @Test func pictureNamesNeverClashWithOtherNotes() {
        var other = note("Trip (2)")
        other.createdAt = created.addingTimeInterval(60)
        other.content.appendDrawing(Data([3]))

        let names = MarkdownExport.files(for: [layered(), other]).map { $0.name.lowercased() }
        #expect(Set(names).count == names.count)
        #expect(names.contains("trip (2) 2.png"))
    }

    // MARK: Photos and code

    private func mixed() -> ExportedNote {
        var mixed = note("Recipe", "Steps")
        mixed.content.append(.code("let x = 1"))
        mixed.content.append(.photo(Data([5])))
        mixed.content.texts[2] = "Done"
        mixed.content.append(.photo(Data([6])))
        return mixed
    }

    @Test func photosGetJPEGsAndCodeStaysInTheMarkdown() {
        let files = MarkdownExport.files(for: [mixed()])
        #expect(files.map(\.name) == ["Recipe.md", "Recipe (photo).jpg", "Recipe (photo 2).jpg"])
        #expect(files[1].content == .photo(Data([5])))
        #expect(files[0].contents?.hasSuffix(
            "# Recipe\n\nSteps\n\n```\nlet x = 1\n```\n\n![Photo](Recipe%20%28photo%29.jpg)\n\nDone\n\n![Photo](Recipe%20%28photo%202%29.jpg)\n") == true)
        #expect(files[0].contents?.contains("photos: 2\n---") == true)
    }

    @Test func codeFenceIsLongerThanBackticksInTheCode() {
        #expect(MarkdownExport.codeBlock("a ``` b") == "````\na ``` b\n````")
        #expect(MarkdownExport.codeBlock("\nx\n") == "```\nx\n```")
    }

    @Test func photoOnlyNoteIsNamedPhoto() {
        var photoOnly = note("", "")
        photoOnly.content.append(.photo(Data([1])))
        #expect(MarkdownExport.baseName(for: photoOnly) == "Photo")
    }

    @Test func unchangedPhotoIsNotWrittenAgain() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = MarkdownExport.files(for: [mixed()])

        let first = try MarkdownExport.write(files, to: folder, renderPNG: { _ in nil })
        let second = try MarkdownExport.write(files, to: folder, renderPNG: { _ in nil })

        #expect(first.written == 3)
        #expect(second.written == 0)
        #expect(try Data(contentsOf: folder.appending(path: "Recipe (photo 2).jpg")) == Data([6]))
    }
}
