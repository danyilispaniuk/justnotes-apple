import SwiftUI
import SwiftData

struct NotesListView: View {
    @Query(sort: \Note.updatedAt, order: .reverse) private var notes: [Note]
    @State private var searchText = ""
    @State private var isCreatingNote = false

    private var filteredNotes: [Note] {
        notes.filter { $0.matches(searchText) }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Recent notes")
                .navigationDestination(for: Note.self) { note in
                    NoteEditorView(note: note)
                }
                .navigationDestination(isPresented: $isCreatingNote) {
                    NoteEditorView(note: nil)
                }
                .searchable(text: $searchText, prompt: "Search")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            isCreatingNote = true
                        } label: {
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
}

#Preview {
    NotesListView()
        .modelContainer(previewContainer)
}

#Preview("Empty") {
    NotesListView()
        .modelContainer(for: Note.self, inMemory: true)
}
