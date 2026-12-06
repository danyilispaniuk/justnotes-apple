import Foundation
import SwiftData
import Testing
@testable import JustNotes

@MainActor
struct NotesContainerTests {
    @Test func localContainerStoresNotes() throws {
        let container = try NotesContainer.make(syncEnabled: false, inMemory: true)
        let context = container.mainContext

        context.insert(Note(title: "Idea", text: "Sync later"))
        try context.save()

        let notes = try context.fetch(FetchDescriptor<Note>())
        #expect(notes.map(\.title) == ["Idea"])
    }

    @Test func duplicateIDsAreAllowed() throws {
        // CloudKit doesn't support unique constraints, so `id` isn't unique anymore.
        let container = try NotesContainer.make(syncEnabled: false, inMemory: true)
        let context = container.mainContext
        let id = UUID()

        context.insert(Note(id: id, title: "One", text: ""))
        context.insert(Note(id: id, title: "Two", text: ""))
        try context.save()

        #expect(try context.fetchCount(FetchDescriptor<Note>()) == 2)
    }
}
