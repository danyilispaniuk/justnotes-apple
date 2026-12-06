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

    init(id: UUID = UUID(), title: String, text: String, createdAt: Date = .now, updatedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

extension Note {
    /// Case-insensitive match on title or text. A blank query matches every note.
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(query)
            || text.localizedCaseInsensitiveContains(query)
    }
}
