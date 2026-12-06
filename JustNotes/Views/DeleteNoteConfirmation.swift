import SwiftUI

extension View {
    /// Asks "Delete this note?" while `note` is set, and calls `perform` if the user confirms.
    func deleteNoteConfirmation(for note: Binding<Note?>, perform: @escaping (Note) -> Void) -> some View {
        confirmationDialog(
            "Delete this note?",
            isPresented: Binding(
                get: { note.wrappedValue != nil },
                set: { if !$0 { note.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: note.wrappedValue
        ) { pending in
            Button("Delete", role: .destructive) { perform(pending) }
        } message: { _ in
            Text("This can't be undone.")
        }
    }
}
