import Foundation
import SwiftData
import Testing
@testable import JustNotes

@MainActor
struct NoteEditingTests {
    let container: ModelContainer
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let earlier = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        container = try NotesContainer.make(syncEnabled: false, inMemory: true)
    }

    private var context: ModelContext { container.mainContext }

    private func noteCount() throws -> Int {
        try context.fetchCount(FetchDescriptor<Note>())
    }

    private func insertNote() throws -> Note {
        let note = Note(title: "Shopping", text: "Milk", createdAt: earlier)
        context.insert(note)
        try context.save()
        return note
    }

    @Test func emptyNewNoteIsDiscarded() throws {
        let result = NoteEditing.save(title: "  ", text: "\n", to: nil, in: context, now: now)
        #expect(result == .discarded)
        #expect(try noteCount() == 0)
    }

    @Test func newNoteIsCreated() throws {
        let result = NoteEditing.save(title: "Idea", text: "", to: nil, in: context, now: now)

        guard case .created(let note) = result else {
            Issue.record("Expected .created, got \(result)")
            return
        }
        #expect(note.title == "Idea")
        #expect(note.createdAt == now)
        #expect(note.updatedAt == now)
        #expect(try noteCount() == 1)
    }

    @Test func unchangedNoteKeepsItsDate() throws {
        let note = try insertNote()

        let result = NoteEditing.save(title: "Shopping", text: "Milk", to: note, in: context, now: now)

        #expect(result == .unchanged)
        #expect(note.updatedAt == earlier)
    }

    @Test func editedNoteIsUpdatedAndBumped() throws {
        let note = try insertNote()

        let result = NoteEditing.save(title: "Shopping", text: "Milk\nEggs", to: note, in: context, now: now)

        #expect(result == .updated(note))
        #expect(note.text == "Milk\nEggs")
        #expect(note.updatedAt == now)
        #expect(note.createdAt == earlier)
    }

    @Test func clearedNoteIsDeleted() throws {
        let note = try insertNote()

        let result = NoteEditing.save(title: "", text: " ", to: note, in: context, now: now)

        #expect(result == .deleted)
        #expect(try noteCount() == 0)
    }

    @Test func deleteRemovesNote() throws {
        let note = try insertNote()
        context.insert(Note(title: "Other", text: ""))

        NoteEditing.delete(note, in: context)

        #expect(try noteCount() == 1)
    }

    // MARK: Drawings

    private let drawing = Data([1, 2, 3])

    @Test func noteWithOnlyADrawingIsCreated() throws {
        let result = NoteEditing.save(title: "", text: " ", drawing: drawing, to: nil, in: context, now: now)

        guard case .created(let note) = result else {
            Issue.record("Expected .created, got \(result)")
            return
        }
        #expect(note.drawingData == drawing)
        #expect(note.hasDrawing)
    }

    @Test func addingADrawingUpdatesTheNote() throws {
        let note = try insertNote()

        let result = NoteEditing.save(title: "Shopping", text: "Milk", drawing: drawing, to: note, in: context, now: now)

        #expect(result == .updated(note))
        #expect(note.drawingData == drawing)
        #expect(note.updatedAt == now)
    }

    @Test func unchangedDrawingKeepsTheDate() throws {
        let note = Note(title: "", text: "", createdAt: earlier, drawingData: drawing)
        context.insert(note)
        try context.save()

        let result = NoteEditing.save(title: "", text: "", drawing: drawing, to: note, in: context, now: now)

        #expect(result == .unchanged)
        #expect(note.updatedAt == earlier)
    }

    @Test func clearingTheOnlyDrawingDeletesTheNote() throws {
        let note = Note(title: "", text: "", createdAt: earlier, drawingData: drawing)
        context.insert(note)
        try context.save()

        let result = NoteEditing.save(title: "", text: "", drawing: nil, to: note, in: context, now: now)

        #expect(result == .deleted)
        #expect(try noteCount() == 0)
    }

    @Test func savingDeletedNoteDoesNothing() throws {
        let note = try insertNote()
        NoteEditing.delete(note, in: context)

        // An editor that was still open on the deleted note saves when it closes.
        let result = NoteEditing.save(title: "Shopping", text: "Milk and eggs", to: note, in: context, now: now)

        #expect(result == .unchanged)
        #expect(try noteCount() == 0)
    }
}
