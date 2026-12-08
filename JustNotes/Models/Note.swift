import Foundation
import SwiftData

@Model
final class Note {
    // Ready for iCloud (CloudKit) sync: every property has a default value and
    // nothing is marked unique, because CloudKit supports neither.
    var id: UUID = UUID()
    var title: String = ""
    /// All of the note's text (`NoteContent.plainText`): what search, cards and summaries use.
    /// For a note with attachments, the parts are kept in `contentData`.
    var text: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    /// Phase 8's single drawing. Read for notes saved before phase 9 and cleared when the
    /// note is saved again (the drawing then moves into `contentData`).
    @Attribute(.externalStorage) var drawingData: Data? = nil
    /// The text parts with drawings, photos and code snippets between them (`NoteContent`, a
    /// binary property list), or nil for a note without attachments, whose whole content is
    /// `text`. Optional, so adding it is a lightweight migration and fine for CloudKit. Stored
    /// outside the database file, since drawings and photos can be large.
    @Attribute(.externalStorage) var contentData: Data? = nil

    init(id: UUID = UUID(), title: String, text: String, createdAt: Date = .now, updatedAt: Date? = nil,
         drawingData: Data? = nil) {
        self.id = id
        self.title = title
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.drawingData = drawingData
    }
}

extension Note {
    var hasDrawing: Bool {
        drawingData != nil || (contentData != nil && content.hasDrawings)
    }

    /// The text and attachments, top to bottom. Notes from before phase 9 are read from
    /// `text` and `drawingData`.
    var content: NoteContent {
        if let contentData, let content = NoteContent.decoded(from: contentData) {
            return content
        }
        return NoteContent(text: text, drawing: drawingData)
    }

    var firstDrawingData: Data? {
        drawingData ?? (contentData == nil ? nil : content.drawings.first)
    }

    /// The first drawing or photo, shown on the card. Decodes the content only when there is one.
    var firstPicture: NoteAttachment? {
        if let drawingData { return .drawing(drawingData) }
        return contentData == nil ? nil : content.firstPicture
    }

    /// Stores `content`. A note without attachments keeps only `text`, as before phase 9.
    func setContent(_ content: NoteContent) {
        let data = content.hasAttachments ? content.encoded() : nil
        if contentData != data { contentData = data }
        if text != content.plainText { text = content.plainText }
        if drawingData != nil { drawingData = nil }
    }

    /// Case-insensitive match on title or text. A blank query matches every note.
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(query)
            || text.localizedCaseInsensitiveContains(query)
    }
}
