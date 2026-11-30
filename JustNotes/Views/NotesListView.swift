import SwiftUI
import SwiftData

struct NotesListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Note.updatedAt, order: .reverse) private var notes: [Note]
    @State private var searchText = ""

    private var filteredNotes: [Note] {
        notes.filter { $0.matches(searchText) }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Recent notes")
                .navigationDestination(for: Note.self) { note in
                    NoteDetailView(note: note)
                }
                .searchable(text: $searchText, prompt: "Search")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: addNote) {
                            Label("New note", systemImage: "plus")
                        }
                        .keyboardShortcut("n")
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if notes.isEmpty {
            ContentUnavailableView(
                "No notes yet",
                systemImage: "note.text",
                description: Text("Tap + to add your first note.")
            )
        } else if filteredNotes.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            ScrollView {
                MasonryLayout(minColumnWidth: 165, spacing: 12) {
                    ForEach(filteredNotes) { note in
                        NavigationLink(value: note) {
                            NoteCard(note: note)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
        }
    }

    // Placeholder until the note editor is added in phase 2.
    private func addNote() {
        withAnimation {
            modelContext.insert(Note(title: "New note", text: ""))
        }
        // Save now: autosave may not run before the app is closed, and the note would be lost.
        try? modelContext.save()
    }
}

#Preview {
    NotesListView()
        .modelContainer(previewContainer)
}

#Preview("Empty") {
    NotesListView()
        .modelContainer(for: Note.self, inMemory: true)
}
