import CryptoKit
import Foundation

/// A note copied into plain values, so an export can be prepared on the main actor
/// and written to disk on a background thread.
nonisolated struct ExportedNote: Equatable, Sendable {
    var id: UUID
    var title: String
    /// The text parts and attachments: each drawing is exported as a PNG and each photo as a
    /// JPEG next to the Markdown file; code snippets go into the Markdown as code blocks.
    var content: NoteContent
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID, title: String, content: NoteContent, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// A note with plain text and at most one drawing.
    init(id: UUID, title: String, text: String, createdAt: Date, updatedAt: Date, drawingData: Data? = nil) {
        self.init(id: id, title: title, content: NoteContent(text: text, drawing: drawingData),
                  createdAt: createdAt, updatedAt: updatedAt)
    }

    /// All the text (`NoteContent.plainText`).
    var text: String { content.plainText }
    var hasDrawing: Bool { content.hasDrawings }
    var hasPhoto: Bool { !content.photos.isEmpty }
}

extension ExportedNote {
    @MainActor
    init(_ note: Note) {
        self.init(id: note.id, title: note.title, content: note.content,
                  createdAt: note.createdAt, updatedAt: note.updatedAt)
    }
}

/// One file to write: its name inside the export folder and what goes in it.
nonisolated struct ExportFile: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        /// A note's Markdown.
        case markdown(String)
        /// A note's drawing (PencilKit data), rendered to a PNG only when it changed.
        case drawing(Data)
        /// A note's photo (JPEG data), written as it is, only when it changed.
        case photo(Data)
    }

    var name: String
    var content: Content

    init(name: String, content: Content) {
        self.name = name
        self.content = content
    }

    init(name: String, contents: String) {
        self.init(name: name, content: .markdown(contents))
    }

    /// The Markdown text, or nil for a drawing.
    var contents: String? {
        if case .markdown(let text) = content { text } else { nil }
    }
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

    /// Front matter with the note's id and dates, then the title as a heading, then the text
    /// parts with the attachments between them, in the note's order: code snippets as fenced
    /// code blocks, drawings and photos as links to their pictures. `attachmentFileNames`
    /// has one entry per attachment (nil for code); without one, a picture is left out.
    static func markdown(for note: ExportedNote, attachmentFileNames: [String?] = []) -> String {
        var frontMatterLines = [
            "---",
            "id: \(note.id.uuidString)",
            "created: \(note.createdAt.ISO8601Format())",
            "updated: \(note.updatedAt.ISO8601Format())",
        ]
        let drawingCount = note.content.drawings.count
        if drawingCount > 0 {
            frontMatterLines.append("drawing: true")
            if drawingCount > 1 {
                frontMatterLines.append("drawings: \(drawingCount)")
            }
        }
        if !note.content.photos.isEmpty {
            frontMatterLines.append("photos: \(note.content.photos.count)")
        }
        frontMatterLines.append("---")
        let frontMatter = frontMatterLines.joined(separator: "\n")

        var sections = [frontMatter]
        let heading = singleLine(note.title)
        if !heading.isEmpty {
            sections.append("# \(heading)")
        }
        let attachments = note.content.attachments
        for (index, part) in note.content.texts.enumerated() {
            let text = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                sections.append(text)
            }
            guard index < attachments.count else { continue }
            let fileName = attachmentFileNames.indices.contains(index) ? attachmentFileNames[index] : nil
            switch attachments[index] {
            case .code(let code):
                if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    sections.append(codeBlock(code))
                }
            case .drawing:
                if let fileName { sections.append("![Drawing](\(linkPath(fileName)))") }
            case .photo:
                if let fileName { sections.append("![Photo](\(linkPath(fileName)))") }
            }
        }
        return sections.joined(separator: "\n\n") + "\n"
    }

    /// A fenced code block. The fence is longer than any run of backticks in the code,
    /// so code containing ``` can't end it early.
    static func codeBlock(_ code: String) -> String {
        var longestRun = 0
        var run = 0
        for character in code {
            run = character == "`" ? run + 1 : 0
            longestRun = max(longestRun, run)
        }
        let fence = String(repeating: "`", count: max(3, longestRun + 1))
        let body = code.trimmingCharacters(in: .newlines)
        return "\(fence)\n\(body)\n\(fence)"
    }

    /// A file name as a Markdown link target: spaces and other special characters are
    /// percent-encoded, which Obsidian, VS Code and GitHub all understand.
    static func linkPath(_ fileName: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "()[]")
        return fileName.addingPercentEncoding(withAllowedCharacters: allowed) ?? fileName
    }

    // MARK: File names

    /// A safe file name (without `.md`) from the title, or from the text's first line
    /// when there's no title.
    static func baseName(for note: ExportedNote) -> String {
        let title = singleLine(note.title)
        // The first line without its Markdown marks ("# Plan" → "Plan").
        let source = title.isEmpty ? MarkdownStyling.plainLine(firstLine(of: note.text)) : title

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
            switch note.content.firstPicture {
            case .drawing: return "Drawing"
            case .photo: return "Photo"
            default: return "Untitled"
            }
        }
        return name
    }

    /// One Markdown file per note, plus a PNG per drawing (`Name.png`, then `Name (2).png`…)
    /// and a JPEG per photo (`Name (photo).jpg`, then `Name (photo 2).jpg`…). Notes with the
    /// same name get " 2", " 3"… in the order they were created, so names stay stable; a name
    /// is only used when none of the note's files clash with another note's. Names are
    /// compared ignoring case, because the Mac and iOS file systems usually do.
    static func files(for notes: [ExportedNote]) -> [ExportFile] {
        let ordered = notes.sorted {
            ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString)
        }
        var used = Set<String>()
        var files: [ExportFile] = []
        for note in ordered {
            let attachments = note.content.attachments
            let base = baseName(for: note)
            var name = base
            var number = 2
            while allNames(markdown: name, attachments: attachments).contains(where: { used.contains($0.lowercased()) }) {
                name = "\(base) \(number)"
                number += 1
            }
            let pictureNames = attachmentFileNames(for: name, attachments: attachments)
            used.formUnion(allNames(markdown: name, attachments: attachments).map { $0.lowercased() })

            files.append(ExportFile(name: "\(name).md",
                                    content: .markdown(markdown(for: note, attachmentFileNames: pictureNames))))
            for (attachment, fileName) in zip(attachments, pictureNames) {
                guard let fileName else { continue }
                switch attachment {
                case .drawing(let data): files.append(ExportFile(name: fileName, content: .drawing(data)))
                case .photo(let data): files.append(ExportFile(name: fileName, content: .photo(data)))
                case .code: break
                }
            }
        }
        return files
    }

    /// One file name per attachment: pictures are numbered per kind; code has none.
    private static func attachmentFileNames(for name: String, attachments: [NoteAttachment]) -> [String?] {
        var drawings = 0
        var photos = 0
        return attachments.map { attachment in
            switch attachment {
            case .drawing:
                drawings += 1
                return drawings == 1 ? "\(name).png" : "\(name) (\(drawings)).png"
            case .photo:
                photos += 1
                return photos == 1 ? "\(name) (photo).jpg" : "\(name) (photo \(photos)).jpg"
            case .code:
                return nil
            }
        }
    }

    private static func allNames(markdown name: String, attachments: [NoteAttachment]) -> [String] {
        ["\(name).md"] + attachmentFileNames(for: name, attachments: attachments).compactMap { $0 }
    }

    // MARK: Writing

    /// What the last export wrote: every file name, and a fingerprint of each exported
    /// drawing, so a PNG is only rendered again when its drawing changed.
    struct Manifest: Codable, Equatable {
        var files: [String] = []
        /// Picture file name → SHA-256 of the drawing or photo data it came from. Named
        /// `drawings` because phase 8 started it for drawings; photos are in it too.
        var drawings: [String: String] = [:]
    }

    /// Writes `files` into `folder` (created if needed) and removes files that an earlier
    /// export wrote but that no longer belong to a note. Files the app didn't write are
    /// left alone. Unchanged files aren't rewritten, and a drawing is only rendered (with
    /// `renderPNG`) when it changed or its PNG is missing.
    @discardableResult
    static func write(_ files: [ExportFile], to folder: URL, fileManager: FileManager = .default,
                      renderPNG: (Data) -> Data? = DrawingPNG.render) throws -> ExportSummary {
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        let manifestURL = folder.appending(path: manifestName)
        let previous = readManifest(at: manifestURL)
        let current = files.map(\.name)
        var manifest = Manifest(files: current.sorted())
        var summary = ExportSummary(total: files.filter { $0.contents != nil }.count)

        // Delete first: if only the case of a name changed ("Idea.md" → "idea.md"),
        // deleting after writing would remove the new file on a case-insensitive disk.
        for name in Set(previous.files).subtracting(current).sorted() {
            let url = folder.appending(path: name)
            if fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
                try fileManager.removeItem(at: url)
                summary.deleted += 1
            }
        }

        for file in files {
            let url = folder.appending(path: file.name)
            let data: Data
            switch file.content {
            case .markdown(let text):
                data = Data(text.utf8)
            case .drawing(let drawingData):
                let fingerprint = fingerprint(of: drawingData)
                let exists = fileManager.fileExists(atPath: url.path(percentEncoded: false))
                if exists, previous.drawings[file.name] == fingerprint {
                    manifest.drawings[file.name] = fingerprint
                    continue
                }
                guard let png = renderPNG(drawingData) else { continue }
                manifest.drawings[file.name] = fingerprint
                data = png
            case .photo(let photoData):
                let fingerprint = fingerprint(of: photoData)
                let exists = fileManager.fileExists(atPath: url.path(percentEncoded: false))
                if exists, previous.drawings[file.name] == fingerprint {
                    manifest.drawings[file.name] = fingerprint
                    continue
                }
                manifest.drawings[file.name] = fingerprint
                data = photoData
            }
            if let existing = try? Data(contentsOf: url), existing == data {
                continue
            }
            try data.write(to: url, options: .atomic)
            summary.written += 1
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let manifestData = try encoder.encode(manifest)
        if (try? Data(contentsOf: manifestURL)) != manifestData {
            try manifestData.write(to: manifestURL, options: .atomic)
        }
        return summary
    }

    /// SHA-256 of a drawing's data, as hex.
    static func fingerprint(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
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

    /// The last export's manifest. Exports before drawings were exported wrote a plain
    /// list of names, which is still read.
    static func readManifest(at url: URL) -> Manifest {
        guard let data = try? Data(contentsOf: url) else { return Manifest() }
        var manifest: Manifest
        if let decoded = try? JSONDecoder().decode(Manifest.self, from: data) {
            manifest = decoded
        } else if let names = try? JSONDecoder().decode([String].self, from: data) {
            manifest = Manifest(files: names)
        } else {
            return Manifest()
        }
        // Only plain names in this folder, never paths, in case the file was edited by hand.
        manifest.files = manifest.files.filter {
            !$0.contains("/") && ($0.hasSuffix(".md") || $0.hasSuffix(".png") || $0.hasSuffix(".jpg"))
        }
        return manifest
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
