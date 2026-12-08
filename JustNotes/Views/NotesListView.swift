import SwiftUI
import SwiftData

/// What the split view's editor column shows.
enum EditorTarget: Hashable {
    case note(Note)
    /// A new, not yet saved note. The UUID makes each tap on + open a fresh editor.
    case new(UUID)
}

/// Main page. On iPhone (compact width) the grid pushes the editor full-screen.
/// On iPad (regular width) and Mac, the grid and the editor sit side by side.
struct NotesListView: View {
    @Environment(\.modelContext) private var modelContext
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Query(sort: \Note.updatedAt, order: .reverse) private var notes: [Note]
    @State private var searchText = ""
    @State private var isCreatingNote = false
    @State private var selection: EditorTarget?
    @State private var noteToDelete: Note?
    @State private var isShowingExport = false
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .system

    private var filteredNotes: [Note] {
        notes.filter { $0.matches(searchText) }
    }

    private var usesSplitView: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    var body: some View {
        Group {
            if usesSplitView {
                splitView
            } else {
                stackView
            }
        }
        .deleteNoteConfirmation(for: $noteToDelete, perform: delete)
    }

    private var stackView: some View {
        NavigationStack {
            notesPage
                .navigationDestination(for: Note.self) { note in
                    NoteEditorView(note: note)
                }
                .navigationDestination(isPresented: $isCreatingNote) {
                    NoteEditorView(note: nil)
                }
        }
    }

    private var splitView: some View {
        NavigationSplitView {
            notesPage
                .navigationSplitViewColumnWidth(min: 320, ideal: 420, max: 640)
        } detail: {
            Group {
                switch selection {
                case .note(let note):
                    NoteEditorView(note: note, onDelete: { selection = nil })
                        .id(selection)
                case .new:
                    NoteEditorView(note: nil, onDelete: { selection = nil })
                        .id(selection)
                case nil:
                    ContentUnavailableView(
                        "No note selected",
                        systemImage: "note.text",
                        description: Text("Choose a note, or tap + to create one.")
                    )
                }
            }
        }
    }

    /// Export and Appearance: in the ⋯ menu on iPhone and iPad, next to + on the Mac.
    private var moreItemsPlacement: ToolbarItemPlacement {
        #if os(macOS)
        .primaryAction
        #else
        .secondaryAction
        #endif
    }

    @ToolbarContentBuilder
    private var moreToolbarItems: some ToolbarContent {
        ToolbarItem(placement: moreItemsPlacement) {
            Button {
                isShowingExport = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
        }
        ToolbarItem(placement: moreItemsPlacement) {
            // A button showing the current mode with a drop-down of the three choices.
            Menu {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { option in
                        Label(option.title, systemImage: option.systemImage)
                            .tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Label("Appearance", systemImage: appearance.systemImage)
            }
            .menuIndicator(.visible)
        }
    }

    private var notesPage: some View {
        content
            .navigationTitle("Recent notes")
            #if os(macOS)
            // In the sidebar, above the grid, the field is always shown in full.
            .searchable(text: $searchText, placement: .sidebar, prompt: "Search")
            #else
            .searchable(text: $searchText, prompt: "Search")
            #endif
            .toolbar {
                moreToolbarItems
                ToolbarItem(placement: .primaryAction) {
                    Button(action: createNote) {
                        Label("New note", systemImage: "plus")
                    }
                    .keyboardShortcut("n")
                }
            }
            .sheet(isPresented: $isShowingExport) {
                ExportSettingsView()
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
                        card(for: note)
                            .contextMenu {
                                Button(role: .destructive) {
                                    noteToDelete = note
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
                .padding()
            }
        }
    }

    @ViewBuilder
    private func card(for note: Note) -> some View {
        if usesSplitView {
            Button {
                selection = .note(note)
            } label: {
                NoteCard(note: note, isSelected: selection == .note(note))
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: note) {
                NoteCard(note: note)
            }
            .buttonStyle(.plain)
        }
    }

    private func createNote() {
        if usesSplitView {
            selection = .new(UUID())
        } else {
            isCreatingNote = true
        }
    }

    private func delete(_ note: Note) {
        // Close the note's editor first, so it saves and goes away before the note is deleted.
        if selection == .note(note) {
            selection = nil
        }
        Task { @MainActor in
            withAnimation {
                NoteEditing.delete(note, in: modelContext)
            }
        }
    }
}

#Preview {
    NotesListView()
        .environment(AutoExport(defaults: UserDefaults(suiteName: "preview") ?? .standard))
        .modelContainer(previewContainer)
}

#Preview("Empty") {
    NotesListView()
        .environment(AutoExport(defaults: UserDefaults(suiteName: "preview") ?? .standard))
        .modelContainer(for: Note.self, inMemory: true)
}
