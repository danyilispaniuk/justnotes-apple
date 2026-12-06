import SwiftUI
import SwiftData

/// Creates a new note (`note == nil`) or edits an existing one. Changes are saved
/// when leaving the screen or when the app goes to the background; there's no Save button.
struct NoteEditorView: View {
    private enum Field { case title, text }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var note: Note?
    @State private var title: String
    @State private var text: String
    @State private var noteToDelete: Note?
    @FocusState private var focusedField: Field?

    /// Called after the note is deleted. When nil (the iPhone stack), the editor dismisses itself.
    private let onDelete: (() -> Void)?

    init(note: Note?, onDelete: (() -> Void)? = nil) {
        _note = State(initialValue: note)
        _title = State(initialValue: note?.title ?? "")
        _text = State(initialValue: note?.text ?? "")
        self.onDelete = onDelete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Title", text: $title, axis: .vertical)
                .font(.title2.bold())
                .focused($focusedField, equals: .title)

            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .focused($focusedField, equals: .text)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Note")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

            if let note {
                Text("Edited \(note.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding()
        .navigationTitle(note == nil ? "New note" : "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let note {
                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive) {
                        noteToDelete = note
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .keyboardShortcut(.delete, modifiers: .command)
                }
            }
            if focusedField != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { focusedField = nil }
                }
            }
        }
        .deleteNoteConfirmation(for: $noteToDelete, perform: delete)
        .onAppear {
            if note == nil { focusedField = .title }
        }
        .onDisappear(perform: save)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { save() }
        }
    }

    private func save() {
        switch NoteEditing.save(title: title, text: text, to: note, in: modelContext) {
        case .created(let saved), .updated(let saved):
            note = saved
        case .deleted:
            note = nil
        case .unchanged, .discarded:
            break
        }
    }

    private func delete(_ deleted: Note) {
        // Forget the note and its text first, so the save on disappear finds nothing to keep.
        note = nil
        title = ""
        text = ""
        NoteEditing.delete(deleted, in: modelContext)
        if let onDelete {
            onDelete()
        } else {
            dismiss()
        }
    }
}

#Preview("New note") {
    NavigationStack {
        NoteEditorView(note: nil)
    }
    .modelContainer(previewContainer)
}

#Preview("Edit note") {
    NavigationStack {
        NoteEditorView(note: SampleNotes.make()[2])
    }
    .modelContainer(previewContainer)
}
