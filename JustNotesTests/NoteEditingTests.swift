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
        #expect(note.content.drawings == [drawing])
        #expect(note.hasDrawing)
    }

    @Test func addingADrawingUpdatesTheNote() throws {
        let note = try insertNote()

        let result = NoteEditing.save(title: "Shopping", text: "Milk", drawing: drawing, to: note, in: context, now: now)

        #expect(result == .updated(note))
        #expect(note.content.drawings == [drawing])
        #expect(note.drawingData == nil)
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

    // MARK: Text and several drawings

    private func content(_ top: String, _ drawings: [Data], below: [String]) -> NoteContent {
        var content = NoteContent(text: top)
        for (drawing, text) in zip(drawings, below) {
            content.appendDrawing(drawing)
            content.texts[content.texts.count - 1] = text
        }
        return content
    }

    @Test func textUnderAndBetweenDrawingsIsSaved() throws {
        let body = content("Top", [Data([1]), Data([2])], below: ["Middle", "Bottom"])

        guard case .created(let note) = NoteEditing.save(title: "Trip", content: body, to: nil, in: context, now: now) else {
            Issue.record("Expected .created")
            return
        }
        #expect(note.content == body)
        #expect(note.text == "Top\n\nMiddle\n\nBottom")
        #expect(note.firstDrawingData == Data([1]))
        #expect(note.hasDrawing)
    }

    @Test func addingASecondDrawingUpdatesTheNote() throws {
        let note = try insertNote()
        let one = content("Milk", [Data([1])], below: [""])
        NoteEditing.save(title: "Shopping", content: one, to: note, in: context, now: earlier)

        var two = one
        two.appendDrawing(Data([2]))
        let result = NoteEditing.save(title: "Shopping", content: two, to: note, in: context, now: now)

        #expect(result == .updated(note))
        #expect(note.content.drawings == [Data([1]), Data([2])])
        #expect(note.updatedAt == now)
    }

    @Test func unchangedContentWithDrawingsKeepsTheDate() throws {
        let note = try insertNote()
        let body = content("Milk", [Data([1]), Data([2])], below: ["Eggs", ""])
        NoteEditing.save(title: "Shopping", content: body, to: note, in: context, now: earlier)

        let result = NoteEditing.save(title: "Shopping", content: body, to: note, in: context, now: now)

        #expect(result == .unchanged)
        #expect(note.updatedAt == earlier)
    }

    @Test func textOnlyNoteStoresNoContentData() throws {
        guard case .created(let note) = NoteEditing.save(title: "", content: NoteContent(text: "Plain"),
                                                         to: nil, in: context, now: now) else {
            Issue.record("Expected .created")
            return
        }
        #expect(note.contentData == nil)
        #expect(note.text == "Plain")
        #expect(!note.hasDrawing)
    }

    /// Notes saved by phase 8 kept their one drawing in `drawingData`.
    @Test func phase8DrawingIsReadAndMovedOnTheNextEdit() throws {
        let note = Note(title: "Old", text: "Above", createdAt: earlier, drawingData: Data([9]))
        context.insert(note)
        try context.save()

        #expect(note.content == NoteContent(text: "Above", drawing: Data([9])))
        #expect(note.firstDrawingData == Data([9]))

        var edited = note.content
        edited.texts[1] = "Below"
        NoteEditing.save(title: "Old", content: edited, to: note, in: context, now: now)

        #expect(note.drawingData == nil)
        #expect(note.content.texts == ["Above", "Below"])
        #expect(note.content.drawings == [Data([9])])
    }
}
