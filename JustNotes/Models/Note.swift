import Foundation
import SwiftData

@Model
final class Note {
    // Ready for iCloud (CloudKit) sync: every property has a default value and
    // nothing is marked unique, because CloudKit supports neither.
    var id: UUID = UUID()
    var title: String = ""
    var text: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    /// A PencilKit drawing (`PKDrawing.dataRepresentation()`), or nil when the note has none.
    /// Optional, so adding it is a lightweight migration and fine for CloudKit.
    /// Stored outside the database file, since drawings can be large.
    @Attribute(.externalStorage) var drawingData: Data? = nil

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
    var hasDrawing: Bool { drawingData != nil }

    /// Case-insensitive match on title or text. A blank query matches every note.
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(query)
            || text.localizedCaseInsensitiveContains(query)
    }
}
