import Foundation

/// A note copied into plain values, so an export can be prepared on the main actor
/// and written to disk on a background thread.
nonisolated struct ExportedNote: Equatable, Sendable {
    var id: UUID
    var title: String
    var text: String
    var createdAt: Date
    var updatedAt: Date
    /// Drawings aren't exported as images yet; the front matter says the note has one.
    var hasDrawing = false
}

extension ExportedNote {
    @MainActor
    init(_ note: Note) {
        self.init(id: note.id, title: note.title, text: note.text,
                  createdAt: note.createdAt, updatedAt: note.updatedAt, hasDrawing: note.hasDrawing)
    }
}

/// One Markdown file to write: its name inside the export folder and its contents.
nonisolated struct ExportFile: Equatable, Sendable {
    var name: String
    var contents: String
}

nonisolated struct ExportSummary: Equatable, Sendable {
    var written = 0
    var deleted = 0
    var total = 0
}

/// Turns notes into Markdown files and writes them to a folder. Kept free of SwiftUI and
/// SwiftData so the rules can be unit-tested.
nonisolated enum MarkdownExport {
    /// The app writes into this subfolder of the folder the user picks, so it never
    /// overwrites or deletes the user's own files.
    static let folderName = "JustNotes"
    /// Lists the files the last export wrote, so files of deleted notes can be removed.
    static let manifestName = ".justnotes-export.json"
    static let maxNameLength = 60

    // MARK: Contents

    /// Front matter with the note's id and dates, then the title as a heading, then the text.
    static func markdown(for note: ExportedNote) -> String {
        var frontMatterLines = [
            "---",
            "id: \(note.id.uuidString)",
            "created: \(note.createdAt.ISO8601Format())",
            "updated: \(note.updatedAt.ISO8601Format())",
        ]
        if note.hasDrawing {
            frontMatterLines.append("drawing: true")
        }
        frontMatterLines.append("---")
        let frontMatter = frontMatterLines.joined(separator: "\n")

        var sections = [frontMatter]
        let heading = singleLine(note.title)
        if !heading.isEmpty {
            sections.append("# \(heading)")
        }
        let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            sections.append(text)
        }
        return sections.joined(separator: "\n\n") + "\n"
    }

    // MARK: File names

    /// A safe file name (without `.md`) from the title, or from the text's first line
    /// when there's no title.
    static func baseName(for note: ExportedNote) -> String {
        let title = singleLine(note.title)
        let source = title.isEmpty ? firstLine(of: note.text) : title

        let unsafe = CharacterSet(charactersIn: "/\\:*?\"<>|")
            .union(.controlCharacters)
            .union(.newlines)
        let scalars = source.unicodeScalars.map { unsafe.contains($0) ? " " : $0 }
        var name = String(String.UnicodeScalarView(scalars))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        // A leading dot would make the file hidden.
        while name.hasPrefix(".") {
            name.removeFirst()
        }
        name = String(name.trimmingCharacters(in: .whitespaces).prefix(maxNameLength))
            .trimmingCharacters(in: .whitespaces)
        if name.isEmpty {
            return note.hasDrawing ? "Drawing" : "Untitled"
        }
        return name
    }

    /// One file per note. Notes with the same name get " 2", " 3"… in the order they were
    /// created, so names stay stable. Names are compared ignoring case, because the
    /// Mac and iOS file systems usually do.
    static func files(for notes: [ExportedNote]) -> [ExportFile] {
        let ordered = notes.sorted {
            ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString)
        }
        var used = Set<String>()
        return ordered.map { note in
            let base = baseName(for: note)
            var name = "\(base).md"
            var number = 2
            while used.contains(name.lowercased()) {
                name = "\(base) \(number).md"
                number += 1
            }
            used.insert(name.lowercased())
            return ExportFile(name: name, contents: markdown(for: note))
        }
    }

    // MARK: Writing

    /// Writes `files` into `folder` (created if needed) and removes files that an earlier
    /// export wrote but that no longer belong to a note. Files the app didn't write are
    /// left alone. Unchanged files aren't rewritten.
    @discardableResult
    static func write(_ files: [ExportFile], to folder: URL, fileManager: FileManager = .default) throws -> ExportSummary {
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        let manifestURL = folder.appending(path: manifestName)
        let previous = readManifest(at: manifestURL)
        let current = files.map(\.name)
        var summary = ExportSummary(total: files.count)

        // Delete first: if only the case of a name changed ("Idea.md" → "idea.md"),
        // deleting after writing would remove the new file on a case-insensitive disk.
        for name in previous.subtracting(current).sorted() {
            let url = folder.appending(path: name)
            if fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
                try fileManager.removeItem(at: url)
                summary.deleted += 1
            }
        }

        for file in files {
            let url = folder.appending(path: file.name)
            let data = Data(file.contents.utf8)
            if let existing = try? Data(contentsOf: url), existing == data {
                continue
            }
            try data.write(to: url, options: .atomic)
            summary.written += 1
        }

        let manifest = try JSONEncoder().encode(current.sorted())
        if (try? Data(contentsOf: manifestURL)) != manifest {
            try manifest.write(to: manifestURL, options: .atomic)
        }
        return summary
    }

    /// Writes into the `JustNotes` subfolder of a folder the user picked (which may be in
    /// iCloud Drive or another app's storage), with the access and file coordination
    /// that such folders need.
    static func writeToPickedFolder(_ files: [ExportFile], pickedFolder: URL) throws -> ExportSummary {
        let didAccess = pickedFolder.startAccessingSecurityScopedResource()
        defer {
            if didAccess { pickedFolder.stopAccessingSecurityScopedResource() }
        }

        let folder = pickedFolder.appending(path: folderName, directoryHint: .isDirectory)
        var coordinationError: NSError?
        var result: Result<ExportSummary, Error> = .success(ExportSummary())
        NSFileCoordinator().coordinate(writingItemAt: pickedFolder, options: .forMerging, error: &coordinationError) { _ in
            result = Result { try write(files, to: folder) }
        }
        if let coordinationError {
            throw coordinationError
        }
        return try result.get()
    }

    // MARK: Helpers

    private static func readManifest(at url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url),
              let names = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        // Only plain names in this folder, never paths, in case the file was edited by hand.
        return Set(names.filter { !$0.contains("/") && $0.hasSuffix(".md") })
    }

    /// Joins the non-empty lines with spaces (the title field allows several lines).
    private static func singleLine(_ string: String) -> String {
        string.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func firstLine(of string: String) -> String {
        string.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
    }
}
