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

/// Saving and deleting rules for notes, kept out of the views so they can be unit-tested.
@MainActor
enum NoteEditing {
    /// Saves a note with plain text and at most one drawing (kept for tests and simple callers).
    @discardableResult
    static func save(
        title: String,
        text: String,
        drawing: Data? = nil,
        to note: Note?,
        in context: ModelContext,
        now: Date = .now
    ) -> NoteSaveResult {
        save(title: title, content: NoteContent(text: text, drawing: drawing), to: note, in: context, now: now)
    }

    @discardableResult
    static func save(
        title: String,
        content: NoteContent,
        to note: Note?,
        in context: ModelContext,
        now: Date = .now
    ) -> NoteSaveResult {
        // The note was deleted elsewhere (for example from the grid's context menu)
        // while the editor was still open: don't touch it or bring it back.
        if let note, note.isDeleted || note.modelContext == nil {
            return .unchanged
        }

        // A drawing alone is enough to keep a note.
        let isEmpty = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && content.isBlank

        let result: NoteSaveResult
        switch (note, isEmpty) {
        case (nil, true):
            return .discarded
        case (nil, false):
            let newNote = Note(title: title, text: "", createdAt: now)
            newNote.setContent(content)
            context.insert(newNote)
            result = .created(newNote)
        case (let note?, true):
            context.delete(note)
            result = .deleted
        case (let note?, false):
            guard note.title != title || note.content != content else { return .unchanged }
            note.title = title
            note.setContent(content)
            // Bumping `updatedAt` moves the note to the top of the main page.
            note.updatedAt = now
            result = .updated(note)
        }

        commit(context)
        return result
    }

    static func delete(_ note: Note, in context: ModelContext) {
        context.delete(note)
        commit(context)
    }

    // Save right after every write: autosave may not run before the app is closed.
    private static func commit(_ context: ModelContext) {
        do {
            try context.save()
        } catch {
            print("Failed to save notes: \(error)")
        }
    }
}
