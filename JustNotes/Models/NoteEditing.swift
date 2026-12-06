import Foundation
import SwiftData

enum NoteSaveResult: Equatable {
    case unchanged
    /// A new note with no title and no text was dropped.
    case discarded
    case created(Note)
    case updated(Note)
    /// An existing note was cleared completely, so it was removed (like Google Keep).
    case deleted
}

/// Saving rules for the note editor, kept out of the view so they can be unit-tested.
@MainActor
enum NoteEditing {
    @discardableResult
    static func save(
        title: String,
        text: String,
        to note: Note?,
        in context: ModelContext,
        now: Date = .now
    ) -> NoteSaveResult {
        let isEmpty = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let result: NoteSaveResult
        switch (note, isEmpty) {
        case (nil, true):
            return .discarded
        case (nil, false):
            let newNote = Note(title: title, text: text, createdAt: now)
            context.insert(newNote)
            result = .created(newNote)
        case (let note?, true):
            context.delete(note)
            result = .deleted
        case (let note?, false):
            guard note.title != title || note.text != text else { return .unchanged }
            note.title = title
            note.text = text
            // Bumping `updatedAt` moves the note to the top of the main page.
            note.updatedAt = now
            result = .updated(note)
        }

        do {
            try context.save()
        } catch {
            print("Failed to save note: \(error)")
        }
        return result
    }
}
